#!/usr/bin/env python3
"""End-to-end smoke for the production-shaped stack (AWS move step 1).

Drives the real API through the fake ALB and listens on the websocket like
the app does (Pusher protocol 7), so one run proves:

  * two web replicas behind a TLS proxy serve the API with https URLs
  * uploaded media comes back byte for byte through the API host, whichever
    web replica answers (both mount the same uploads folder)
  * a 1:1 message reaches the receiver live (sync broadcast -> Reverb)
  * a reaction reaches the sender live (queued broadcast -> worker -> Reverb)
  * a group message reaches the other member live
  * the host's app-link files name the app in --app-id (the staging app
    unless said otherwise), so an invite link opens the right app

Stdlib plus `websockets`. Exit code 0 only when every step passed.

  python3 smoke_aws.py --ca infra/fake-alb/certs/fullchain.pem \
      --video /tmp/smoke.mp4 --reaction /tmp/reaction.mp4

Against a real stack leave --ca out (the system trust store is used), pass
--api, --ws, --key, --password and --origin, and put the load balancer's
entry secret in the environment variable REACTI_EDGE_SECRET. It is sent as
X-Reacti-Edge to the API host only and is never printed.
"""
from __future__ import annotations

import argparse
import asyncio
import json
import mimetypes
import os
import ssl
import sys
import time
import urllib.error
import urllib.request
import uuid
from urllib.parse import urlsplit

import websockets

USER_A = "smoke-a@reacti.test"
USER_B = "smoke-b@reacti.test"
# Same name the staging seeder gives the pair's shared group, so it is reused.
GROUP_NAME = "Smoke Test Group"
EDGE_HEADER = "X-Reacti-Edge"


def origin_of(url: str) -> tuple[str, str]:
    """(scheme, host[:port]) of a URL, lower-cased, for same-host checks."""
    parts = urlsplit(url)
    return parts.scheme.lower(), parts.netloc.lower()


class EdgeSafeRedirects(urllib.request.HTTPRedirectHandler):
    """Follow redirects, but drop X-Reacti-Edge when one leaves the API host."""

    def __init__(self, origin: tuple[str, str]):
        """Remember the API origin, the only place the header may go."""
        self.origin = origin

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        """Build the follow-up request; strip the secret for a foreign host."""
        new = super().redirect_request(req, fp, code, msg, headers, newurl)
        # urllib copies the old headers onto the new request, so a redirect
        # to a media host would otherwise carry the secret there.
        if new is not None and origin_of(newurl) != self.origin:
            for key in [k for k in new.headers if k.lower() == EDGE_HEADER.lower()]:
                del new.headers[key]
        return new


def log(msg: str) -> None:
    """Print one progress line, flushed so CI shows it in order."""
    print(f"[smoke] {msg}", flush=True)


class Api:
    """Minimal HTTPS client for the API behind the fake ALB.

    Every call returns (status, lower-cased headers, body bytes) and never
    raises on an HTTP or network error (status 0 means no answer), so the
    caller can report what it got.
    """

    def __init__(self, base: str, ctx: ssl.SSLContext):
        """Remember the API base URL and trust only the given TLS context.

        The edge secret (env REACTI_EDGE_SECRET, optional) is what a real
        load balancer demands on API requests; the fake one in CI has none.
        """
        self.base = base.rstrip("/")
        self.origin = origin_of(self.base)
        self.edge = os.environ.get("REACTI_EDGE_SECRET", "")
        self.opener = urllib.request.build_opener(
            urllib.request.HTTPSHandler(context=ctx), EdgeSafeRedirects(self.origin)
        )

    def _send(self, req: urllib.request.Request):
        """Send one request; turn HTTP and network errors into a status."""
        try:
            with self.opener.open(req, timeout=120) as res:
                return res.status, {k.lower(): v for k, v in res.headers.items()}, res.read()
        except urllib.error.HTTPError as e:
            return e.code, {k.lower(): v for k, v in e.headers.items()}, e.read()
        except (urllib.error.URLError, OSError) as e:
            return 0, {}, str(e).encode()

    def get(self, path: str, token: str | None = None):
        """GET an API path, or a full https URL as given."""
        url = path if path.startswith("https://") else f"{self.base}/{path}"
        return self._send(urllib.request.Request(url, headers=self._headers(url, token)))

    def post_json(self, path: str, body: dict, token: str | None = None):
        """POST a JSON body to an API path."""
        data = json.dumps(body).encode()
        url = f"{self.base}/{path}"
        headers = self._headers(url, token) | {"Content-Type": "application/json"}
        return self._send(urllib.request.Request(url, data=data, headers=headers, method="POST"))

    def post_form(self, path: str, fields: dict, token: str | None = None, files: dict | None = None):
        """POST a multipart form: text fields plus files read from disk."""
        boundary = f"----smoke{uuid.uuid4().hex}"
        body = bytearray()
        for name, value in fields.items():
            body += f"--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n{value}\r\n".encode()
        for name, path_on_disk in (files or {}).items():
            ctype = mimetypes.guess_type(path_on_disk)[0] or "application/octet-stream"
            # basename, not a split on "/": a Windows path uses backslashes.
            filename = os.path.basename(path_on_disk)
            body += (
                f"--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"; filename=\"{filename}\"\r\n"
                f"Content-Type: {ctype}\r\n\r\n"
            ).encode()
            with open(path_on_disk, "rb") as fh:
                body += fh.read()
            body += b"\r\n"
        body += f"--{boundary}--\r\n".encode()
        url = f"{self.base}/{path}"
        headers = self._headers(url, token) | {"Content-Type": f"multipart/form-data; boundary={boundary}"}
        return self._send(urllib.request.Request(url, data=bytes(body), headers=headers, method="POST"))

    def _headers(self, url: str, token: str | None) -> dict:
        """Headers for one request to url: what the app sends, plus the edge
        secret when one is set and url is on the API host."""
        h = {"Accept": "application/json", "User-Agent": "reacti-smoke/1"}
        if token:
            h["Authorization"] = f"Bearer {token}"
        # Media URLs inside API answers can point at another host, and that
        # host must never learn the secret.
        if self.edge and origin_of(url) == self.origin:
            h[EDGE_HEADER] = self.edge
        return h


def expect(cond: bool, what: str, detail: object = "") -> None:
    """Log the step as ok, or log the failure with its detail and exit 1."""
    if not cond:
        log(f"FAIL: {what} {detail}")
        sys.exit(1)
    log(f"ok: {what}")


def http_urls(obj, found: list[str]) -> list[str]:
    """Collect every string value that looks like a URL."""
    if isinstance(obj, dict):
        for v in obj.values():
            http_urls(v, found)
    elif isinstance(obj, list):
        for v in obj:
            http_urls(v, found)
    elif isinstance(obj, str) and obj.startswith(("http://", "https://")):
        found.append(obj)
    return found


class Socket:
    """One Pusher-protocol connection, authorised through /api/broadcasting/auth."""

    def __init__(self, ws_base: str, key: str, api: Api, token: str, ctx: ssl.SSLContext):
        """Build the websocket URL; nothing connects until connect()."""
        self.url = f"{ws_base.rstrip('/')}/app/{key}?protocol=7&client=reacti-smoke&version=1&flash=false"
        self.api, self.token, self.ctx = api, token, ctx
        self.ws = None
        self.socket_id = None

    async def connect(self):
        """Open the websocket and keep the socket id the server hands out."""
        self.ws = await websockets.connect(self.url, ssl=self.ctx, open_timeout=20)
        hello = json.loads(await asyncio.wait_for(self.ws.recv(), 20))
        expect(hello.get("event") == "pusher:connection_established", "websocket handshake", hello)
        self.socket_id = json.loads(hello["data"])["socket_id"]

    async def subscribe(self, channel: str):
        """Join a private channel, signing the request through the API."""
        status, _, body = self.api.post_form(
            "broadcasting/auth", {"socket_id": self.socket_id, "channel_name": channel}, token=self.token
        )
        expect(status == 200, f"channel auth {channel}", body[:300])
        auth = json.loads(body)["auth"]
        await self.ws.send(json.dumps({"event": "pusher:subscribe", "data": {"channel": channel, "auth": auth}}))
        while True:
            msg = json.loads(await asyncio.wait_for(self.ws.recv(), 20))
            if msg.get("event") == "pusher_internal:subscription_succeeded":
                log(f"ok: subscribed {channel}")
                return
            if msg.get("event") == "pusher:error":
                expect(False, f"subscribe {channel}", msg)

    async def wait_for(self, predicate, timeout: float, what: str) -> dict:
        """Return the first event predicate(event, data) accepts; fail on timeout."""
        deadline = time.monotonic() + timeout
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                expect(False, what, "timed out")
            try:
                raw = await asyncio.wait_for(self.ws.recv(), remaining)
            except asyncio.TimeoutError:
                expect(False, what, "timed out")
            msg = json.loads(raw)
            if msg.get("event") == "pusher:ping":
                await self.ws.send(json.dumps({"event": "pusher:pong", "data": {}}))
                continue
            data = msg.get("data")
            if isinstance(data, str):
                try:
                    data = json.loads(data)
                except ValueError:
                    pass
            if predicate(msg.get("event", ""), data):
                log(f"ok: {what} (event {msg.get('event')})")
                return msg
            log(f"  ... other event on {msg.get('channel')}: {msg.get('event')}")

    async def close(self):
        """Close the websocket if it was opened."""
        if self.ws:
            await self.ws.close()


def login(api: Api, email: str, password: str) -> tuple[int, str]:
    """Log a seeded account in and return (user id, token)."""
    status, _, body = api.post_json("login", {"email": email, "password": password})
    expect(status == 200, f"login {email}", body[:300])
    data = json.loads(body)["data"]
    return int(data["id"]), data["token"]


def mentions(data, message_id: int) -> bool:
    """True when the event payload carries the message id anywhere."""
    return str(message_id) in json.dumps(data)


async def main() -> None:
    """Run the eight smoke steps in order; the first failure exits 1."""
    p = argparse.ArgumentParser()
    p.add_argument("--api", default="https://api.reacti.test/api")
    p.add_argument("--ws", default="wss://ws.reacti.test")
    p.add_argument("--key", default="reacti-ci-key", help="REVERB_APP_KEY")
    p.add_argument("--password", default="smoke-ci-password-1", help="STAGING_SEED_PASSWORD")
    p.add_argument("--user-a", default=USER_A, help="email of the sending smoke account")
    p.add_argument("--user-b", default=USER_B, help="email of the receiving smoke account")
    p.add_argument("--ca", help="CA/cert PEM the fake ALB serves; without it the system trust store is used")
    p.add_argument("--origin", default="aws-compose", help="expected X-Reacti-Origin answer header (SERVED_BY)")
    p.add_argument("--app-id", default="com.reacti.app.staging", help="app the host's invite links must open")
    p.add_argument("--video", required=True, help="video sent A -> B (tests the upload path)")
    p.add_argument("--reaction", required=True, help="short video B sends back as the reaction")
    args = p.parse_args()

    # cafile=None loads the system trust store; verification stays on either way.
    ctx = ssl.create_default_context(cafile=args.ca)
    api = Api(args.api, ctx)

    # 1. The stack answers.
    origin = args.api.rsplit("/api", 1)[0]
    up_url = origin + "/up"
    for _ in range(60):
        status, headers, _ = api.get(up_url)
        if status == 200:
            break
        time.sleep(2)
    expect(status == 200, "/up answers 200", status)
    expect(headers.get("x-reacti-origin") == args.origin, "X-Reacti-Origin set by the app", headers.get("x-reacti-origin"))

    # The host names the right app for invite links (iPhone file, then Android file).
    # The closing quote keeps "com.reacti.app" from matching "com.reacti.app.staging".
    for name in ("apple-app-site-association", "assetlinks.json"):
        status, _, body = api.get(f"{origin}/.well-known/{name}")
        expect(status == 200 and f'{args.app_id}"'.encode() in body, f"{name} names {args.app_id}", status)

    # 2. Both seeded accounts log in.
    a_id, a_tok = login(api, args.user_a, args.password)
    b_id, b_tok = login(api, args.user_b, args.password)

    # 3. B listens on its receiver channel before A sends.
    b_sock = Socket(args.ws, args.key, api, b_tok, ctx)
    await b_sock.connect()
    await b_sock.subscribe(f"private-chat-receiver.{b_id}")

    # 4. A sends a video to B. The response must carry only https URLs and a
    #    media URL on the API host. Fetching that URL several times spreads
    #    over both web replicas, and every answer must be the uploaded bytes:
    #    the replicas share one uploads folder (on AWS, the Hostinger one).
    status, _, body = api.post_form(
        f"auth/chat/send/{b_id}", {"text": "[smoke] video", "message_type": "normal"}, token=a_tok, files={"file": args.video}
    )
    expect(status == 200, "A sends a video to B", body[:500])
    chat = json.loads(body)["data"]["chat"]
    message_id, room_id, file_url = int(chat["id"]), chat["room_id"], chat["file"]
    urls = http_urls(chat, [])
    expect(all(u.startswith("https://") for u in urls), "every URL in the send response is https", urls)
    expect(isinstance(file_url, str) and file_url.startswith(origin + "/"), "media URL is on the API host", file_url)
    with open(args.video, "rb") as fh:
        sent = fh.read()
    for _ in range(4):
        status, _, blob = api.get(file_url)
        expect(
            status == 200 and blob == sent,
            "media read back through the API host, byte-exact",
            (status, len(blob), len(sent), blob[:300] if status != 200 else b""),
        )

    # 5. B received the message live (sync broadcast through Reverb).
    await b_sock.wait_for(lambda ev, d: mentions(d, message_id), 20, "B receives the message over the websocket")

    # 6. A listens on the room; B opens the message and reacts. The reaction
    #    event is queued, so this leg proves worker -> Reverb -> client.
    a_sock = Socket(args.ws, args.key, api, a_tok, ctx)
    await a_sock.connect()
    await a_sock.subscribe(f"private-chat-room.{room_id}")

    status, _, body = api.post_form(f"auth/chat/mark-viewed/{message_id}", {}, token=b_tok)
    expect(status == 200, "B marks the message viewed", body[:300])
    status, _, body = api.post_form(
        f"auth/chat/send/{a_id}",
        {"message_type": "reaction", "reply_to_id": str(message_id)},
        token=b_tok,
        files={"file": args.reaction},
    )
    expect(status == 200, "B uploads a reaction", body[:500])
    # Exact event name: the read receipt (sync) also mentions these ids and
    # must not stand in for the queued reaction event.
    await a_sock.wait_for(
        lambda ev, d: ev.endswith("MessageReactionEvent"),
        40,
        "A receives MessageReactionEvent over the websocket (queued -> worker -> Reverb)",
    )

    # 7. A few authenticated reads spread over both web replicas.
    for _ in range(4):
        status, headers, _ = api.get("profile", token=a_tok)
        expect(status == 200 and headers.get("x-reacti-origin") == args.origin, "profile read through the ALB", status)

    # 8. Group chat: A sends to a group both accounts are in, B hears it on
    #    its own group channel. The group is reused between runs and made
    #    once where the accounts have none (the AWS smoke pair starts bare).
    status, _, body = api.get("auth/group/list", token=a_tok)
    expect(status == 200, "A lists its groups", body[:300])
    group = next((g for g in json.loads(body)["groups"] if g["name"] == GROUP_NAME), None)
    if group is None:
        status, _, body = api.post_form("auth/group/create", {"name": GROUP_NAME, "members[0]": str(b_id)}, token=a_tok)
        expect(status in (200, 201) and json.loads(body).get("success"), "A creates the smoke group", body[:500])
        group = json.loads(body)["data"]
    await b_sock.subscribe(f"private-group-message.{b_id}")
    status, _, body = api.post_form(f"auth/group/{group['id']}/send", {"text": "[smoke] group"}, token=a_tok)
    # This endpoint answers 200 with success:false for "not a member".
    expect(status == 200 and json.loads(body).get("success"), "A sends a message to the group", body[:500])
    group_message_id = int(json.loads(body)["data"]["message"]["id"])
    await b_sock.wait_for(
        lambda ev, d: ev.endswith("GroupMessageSendEvent") and mentions(d, group_message_id),
        20,
        "B receives the group message over the websocket",
    )

    await b_sock.close()
    await a_sock.close()
    log("ALL PASSED")


if __name__ == "__main__":
    asyncio.run(main())
