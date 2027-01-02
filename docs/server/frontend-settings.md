# Settings in the app

How the app saves its preferences, and what the account export contains. Released with
version 4.0.0.

Appearance and haptics use authenticated
`GET /user/settings` and partial `PUT /user/settings` requests through the shared
API client. Controls wait for account preferences to load. The backend returns
`Cache-Control: no-store` and validates theme and boolean values.

## Saving and restoring preferences

Edits appear immediately, update the global theme/haptics, and save in order.
Reloads wait for already queued saves; an older read cannot overwrite a newer
edit. A failed save rolls back its own patch and exposes the existing reload
action. A lost acknowledgement can still mean the server saved the change:
reload reconciles the authoritative value. There is no offline write queue.

Confirmed preferences have an account-owned device cache for offline reading.
Cache failures do not turn a successful server save into a failed operation.
Account changes clear active preferences, reset theme/haptics, and fence late
responses. Removing the device cache still restores preferences from the API.

The API also has language, notification, privacy and mascot fields. **The settings
screen has no control for language, notifications or privacy.** The daily reminder is
scheduled by the phone and never reaches the server.

## Account export

The export action uses the authenticated `GET /user/export` endpoint.
It reads a consistent PostgreSQL snapshot without pagination truncation and
returns `{schemaVersion: 1, exportedAt, profile, settings, moods, journal,
messages, challenges, meditationSessions, coachSessions, coachJourneys,
notifications, points, home}`. All records are scoped to the authenticated account.

**What Elyrii remembers is not in the export**: the facts, memories and conversation
summaries drawn from chat and the journal are missing. Facts and memories can be read
through the [context API](context-lifecycle.md), which the app does not use yet.

Journal contains active entries, owned tags, their relations, and attachment
metadata/URLs. Deleted entries are omitted. Coach includes archived enrollments
as well as the current one. Credentials, refresh sessions and internal AI jobs
are excluded through an explicit profile allowlist and selected tables. Binary
attachments are not embedded in the JSON.

After the user's consent, Flutter waits for pending settings/chat writes,
combines this response with account-owned local conversations, journal drafts
and current journey, and writes the existing temporary JSON export. Drafts stay
local; they are not uploaded to prepare the export. Account/session identity is
checked before the share handoff. At the next launch, the app removes temporary
exports older than 24 hours. The file also contains the Home data of the device and
its backup from before version 4.

Logout and account deletion (confirmed with the password) call the server, then clear
the account's data from the device.

## Validation

```sh
cd elyrii_server
bun run test:settings
# Add IOS_SIMULATOR_UDID=<owned-simulator> to run native UI verification too.
```

The runner creates disposable local PostgreSQL/API services and cleans them up.
Backend checks cover concurrent initialization/patches, validation, export
ownership, more than one journal page, archived Coach and deletion. The connected
Flutter check forwards real requests and interrupts responses to exercise
offline rollback, lost acknowledgements, stale reads and account changes.

The native test exercises theme/haptics, consent and actual export file creation,
remote restoration after clearing the fixture cache, logout and fixture account
deletion. It intercepts the platform share handoff; delivery to a native share
target is outside that test. Simulator-browser verification checks a real frame
of the settings screen. This is local validation, not a production or
physical-device audit.
