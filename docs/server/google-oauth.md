# Google account authentication (#295)

Backend-only: Flutter screens, buttons and navigation are unchanged. The native
Google SDK flow belongs to the mobile integration. This backend exchanges a
Google **ID token** for the same Elyrii access/refresh session as password login.

## Server configuration

Set `GOOGLE_CLIENT_ID` to the Google OAuth client ID expected in `aud`, normally
the server/web client ID requested by the mobile SDK. `GOOGLE_CLIENT_IDS` accepts
additional comma-separated IDs belonging to Elyrii (for example during client
rotation or across platforms). Both variables contribute to the allowlist. If
the token has an `azp` claim, that client must also be on the allowlist. Never
accept an arbitrary client ID from the request body. IDs are public identifiers;
this token-verification flow does not need a Google client secret.

Missing client configuration disables the endpoint with `503`. The server needs
outbound HTTPS access to `https://www.googleapis.com/oauth2/v3/certs`. Public keys
are cached for 10 minutes, with a 5-second fetch timeout and a 30-second cooldown
between rotation-triggered fetches. The certificate URL is fixed in server code;
token-supplied key URLs are not used.

The mobile team must configure Google's iOS bundle/Android package and signing
certificates, request an ID token for the configured backend audience, and send
it to the gateway over HTTPS. This endpoint accepts JSON from the native client;
it is not a Google browser redirect/callback or an authorization-code exchange.

## Login and signup

`POST /auth/oauth/google`

```json
{"idToken":"<Google-issued-ID-token>"}
```

On success, `200` returns `{ "message": "OAuth login successful", "token": "...",
"refreshToken": "..." }`, plus the existing HttpOnly refresh cookie. Sessions
work with the existing refresh/logout APIs. Responses are marked `no-store`.

The server verifies the RSA signature, `RS256`, exact Google issuer, configured
audience and authorized party, issue/expiry times, subject and verified email.
Only signed claims supply identity and profile names. Caller-supplied email,
name, user ID and provider fields are ignored. Access tokens and plain Google
user IDs are not accepted as authentication. Invalid credentials return `401`;
invalid JSON/input returns `400`; missing configuration/key-service or storage
failures return `503` without leaking credentials or provider error details.

A returning account is looked up by `(google, sub)`, so provider email/name
changes do not switch account ownership or overwrite the Elyrii profile. A new
identity creates a verified account and OAuth association in one transaction.
The local password is a random, Argon2id-hashed value and is never returned.
Advisory transaction locks and existing unique indexes prevent duplicate users
or inconsistent associations under concurrent first sign-in. No migration is
needed beyond the existing OAuth tables.

## Existing Elyrii accounts

An email match alone never links a Google identity to an existing account.
It returns `409` with `code: "GOOGLE_ACCOUNT_LINK_REQUIRED"`. The user must sign
in to their existing Elyrii account, then use:

`POST /auth/oauth/google/link` with `Authorization: Bearer <Elyrii-access-token>`
and the same `{ "idToken": "..." }` body.

The existing authentication middleware rejects expired/revoked sessions and
deleted users. The verified Google email must match the signed-in account
case-insensitively. A mismatch returns `409 GOOGLE_EMAIL_MISMATCH`; an identity
already owned by another user returns `409 GOOGLE_ALREADY_LINKED`. Repeating a
link to the same account is safe. Success returns `200` with Elyrii session
tokens. The existing profile/password remain; email verification is confirmed
and outstanding activation tokens are cleared when verification changes.

Both Google endpoints allow at most 20 KiB per body and 30 requests per
15-minute window per process/IP, using the existing trusted-proxy rules.
Deployments with replicas must also enforce shared gateway/provider quotas.

## Validation

From `elyrii_server/`:

```sh
bun --no-env-file test modules/auth/google-oauth.service.test.ts
bun run test:google-oauth
bunx tsc --noEmit
bun run build
```

Tests verify locally signed RSA JWTs and mock only the Google public-key
delivery boundary. They cover tampering, issuer/audience/expiry/email failures,
key caching and rotation, service outages and body limits. The backend runner
creates its own disposable loopback PostgreSQL cluster without loading `.env`
and stops it on exit. Database tests cover concurrent signup, returning users,
authenticated linking, ownership conflicts and session refresh/replay.
Real Google account sign-in on iOS/Android still requires configured client IDs
and mobile/provider validation; these tests do not claim that external check.

Token verification follows [Google's backend authentication guidance](https://developers.google.com/identity/sign-in/android/backend-auth)
and uses [jose](https://github.com/panva/jose) for signature and JWT claim checks.
