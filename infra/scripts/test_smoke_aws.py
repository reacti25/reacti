#!/usr/bin/env python3
"""Check that smoke_aws.py sends the edge secret to the API host and nowhere else.

Plain asserts: no network, no test framework, nothing to install.

  python infra/scripts/test_smoke_aws.py
"""
import os
import ssl
import sys
import types

# smoke_aws imports `websockets` at the top, but this check never opens one.
# A stand-in lets CI run the check before the slow image build, without a
# pip install.
sys.modules.setdefault("websockets", types.ModuleType("websockets"))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smoke_aws  # noqa: E402  (the path line above must run first)

EDGE_VALUE = "test-edge-value"
API = "https://api.example.test/api"
# Hosts that must never get the secret: another host, look-alikes of the API
# host, and the API host over plain http or on another port.
FOREIGN = [
    "https://media.example.test/uploads/a.mp4",
    "https://api.example.test.evil.test/api/profile",
    "https://api.example.test@evil.test/api/profile",
    "https://evil.test/https://api.example.test/api/profile",
    "http://api.example.test/api/profile",
    "https://api.example.test:8443/api/profile",
]


def make_api(secret: str) -> smoke_aws.Api:
    """An Api whose requests are captured, not sent; secret "" means unset."""
    os.environ["REACTI_EDGE_SECRET"] = secret
    api = smoke_aws.Api(API, ssl.create_default_context())
    api._send = lambda req: req
    return api


def edge(req) -> str | None:
    """The edge header on a captured request (urllib stores it capitalised)."""
    return req.get_header(smoke_aws.EDGE_HEADER.capitalize())


def main() -> None:
    """Run every check; the first failed assert exits non-zero."""
    api = make_api(EDGE_VALUE)
    # Present on every kind of request to the API host.
    assert edge(api.get("profile")) == EDGE_VALUE
    assert edge(api.get("https://API.example.test/up")) == EDGE_VALUE
    assert edge(api.post_json("login", {})) == EDGE_VALUE
    assert edge(api.post_form("auth/chat/send/1", {"text": "x"})) == EDGE_VALUE
    # Absent for every foreign host, even with a token.
    for url in FOREIGN:
        assert smoke_aws.EDGE_HEADER not in api._headers(url, "t"), url
        # Api.get only takes https URLs as given (anything else is a path
        # under the API base), so only those can leave the API host there.
        if url.startswith("https://"):
            assert edge(api.get(url, token="t")) is None, url

    # A redirect keeps the header on the API host and loses it elsewhere.
    redirects = smoke_aws.EdgeSafeRedirects(api.origin)
    req = api.get("profile")
    same = redirects.redirect_request(req, None, 302, "Found", {}, "https://api.example.test/api/other")
    assert edge(same) == EDGE_VALUE
    for url in FOREIGN:
        away = redirects.redirect_request(req, None, 302, "Found", {}, url)
        assert edge(away) is None, url

    # No secret in the environment (CI): no header at all.
    assert edge(make_api("").get("profile")) is None
    print("ok: edge header goes to the API host only")


if __name__ == "__main__":
    main()
