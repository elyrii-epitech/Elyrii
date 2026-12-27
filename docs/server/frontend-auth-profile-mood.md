# Accounts, profile and mood in the app

How the app and the server work together for accounts, the profile and the daily mood.
Released with version 4.0.0. The other features have their own page:
[Home](frontend-home.md), [Chat](frontend-chat.md), [Journal](frontend-journal.md),
[Challenges](frontend-challenges.md), [Coach](frontend-coach.md),
[Meditation](frontend-meditation.md) and [Settings](frontend-settings.md).

## Contracts

- Register/login return `token` and rotating `refreshToken` in JSON. Cookie
  support remains available to existing clients.
- A new password needs a capital letter and a digit. The app asks for 12 to 128
  characters; the server accepts 8 to 128. The last name is optional.
- Tokens remain in Keychain/Keystore. Expired restored sessions can refresh;
  concurrent requests share one refresh. A 401 can replay an authenticated
  request once. Network failures never replay writes.
- Logout clears local state immediately, then attempts server revocation with
  the captured credentials. A late refresh cannot revive an old session.
- Profile reads/edits use `GET/PUT /user/me`. Concurrent first-launch settings
  initialization no longer races the unique user settings row.
- Mood writes use `POST /user/mood` with `verySad`, `sad`, `neutral`, `happy`
  or `veryHappy`. Latest mood and dashboard reads are account scoped.
- Password recovery uses `POST /auth/password-reset/request` and
  `POST /auth/password-reset/confirm`. Recovery codes are hashed, expire after
  15 minutes, and can be consumed once. Recovery requires a 12–128 character
  new password and ends every existing session.

## Local configuration and testing

The API and mobile default to port `3000`. An iOS simulator uses `localhost`,
Android Emulator uses `10.0.2.2`; a physical device requires a reachable gateway.
Override the target explicitly:

```sh
cd elyrii_app
flutter run --dart-define=ELYRII_ENV=development \
  --dart-define=ELYRII_API_URL=http://127.0.0.1:3188
```

The connected runner starts its own local PostgreSQL cluster and API, executes
the real HTTP contracts and Dart providers, and stops both services on exit.
It requires PostgreSQL binaries, `lsof`, Bun and Flutter dependencies already installed.
Leave `POSTGRES_BINDIR` out when `pg_config --bindir` finds the right PostgreSQL:

```sh
cd elyrii_server
POSTGRES_BINDIR=/opt/homebrew/opt/postgresql@17/bin bun run test:auth-profile-mood
```

Set `MOBILE_TEST_API_PORT` / `MOBILE_TEST_DB_PORT` if the default test ports
3188 / 15448 are occupied. A supplied `IOS_SIMULATOR_UDID` additionally runs
the iOS login/onboarding and restart test. It must be a dedicated,
already-booted test simulator; this test clears its Elyrii test credentials.

The same command also checks the [journal](frontend-journal.md), and the same runner
serves the other features. It applies the baseline schema, the context columns that the
user, mood and journal code reads, and the account, journal, Coach, Home and challenge
migrations. It does not validate the pgvector/AI migration chain.
Run the existing `scripts/test-context-db.sh` suite separately for that chain.
Do not point these fixture tests at a shared development or production database.

## Activation and mail

Production always requires email verification. Set `PUBLIC_URL` to the public
HTTPS API origin and configure `EMAIL_VERIFICATION_MAIL_WEBHOOK` plus
`EMAIL_VERIFICATION_MAIL_SECRET`. The mail provider receives an
`email-verification` template with `to`, `verificationUrl` and
`expiresInMinutes`. Activation links use a fragment token, consumed by the
confirmation page through POST; the token never needs to appear in access logs.

Recovery supports direct SMTP or an HTTPS webhook; see
[password reset configuration](password-reset.md). The webhook template is `password-reset`, with `to`,
`code` and `expiresInMinutes`. The activation sender can use the recovery
configuration as a fallback. Webhooks require HTTPS and reject redirects.
No real email is sent by these tests. Unconfigured mail returns an unavailable
response instead of claiming successful delivery.

## Database and release builds

Migration `0006_native_auth_recovery` adds the recovery-token table, and
`0013_password_changed_at` adds the date that ends older sessions after a reset.
Apply the ordered migrations with `bun run db:migrate` (see [Database](database.md));
the test fixture is not a deployment recipe.

Builds with `ELYRII_ENV=staging` or `production` only accept an HTTPS `ELYRII_API_URL`.

## Verification on 10 November 2026

- Flutter analysis: no issues; TypeScript checking and Bun build succeeded.
- Flutter suite: 504 passed, one opt-in connected test skipped in the ordinary
  suite and then passed separately against the real local API.
- Backend default suite: 29 passed, 86 opt-in database/AI cases skipped.
- Disposable PostgreSQL runner: eight connected backend cases and the real
  Dart auth/profile/mood provider flow passed.
- Dedicated iOS 27 simulator: the actual new login and onboarding screens saved
  the name, goal and mood, then a fresh app bootstrap restored the native session
  and recovered the name and mood. This was not a demo session.
- No production database, deployed API, real mail delivery or physical device
  was used. Temporary test services and the dedicated simulator were removed
  or stopped afterward.
