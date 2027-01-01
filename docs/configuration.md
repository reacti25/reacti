# Configuration — backend environment variables

The Laravel backend (`backend/`) is configured entirely through environment
variables. `backend/.env.example` is the template; copy it to `backend/.env`
and fill in the real values for your environment. The committed `.env.example`
ships **production-safe defaults** (`APP_ENV=production`, `APP_DEBUG=false`,
`LOG_LEVEL=error`) so it is safe to copy to a server as-is — for local
development, apply the three dev overrides noted at the top of the file.

> **Never commit a real `.env`** (only `.env.example`), and never put a real
> secret in a file tracked by git. Secrets reach CI via GitHub Actions secrets
> (`gh secret set`), never chat, never the repo.

## Required to boot

The app will not function correctly without these:

| Variable | Meaning | Notes |
|---|---|---|
| `APP_KEY` | Laravel app encryption key | Generate with `php artisan key:generate`. Required. |
| `APP_ENV` | Environment name | `production` on servers, `local` in dev. |
| `APP_DEBUG` | Verbose error pages | **Must be `false` in production** (Ignition leaks source/env on errors). |
| `APP_URL` | Canonical base URL | `https://reacti.io` in prod; used for absolute asset/media URLs. |
| `DB_CONNECTION`, `DB_HOST`, `DB_PORT`, `DB_DATABASE`, `DB_USERNAME`, `DB_PASSWORD` | MySQL connection | The app uses MySQL in every non-test environment (tests use in-memory SQLite). |
| `JWT_SECRET` | `tymon/jwt-auth` signing secret | Generate with `php artisan jwt:secret`. All API auth tokens depend on it. |
| `APP_KEY_VALUE` | Mobile `App-Key` header gate | The mobile client sends this on every request; generate a fresh random value per environment. |
| `CORS_ALLOWED_ORIGINS` | Browser origins allowed to call `/api/*` | Comma-separated. The native app sends no `Origin`, so it is unaffected. Defaults to the `reacti.io` web origins. |

## Required for realtime (patent flow + live chat)

Realtime broadcasting (Pusher) drives live message delivery and the patent
reaction/viewed events. Without it, chat falls back to no live updates.

| Variable | Meaning |
|---|---|
| `BROADCAST_DRIVER` / `BROADCAST_CONNECTION` | `pusher` |
| `PUSHER_APP_ID`, `PUSHER_APP_KEY`, `PUSHER_APP_SECRET` | Pusher app credentials |
| `PUSHER_APP_CLUSTER`, `PUSHER_HOST`, `PUSHER_PORT`, `PUSHER_SCHEME` | Pusher host/transport |

> The **client** realtime host/key is being moved out of hardcoded Flutter code
> into build-time `--dart-define` config (plan A2). Confirm the correct
> production realtime host before wiring it (see `NEEDS-ACHIA.md`).

## Required for push notifications

| Variable | Meaning |
|---|---|
| `FIREBASE_CREDENTIALS` | Path to the Firebase service-account JSON (the file lives **outside** the repo, e.g. `storage/app/firebase/credentials.json`). This is what Hostinger uses. On a server with no such file (the AWS container) the value may instead be the JSON itself as one line: a value starting with `{` is read as JSON, anything else as a path. Secret in that form. Pinned by `backend/tests/Feature/Firebase/FirebaseCredentialsFromEnvTest.php`. |
| `FIREBASE_PROJECT` | Which entry of the Firebase package config to use. Only `app` exists, and it is the default when unset. It is **not** the Google project id: that comes from the service account. |

## Optional / feature-gated

| Group | Variables | When needed |
|---|---|---|
| Mail | `MAIL_*`, `MAIL_FROM_ADDRESS`, `MAIL_FROM_NAME` | OTP/registration/reset emails. |
| AWS S3 | `AWS_*` | Only if media uploads use S3 instead of the local disk (`FILESYSTEM_DISK`). |
| Sign in with Google and Apple | `GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS` | Comma separated app ids whose sign-in proof the server accepts. Empty (the default) switches that provider off. |
| Cancel the Apple link | `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY` | With Apple sign-in: Apple requires the link to be cancelled on Delete Account. The key is the `.p8` file in base64, on one line. |
| Sign-up limit | `REACTI_SIGNUP_LIMIT_PER_DEVICE` | How many accounts one phone may create in 30 days (default 3). `0` switches the limit off; the testing lab sets `0`. |
| Reverb | `REVERB_*`, `VITE_REVERB_*` | Self-hosted realtime alternative to Pusher; usually disabled in prod. |
| Redis / Memcached | `REDIS_*`, `MEMCACHED_HOST` | Only if you switch cache/queue drivers off the file/database defaults. |
| Stripe | `STRIPE_*` | Billing (Cashier) — being removed per DG6; leave blank. |
| Behind a proxy (AWS) | `TRUSTED_PROXIES`, `SERVED_BY` | `TRUSTED_PROXIES` names the proxies whose `X-Forwarded-*` headers are believed: `*` or a comma-separated list of IPs/CIDRs. **Unset or empty trusts no proxy**, which is how the Hostinger server runs: leave it empty there. The AWS server sets `*` because only the load balancer can reach the instance. `SERVED_BY` (`hostinger` by default, `aws` there) is sent as `X-Reacti-Origin` on every response. Pinned by `backend/tests/Feature/Ops/EdgeReadinessTest.php`. |
| Two servers on one database (AWS move) | `REACTI_SCHEDULER`, `DB_QUEUE` | For the time an AWS server and the Hostinger server share one database. `REACTI_SCHEDULER` is read by the image's role launcher (`backend/docker/bin/reacti`), not by Laravel: `off` makes the scheduler container idle, for as long as another server still runs the schedule; unset or any other value runs it. `DB_QUEUE` (default `default`) names the queue the database queue connection uses: give the second server its own name so each worker takes only its own server's jobs. Both are in `backend/.env.aws.example`. |
| Database far from the server (AWS) | `DB_EMULATE_PREPARES`, `DB_PERSISTENT` | For a server that reaches its database over the network (the AWS server and the Hostinger database). `DB_EMULATE_PREPARES=true` sends each query in one trip instead of two; `DB_PERSISTENT=true` lets a PHP worker keep its database connection open between requests. **Unset or `false` leaves both off**, and the MySQL settings are then exactly the framework's: leave them unset on Hostinger. Read in `backend/config/database.php`, pinned by `backend/tests/Unit/DatabaseConfigTest.php`. |
| Session/cache tuning | `SESSION_DRIVER`, `SESSION_LIFETIME`, `SESSION_SECURE_COOKIE`, `CACHE_STORE`, `QUEUE_CONNECTION` | Have sane defaults; override only intentionally. `SESSION_SECURE_COOKIE` must stay `true` outside plain-HTTP local dev. |

## Deploying checklist

Before a production deploy, confirm in `.env`:

- [ ] `APP_ENV=production`
- [ ] `APP_DEBUG=false` (no Ignition stack traces to clients)
- [ ] `LOG_LEVEL=error` (or `warning`) — not `debug`
- [ ] `APP_KEY` is set (`php artisan key:generate`)
- [ ] `JWT_SECRET` is set (`php artisan jwt:secret`)
- [ ] `APP_URL` is the real HTTPS origin (`https://reacti.io`)
- [ ] `APP_KEY_VALUE` is set to this environment's mobile gate value
- [ ] `CORS_ALLOWED_ORIGINS` lists only the intended web origins
- [ ] `SESSION_SECURE_COOKIE=true`
- [ ] Database credentials point at the production DB, and migrations have run
- [ ] Pusher and Firebase credentials are present (realtime + push work)
- [ ] No real secret is committed anywhere — `.env` is not in git
