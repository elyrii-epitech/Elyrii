# Mobile features

Modules live in `elyrii_app/lib/features`. Private local data is account-scoped;
demo mode uses an isolated session. UI labels remain French; this guide uses
English descriptions.

## Backend readiness

The mobile client uses the existing gateway for accounts, journal, chat history,
programs, challenges, profile settings, exports and meditation sessions.
See [authentication and email delivery](../server/frontend-auth-profile-mood.md)
and [release checks](release.md). The AI report form requires
[the reporting endpoint](https://github.com/elyrii-epitech/Elyrii/issues/268),
which is absent from the reviewed server routes. Local fixtures cannot verify
the deployed gateway, mail delivery or moderation.

| Module | Flow | Data |
| --- | --- | --- |
| Authentication | Login, registration, password recovery, demo, logout | Authentication API; credentials in Keychain/Keystore |
| Profile | Personal profile, identity, single goal, and avatar selection | User API; image copies in account-scoped private cache |
| Dashboard and review | Mood, weekly/monthly/quarterly review, shortcuts | Server journal history; local moods; completed sessions for meditation minutes |
| Journal | Daily feed, writing/editing, mood per entry, reading, deletion, local search, text export | API and SQLite with 100-entry pages; encrypted account-scoped drafts; selected daily question stored locally |
| Chat | Conversations, correlated replies, retry, copy, report | Bearer WebSocket; encrypted SQLite history, 50-item pages |
| Challenges | Challenges to complete, today's actions, monthly gardens, completed challenges | API challenges grouped by completion date; local actions shown read-only |
| Programs | Explicit selection, ordered steps, pause/resume, secondary access to existing challenges | Coach API for connected accounts and encrypted local progress |
| Meditation | 12 domain practices, 1–1,439 minute durations, pause/resume, summary | Monotonic controller; API session synchronization and toggleable offline zen audio |
| Mascot | Colors, finishes, 15 accessories across four zones, explicit save | Shared GLB scene; account-scoped preferences and progression |
| Settings | Dark/light/system appearance, optional daily reminder, haptics, privacy, export, diagnostics, account deletion | Preferences, installed version, API, user-initiated native sharing |

The arrival flow introduces Elyrii in the Arches scene, then offers login,
registration, and account-free discovery. Demo sessions open Home directly.
Four demo challenges count moods and journal entries recorded after starting a
challenge. Their progress and rewards stay within that demo session.
Account setup skips a known first name and goal. With a known first name,
**Compléter mon profil (facultatif)** opens the profile form during setup. The first mood uses the same save operation as Home. The scene
is stored per account after saving the outfit. Avatar selection remains in Profile.

Registration sends separate given and family names. A [build option](release.md)
allows omitting the family name on compatible gateways. Registration and recovery
accept matching passwords of 12–128 characters with an uppercase ASCII letter
and a digit. Existing sign-ins keep their previous credentials. The app submits
only the first password. The sign-up screen explains how Elyrii uses account
data. When verification is required, the login form retains the email address
and offers to resend the activation link.

Password recovery uses the email address from the login form. Requesting a new code
preserves the address and clears the previous code and passwords. Returning to
login clears the old password. The [release guide](release.md) describes the
optional native identity providers and the HTTPS links to approved legal texts.

The chat starts a fresh conversation on cold launch. A failed send keeps the
message. Explicit retry reopens a broken connection and reuses the message ID
with a new request ID. Messages over 16,000 UTF-16 code units stay in the composer.

Chat exposes emergency resources independently of local distress detection.
This heuristic does not replace professional assessment. Meditation sessions
pair breathing guidance or written instructions with bundled offline zen audio
(start/end bell, looping ambient bed, and inhale/exhale chimes), enabled by
default with a header toggle.

Coach presents guided programs at `/parcours`. Selecting a program and
completing a step are explicit actions. Replacing a journey requires confirmation;
canceling preserves its position. Pausing creates no deadline or penalty.
Connected accounts synchronize progress with the Coach API. Demo progress stays
local. Account export and deletion include journey progress. Active challenges, proposals to accept or
reject, and available ideas appear first in Challenges and remain accessible from
the challenge list in Programs. Catalogs expand without hiding the monthly
garden. Only completed challenges produce flowers; journey steps do not.

Challenges (`Défis`) shows challenges to complete, today's actions, then the monthly garden.
Progress follows confirmed activity. A challenge that remains active with its
conditions met offers **Faire pousser ma fleur**. A successful refresh must
confirm completion before the garden shows the reward. Gateways that complete
challenges automatically need no extra tap.
Arrows browse past months without entering the future. Each completed challenge
produces one flower according to its local completion date, without duplicates.
Challenges without dates remain identified without being assigned to an arbitrary
month. Dense gardens scroll horizontally. Tapping a flower opens its title and
date; the completed challenge list expands below the landscape. Synchronization
grows new flowers without moving existing ones. After the initial sync, a higher
completed count reveals the newly unlocked accessories and scene below the
garden. The first load and a switch to another account reset this comparison. Today's local actions do not
create flowers or complete challenges.

On Home, tap **Respirer** to start a two-minute breathing exercise. Finishing
a breathing exercise with at least two active minutes checks the activity for
that day. **Noter un bon moment** opens a guided note. The first successful
save with the positive-moment or positive-day prompt checks the writing activity.
Editing a previous entry does not count. Users can still mark activities done
outside the app, including walking, using the check circles.

Journal opens with a blank composer. **Une idée ?** offers a question on demand.
**Retirer l’idée** returns to free writing without deleting the text. Privacy
information remains in each entry's menu. Search
covers loaded entries and discloses that limit when more history pages exist.
The pencil on a note opens the editor directly from the feed or search results.
Tapping the rest of the card opens the reader.
Text export loads history and includes local drafts. The same autosaving editor
expands inside the plum composer on Journal, including first use. Home and
program steps reuse the same editor in a sheet. Dictation, photo, and keyword tools
are not offered without real services. Opening/closing the editor does not
automatically complete a step. The status distinguishes local drafts from
confirmed saves. A title alone can be kept as a draft on close. A failed local
write leaves the editor open.

The Home avatar opens Profile with a slide from the left; reduced motion uses
a fade. Profile reuses the selected mascot scene behind the avatar, first name,
and arrival date. Top controls in Home, Profile, and Review share 48-point
bubbles aligned below the system area. The rounded body groups profile,
settings, review, and data, in that order. Statistics and outfits remain
accessible from the Home capsule. Avatar selection saves immediately.
The profile form retains its explicit save button and single wellness goal,
chosen from six account values. Clearing name, age, gender, or goal does not
clear it with the current mobile form.

Review displays only moods known on this device. Months and quarters are
grouped into seven periods. Meditation minutes come from completed sessions, without
converting session counts into durations. If the 100-session limit truncates
the period, Review marks the minutes as partial and leaves earlier periods
unknown. Points, percentages, and challenge rates are absent. The helpful
activities card stays hidden without a sufficient association in the data.

The data section explains local copies and offers export with explicit consent.
Deletion requires the password and retains account-scoped local purging.
The same factual service/data information is available before signup and in
Settings. Both screens link to the approved documents when configured.
The former strict-privacy switch is hidden because no distinct enforcement
behavior is defined; the stored/API preference is retained for compatibility.

French is the only declared UI language. Settings starts with appearance and
reminders. Profile editing stays in Profile. Sign-out and confirmed account
deletion appear at the end, with destructive styling reserved for deletion.

**Rappel quotidien** schedules
a silent reminder at 20:00 by default. **Heure du rappel** changes the local
time. The OS request stores the chosen minute of the day in its payload.
Notifications are off by default. Only enabling this switch requests OS permission.
The reminder contains no account or journal data. Disabling it, signing out or
switching accounts cancels the device schedule. This feature uses local
notifications and leaves server push preferences unchanged.

The app supports automatic native access-token renewal and email
activation. An invalid refresh closes the current session locally; network
failures preserve local data without claiming a successful server mutation.

See [architecture](architecture.md) for session/persistence contracts,
[meditation](meditation.md) and [customization](mascot-accessories.md) for their
specifications, and [release](release.md) for remote-service requirements.

See [UI wording](wording.md) for the vocabulary, tone, compatibility rules, and
reproducible page-by-page review captures.
