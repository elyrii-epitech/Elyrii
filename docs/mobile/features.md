# Mobile features

This guide describes what each screen does. The code lives in `elyrii_app/lib/features`. The
interface is in French, so labels are quoted as they appear in the app.

| Module | What the user can do | Where the data lives |
| --- | --- | --- |
| Accounts | Sign up, sign in, recover a password, try the demo, sign out | Authentication API; credentials in Keychain/Keystore |
| Home | Note a mood, do the activities of the day, see the calendar, dress Elyrii | Server; encrypted copy of the activities on the device |
| Journal | Write, edit, read, search, delete and export notes, with a mood | Server; encrypted copy and drafts on the device |
| Chat | Talk with Elyrii, retry, copy, find old conversations, get emergency numbers | Server; encrypted history on the device |
| Challenges (`Défis`) | Accept or start a challenge, complete it, watch the garden grow | Server |
| Coach | Follow one guided program at a time, pause it, change it | Server; encrypted copy on the device |
| Meditation (`Méditer`) | 12 practices with breathing or written guidance, and sound | Completed sessions on the server |
| Profile and settings | Edit the profile, change the appearance, export or delete the account | Server; preferences cached on the device |
| Review (`Mon bilan`) | See moods, notes and meditation over a week, a month or a quarter | Notes and sessions from the server; moods from the device |

What each screen exchanges with the server is described in the
[server guides](../server/index.md#features-of-the-app). All local data belongs to one
account, and the demo uses its own isolated session.

**One feature does not work yet:** sending a report about an AI reply. The server does not
have [its route](https://github.com/elyrii-epitech/Elyrii/issues/268), so the form shows an
error.

## Arrival and accounts

The app first introduces Elyrii, then offers to create an account, sign in, or try the demo:
**Explorer sans compte** on the first screen, **Essayer la démo** on the sign-in screen.

- **Demo**: opens Home directly. Four demo challenges count the moods and notes added after
  they start. Moods, notes and sessions stay on the device. **The chat does not work in the
  demo:** the server refuses the connection, so each message fails.
- **Sign-up**: first name, email and password. A password has 12 to 128 characters, with an
  uppercase letter and a digit. The user must confirm that they read how Elyrii uses their
  data. The last name is only asked for when a [build option](release.md#mobile-build-configuration)
  requires it.
- **Email activation**: when the server requires it, the sign-in form keeps the address and
  offers to send the link again.
- **Forgotten password**: a code sent by email, valid for 15 minutes. Asking for a new code
  keeps the address and clears the older code.
- **Google and Apple**: hidden unless the build [configures them](release.md#mobile-build-configuration).
  When a Google address already has an Elyrii account, the app asks for its password before
  linking them. **Continuer sans associer Google** leaves them separate.

After sign-up, four steps follow. All are optional, with **Passer** and **Tout passer**:

1. `Faisons connaissance`: avatar, last name, age, pronouns, gender and a few words
2. `Ton objectif`: one goal among six
3. `Ton humeur du moment`: saved like a mood on Home
4. `L’apparence d’Elyrii`: colors, outfit, and one of three scenes (Arches, Collines, Vagues)

## Home

- **Mood**: five values, from `Très mal` to `Très bien`. Elyrii answers with one or two
  suggestions. When the mood is `Très mal`, the answer also shows the 3114, the French
  suicide prevention line.
- **Activités du jour**: breathe for 2 minutes, note a good moment, walk for 10 minutes.
  Breathing is checked after at least two active minutes, and writing after the first save of
  that note; editing an older note does not count. The user can also check an activity by
  hand.
- **Follow-up**: Elyrii quotes a note from the last three days and asks how things are since
  then.
- **Garder le contact**: an idea to get in touch with someone, three times a week.
- **Humeur et journal**: appears only when moods are better on the days with a note: at least
  5 days with a mood and a note, 5 days with a mood but no note, and an average mood half a
  point higher when the user wrote. It opens the [review](#review).

At the top, the date opens the calendar. The capsule under it opens the streak (`Série`), the
flowers of the week, and [Elyrii's appearance](mascot-accessories.md). The settings icon opens
the [profile](#profile).

## Journal

**Écrire librement** opens the editor in place, with an optional mood. An optional card
suggests a question of the day, and **Changer la question** proposes another one. Home and
Coach open the same editor in a sheet, with their own question.

- **Saving is automatic**: first a draft on the device, then the server. The status says which
  one is done. **Reprendre mon brouillon** reopens an unfinished note. When a note has only a
  title, closing it offers to keep a draft.
- **The timeline** groups notes by month. Tapping a note opens the reader. The menu
  **Actions de la note** has `Modifier`, `Confidentialité` and `Supprimer`.
- **Search** filters by words, month and mood. It covers the notes already loaded, and says
  so when older ones exist.
- **Export**: a text file with all notes and local drafts, under `Données du journal`.

There is no dictation, photo or keyword tool.

## Chat

- The chat opens on a new conversation each time the app starts. Older ones are in
  **Historique**, where they can be reopened or deleted.
- When a message fails, it stays visible with a retry button. A message can have at most
  16,000 characters (UTF-16 units); a longer one stays in the input field.
- The emergency numbers are always available from the header. A list of phrases also detects
  distress on the device and shows them at once. **This is a simple word search, not a
  professional assessment.**
- A reply can be copied. Reporting one [does not work yet](#mobile-features).

## Challenges

The page shows, in this order:

1. **Défis à réaliser**: the challenges in progress, then the suggestions made for the user
   (`Accepter` or `Refuser`), then ideas open to everyone (`Commencer`)
2. **Activités terminées aujourd’hui**: the Home activities already checked. They do not grow
   flowers
3. **The monthly garden**, then the list of completed challenges

Opening the page asks the server for a [new suggestion](../server/quest-generation.md) when
one is due. Progress follows the moods and notes that are saved. When the goal is reached, the
challenge shows `Prêt à valider`, and **Valider le défi** completes it. The flower then
appears, with the accessories or the scene it unlocks.

Each completed challenge gives one flower, on the day it was completed. Arrows show past
months, never future ones. A crowded garden scrolls sideways. Tapping a flower shows its title
and date. Challenges without a date are counted below the garden.

## Coach

Coach offers guided programs, filtered by `Lien`, `Calme` and `Sommeil`. Its route is
`/parcours`.

- **Choosing** a program is always explicit. **Choisir et commencer** also starts its first
  practice. Changing program asks for a confirmation, because it replaces the current
  progress.
- **Steps** come in order. A step with a practice is completed when the session runs to its
  end. Other steps need **Terminer l’étape**.
- **Pausing** keeps the position, without a deadline or a penalty.
- **Mes défis** opens the challenges in a sheet. Program steps do not grow flowers.
- **Besoin d’aide maintenant ?** shows the 3114 and the 112.

## Meditation

Sessions combine breathing or written guidance with sounds stored in the app: a bell, a
background loop and breathing cues. Sound is on by default and has a switch. See
[Meditation](meditation.md) for the practices and durations.

## Profile

The profile slides in from the left, or fades when the system asks for less motion. It shows
the avatar, the first name and `Avec Elyrii depuis le …`, then two rows:

- **Modifier mon profil**: the first name is required. The goal is one of six. Changes are
  saved with the button. The form can clear pronouns and the short text, but clearing the last
  name, age, gender or goal has no effect yet.
- **Réglages**: see below.

Tapping the avatar opens the picker, and the choice is saved at once.

## Settings

| Section | Content |
| --- | --- |
| `Apparence` | Light, dark, or same as the device |
| `Rappels et vibrations` | `Rappel quotidien`, `Heure du rappel`, `Vibrations` |
| `À propos` | Version, information about the service and the data, `Diagnostic technique` |
| `Compte` | `Exporter mes données`, `Se déconnecter` |
| Last | `Supprimer mon compte`, which asks for the password |

- **The daily reminder** is off by default and set to 20:00. Turning it on is the only thing
  that asks for the notification permission. The phone schedules it: it is silent, and contains
  no personal data. Signing out or changing account cancels it.
- **The export** needs the user's consent, then opens the share menu of the phone. It
  [does not contain](../server/frontend-settings.md#account-export) what Elyrii remembers from
  the chat and the journal.
- French is the only language of the interface. The server stores a strict-privacy preference,
  but the app has no switch for it.

## Review

**Mon bilan** only opens from the `Humeur et journal` card on Home, so many users cannot reach
it: the card stays hidden without that link between notes and moods. It covers the last 7
days, the current month, or the last 90 days, never before the account was created.

- Moods are the ones noted on this device.
- Meditation minutes come from completed sessions. Only the last 100 sessions are read: when
  that is not enough for the period, the total is marked `partiel`.
- There are no points, percentages or challenge rates.

## Sessions

The app renews its access token by itself. If the server refuses the renewal, the user is
signed out on this device. When the network fails, local data is kept, and the app never says
that a change was saved when it was not.

See also [architecture](architecture.md) for sessions and storage, and
[UI wording](wording.md) for the vocabulary and the tone.
