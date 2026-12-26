<p align="center">
  <img src="docs/logo.png" width="128" alt="Eave icon">
</p>

# Eave

A Dynamic Island for the MacBook notch, written from scratch in Swift and SwiftUI.

Eave sits on top of the hardware notch. It stays invisible until there is something to show, grows into a compact "live activity" while music plays or a timer runs, and opens into a small control panel when you hover over it or click it.

<p align="center">
  <img src="docs/screenshots/expanded-media.png" width="600" alt="Open island with the media player">
</p>

### The open island

| Notifications | Per-app volume |
| --- | --- |
| <img src="docs/screenshots/expanded-notifications.png" width="400" alt="Notifications tab"> | <img src="docs/screenshots/expanded-mixer.png" width="400" alt="Mixer tab"> |
| **Calendar** | **Timer** |
| <img src="docs/screenshots/expanded-calendar-reminders.png" width="400" alt="Calendar tab with events and reminders"> | <img src="docs/screenshots/expanded-timer.png" width="400" alt="Timer tab"> |
| **Timer presets** | **Settings window** |
| <img src="docs/screenshots/expanded-timer-idle.png" width="400" alt="Timer presets"> | <img src="docs/screenshots/settings-island.png" width="300" alt="Settings window"> |
| **File shelf** | **Dropping a file** |
| <img src="docs/screenshots/expanded-shelf.png" width="400" alt="Shelf tab with four files"> | <img src="docs/screenshots/expanded-shelf-drop.png" width="400" alt="Drop targets for the shelf and AirDrop"> |

### Live activities around the notch

| | |
| --- | --- |
| Music playing | <img src="docs/screenshots/compact-media.png" width="460" alt="Compact media activity"> |
| Song changed | <img src="docs/screenshots/compact-track-change.png" width="460" alt="Track change banner below the notch"> |
| New message | <img src="docs/screenshots/compact-notification.png" width="460" alt="Compact notification"> |
| Headphones connected | <img src="docs/screenshots/compact-headphones.png" width="460" alt="Headphones and their battery"> |
| Meeting soon | <img src="docs/screenshots/compact-event.png" width="460" alt="Compact calendar reminder"> |
| Meeting named | <img src="docs/screenshots/compact-event-banner.png" width="460" alt="Event name below the notch"> |
| Timer running | <img src="docs/screenshots/compact-timer.png" width="460" alt="Compact timer"> |
| Volume keys | <img src="docs/screenshots/compact-volume.png" width="460" alt="Compact volume level"> |
| Brightness keys | <img src="docs/screenshots/compact-brightness.png" width="460" alt="Compact brightness level"> |
| Charger plugged in | <img src="docs/screenshots/compact-charging.png" width="460" alt="Compact charging banner"> |
| Charger unplugged | <img src="docs/screenshots/compact-unplugged.png" width="460" alt="Compact unplugged banner"> |
| Battery low | <img src="docs/screenshots/compact-low-battery.png" width="460" alt="Compact low battery banner"> |

## Features

- **Hover or click to expand.** The island springs open when the pointer rests on the notch, after a delay you can set (0 to 1 s, 0.3 s by default), and closes when it leaves. If it opens by accident, set it to open only on click. A click opens it right away in either mode. While collapsed it ignores the mouse, so the menu bar beside it keeps working.
- **Keyboard.** ⌃⌥⌘E opens and closes the island from any app. While it is open that way, ← and → change tabs, Space plays or pauses (or starts the timer in its tab), and Esc or a click elsewhere closes it. A switch in Settings turns the shortcut off.
- **File shelf.** Drag files to the notch to park them, drag them out again anywhere, or drop them on the AirDrop target. The shelf only points to your files: it never copies, moves or deletes them, and dragging one out always copies. Files that don't exist yet, such as a photo dragged from Photos or an attachment from Mail, are saved by Eave first. It holds 50 files and keeps them across restarts.
- **Swipe gestures.** Two fingers on the trackpad, with the pointer over the island: swipe sideways to skip tracks or change tabs, down to open, up to close. A switch in Settings turns them off.
- **Now playing.** Whatever macOS reports as playing: Apple Music, Spotify, YouTube and other video in a browser, podcasts, any player. Track, artist, artwork, the app it comes from, a progress bar you can click or drag to seek, and play/pause/next/previous. Controls a source doesn't support are dimmed.
- **Live activities.** Album art and an animated equalizer around the notch while music plays, with bars colored from the album cover. When the song changes, the island grows down for a few seconds to show the new title and artist. It also shows a countdown while a timer runs or a meeting is about to start.
- **Notifications.** New Messages, Mail, Calendar (and any other app's) banners appear around the notch. Hover to read the whole message in the Notifications tab, click to open it. To keep an app out of the island, hover over one of its notifications and click the crossed-out bell; Settings lists muted apps and brings them back. macOS still shows their banners. Needs the Accessibility permission.
- **Per-app volume.** A mixer tab lists every app that is playing sound, with its own 0–150% slider and mute. macOS has no built-in way to do this. Eave uses Core Audio process taps (macOS 14.2+), and only for apps whose volume you changed.
- **Sound output.** Switch between speakers, headphones and displays at the top of the mixer. Headphones that connect show their name and, if they report it, their battery.
- **Small signals.** Low headphone battery (at 20% and 10%, if the headphones report it) and Caps Lock.
- **Microphone switch.** ⌃⌥⌘M, or the button in the mixer, turns the microphone off for every app. A red icon stays in the island while it is off.
- **Screenshots and downloads.** Optional: new screenshots go to the shelf by themselves, and finished downloads are named in the island. Turn them on in Settings.
- **Calendar.** Today's and tomorrow's events with a one-click **Join** button for Zoom, Meet, Teams and Webex links. Ten minutes before an event, the island shows a countdown around the notch. It names the event for a few seconds then, and again when it starts.
- **Stopwatch and Keep awake.** Both are in the Timer tab. **Keep awake** stops the Mac and its display from going to sleep for one hour, two hours or until you turn it off; it ends by itself at 10% battery. Closing the lid still puts the Mac to sleep.
- **Reminders.** Optional: those due today and overdue stand next to your events. Click the circle to complete one; click it again within three seconds to take that back.
- **Timer.** 1/5/10/25 minute presets or any length you set with − and + (up to 3 hours; Eave remembers it), pause/resume, +1 min, and a sound when time is up.
- **Volume and brightness.** The volume, mute and brightness keys show a slim level bar in the island instead of the macOS overlay, with the same 16 steps (quarter steps with Shift+Option). Whenever Eave can't change a level itself, the key goes to macOS as usual. Needs the Accessibility permission; a switch in Settings turns it off.
- **Battery alerts.** A short banner when you plug in or unplug the charger, and when the battery drops below 20%.
- **Settings window.** Open it from the drop icon in the menu bar (⌘,). Choose how the island opens, turn swipe gestures on or off, change the width of the live activities, choose the display, hide the island in full screen, turn launch at login on or off, and check for updates.
- **Multiple displays.** Keep the island on the main display, or let it follow the display you are working on. It fits the real notch where there is one and draws a virtual notch elsewhere.
- **Full screen.** The island hides while an app is full screen on its display, and comes back when you leave. A switch in Settings turns this off.
- **Launch at login.** On by default, with a switch in Settings.
- **Languages.** English, Turkish and German, following your macOS language. You can also pick one for Eave alone in **System Settings → General → Language & Region → Applications**.
- **Automatic updates.** Once a day Eave asks GitHub whether a newer release is out, downloads it and checks that it carries Eave's own signature. It installs it when you have been away from the Mac for two minutes and nothing is running in Eave, or when you quit Eave. **Check for Updates…** does it right away, and switches in Settings turn the check or the installing off.
- **Light on resources.** About 22 MB of memory after launch and up to 60 MB once every tab has been used, plus 8 MB for the helper that reads what is playing. CPU use is close to zero at idle and around 2% while music plays. Polling runs only while the matching tab is on screen; otherwise Eave waits for system events, and the equalizer animation runs in Core Animation, at up to 120 Hz on ProMotion displays.
- Runs as a menu bar accessory (no Dock icon), on every Space.

## Requirements

- macOS 14.2 Sonoma or later
- A Mac with Apple silicon (M1 or later). On a MacBook with a notch the island sits on the notch; on other displays it draws a notch-sized pill at the top center.

## Install

1. Download `Eave-<version>.dmg` from the [Releases](https://github.com/mutiyim/Eave/releases) page.
2. Open it and drag **Eave** into **Applications**.
3. Open Eave from Applications. Eave is free and not notarized by Apple, so the first time macOS says it can't check the app:
   - Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to the Eave message, then confirm.
   - You only do this once.

A short guide opens on the first launch: how to use the island, and what each permission is for. Eave starts at login from then on; you can turn that off in the guide or in Settings.

From 0.6.0 on, Eave keeps itself up to date. To move to it from 0.5.0 or older, replace the app in Applications one last time. Releases after 0.3.0 all carry the same signature, so your permissions stay in place. Only the update from 0.3.0 or older asks for them once more; if a switch won't stay on, see [Troubleshooting](#troubleshooting).

## Using Eave

- **Move the pointer to the notch** (or click it) and the island opens on **Now playing**. Move away and it closes.
- **Swipe with two fingers** over the island. Directions are those of your fingers, whether or not natural scrolling is on.

  | Island | Swipe | Does |
  | --- | --- | --- |
  | Closed, showing music | Left / right | Next / previous track |
  | Closed | Down | Opens it |
  | Open | Left / right | Next / previous tab |
  | Open | Up | Closes it; it does not reopen on hover until the pointer has left the notch |

  Over a list that scrolls, swiping up or down scrolls the list. A mouse wheel does not count as a swipe.
- Left of the notch are **Now playing** and the **Shelf**. Right of the notch are **Notifications**, **Calendar**, **Timer** and the **Mixer** (per-app volume).
- While something is going on (music, a song change, a new message, a meeting soon, a running timer, the volume or brightness keys, the charger or a low battery) the island shows it around the notch without opening.
- Seek by clicking or dragging the progress bar. In the mixer, double-click a percentage to reset it to 100%.
- **Shelf.** Drag a file towards the notch and the island opens on the Shelf tab, also when set to open on click. Drop it on **Keep on shelf** or **AirDrop**. From the shelf, drag a file anywhere to copy it, double-click to open it, or right-click for Show in Finder, AirDrop and Remove. **Clear** empties the shelf, and **File shelf** in Settings turns the whole feature off (your shelf is kept).
- **Microphone.** Eave silences every microphone macOS lets it control and puts each back as it was when you turn it on again or quit Eave. If the one in use has no such control, as with an iPhone used as a microphone, Eave says that it is still on.
- **Downloads.** Open the island while a finished download is showing, and the file is on the shelf, ready to drag. The shelf keeps the last 10 automatic screenshots; the files themselves stay where they are.
- **Settings**, **Eave Guide**, **Check for Updates…** and **Quit Eave** are in the drop icon's menu in the menu bar.

## Permissions and privacy

Each permission is asked for only when you allow it in the guide or first use the feature that needs it. Everything works without the others.

| Feature | Permission | Why |
| --- | --- | --- |
| Now playing | None. Only if the fallback is needed: Automation (Music, Spotify) | Read the current track and control playback |
| Notifications | Accessibility | Read the banners that Notification Center shows |
| Volume and brightness keys | Accessibility | Receive the volume, mute and brightness keys before macOS does. Eave asks for media key events only, never for what you type |
| Per-app volume | System Audio Recording | Route an app's audio to change its volume. Nothing is recorded or saved |
| Calendar | Calendars | Show upcoming events |
| Reminders (off at first) | Reminders | Show today's reminders and complete the ones you tick |
| Caps Lock | Accessibility | Notice the key. Eave listens to modifier keys only, not to what you type |
| Screenshots on the shelf (off at first) | The folder macOS saves them in | Notice new screenshots |
| Finished downloads (off at first) | Downloads folder | Notice new files |
| Sound output, headphones, microphone switch | None | Eave changes the device settings and never listens to the microphone |

Eave has no account, no analytics and no server. Three things go out over the network, all over HTTPS:

- When Apple Music or Spotify doesn't provide a track's cover, Eave looks it up in Apple's public iTunes catalog by sending the artist, title and album. Titles from any other app, such as the videos in your browser, are never sent anywhere.
- If Eave has to fall back to asking Spotify directly, it downloads the cover from the address Spotify gives it.
- To stay up to date, Eave asks GitHub's API for the latest release, at most once a day and when you choose **Check for Updates…**, and downloads a newer one from there. The requests carry no identifier, only `Eave` as the User-Agent; like any request, they show GitHub your IP address. Turn **Check for updates automatically** off in Settings to stop them.

Files on the shelf stay on your Mac and leave it only when you send them yourself, for example with AirDrop. The list is in `~/Library/Application Support/Eave/Shelf`. Copies of files that did not exist on disk when you dropped them (from Photos, Mail and the like) are in its `Received` folder; removing such an item moves Eave's copy to the Trash, since you may have edited it. Eave never deletes or trashes any other file of yours.

Eave keeps a small diagnostics log at `~/Library/Logs/Eave/eave.log` with window counts and app identifiers, never message text, track names or file names.

## Troubleshooting

**A permission keeps turning itself off.** macOS ties each permission to the app's signature. After an update, or if you built Eave yourself before, an old entry with a different signature can stay behind: the switch turns back off and Eave keeps asking. Quit Eave, clear its old entries, then open Eave and grant the permission once:

```bash
tccutil reset Accessibility io.github.mutiyim.eave
```

Use `All` instead of `Accessibility` to reset every Eave permission. If Eave is still listed in **System Settings → Privacy & Security → Accessibility**, select it and remove it with **−** first.

**Now playing shows nothing, or only Music and Spotify.** Eave shows the one app macOS treats as now playing, the same one Control Center shows. If Control Center shows your media and Eave does not, a macOS update may have closed the route Eave uses. If the helper process keeps exiting, Eave falls back to Music and Spotify, and `~/Library/Logs/Eave/eave.log` contains `media adapter exited`.

**Notifications don't appear.** Check that the Accessibility switch for Eave is on, then use **Save Notification Debug Dump** in the menu bar menu (see [How it works](#how-it-works)).

**The volume or brightness keys still show the macOS overlay.** Check that **Show volume and brightness in the island** is on in Settings and that the Accessibility switch for Eave is on. Eave also leaves the keys to macOS on purpose:

- volume, when the sound output has no volume Eave can set (HDMI, some USB devices, multi-output devices)
- mute, when the output has no mute switch
- brightness, when the built-in display is off, or when an external display with its own brightness control, such as a Studio Display, is connected
- all of them, while the screen is locked or another user's session is in front
- all of them, while the island is hidden for a full-screen app, or with Option, Command or Control held (except Shift+Option)
- after a change failed, until the output or display changes. `~/Library/Logs/Eave/eave.log` then contains `left to macOS`

## Build from source

You need Xcode 15 or later.

```bash
git clone https://github.com/mutiyim/Eave.git
```

```bash
cd Eave && ./scripts/build.sh --run
```

This builds a release binary with Swift Package Manager, wraps it in `build/Eave.app` and launches it. If `/Applications/Eave.app` exists, it is replaced and launched instead. Use `--debug` for a debug build. You can also open `Package.swift` in Xcode to work on the code.

The script signs with your Apple Development certificate when you have one, otherwise ad hoc. macOS ties permissions to the signature, so with an ad-hoc signature it may ask for them again after every rebuild. To package a release, create a signing certificate once with `./scripts/create-release-identity.sh`, then run `./scripts/package.sh`, which writes `dist/Eave-<version>.dmg`.

### Adding a language

The English text in the code is the key of each string.

1. Copy `Resources/en.lproj` to `Resources/<code>.lproj` (for example `fr.lproj`) and translate the values, not the keys, in `Localizable.strings` and `InfoPlist.strings` (the permission prompts). Keep placeholders such as `%@` and `%lld`; `%%` is a percent sign.
2. Add the code to `CFBundleLocalizations` in `Resources/Info.plist` and to the list in `Tests/EaveTests/LocalizationTests.swift`.
3. If the language has more plural forms than "one" and "many", add a `Localizable.stringsdict` for `%lld files`.
4. Run `swift test`, then render the screenshots in that language and check that nothing is cut off:

```bash
./scripts/build.sh && build/Eave.app/Contents/MacOS/Eave --snapshot shots -AppleLanguages "(fr)"
```

### App icon

The icon is drawn in code. `swift scripts/make-icon.swift` rebuilds `Resources/AppIcon.icns` and `docs/logo.png`.

### Rendering screenshots

```bash
build/Eave.app/Contents/MacOS/Eave --snapshot docs/screenshots
```

renders every island state to PNG with sample data and exits. It is useful for checking layout without hovering.

## How it works

| Piece | File |
| --- | --- |
| Borderless, non-activating `NSPanel` pinned to the notch; mouse and scroll monitors for hover, click and swipes | `NotchWindowController.swift` |
| Global shortcut, and the keys that work while the island is open from it | `HotKeys.swift` |
| When the island opens, what a trackpad swipe or a file drag is, and what a swipe does | `Gestures.swift` |
| File shelf: the list and received copies, dropping, AirDrop, tiles and drag out | `Services/ShelfStore.swift`, `Services/ShelfDrop.swift`, `Services/AirDrop.swift`, `Views/ShelfTabView.swift` |
| Notch geometry from `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea/RightArea` | `NotchWindowController.swift` |
| Animatable island outline (top "ears" plus rounded bottom) | `NotchShape.swift` |
| State and which live activity wins (volume and brightness, then battery or timer done, then notification, song change, timer, meeting, music) | `NotchViewModel.swift` |
| Which display the island lives on (main or the one under the pointer) | `DisplayPicker.swift` |
| Full-screen detection from window bounds and the menu bar window | `FullScreenCheck.swift` |
| Song-change and battery-alert rules | `TrackChangeDetector.swift`, `BatteryAlertTracker.swift` |
| Equalizer colors from the album cover's dominant hues | `Services/ArtworkPalette.swift` |
| Settings stored in UserDefaults, shown in a SwiftUI window | `Services/SettingsStore.swift`, `SettingsWindowController.swift` |
| Now playing from the bundled mediaremote-adapter: any app, pushed as it changes | `Services/MediaRemoteStream.swift` |
| Media state, controls and covers; AppleScript fallback for Music and Spotify | `Services/MediaService.swift` |
| Missing covers from the iTunes catalog: song search, album search, then the artist's album list | `Services/ArtworkSearch.swift` |
| Battery through IOKit power-source notifications | `Services/BatteryService.swift` |
| Countdown based on an end date, so it stays accurate | `Services/TimerService.swift` |
| Notification banners read through the Accessibility API | `Services/NotificationService.swift` |
| Calendar events through EventKit | `Services/CalendarService.swift` |
| Daily question to GitHub about a newer release | `Services/UpdateChecker.swift` |
| Downloading, checking and installing it | `Services/UpdateInstaller.swift` |
| Volume, mute and brightness keys: event tap, and the rules for which presses Eave takes | `Services/Levels/LevelKeyService.swift`, `Services/Levels/LevelKeys.swift` |
| Volume through Core Audio, built-in display brightness through DisplayServices | `Services/Levels/OutputVolume.swift`, `Services/Levels/DisplayBrightness.swift` |
| Per-app volume: process tap + private aggregate device + real-time gain | `Services/Mixer/AppVolumeTap.swift` |
| Launch at login through Login Items (`SMAppService`) | `Services/LaunchAtLoginService.swift` |

Recent macOS versions block the private MediaRemote framework for third-party apps. Eave uses [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter): the system's `/usr/bin/perl`, which is allowed to use it, loads a small helper framework that reports what is playing. This relies on private API, so a macOS update can break it. If the adapter is missing or keeps failing, Eave asks Music and Spotify directly over AppleScript. Scripts only run while a player is already open, so Eave never launches one by itself.

macOS has no public API for display brightness either. Eave looks up the private DisplayServices framework when it starts. If a macOS update removes it, the brightness keys simply go back to macOS.

macOS has no public API for reading other apps' notifications. Eave watches the banners that Notification Center puts on screen and reads their text through the Accessibility API. A macOS update can change that layout. If notifications stop showing up, use **Save Notification Debug Dump** in the menu bar menu. It writes the banner tree to `~/Library/Logs/Eave/notification-tree.txt`.

## License

[MIT](LICENSE)

Eave includes [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg and contributors, under the [BSD 3-Clause License](ThirdParty/mediaremote-adapter/LICENSE).
