<p align="center"><img src="screenshots/icon.png" width="128" alt="Brim icon"></p>

# Brim — your MacBook's notch, put to work

[![CI](https://github.com/monsefknk/Brim/actions/workflows/ci.yml/badge.svg)](https://github.com/monsefknk/Brim/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![macOS 14](https://img.shields.io/badge/macOS-14%2B-000?logo=apple)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

Brim turns the notch into a small workspace. Hover over it and it opens onto a **music player**: the
song's cover on a spinning record (or as a plain cover, if you prefer), with play, skip and a
progress bar you can drag, for Apple Music, Spotify or YouTube Music. Beside it are a focus timer, a file
shelf, your next meetings, a notepad and a small camera mirror, with your battery level always in view. While it's closed, short "peeks" appear beside it, and a thin
line traces the notch's edge as your focus session runs. On a Force Touch trackpad you feel a soft tick
as it opens; swipe up with two fingers to put it away.

| The player, with the cover on a spinning record | Or as a still album cover |
|---|---|
| ![](screenshots/open-player.png) | ![](screenshots/open-player-cover.png) |

| Closed, while music plays: the cover on the left, a level meter on the right | |
|---|---|
| ![](screenshots/closed-music.png) | |

| Settings: General | Settings: Music |
|---|---|
| ![](screenshots/settings-general.png) | ![](screenshots/settings-music.png) |

<sub>The cover in these pictures is drawn in code for the demo; it isn't a real album.</sub>

<p align="center"><img src="screenshots/open.gif" width="600" alt="The notch opening into the focus timer"></p>

| Closed: the timer peeks out, progress traced along the edge | Closed: plugging in the charger |
|---|---|
| ![](screenshots/closed-timer.png) | ![](screenshots/closed-charging.png) |

| Next up: meetings with a Join button | Notes |
|---|---|
| ![](screenshots/open-next.png) | ![](screenshots/open-notes.png) |
| **Tools**: keep awake, colour picker, screenshot | |
| ![](screenshots/open-tools.png) | |
| **Mirror** (placeholder image, not a camera frame) | **Battery** beside the notch when nothing else is |
| ![](screenshots/open-mirror.png) | ![](screenshots/closed-battery.png) |

<p align="center"><img src="screenshots/open-shelf.png" width="600" alt="The shelf holding five files"></p>

## Features

- **Music player**, the first screen when the notch opens. Pick the source in **Settings › Music**:
  - **Automatic**: whichever of Apple Music or Spotify is playing.
  - **Apple Music** or **Spotify** only.
  - **YouTube Music** in Chrome, Safari, Arc, Brave or Edge. It reads the page's Media Session and
    `<video>` element, so it needs the browser's **Allow JavaScript from Apple Events** setting turned
    on once (Brim tells you where to find it).

  Under **Artwork**, choose a **Spinning Vinyl** (the cover becomes the record's label,
  turning at 33⅓ rpm, with a tonearm that lowers while it plays) or a still **Album Cover**. Either way
  the player picks up a glow from the cover's colours. Drag the progress bar to seek. Click the cover to
  open the player app. **Open the notch on the player** can be turned off if you'd rather the notch remember
  your last tab. With **What's playing** beside the closed notch (Settings › General), a tiny cover and level meter sit beside the
  closed notch while Music or Spotify plays (they update from the players' own change notifications,
  so nothing is polled).
- **Lyrics**: the line being sung sits under the artist, in the cover's colour. Timed lyrics come
  from [LRCLIB](https://lrclib.net), a free, open lyrics database; Brim sends it only the song's title,
  artist, album and length. If that exact song isn't there, it searches by title and artist and takes a
  version only if its length matches. Turn it off in Settings › Music.
- **Slim volume and brightness bar** beside the closed notch whenever either changes. Volume comes
  from Core Audio change events, brightness from the built-in display's registry entry, which announces
  every change (Apple silicon Macs). The light sensor's slow drift, dimming and wake-ups stay quiet.
  (macOS's own grey box still appears too: only private hacks can hide it.)
- **Headphones**: when AirPods or other Bluetooth headphones become the output, a pop-up shows them,
  then their battery (left, right and case for AirPods).

  <img src="screenshots/closed-volume.png" width="640" alt="A slim volume bar beside the notch">
  <img src="screenshots/closed-airpods.png" width="640" alt="AirPods connected, with battery levels">
- **AirDrop from the Shelf**: one button sends everything on it; right-click a file to send just that.
  Files let go over the closed notch, before it has opened, land on the Shelf too.
- **Welcome**: a short tour on first launch, with the permissions explained before macOS asks.
  It's under Settings › About later.

  <img src="screenshots/welcome-1.png" width="420" alt="Welcome to Brim"> <img src="screenshots/welcome-3.png" width="420" alt="Permissions, explained">
- **Updates from GitHub**: Brim checks this repo's latest release once a day and offers it in a
  pop-up and in Settings › About. It installs the new version only if it's signed by the same
  developer as the copy you're running, then restarts itself. The new copy is checked in place before
  the old one goes, and the old one comes back if the swap fails.
- **A calm layout**: icon tabs (names on hover), the player on its own with nothing beside it, and a
  side column on the other tabs that holds only the week, what's playing and what's next.
- **Focus timer**: 25-minute sessions, short breaks, and a long break after every fourth session. The
  remaining time peeks out beside the notch, and the progress line fills along its edge. It keeps
  counting across relaunches.
- **Shelf**: drop files on the notch to park them, then drag them out into any app. The right-click
  menu has Open, Show in Finder, AirDrop, Copy Path and Remove. Files that no longer exist are
  forgotten; files on a disk that's only disconnected stay.
- **Next up** (optional, asks for Calendar access): what's on now and next, with a **Join** button when
  the event has a Zoom, Meet, Teams, Webex or FaceTime link. A reminder peeks out 10, 5 and 1 minutes
  before.
- **Notes**: a scratchpad in the notch, saved as you type.
- **Glance column**: beside every tab but the player, on the right. It has this week with today marked,
  what's playing as one line (tap it for the player), and your next meeting. Brim asks a player over
  AppleScript only if it's already running, so it never launches one, and macOS asks once for permission.
- **Tools**: live **CPU and memory** bars (from Mach host statistics, no permission needed), and Keep Awake for 30 min, 1 h, 2 h or until you turn it off, using a public power assertion.
  **Pick Colour** uses the system loupe and copies the hex code, and keeps the last six picks; click one
  to copy it again, or right-click for RGB. **Screenshot** copies an area to the clipboard.
- **Mirror**: a small, mirrored camera preview for checking yourself before a call. The camera runs
  only while the Mirror tab is on screen, and stops the moment the notch closes or you switch tabs.
- **Battery**: the percentage sits beside the notch when nothing else is showing, and in the open
  header with time left ("4:23 left", "Full in 0:40", or "On hold" while macOS holds the charge for
  Optimized Battery Charging or a charge limit; hover for the explanation).
  Low-battery warnings come at 20, 10 and 5 percent, once each per discharge; plugging in re-arms them.
- **Gestures and feel**: hover to open, with a trackpad tick. Two-finger swipe **up** closes it, and it
  stays closed while your pointer rests there. Swipe **down** on the notch opens it at once, and
  **left** or **right** turns to the next or previous tab.
- **⌃⌥B** opens or closes it from the keyboard. Carbon hot keys need no Accessibility permission.
- **Settings window**: the menu bar icon has just two items, **Settings…** (⌘,) and **Quit Brim**.
  Settings has General (login, trackpad feedback, what shows beside the notch, calendar, shortcuts,
  shelf), Music (source, and the artwork style with a live preview of each) and Focus (session length).
- **Peeks**: charger connected or removed, session finished, files added. A priority queue decides
  which one shows.
- Works on Macs **without** a notch too: it draws a menu-bar-height pill at the top centre.
- An agent app with a menu bar item and no Dock icon.

## How it works

- **Finding the notch** uses public APIs only: `NSScreen.safeAreaInsets.top` gives the height, and the
  gap between `auxiliaryTopLeftArea` and `auxiliaryTopRightArea` gives the width. On a 14″ MacBook Pro
  that's 179 × 32 pt, and that exact screen is a test case.
- **Clicks pass through.** The panel sits one level above the menu bar and is as big as the open
  state, but it sets `ignoresMouseEvents` unless the pointer is in the hot zone. That zone is the notch
  plus an 8 pt margin while closed, and the whole panel while open. Mouse-move monitors drive this, and
  watching the mouse needs no Accessibility permission.
- **Hover intent** is a small state machine. Opening waits 0.18 s, so sweeping across the menu bar
  doesn't flash it open. Closing waits 0.45 s, so slipping off the edge doesn't snap it shut. A file
  drag opens it at once and keeps it open until you drop.
- **The shape** is one outline: a flare into the screen edge, straight sides, and rounded bottom
  corners. The same outline draws the panel, and `trace(fraction)` gives the progress line by arc
  length. The tests check that length against the exact geometry.
- **CPU load** is the busy share of the ticks between two samples. The counters are cumulative, so a
  single sample would only give the average since boot. **Memory** is counted the way Activity
  Monitor's "Memory Used" is: app memory, wired and compressed.
- **The record** keeps its angle when the music pauses. A small `SpinClock` banks the angle reached
  so far and only runs while playing, so it never jumps back when it starts again. The spin is drawn
  with a `TimelineView` that's paused unless the notch is open and music is playing.
- **Covers** are fetched once per song. Music hands over the image itself over AppleScript; Spotify
  and YouTube Music give an address. Apple Music streams have no cover over AppleScript, so then Brim
  looks the song up in Apple's public iTunes Search catalogue (artist and title only) and picks the
  exact match.
- **A paused song stays.** Music can report a paused stream as stopped; while the player is still
  open, Brim keeps the last song on screen, paused, instead of emptying the player. The glow colour is the cover's average, drawn into a 1×1 bitmap and
  made brighter.
- **Now Playing** parses one tab-separated line per player. Spotify reports milliseconds and Music
  seconds, and AppleScript writes numbers with the user's decimal comma. All of that is tested.
- **Swipes** are read from scroll events, once per gesture. Momentum is ignored, and "natural
  scrolling" is undone with `isDirectionInvertedFromDevice`, so "up" always means your fingers moved
  up. Mouse wheels work too.
- **Meeting reminders** fire at the latest mark that's due. A Mac waking at T-3 gets one "5 min"
  reminder, not a backlog of stale ones.
- **Peeks** start their clock only when shown. A charging peek hidden behind "Focus done" still gets
  its full three seconds afterwards.

All of this logic is in `BrimKit`, as pure value types with injected time. **73 tests**:

```bash
cd BrimKit && swift test
```

## Light on the Mac

Closed and idle, with `top`, `ps` and `footprint`, while the Mac was in use. The first two columns are
from the work that made version 1.0 light; 1.2 was measured on a MacBook Air (M2) over 50 seconds, soon
after launch:

| | Before | After | 1.2 |
|---|---|---|---|
| CPU | ~3.3% | ~0.05% | ~0.2% |
| Wake-ups | ~60 / s | ~0.1 / s | ~0.1 / s |
| Memory | 34 MB | 24 MB | 22 MB |

Memory grows with use, as covers and the camera are loaded: about 60 MB after half an hour in 1.1.

What changed:
- **No global mouse watching while closed.** A small window over the notch notices the pointer or a
  file drag arriving. Only then does Brim follow the mouse, until it closes again.
- **An adaptive clock.** Brim ticks every 0.5 s while open or fading a message, every 1 s for a
  running timer, and every 5 s otherwise. Timer tolerance lets macOS batch the wake-ups.
- **Events instead of polling.** Battery changes come from an IOKit run-loop source and track changes
  from Music and Spotify notifications, volume from Core Audio, and brightness from the display's
  registry entry. CPU and memory are sampled only while the notch is open.
- **No redundant redraws or writes.** Observable values are set only when they change, the timer is
  saved only when its state changes, and window-server calls happen only on a real change.

## Inspiration

This idea comes from [boring.notch](https://github.com/TheBoredTeam/boring.notch). I studied how it
finds the notch and sets up its window, then designed and wrote Brim from scratch with different
features. Brim uses no private APIs, and none of boring.notch's code (which is GPL-3.0).

## Build

```bash
brew install xcodegen && xcodegen generate && open Brim.xcodeproj
```

`-snapshot <folder>` renders the README images and exits.

MIT licensed.
