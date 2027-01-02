# Frontend CI — iOS and Android

The app targets **iOS and Android** only. Three workflows in `.github/workflows/`
build it. All three can also be started by hand:

| Workflow | Starts on | Produces |
| --- | --- | --- |
| `flutter-check-and-docs.yml` (**Flutter Style, Test & Docs**) | Pushes and pull requests to `dev`, `main` and `frontend`, when Flutter code, mobile documentation or its CI changes | The checks below, debug builds and the API documentation |
| `android-release-build.yml` (**Android Release APK**) | Pushes to `main` that change the app | A signed release APK, kept for 90 days |
| `frontend-release-validation.yml` (**Frontend production artifact validation**) | By hand only | Signed Android files and an unsigned iOS build, kept for 7 days |

The documentation site uses the name and the file name of the first one to find the API
documentation. If you change either, update `build-and-deploy-docs.yml` too.

## Checks

The shared action reads Flutter **3.47.4** from `elyrii_app/.fvmrc`, then enforces
`flutter pub get --enforce-lockfile`. Local validation uses the same SDK and
Dart **3.13.3**.

| Job | Check / artifact |
| --- | --- |
| Frontend quality | Non-mutating formatting check, design-token check, analysis, unit/widget tests, LCOV coverage (`frontend-coverage`) and dependency inventory (`frontend-accessibility-and-inventory`, kept for 30 days) |
| Frontend Swift lint | SwiftLint 0.65.1 on the app's own Swift code, rules in `ios/.swiftlint.yml`. It runs on Linux, and warnings fail it too |
| Frontend Android lint | Android Lint on the app's manifest, resources and Kotlin. Errors fail it, warnings are only listed in the report (`frontend-android-lint`) |
| Android technical build | Java 17, development debug APK |
| iOS simulator technical build | Development debug simulator application, macOS runner |
| Frontend Android integration | API 35 emulator, bootstrap, persistence, and navigation with native plugins |
| Frontend iOS integration | Available iPhone simulator on macOS 15 with Xcode 26.2, bootstrap, native persistence, and navigation |
| Frontend API documentation | Pinned Dartdoc 9.0.11, `dartdoc-html` artifact retained for the documentation pipeline |

Android lint, builds and integration depend on the quality job. On `dev` and `main`, the repository
rules ask for a pull request with four approvals. **No check is mandatory yet**, so a
failed one does not block a merge: administrators can require them in GitHub.

The **design-token check** (`tool/check_design_tokens.dart`) refuses text styles, text
colors, radii and spacing written by hand outside `lib/core/theme`. Use the values described in the
[design system](design.md).

## Compatibility and native integration

The Android wrapper uses **Gradle 9.3.1**, with Java 17, AGP 9.1.1, and
Kotlin 2.4.0, the versions that Flutter 3.47.4 supports. SDK compatibility checks
remain enabled.

`android.r8.proguardAndroidTxt.disallowed=false` in `gradle.properties` is there for
`flutter_inappwebview_android` 1.1.3, which `flutter_3d_controller` needs. Remove it when
that plugin supports AGP 9.

Flows wait for the launch screen to finish and scroll controls into view before
tapping, so they work at simulator screen sizes.
A dedicated native scenario verifies encrypted history reopening and purging
with the real SQLite and Keychain/Keystore plugins. It covers SQLite commands
that return a row and require `rawQuery`, even when setting a value such as
`PRAGMA secure_delete = ON`.

## Local commands

From `elyrii_app`, using the SDK version in `.fvmrc`:

```bash
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test tool integration_test
dart run tool/check_design_tokens.dart
flutter analyze --no-pub
flutter test --no-pub --coverage
flutter build apk --debug --no-pub --dart-define=ELYRII_ENV=development
flutter build ios --simulator --debug --no-pub --dart-define=ELYRII_ENV=development
flutter test integration_test/frontend_flows_test.dart -d DEVICE_ID --dart-define=ELYRII_ENV=development
dart pub global activate dartdoc 9.0.11
dart pub global run dartdoc --output doc/api
```

From the repository root, `bash scripts/flutter_ci_check.sh` runs locked
dependency resolution, the non-mutating format check, the design-token check,
analysis, and tests. It does not run the two native checks. Run them from
`elyrii_app/` after an Android build, with Java 17 and SwiftLint installed:

```bash
(cd android && ./gradlew :app:lintDebug)
(cd ios && swiftlint lint --strict)
```

## Distribution

A production/staging build requires an explicit HTTPS gateway URL:

```bash
flutter build appbundle --release --dart-define=ELYRII_ENV=production --dart-define=ELYRII_API_URL=https://YOUR_GATEWAY
flutter build ipa --release --dart-define=ELYRII_ENV=production --dart-define=ELYRII_API_URL=https://YOUR_GATEWAY
```

Replace the example with the real URL. Android release signing requires
`android/key.properties` and a distribution keystore; no debug key is used as
a fallback. iOS requires the organization's certificates and provisioning
profiles. Development CI artifacts are not production releases. This CI does
not deploy or submit builds to stores.

### Signed release APK

**Android Release APK** needs the GitHub environment `android-release`, with the four
`ANDROID_*` signing secrets and the variable `ELYRII_PRODUCTION_API_URL`. It checks the
16 KiB page alignment, then publishes `elyrii-app-<version>-release.apk` in the artifact
`android-release-apk`.

**Temporary exception:** until the server has HTTPS, this APK is built with
`ELYRII_ENV=development` and may use a plain HTTP address, so its traffic is not encrypted.
Look for `TODO(https-restore)` to restore the production settings.
