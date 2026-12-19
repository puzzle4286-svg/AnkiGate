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

Optionally, block only during **blocking hours** (say 9:00 – 17:00, or 22:00 – 7:00
across midnight); outside them, blocked apps open freely. AnkiGate runs on Android
(with AnkiDroid) and on Linux desktops (with Anki); see [Linux](#linux).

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
7. Optional: **Blocking hours** limits blocking to part of the day.
8. Optional: the gear icon opens **Settings** for the look (Light, Dark or Black;
   Flat, Neon or Grayscale; an accent colour; the app icon follows the style) and the
   **Progress popup**. The popup shows how many cards are left after each answer. It
   is the only sign that answers are counted: with it off, nothing shows whether a
   card counted until the app opens. Errors are still shown.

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

## Linux

The same app on the desktop, using Anki instead of AnkiDroid.

**Requirements:** a Linux desktop with systemd (GNOME, KDE, …; X11 or Wayland),
[Anki](https://apps.ankiweb.net) and its
[AnkiConnect](https://ankiweb.net/shared/info/2055492159) add-on (code `2055492159`).

**Install** (for your user only, no root needed):

```bash
curl -fsSL https://github.com/puzzle4286-svg/AnkiGate/releases/latest/download/install.sh | bash
```

Or download `anki_gate-linux-x64.tar.gz` from Releases, unpack it and run
`./install.sh` in the `anki_gate` folder.

**Uninstall:** `bash ~/.local/share/anki_gate/install.sh --uninstall` removes AnkiGate and
keeps your settings; add `--purge` to remove those too (settings, gate state and theme).

**Updates:** when a newer release is on GitHub, a notification says so (checked shortly
after login and twice a day), and AnkiGate offers it when you open it: **Update** installs
it and restarts the app. Running the install command again updates too.

Installing also turns blocking on: it starts the gate, adds it to your login items and,
on GNOME, installs AnkiGate's small GNOME Shell extension. GNOME loads a new extension
only at login, so **log out and back in once** after the first install; until then,
nothing is blocked. Then open AnkiGate to choose your deck and the apps to block. Anki doesn't need to be open: AnkiGate starts it when it gates an
app, and the Deck card starts it to read your decks (they are remembered afterwards).

**On GNOME** it works like on Android: a blocked app is gated each time you *open* it,
that is when one of its windows gets focus: started, switched to, or brought back after
minimizing. Its windows are minimized and Anki comes up **maximized** on your deck.
Once enough answers count, the app comes back. An app that
just runs in the background (music, a download) is left alone. Within the unlock period
you can leave and reopen it freely; after it, leaving it (focusing another window for over 30 seconds, minimizing it or
closing all its windows) locks it. Leave Anki before you're done and you start from zero next time.

The extension (`linux/gnome-extension/`) only lists windows, minimizes, shows or
maximizes the windows the gate asks for, and shows its banner; it does nothing on its own.

**Other desktops** (KDE, …) have no way to see which
window you open, so a blocked app is *paused* (SIGSTOP) while it runs locked: nothing is
lost, its windows just stop responding until it unlocks. There, starting and closing the
app count as opening and leaving it.

**On both:**

- Answers are read from Anki's review log through AnkiConnect, so every way of
  answering counts (buttons, keyboard; undo takes one back). Only answers in the chosen
  deck (and its subdecks) count.
- The popup is a banner at the top of the screen on GNOME, like on Android (drawn by
  the extension); elsewhere it is a desktop notification.
- Apps are recognised by GNOME's own app id, the scope the desktop starts them in, their
  Flatpak id or their program name. An app started some other way (e.g. a wrapper
  script with a different name, run from a terminal) may slip through.
- Stopping the gate (`pkill -f anki_gate_daemon`) turns blocking off and resumes any paused
  app. If it is killed outright (SIGKILL), paused apps resume when it next starts.

Settings live in `~/.config/anki_gate/settings.json`, gate state in
`~/.local/state/anki_gate/`. `ANKICONNECT_URL` overrides AnkiConnect's address.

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

Linux (needs Flutter's Linux toolchain):

```bash
./tool/build_linux.sh
```

This builds the app and the gate daemon (`bin/anki_gate_daemon.dart`, plain Dart) and
packs them with `install.sh` into `build/linux/dist/`: `anki_gate-linux-x64.tar.gz`, its
`.sha256` and `install.sh`. `linux/packaging/install.sh` installs that build directly.

Releasing:

1. Bump the version in `pubspec.yaml` and `lib/app_version.dart` (a test checks they
   match), commit and push.
2. Publish the GitHub release as before, with the APK and the tag `vX.Y.Z` for that
   version.
3. The **Linux release** workflow (`.github/workflows/linux-release.yml`) builds the
   Linux version, attaches it and adds the Linux install steps to the release notes. It
   stops if the tag doesn't match the version.

Installed copies then see the update: the gate checks shortly after login and twice a
day and shows a notification once per version, and opening AnkiGate offers **Update**.
To redo an existing release, run the workflow by hand with its tag; without a tag it
only test-builds.

The settings UI is Flutter (`lib/`). The gate itself is native Kotlin
(`android/app/src/main/kotlin/…`): `GateService.kt` (the Accessibility service),
`AnkiApi.kt` (AnkiDroid API) and `GatePrefs.kt` (settings and gate state). The Linux
gate is in `lib/linux/`: `gate_daemon.dart` (the gate), `anki_connect.dart`,
`desktop_apps.dart`, `processes.dart` and `window_tracker.dart` (client of the GNOME
Shell extension in `linux/gnome-extension/`); `linux_backend.dart` connects the app to it.

## License

MIT
