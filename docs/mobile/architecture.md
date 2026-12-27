# Elyrii client architecture

The Flutter client is organized by feature,
with Provider for state/injection, GoRouter for navigation, and a shared HTTP
client connecting to the gateway.

## Organization

```text
elyrii_app/lib/
  app/
    app_dependencies.dart  # service composition and lifetime
    router/                # GoRouter, guards, persistent shell, transitions
  core/
    config/                # URLs and mascot configuration
    network/               # ApiClient, ApiException
    services/              # secure storage, theme, animation
    storage/               # platform SQLite and content encryption
    diagnostics/           # bounded events without private content
    theme/                 # visual design
    glass/ and widgets/    # shared components, surfaces, 3D rendering
  features/
    auth/ chatbot/ parcours/ dashboard/ gamification/
    journal/ launch/ mascot/ meditation/ settings/ …
  routes/                  # route names shared by pages and AppRouter
```

Pages consume providers. Repositories handle REST exchanges and local storage;
`ApiClient` adds the Bearer token and enforces a timeout. Chat uses an
authenticated WebSocket to the gateway.

## Startup and navigation

1. `main.dart` installs error handlers. The native launch image stays visible
   until Flutter has decoded the matching [opening artwork](design.md#icons-and-launch).
   A startup error releases the first frame so the retry screen can appear.
2. Configuration, locales, and plugins initialize with recoverable errors,
   deadlines, and a retry button.
3. `AppDependencies` owns services and providers. It first resumes incomplete
   account purges, then restores the secure session without waiting for the network.
4. Each session change invalidates the HTTP client and all account state, then
   hydrates the profile, preferences, and gamification.
5. Pages load data through deduplicated requests. The router is recreated on
   account changes and disposed of with its owner.

Global providers cover theme, authentication, journal, chat, gamification,
profile/settings, mascot, dashboard, Home activities, and journeys.

`AppRouter` uses `StatefulShellRoute.indexedStack` for six branches: Home,
Challenges, Journal, Meditation, Coach, and Chat. Guards handle authentication
and profile completion. Tab state persists; the mascot stops animating offscreen
and releases its viewer after 15 seconds.

## Network configuration

Resolution order: explicit argument, `ELYRII_API_URL`, legacy `BASE_URL`, then
a local address in development only. Other environments require an explicit
HTTPS URL. The default local port is **3000**, overridable with `ELYRII_API_PORT`.
The Android emulator uses `10.0.2.2`; iOS uses `localhost`. Supply the appropriate
URL explicitly:

```bash
flutter run --dart-define=ELYRII_API_URL=http://127.0.0.1:3000
```

All REST services go through the gateway. Chat opens `/chat/ws`. Service health
diagnostics run only in debug mode, on request:

```bash
flutter run --dart-define=CHECK_BACKEND_HEALTH=true
```

## Data and persistence

`ApiClient` shares concurrent GETs and checks the active session after reading
credentials. Authentication failures can trigger one replay after a token refresh.
A transport failure never automatically repeats a mutation. `ApiException` keeps
the status, failure category and message. Diagnostics retain up to 100 local
events for seven days, with an event name, category and timestamp only.

- **Authentication**: tokens and account ID in `SecureStorageService`. Logout
  clears the local session even if the remote call fails.
- **Chat**: `ChatHistoryService` uses SQLite with owner-indexed conversation and
  message tables. Writes are incremental and transactional; summary/message
  pages contain 50 items. Encryption migration is marked per account to avoid
  rereading the entire history at every startup. Provider getters no longer
  allocate a complete copy on every access. Each reply stays attached to its
  original conversation, even when the user switches conversations.
  `ConnectedChatHistory` refreshes conversations and messages from the gateway.
  The provider separates connection management, message delivery and history
  in `chat_transport_session.dart`, `chat_messages.dart` and `chat_history.dart`.
- **Chat migration**: the legacy global JSON does not identify its owner. The
  user must explicitly confirm recovery of the old history. The JSON remains
  available if import fails and is deleted only after the transaction succeeds.
- **Journal**: REST CRUD requests pages of 100 notes with filters, sorting, and
  stable cursors; entries and drafts use account-scoped encrypted SQLite. Legacy
  cache reads are filtered by `userId`. A 401/403 remains an error and cannot
  become a cached success. Logout also invalidates in-flight journal requests
  and clears memory state.
- **Journal editor**: only one save is in flight; a revision entered during the
  request still needs saving. A failed request does not produce a saved status.
  `JournalAutosave` schedules a draft after 200 ms, remote saving after two
  seconds and follow-up writes after 500 ms. Closing pauses remote saves.
- **Challenges**: each challenge ID can have one command in flight per session.
  Starting or accepting a challenge waits for an ongoing read before refreshing.
  A change of account invalidates that refresh. Rejected proposals stay hidden
  even if a pending read returns them again.
- **Preferences**: theme, vibrations and mascot customization are saved on the server
  (`/user/settings`, `/user/mascot`) and cached in SharedPreferences. The server does not
  keep the finish of the accessories: it stays on the device.
- **Home**: checked activities, answers and the scene are saved with `/user/home`, with an
  encrypted copy on the device. See [Home activities](../server/frontend-home.md).
- **Journeys**: the editorial catalog lives in
  `features/parcours/data/journey_catalog.dart`. `JourneyProvider` retains one
  active, paused, or completed program. `ConnectedJourneyRepository` uses
  the Coach API for connected accounts and keeps an encrypted local snapshot.
  It can import earlier device progress when no server enrollment exists.
  Demo mode uses its own document. Account changes invalidate late results.
  Built-in content version 1 can receive
  version 2 editorial text only when path ID, topic, ordered step IDs, durations,
  and action types/meditation targets match. Enrollment identity, progress,
  revision, and timestamps remain unchanged; unknown structures keep their
  stored snapshot. The next successful mutation persists the refreshed copy.

Chat titles/messages and journal entries/drafts are encrypted with AES-GCM
using an account key in secure storage, authenticated against the owner and
resource. Plaintext caches are migrated. Account deletion attempts every purge
and destroys its key; a marker retains failed steps for retry. Logout keeps
protected local data for a later login. The history API serves saved chat messages.
Unsent drafts and local-only messages remain scoped to this device.

### Chat contract

The native WebSocket uses the Bearer header and sends
`{message, requestId, messageId, conversationId}`. Each send/retry attempt gets a new
`requestId`, while the stored message ID stays stable. A response
`{type, message, requestId, conversationId, messageId, createdAt}` is accepted only when
its request and conversation IDs match a pending attempt. `type` is `reply` or `error`.
Duplicate and late responses are ignored; failures and timeouts (340 seconds) allow
explicit retry. Switching conversations preserves the draft and blocks sending while
loading.

The server side is described in [Chat in the app](../server/frontend-chat.md). Before a
release, check it against the deployed server, including a retry after a disconnect
([issue 265](https://github.com/elyrii-epitech/Elyrii/issues/265) is still open). In SQLite, metadata
uses `INSERT OR IGNORE` followed by `UPDATE` within a transaction. Do not use
`REPLACE`: deleting the parent conversation would cascade-delete its messages.

## Rendering and performance

The dashboard uses focused selectors instead of subscribing the whole page to
four providers. Journal and history sheets build cards on demand with slivers.
Avatars are decoded at their physical display size.

The mascot and its headwear form a single 3D scene; original sources remain
in the repository. Optimized variants are reproducible through
`elyrii_app/tool/mascot/`.

Scene rebuilding is described in the [accessories guide](mascot-accessories.md).

## Limits of the guarantees

- Concurrent requests share a token refresh. A refused refresh clears the
  current session. A late response cannot sign out a subsequent account.
- Widget tests and simulators do not measure physical-device FPS, power use,
  or GPU memory.
- Local fixtures do not certify real AI chat, Android hardware, or remote services.
- Only iOS and Android are release targets. Native builds, device plugins, and
  hardware profiling require their corresponding environments.

## Verification

```bash
cd elyrii_app
flutter analyze --no-pub
flutter test --no-pub
flutter build ios --simulator --debug --no-pub
```

CI uses Flutter 3.47.4. Its iOS artifact is explicitly a **simulator** application,
not a signed archive or TestFlight distribution.

Pre-distribution checks are listed in the [release guide](release.md) and
[accessibility protocol](accessibility.md).
