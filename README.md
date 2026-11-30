<p align="center">
  <img src="docs/logo.png" width="128" alt="Eave icon">
</p>

# Eave

A Dynamic Island for the MacBook notch, written from scratch in Swift and SwiftUI.

Eave sits on top of the hardware notch. It stays invisible until there is something to show, grows into a compact "live activity" while music plays or a timer runs, and opens into a small control panel when you hover over it.

<p align="center">
  <img src="docs/screenshots/expanded-media.png" width="600" alt="Open island with the media player">
</p>

### The open island

| Notifications | Per-app volume |
| --- | --- |
| <img src="docs/screenshots/expanded-notifications.png" width="400" alt="Notifications tab"> | <img src="docs/screenshots/expanded-mixer.png" width="400" alt="Mixer tab"> |
| **Calendar** | **Timer** |
| <img src="docs/screenshots/expanded-calendar.png" width="400" alt="Calendar tab"> | <img src="docs/screenshots/expanded-timer.png" width="400" alt="Timer tab"> |
| **Settings** | **Timer presets** |
| <img src="docs/screenshots/expanded-settings.png" width="400" alt="Settings tab"> | <img src="docs/screenshots/expanded-timer-idle.png" width="400" alt="Timer presets"> |

### Live activities around the notch

| | |
| --- | --- |
| Music playing | <img src="docs/screenshots/compact-media.png" width="460" alt="Compact media activity"> |
| New message | <img src="docs/screenshots/compact-notification.png" width="460" alt="Compact notification"> |
| Meeting soon | <img src="docs/screenshots/compact-event.png" width="460" alt="Compact calendar reminder"> |
| Timer running | <img src="docs/screenshots/compact-timer.png" width="460" alt="Compact timer"> |
| Charger plugged in | <img src="docs/screenshots/compact-charging.png" width="460" alt="Compact charging banner"> |

## Features

- **Hover to expand.** The island springs open when the pointer reaches the notch and closes when it leaves. While collapsed it ignores the mouse, so the menu bar under it keeps working.
- **Now playing.** Track, artist, artwork, a progress bar you can click or drag to seek, and play/pause/next/previous for **Apple Music** and **Spotify**.
- **Live activities.** Album art and an animated equalizer around the notch while music plays, a countdown while a timer runs or a meeting is about to start, and a short "charging" banner when you plug in.
- **Notifications.** New Messages, Mail, Calendar (and any other app's) banners appear around the notch. Hover to read the whole message in the Notifications tab, click to open it. Needs the Accessibility permission.
- **Per-app volume.** A mixer tab lists every app that is playing sound, with its own 0–150% slider and mute. macOS has no built-in way to do this. Eave uses Core Audio process taps (macOS 14.2+), and only for apps whose volume you changed.
- **Calendar.** Today's and tomorrow's events with a one-click **Join** button for Zoom, Meet, Teams and Webex links. Ten minutes before an event, the island shows a countdown around the notch.
- **Timer.** 1/5/10/25 minute presets, pause/resume, +1 min, and a sound when time is up.
- **Battery.** Level and charging state in the panel header.
- **Launch at login.** On by default, and a switch in the Settings tab (gear icon) turns it off.
- **Light on resources.** About 23 MB of memory and well under 1% CPU at idle. Polling runs only while the matching tab is on screen; otherwise Eave waits for system events, and the equalizer animation runs in Core Animation.
- Runs as a menu bar accessory (no Dock icon), on every Space and next to full-screen apps.

## Requirements

- macOS 14.2 Sonoma or later
- A MacBook with a notch (on other displays it draws a notch-sized pill at the top center)

## Install

1. Download `Eave-<version>.dmg` from the [Releases](https://github.com/mutiyim/Eave/releases) page.
2. Open it and drag **Eave** into **Applications**.
3. Open Eave from Applications. Eave is free and not notarized by Apple, so the first time macOS says it can't check the app:
   - Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to the Eave message, then confirm.
   - You only do this once.

Eave starts at login from then on. You can turn that off in its Settings tab.

To update, replace the app in Applications with the new version. Releases are not signed with a paid Apple developer certificate, so macOS may ask for Eave's permissions again after an update.

## Using Eave

- **Move the pointer to the notch** and the island opens. Move away and it closes.
- The icons left of the notch are **Now playing**, **Notifications**, **Calendar** and **Timer**. Right of the notch are the **Mixer** (per-app volume), **Settings** and the battery.
- While something is going on (music, a new message, a meeting soon, a running timer, plugging in the charger) the island shows it on both sides of the notch without opening.
- Seek by clicking or dragging the progress bar. In the mixer, double-click a percentage to reset it to 100%.
- To quit, use **Quit Eave** in the Settings tab or the drop icon in the menu bar.

## Permissions and privacy

Each permission is asked for only when you first use the feature that needs it. Everything works without the others.

| Feature | Permission | Why |
| --- | --- | --- |
| Now playing | Automation (Music, Spotify) | Read the current track and control playback |
| Notifications | Accessibility | Read the banners that Notification Center shows |
| Per-app volume | System Audio Recording | Route an app's audio to change its volume. Nothing is recorded or saved |
| Calendar | Calendars | Show upcoming events |

Eave has no account, no analytics and no server. One thing leaves your Mac: when a player doesn't provide a track's cover, Eave looks it up in Apple's public iTunes catalog by sending the artist, title and album over HTTPS.

Eave keeps a small diagnostics log at `~/Library/Logs/Eave/eave.log` with window counts and app identifiers, never message text or track names.

## Troubleshooting

**A permission keeps turning itself off.** macOS ties each permission to the app's signature. After an update, or if you built Eave yourself before, an old entry with a different signature can stay behind: the switch turns back off and Eave keeps asking. Quit Eave, clear its old entries, then open Eave and grant the permission once:

```bash
tccutil reset Accessibility io.github.mutiyim.eave
```

Use `All` instead of `Accessibility` to reset every Eave permission. If Eave is still listed in **System Settings → Privacy & Security → Accessibility**, select it and remove it with **−** first.

**Notifications don't appear.** Check that the Accessibility switch for Eave is on, then use **Save Notification Debug Dump** in the menu bar menu (see [How it works](#how-it-works)).

## Build from source

You need Xcode 15 or later.

```bash
git clone https://github.com/mutiyim/Eave.git
```

```bash
cd Eave && ./scripts/build.sh --run
```

This builds a release binary with Swift Package Manager, wraps it in `build/Eave.app` and launches it. If `/Applications/Eave.app` exists, it is replaced and launched instead. Use `--debug` for a debug build. You can also open `Package.swift` in Xcode to work on the code.

The script signs with your Apple Development certificate when you have one, otherwise ad hoc. macOS ties permissions to the signature, so with an ad-hoc signature it may ask for them again after every rebuild. To package a release, run `./scripts/package.sh`, which writes `dist/Eave-<version>.dmg`.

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
| Borderless, non-activating `NSPanel` pinned to the notch; mouse monitors for hover | `NotchWindowController.swift` |
| Notch geometry from `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea/RightArea` | `NotchWindowController.swift` |
| Animatable island outline (top "ears" plus rounded bottom) | `NotchShape.swift` |
| State and which live activity wins (charging or timer done, then notification, timer, meeting, music) | `NotchViewModel.swift` |
| Now playing over AppleScript, refreshed on player notifications (polled only while the player is on screen) | `Services/MediaService.swift` |
| Missing covers from the iTunes catalog: song search, album search, then the artist's album list | `Services/ArtworkSearch.swift` |
| Battery through IOKit power-source notifications | `Services/BatteryService.swift` |
| Countdown based on an end date, so it stays accurate | `Services/TimerService.swift` |
| Notification banners read through the Accessibility API | `Services/NotificationService.swift` |
| Calendar events through EventKit | `Services/CalendarService.swift` |
| Per-app volume: process tap + private aggregate device + real-time gain | `Services/Mixer/AppVolumeTap.swift` |
| Launch at login through Login Items (`SMAppService`) | `Services/LaunchAtLoginService.swift` |

Recent macOS versions block the private MediaRemote framework for third-party apps, so Eave asks the players directly. Scripts only run while a player is already open, so Eave never launches one by itself.

macOS has no public API for reading other apps' notifications. Eave watches the banners that Notification Center puts on screen and reads their text through the Accessibility API. A macOS update can change that layout. If notifications stop showing up, use **Save Notification Debug Dump** in the menu bar menu. It writes the banner tree to `~/Library/Logs/Eave/notification-tree.txt`.

## Acknowledgements

The idea comes from Apple's Dynamic Island and open-source notch apps such as [Atoll](https://github.com/Ebullioscopic/Atoll) and [boring.notch](https://github.com/TheBoredTeam/boring.notch). Eave shares no code with them.

## License

[MIT](LICENSE)
