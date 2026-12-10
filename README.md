# AnkiGate

Block apps until you've answered your Anki cards.

Pick an AnkiDroid deck and the apps to block. Each time you open a blocked app,
AnkiGate sends you to that deck's study screen instead. The app opens once you've
answered enough cards (5 Easy answers by default; you choose the number and the
lowest rating that counts). It then stays unlocked for the unlock period (5 minutes
by default), counted from the moment it unlocks: within it you can leave and reopen
the app freely; after it, the app locks once you leave it. Set it to 0 to lock the
app as soon as you leave it. Changing the period also applies to apps already
unlocked. Each app unlocks on its own: unlocking one doesn't open
the others. Pulling down notifications, sharing or picking a photo doesn't count as leaving an app;
turning the screen off does.

- **No way back in without answering.** The gate reacts every time a blocked app
  appears on screen: launched, switched to from Recents, reached with Back, or shown
  in split screen. Each time you open a blocked app is a fresh attempt: leave Anki
  before you're done and you start from zero next time.
- **Real reviews.** Your answers go through AnkiDroid itself, so scheduling, media,
  type-in answers and card styling all work as normal.
- **Nothing due, no block.** If the deck has nothing to study right now, the app
  opens straight away.
- **Offline and private.** All data is stored only on this device.

## Install

Download the APK from [Releases](https://github.com/puzzle4286-svg/AnkiGate/releases),
or add `https://github.com/puzzle4286-svg/AnkiGate` to
[Obtainium](https://github.com/ImranR98/Obtainium) to get updates.

## Requirements

- Android 8.0 or newer
- [AnkiDroid](https://github.com/ankidroid/Anki-Android) 2.17 or newer

## Setup

1. Install the APK and open AnkiGate.
2. **Allow AnkiDroid access**, so AnkiGate can list your decks and see what's due.
3. **Turn on blocking.** Go to Accessibility › AnkiGate and turn it on. If the switch
   is greyed out (apps installed outside the Play Store), go to App info › ⋮ ›
   *Allow restricted settings* first.
4. Tap **Deck** to pick one. If it has subdecks, a second dropdown lets you narrow it down;
   *Parent deck* (the default) studies the deck with all its subdecks.
5. Set how many cards unlock an app, the lowest rating that counts (Again, Hard,
   Good or Easy) and the **Unlock period** (hours, minutes, seconds).
6. Open **Blocked apps** to choose the apps. *Select all* skips the phone, settings
   and home screen apps.
7. Optional: the gear icon opens **Settings** for the look: Light, Dark or Black,
   Flat, Neon or Grayscale, and an accent colour. The app icon follows the style.

## How it works

- An Accessibility service watches which app windows are on screen. If a blocked app
  is visible and not unlocked, it opens AnkiDroid's reviewer on your deck.
- It counts taps on AnkiDroid's answer buttons (Again, Hard, Good, Easy). Answers
  given by gesture or keyboard shortcut are not counted.
- It uses AnkiDroid's public ContentProvider API to check whether a card is due.
- Gate state is saved, so restarting the phone doesn't unlock anything.

## Limitations

- A blocked app is visible for a fraction of a second before AnkiGate switches away
  from it.
- Turning off AnkiGate's Accessibility access, force-stopping it, or uninstalling it
  turns off the block.
- Notification quick replies and blocked services used through a browser are not
  blocked.
- Answers to cards from other decks also count, if you navigate to them in AnkiDroid.

## Building

```bash
flutter build apk --release
```

Release builds are signed with the key named in `android/key.properties` (not in the
repo):

```properties
storeFile=/path/to/anki_gate.jks
storePassword=…
keyAlias=anki_gate
keyPassword=…
```

Without that file, release builds use the debug key.

The settings UI is Flutter (`lib/`). The gate itself is native Kotlin
(`android/app/src/main/kotlin/…`): `GateService.kt` (the Accessibility service),
`AnkiApi.kt` (AnkiDroid API) and `GatePrefs.kt` (settings and gate state).

## License

MIT
