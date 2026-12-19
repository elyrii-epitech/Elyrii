# Password reset by email (#296)

Backend-only implementation; the existing mobile screens and JSON contract are unchanged.
All URLs below are relative to the gateway.

1. `POST /auth/password-reset/request` with `{"email":"user@example.com"}`.
   Returns `202` with the same message for registered and unknown addresses. Delivery
   runs asynchronously; acceptance does not guarantee inbox delivery. Unconfigured
   or invalid mail settings return `503` before account lookup.
   Recovery uses the same lookup as login. An exact match takes precedence.
   A case-insensitive match must identify a single account. The code goes to the
   stored address. Ambiguous requests receive the same `202` without sending mail.
2. The email contains a copyable, single-use code valid for 15 minutes.
3. `POST /auth/password-reset/confirm` with `{"code":"<emailed-code>","password":"<new-password>"}`.
   Returns `200` on success, `400` for invalid/expired/reused codes or invalid input,
   and `503` for storage failure. Passwords must contain 12–128 characters.
   The user signs in again using their new password.

## Direct SMTP

Configure these only in the backend process/container environment, through the
deployment secret store or an untracked env file. Do not put credentials in the app.

| Variable | Value |
| --- | --- |
| `PASSWORD_RESET_MAIL_PROVIDER` | `smtp` (automatically selected when `SMTP_HOST` is set) |
| `SMTP_HOST` | Mail provider hostname |
| `SMTP_PORT` | `587` by default; `465` for implicit TLS |
| `SMTP_SECURE` | `false` for STARTTLS, `true` for implicit TLS; inferred from port if omitted |
| `SMTP_USER` | SMTP authentication username |
| `SMTP_PASSWORD` | SMTP authentication password or provider app password |
| `SMTP_FROM` | Single sender email address authorized by the provider |

SMTP authentication must succeed before the server sends a code, even when
the relay omits `AUTH`. STARTTLS is mandatory when implicit TLS is off. Certificates are verified, TLS
must be at least 1.2, and connection/greeting/socket timeouts are 10 seconds.
SMTP debug logging and attachment file/URL access are disabled. The plain-text
French template includes the code, lifetime, and instructions to ignore an
unsolicited request; it never includes a password or tracking link.

## Existing webhook

Use `PASSWORD_RESET_MAIL_PROVIDER=webhook`, `PASSWORD_RESET_MAIL_WEBHOOK` and
`PASSWORD_RESET_MAIL_SECRET` to retain the existing integration. If `SMTP_HOST` is
absent, the webhook remains the default. The URL must use HTTPS and contain no
credentials, query, or fragment. Redirects fail; a non-2xx response or a 10-second
timeout invalidates the issued code. JSON remains
`{"template":"password-reset","to":"user@example.com","code":"...","expiresInMinutes":15}`
with `Authorization: Bearer <server-secret>`.

## Persistence and validation

Apply the server migrations through `0013_password_changed_at.sql`, including
`0006_native_auth_recovery.sql`.
Only SHA-256 code hashes reach PostgreSQL. Issuance has an atomic one-minute
per-account cooldown, and a new code replaces the old one. Confirmation consumes
the hash, updates the Argon2id password, advances `password_changed_at` and
deletes all refresh sessions in one transaction.

After a reset, access and refresh tokens carry the new timestamp in milliseconds
as `passwordVersion`. HTTP, WebSocket and refresh checks require an exact match
with the account. A fresh login works immediately, even in the same second as
the reset. On rollout, users whose accounts already have a reset timestamp
must sign in again if their tokens lack the version. Other sessions stay valid.

Delivery failure deletes only its own hash, preserving a newer concurrent reset.
Existing request body limits and per-process IP quotas still apply; replicas need
shared gateway/provider quotas. `PASSWORD_RESET_TRUSTED_PROXY_IPS` must contain
only actual trusted peers when forwarded IPs are used.

Run from `elyrii_server/`:

```sh
bun --no-env-file test modules/auth/password-reset.service.test.ts modules/auth/password-reset.rate-limit.test.ts modules/auth/password-reset.mailer.test.ts
bun run test:password-reset
bun run build
```

The database runner requires local PostgreSQL binaries (`POSTGRES_BINDIR` may
override `pg_config --bindir`). It creates and stops its own disposable loopback
cluster, and does not load a `.env` file. Tests use captured email delivery and
mock SMTP/webhook boundaries. Real inbox delivery still requires provider
configuration and a staging check; these tests do not send real messages.

## Docker/VPS settings

Both `docker-compose-vm.yml` and `elyrii_server/docker-compose.yml` forward the
mail variables above to the backend without embedding a provider or credentials.
Use a protected, untracked env file with `docker compose --env-file <auth.env>`;
keep the existing deployment env file too when it supplies database/JWT settings.
The sender and SMTP credentials can be changed independently of the app build.
For an existing SMTP account, map its authorized sender address to `SMTP_FROM`.

## HTTPS for a VPS IP or domain

From the repository root, add the HTTPS overlay to the existing Compose command.
Keep the same project name, base file and env files as the running deployment.
This example upgrades a VM stack with the database and broker already running.
Replace the example file paths and hostname with your deployment values.

```sh
docker compose --env-file /path/to/runtime.env --env-file /path/to/auth.env \
  -f docker-compose-vm.yml -f docker-compose-auth-https.yml up -d --build --no-deps server
sudo bash scripts/configure-auth-https.sh api.example.com
```

For the backend-only stack, replace `docker-compose-vm.yml` with
`elyrii_server/docker-compose.yml`. Keep the overlay on subsequent deployments.
It adds a dedicated Docker bridge with nginx at `172.30.246.2` and the backend at
`172.30.246.3`. The overlay prepends the nginx address to any existing
`PASSWORD_RESET_TRUSTED_PROXY_IPS` list.
Remove stale proxy addresses from the env files. If `172.30.246.0/29` overlaps
another network, set `ELYRII_HTTPS_PREFIX` to an unused private prefix such as
`10.60.80` before first deployment.

Run `python3 scripts/test_auth_compose.py` from the repository root to verify
both stacks with fixture settings. This check renders the Compose configurations
without starting services or requesting a certificate.

The helper checks the trusted address, attaches an existing managed proxy to the
bridge if needed, and reads `PORT` from the running backend (default `3000`).
Rerun the helper after changing the backend port. Nginx replaces `X-Real-IP` with
the client address so each client has its own rate limit. Direct HTTP requests
from untrusted peers cannot override their address.

The helper provisions an nginx proxy and a trusted Let's Encrypt certificate, preserving
WebSocket upgrades and large uploads. IP certificates use the short-lived
profile; `elyrii-https-renew.timer` checks renewal twice daily and reloads nginx.
State and private keys live under `/var/lib/elyrii-https`, outside the checkout.
The host is a command argument, so a DNS name can replace the beta IP later.
The existing HTTP beta port is preserved for previously distributed builds;
new app builds should use the HTTPS API URL.

The current beta reuses the authorized Match SMTP account via
`/home/debian/.config/elyrii/auth.env`; no Match account values are committed.
Change `SMTP_HOST`, port, credentials and `SMTP_FROM` in that protected file and
recreate the backend container to switch providers. Preserve the existing
runtime env file because it contains the database and JWT settings.
