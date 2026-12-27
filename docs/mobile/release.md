# Mobile app release

This guide complements the [CI/CD checks](ci-cd.md) and
[accessibility protocol](accessibility.md). Local tests do not replace service
configuration and native checks before distribution.

## Backend readiness

Verify token renewal, email activation, recovery, account export, paginated
journals, correlated chat replies and meditation completion against the target
gateway. What each feature exchanges with it is described in the
[server guides](../server/index.md#features-of-the-app).

**Reporting an AI reply does not work yet.** The app calls `POST /user/ai-reports`, which
the server does not have ([issue 268](https://github.com/elyrii-epitech/Elyrii/issues/268)).
It also needs people in charge of moderation: see
[the proposal](#ai-reporting-and-moderation-not-implemented).

## Mobile build configuration

### iOS content encryption

iOS uses Apple's CryptoKit through the app-local `com.elyrii/content_crypto`
plugin, registered with the implicit Flutter engine. Key generation and
AES-256-GCM operations run in CryptoKit; an unavailable native bridge fails
closed without a Dart encryption or plaintext fallback. Other platforms retain
the existing Dart implementation.

The `aesgcm1:` format, 32-byte per-account Keychain keys, 12-byte nonce,
16-byte authentication tag and account/resource associated data are unchanged.
Existing cached content requires no migration. The native integration test
checks decryption of the old Dart format, decryption of native output by the old
implementation, randomized ciphertext and rejection of altered data and keys:

```bash
cd elyrii_app
flutter test integration_test/content_crypto_test.dart -d <ios-simulator-udid>
```

The iOS Info.plist declares `ITSAppUsesNonExemptEncryption=false` for the
Apple-provided encryption implementation. Reassess that declaration if adding
non-OS encryption to an iOS release. Never apply the new declaration to an older
binary that used the Dart AES implementation.

The following settings are optional for development. Keep each provider hidden
until the corresponding gateway, signing and account deletion flows are verified.
Use public client IDs only. Mail, signing and OAuth secrets belong outside the app.

| Dart define | Configuration |
| --- | --- |
| `ELYRII_OPTIONAL_LAST_NAME=false` | Ask for the last name at sign-up. By default the app does not ask for it, and the server accepts accounts without one. |
| `ELYRII_TERMS_URL` and `ELYRII_PRIVACY_URL` | Approved public HTTPS pages. Check both signup and Settings. Without them the app explains that the full documents are unavailable. |
| `ELYRII_GOOGLE_SERVER_ID` | Google web client ID matching the gateway audience. Register each Android package and signing certificate with Google. |
| `ELYRII_GOOGLE_IOS_ID` | Additional iOS client ID for the registered bundle. Its reversed URL scheme is configured below. |
| `ELYRII_APPLE_SIGN_IN=true` | Enable only for a provisioned iOS App ID with Sign in with Apple and the entitlement below. The server must set `APPLE_CLIENT_ID` to the bundle ID. |

The server never completes a challenge by itself: the app sends
`POST /challenge/active/:userChallengeId/complete` when the user taps
“Valider le défi”. Confirm that one tap creates one flower and that reopening the
garden preserves it.

For Google on iOS, `dart run tool/configure_google_sign_in.dart` writes the URL scheme in
the ignored `ios/Flutter/GoogleSignIn.xcconfig`: see
[Sign in with Google](../server/google-oauth.md#mobile-and-vps-configuration). For Apple,
create the ignored `ios/Flutter/Identity.xcconfig` with
`ELYRII_ENTITLEMENTS = Runner/RunnerApple.entitlements`. Confirm the built URL scheme and
signed entitlements.
Test consent, cancellation, repeat login, private relay and account deletion
on a device before enabling a provider for users.

## Migration and release order

1. Back up the database and test restoration in staging. Measure index creation
   time on representative data; standard index creation can lock writes.
2. Apply the migrations of `elyrii_server/migrations` before the new backend
   starts. The Compose files do it by themselves; elsewhere, use
   `bun run db:migrate` (see [Database](../server/database.md)). Never use
   `drizzle-kit push --force` on a production database.
3. Deliver the backend and check existing/new routes with staging accounts.
   Without pagination parameters, the journal must preserve its legacy array
   format; new clients request pages of 100 with sorting and cursors.
4. Configure mail and its limits below, then deliver the
   tested native app signed for each platform.
5. Verify idempotent creation, challenge effects, paginated reads, owner-scoped
   exports, recovery, and meditation saving from the app.

Creation UUIDs must be unique per account; older rows may retain a null request
ID. Journal cursors must use millisecond-truncated dates and UUIDs, with a
matching index, to avoid PostgreSQL/JavaScript precision-related omissions.

An app/backend rollback can retain additive columns, tables, and indexes.
Do not delete notes or recovery tokens through an improvised rollback.

## Password recovery and activation email

The server sends the recovery code by SMTP or through a webhook, and the activation link
through a webhook. The settings are described in
[Password reset](../server/password-reset.md) and
[activation and mail](../server/frontend-auth-profile-mood.md#activation-and-mail).

Test in staging, with a real mail provider (the automated tests never send a real message):

- an unknown address gets the same answer as a known one;
- the message arrives, with a code that can be copied;
- an expired or already used code is refused, and so is a code whose message failed;
- two confirmations at the same time change the password only once;
- after the change, the older sessions are signed out and the new password works.

The server accepts 10 code requests and 30 confirmations per IP address and per 15 minutes,
and sends at most one code per minute to an account. The first two limits live in the
memory of one server process: with several processes, add a shared limit in front of them.

Behind a proxy, set `PASSWORD_RESET_TRUSTED_PROXY_IPS` to its exact address, and check that:

- the proxy replaces the `X-Real-IP` header sent by the client;
- a client cannot bypass the limits with its own header;
- all visitors are not counted as one.

## AI reporting and moderation (not implemented)

This is the proposed contract for
[issue 268](https://github.com/elyrii-epitech/Elyrii/issues/268).

`POST /user/ai-reports` requires a session, selected response, and reason. Derive
the owner from the session; client-supplied owner, status, or history must never
be authoritative. Proposed limits are 16,000 content characters, a 96 KiB body,
and an atomic quota of 20 reports per rolling 24-hour period per account.
Reports should remain in Elyrii's database without automatic third-party forwarding.

Configure `MODERATION_ADMIN_USER_IDS` with exact authorized account UUIDs,
comma-separated. An empty list must deny all access. The proposed processing
API is `GET /user/moderation/reports` (at most 50 open reports) and
`PUT /user/moderation/reports/:reportId` with `{"status":"REVIEWED"}` or
`{"status":"ACTIONED"}`. The role must not come from a client-editable field.
This is a processing API, not a new administration console in the mobile app.

Assign an owner, review frequency, response deadlines, escalation for dangerous
content, and an AI correction procedure. In staging, verify denial for ordinary
users, moderator access, closure, and prevention of unauthorized closure.
An available route does not establish that reports are actually processed.

## Data and diagnostics

Verify export with two accounts, deleted records, tags/media, conversations,
and local drafts. The server export must use a consistent snapshot, exclude
passwords/tokens, and join relations by owner. Native sharing checks the session
again after preparing the file. Private temporary exports expire after 24 hours,
with cleanup on the next startup/export; account deletion also purges them.
Already shared copies are governed by the chosen destination.

Local diagnostics contain only technical categories, events, and UTC timestamps,
up to 100 events over seven days. Sharing is voluntary, without automatic upload.
Operations still needs a process for receiving/tracking diagnostics, measuring
error/outage rates, alerting, and correlating incidents without collecting
private text. Do not add chat/journal payloads or secrets to logs.

## Dependencies and builds

The frontend workflow enforces the lockfile, analysis, tests, and technical
builds. Server contracts require separate verification before release. Actions
are pinned by SHA and Dependabot opens compatible updates. Major upgrades,
especially to the 3D renderer whose internals are used, require contract review
and native tests.

API documentation uses pinned Dartdoc **9.0.11**. The SDK's bundled 9.0.6
generator crashed on dependency documentation imports with CRLF line endings;
the fixed version runs explicitly locally and in the documentation job.

The CycloneDX inventory generated by `elyrii_app/tool/frontend_sbom.py` contains
the Dart graph, Pub archive hashes, bundled model-viewer JavaScript, and GLBs.
The bundled JavaScript's upstream version is undetermined; it is identified by
its hash and license header. The inventory is neither a vulnerability scan nor
an exhaustive license review. Add the Gradle/CocoaPods dependency closure after
building, review Pub/GitHub/vendor advisories, assign owners and remediation
deadlines, and record an advisory-handling exercise. CRA obligations, if
applicable, need separate assessment; this guide makes no legal determination.

The manual `frontend-release-validation.yml` workflow publishes nothing. It
takes an HTTPS API origin and uses the `frontend-release-validation` GitHub
environment with `ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`,
`ANDROID_KEY_PASSWORD`, and `ANDROID_KEY_ALIAS`. It builds signed release AAB/APK,
checks every native ELF segment for 16 KiB pages, checks the ZIP with
`zipalign -c -P 16 -v 4`, then removes temporary signing files. The iOS job
produces an unsigned technical release artifact; iOS distribution still requires
the organization's certificates, profiles, capabilities, and Xcode validation.

The **Android Release APK** workflow builds a signed APK each time the app changes on
`main`. It temporarily accepts plain HTTP: see [CI/CD](ci-cd.md#signed-release-apk).

The committed iOS identity is `com.eip.elyrii`. Personal test
identities must stay in local configuration.

Flutter tests on a computer do not verify native binaries or
signing. Release validation must run separately with the required tools/secrets.
ELF fixtures prove the check's behavior, not the final APK's compatibility.

## Device checks

Before release, also run TalkBack/VoiceOver flows from the
[accessibility protocol](accessibility.md), gallery permissions, Android
recovery after picker destruction, native sharing, deletion/purge recovery,
and session expiry. Record results, models, versions, traces, and issues;
none of these physical-device checks is marked successful by default.
