# Sign in with Google

The app signs in with the native Google SDK, on Android and iOS. The backend exchanges a
Google **ID token** for the same Elyrii access/refresh session as password login. An
existing email account can be linked after its password is checked. **The button only
appears in builds that set the Google client IDs**: see
[mobile and VPS configuration](#mobile-and-vps-configuration).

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

In the Google project, register the iOS bundle, the Android package and its signing
certificates. The app requests an ID token for the configured backend audience and sends
it to the server over HTTPS. This endpoint accepts JSON from the native client;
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
changes do not switch account ownership or overwrite the Elyrii profile.
For Gmail addresses and Google Workspace accounts with a signed hosted domain
(`hd`), a new identity creates a verified account and OAuth association in one transaction.
The local password is a random, Argon2id-hashed value and is never returned.
Advisory transaction locks and existing unique indexes prevent duplicate users
or inconsistent associations under concurrent first sign-in.

For other Google accounts, `email_verified` can reflect past control of a
third-party mailbox. A first signup returns `403 GOOGLE_EMAIL_SIGNUP_REQUIRED`
without creating a user, an OAuth link or a session. Register with the same
address using Elyrii's email/password flow, confirm the activation email, then
choose Google again and complete the password step below. The app shows these steps. An unverified Elyrii
account cannot link a third-party address even when development settings allow
password login. It receives `403 GOOGLE_EMAIL_VERIFICATION_REQUIRED` and can
request another activation email. This flow needs the verification mailer and an
HTTPS `PUBLIC_URL`.

## Existing Elyrii accounts

An email match alone never links a Google identity to an existing account.
It returns `409` with `code: "GOOGLE_ACCOUNT_LINK_REQUIRED"`. The user must sign
in to their existing Elyrii account, then use:

`POST /auth/oauth/google/link` with `Authorization: Bearer <Elyrii-access-token>`
and the same `{ "idToken": "..." }` body.

Password login, recovery and activation email resend accept a case-insensitive match
when it identifies one user. If legacy accounts differ only by case, use the
exact registered address. Mail always goes to the stored address.

The existing authentication middleware rejects expired/revoked sessions and
deleted users. The verified Google email must match the signed-in account
case-insensitively. A mismatch returns `409 GOOGLE_EMAIL_MISMATCH`; an identity
already owned by another user returns `409 GOOGLE_ALREADY_LINKED`. Repeating a
link to the same account is safe. Success returns `200` with Elyrii session
tokens. The existing profile and password remain. Gmail and Workspace verification
can confirm an unverified address and clear outstanding activation tokens.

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

## Mobile and VPS configuration

The VM and standalone Compose files forward `GOOGLE_CLIENT_ID` and
`GOOGLE_CLIENT_IDS` from the deployment environment. Keep these in a protected,
untracked env file, with an audience list belonging to the configured project.

For third-party mailboxes, supply the following settings in the same backend
env file and recreate the `server` container. Use the public HTTPS origin of
the gateway and the activation provider's actual endpoint and secret.

```dotenv
REQUIRE_EMAIL_VERIFICATION=true
PUBLIC_URL=https://api.example.com
EMAIL_VERIFICATION_MAIL_WEBHOOK=https://mail.example.com/activate
EMAIL_VERIFICATION_MAIL_SECRET=replace-with-provider-secret
```

The verification flag makes password registration send an activation link.
Activation requires an HTTPS webhook even when password reset uses SMTP.
If the recovery webhook also handles the `email-verification` template, omit
both `EMAIL_VERIFICATION_MAIL_*` entries to use the recovery webhook settings.
Keep mail secrets out of the Flutter build.

Copy `elyrii_app/config/auth.example.json` to `config/auth.local.json` inside the
Flutter app. Set `ELYRII_API_URL`, `ELYRII_ENV`, `ELYRII_GOOGLE_SERVER_ID` (web/server
audience) and `ELYRII_GOOGLE_IOS_ID` (an iOS client registered for `com.eip.elyrii`;
Android builds do not need it). Then:

```sh
cd elyrii_app
dart run tool/configure_google_sign_in.dart config/auth.local.json
flutter build ipa --dart-define-from-file=config/auth.local.json
```

The helper generates the matching iOS reversed callback scheme. The JSON and
native settings are public OAuth IDs, not client secrets; local files remain
ignored so providers/projects can be swapped without editing Dart source. For
Android register `com.elyrii.elyrii_app` and the actual release/Play signing
certificate in the same Google project. Match's web audience/project may be
reused, but its native iOS/Android clients are tied to Match's app identifiers
and cannot replace Elyrii's native registrations.

On an email-account collision the app retains the Google token only in memory,
asks for the existing password, links using that authenticated session, and
publishes the final Elyrii session after linking succeeds. The app requests
revocation of the temporary password session on success, failure and cancellation.
If logout occurs while linking, the app also revokes any session returned afterward.
