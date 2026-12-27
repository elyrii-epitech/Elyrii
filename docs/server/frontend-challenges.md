# Challenges in the app

How the app and the server work together for challenges and the monthly garden.
Released with version 4.0.0. The suggestions written by the AI have their own page:
[challenge generation](quest-generation.md).

## Connected behavior

- The catalogue uses account-scoped `/challenge/available`, `/active`,
  `/completed` and `/proposals` reads. The mobile client follows 100-item
  cursor pages instead of silently losing older flowers beyond the first page.
- Paged reads use `pageSize` (1–100) with paired `cursorDate` and `cursorId`.
  Responses are `{items, nextCursor}`; cursors use millisecond precision and ID
  tie-breaks. Existing array responses, limit and sorting remain available
  when `pageSize` is omitted.
- Starting a SYSTEM challenge serializes assignment creation per account.
  Repeated or concurrent starts return the same assignment. Completed
  challenges cannot be restarted for another reward.
- Accept/reject commands use the owned assignment ID. Matching retries are
  idempotent; conflicting transitions return 409 and foreign IDs return 404.
  An AI template cannot be acquired through the public SYSTEM start endpoint.
- A challenge counts what the person does after starting it. An accepted
  suggestion also counts the activity already recorded in its rolling day, week or
  month, because its target is set from that count. Challenges started before this
  rule keep counting all past activity.
- Completing a challenge is always a request:
  `POST /challenge/active/:userChallengeId/complete`, sent by “Valider le défi”. The
  server checks the conditions again and answers 409 when they are not met. A retry
  returns the same completed challenge.
- Mutation responses include joined template details. Proposal definitions are
  validated against the supported condition types, positive integer targets
  and ALL/ANY aggregation. ANY progress uses the best condition; confirmed
  completed challenges display full progress.

## Progress and rewards

Mood and journal writes reconcile challenge progress before acknowledging the
write. A progress failure preserves the committed mood/note and is retried by
the first active/completed history read. Journal retries count the persisted
note once; edits and deletion refresh the conditions that are not met yet. A
condition that was met stays met until the challenge is completed.

Progress updates compare the assignment's previous state under account and row
locks. Older work cannot overwrite newer progress or a terminal completion.
Completion, points, the reward marker and the notification commit together.
The existing unique reward ledger prevents a second grant.

The app refreshes challenges after confirmed mood or journal activity, even
inside its normal 30-second cache window. A new account clears old challenge
state; a late command cannot report success in a replacement session. A
completed record takes precedence if parallel list reads overlap a transition.

Account deletion also removes unshared private AI proposal templates. SYSTEM
templates and templates still assigned to another account are retained.

The test fixture is not a deployment recipe: use `bun run db:migrate`.

## Reproducible local checks

The [monthly garden acceptance check](quest-generation.md#monthly-garden-acceptance-check)
starts with a fictional account, requests a challenge through the mobile tab
and follows its assignment through completion, refresh and session restoration.

```sh
cd elyrii_server
POSTGRES_BINDIR=/opt/homebrew/opt/postgresql@17/bin bun run test:challenges
```

The scoped runner starts disposable PostgreSQL and the real HTTP API, runs the
challenge contracts and real Dart providers, then stops its services. It uses
the same shared fixture as the account and journal checks. Kafka and the AI model
are not needed: proposal fixtures enter through `POST /challenge/proposals`. That
route only works outside production, with `ALLOW_DIRECT_QUEST_PROPOSALS=true`, which
the runner sets. This validates proposal handling, not live AI generation.

To exercise the iOS screens, supply a dedicated booted simulator:

```sh
POSTGRES_BINDIR=/opt/homebrew/opt/postgresql@17/bin \
IOS_SIMULATOR_UDID=<dedicated-udid> \
HOLD_CHALLENGES_QA_FRAME=true \
bun run test:challenges
```

The native flow accepts and rejects proposals, starts a system challenge,
records two moods through the dashboard, checks partial and completed progress,
completes the challenge and rebuilds app state to verify the persisted garden. The optional hold leaves
the garden visible for the simulator browser. This is bootstrap verification,
not a force-kill/relaunch or physical-device test.

`bun run test:auth-profile-mood` checks accounts, moods and the journal.

## Verification on 2026-11-10

- Flutter analysis: no issues. Full Flutter suite: 514 passed, four opt-in
  connected checks skipped by default.
- Challenge runner: eight backend HTTP/database checks, one real Dart provider
  flow and one native iOS flow passed against disposable local PostgreSQL/API.
- Baseline auth/profile/mood/journal runner: 13 backend checks and two real Dart
  flows passed after the shared activity and account-deletion changes.
- Backend TypeScript check and build passed. Default Bun suite: 32 passed,
  112 opt-in integration checks skipped.
- The mood fade regression reproduced the native duplicate-key assertion before
  the fix and passed afterward with animations enabled.
- The simulator browser showed accepted/started challenges, then the restored
  November garden with both completed flowers. The dedicated iPhone 18 Pro
  simulator (iOS 27), mirror and test services were stopped after verification.

These checks cover local integration and simulator behavior. Live AI generation,
deployed services and physical devices were not exercised.
