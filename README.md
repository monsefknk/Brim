<p align="center"><img src="screenshots/icon.png" width="128" alt="Brim icon"></p>

# Brim — your MacBook's notch, put to work

[![CI](https://github.com/monsefknk/Brim/actions/workflows/ci.yml/badge.svg)](https://github.com/monsefknk/Brim/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![macOS 14](https://img.shields.io/badge/macOS-14%2B-000?logo=apple)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

Brim turns the notch into a small workspace. Hover over it and it opens onto **Home**: what's
playing, today and what's next, the volume, and the apps you open most. A bar of tabs floats below it, for a
music player with the cover on a spinning record (Apple Music, Spotify or YouTube Music), a focus timer, a file
shelf, your next meetings, a notepad, a clipboard history and a small camera mirror.
While it's closed it stays empty: nothing is on screen until you go to it. If you'd rather have what's
playing, volume, reminders and a running timer beside it, that's one switch in Settings. On a Force
Touch trackpad you feel a soft tick as it opens; swipe up with two fingers to put it away.

| Home | Clipboard history |
|---|---|
| ![](screenshots/open-home.png) | ![](screenshots/open-clipboard.png) |

| The player, with the cover on a spinning record | Or as a still album cover |
|---|---|
| ![](screenshots/open-player.png) | ![](screenshots/open-player-cover.png) |

| With "Show things beside the closed notch" on: music | And a running focus timer |
|---|---|
| ![](screenshots/closed-music.png) | ![](screenshots/closed-timer.png) |

| Settings: Tabs | Settings: Animations |
|---|---|
| ![](screenshots/settings-tabs.png) | ![](screenshots/settings-animations.png) |

<sub>The cover in these pictures is drawn in code for the demo; it isn't a real album.</sub>

<p align="center"><img src="screenshots/open.gif" width="600" alt="The notch opening into the focus timer"></p>

| Next up: meetings with a Join button | Notes |
|---|---|
| ![](screenshots/open-next.png) | ![](screenshots/open-notes.png) |
| **Tools**: keep awake, colour picker, screenshot | |
| ![](screenshots/open-tools.png) | |
| **Mirror** (placeholder image, not a camera frame) | |
| ![](screenshots/open-mirror.png) | |

<p align="center"><img src="screenshots/open-shelf.png" width="600" alt="The shelf holding five files"></p>

## Features

- **Empty until you want it**: the closed notch shows nothing, apart from the short animations below. **Show things beside the closed notch**
  (Settings › General) turns on what's marked *beside the notch* below, plus the running timer, meeting
  reminders and short messages.
- **Your colour**: the same accent as macOS, one of seven that suit a black notch, or any other. Colours
  too dark to see on black are lightened just enough.
- **Home**, the first screen when the notch opens: play and skip, the date with your next meeting, a volume
  slider to drag, and up to ten apps. They start as the first eight in your Dock; change them,
  add, remove or reorder them in **Settings › Home**, or right-click one in the notch. **Always open on Home** (there too) can be turned off if you'd rather
  the notch remember your last tab.
- **Clipboard** (off until you switch it on): the last 20 texts you copied, one click from being copied
  again. They're only in memory, so quitting Brim or hiding the tab forgets them, and what password
  managers mark as private is skipped.
- **Music player**. Pick the source in **Settings › Music**:
  - **Automatic**: whichever of Apple Music or Spotify is playing.
  - **Apple Music** or **Spotify** only.
  - **YouTube Music** in Chrome, Safari, Arc, Brave or Edge. It reads the page's Media Session and
    `<video>` element, so it needs the browser's **Allow JavaScript from Apple Events** setting turned
    on once (Brim tells you where to find it).

  Under **Artwork**, choose a **Spinning Vinyl** (the cover becomes the record's label,
  turning at 33⅓ rpm, with a tonearm that lowers while it plays) or a still **Album Cover**. Drag the progress bar to seek. Click the cover to
  open the player app. *Beside the notch*, a tiny cover and level meter show while Music or Spotify plays (they update from the players' own change notifications,
  so nothing is polled).
- **Lyrics**: the line being sung sits under the artist. Timed lyrics come
  from [LRCLIB](https://lrclib.net), a free, open lyrics database; Brim sends it only the song's title,
  artist, album and length. If that exact song isn't there, it searches by title and artist and takes a
  version only if its length matches. Off until you switch it on, in the welcome tour or Settings › Music.
- **Slim volume and brightness bar** *beside the notch* whenever either changes. Volume comes
  from Core Audio change events, brightness from the built-in display's registry entry, which announces
  every change (Apple silicon Macs). The light sensor's slow drift, dimming and wake-ups stay quiet.
  (macOS's own grey box still appears too: only private hacks can hide it.)

  <img src="screenshots/closed-volume.png" width="640" alt="A slim volume bar beside the notch">
- **AirPods connecting**: the notch drops open for a few seconds. The buds swing in, and a ring around
  each fills to its battery level, with the case beside them. Other headphones get one ring. It has its
  own switch in Settings › Animations, and a button to play it.

  <img src="screenshots/airpods.gif" width="420" alt="AirPods connecting: the buds swing in and their battery rings fill">
- **Charger in and out**: a plug flies in, hits the battery, and the battery fills up to its level like a
  glass, with the time until it's full. Unplugging pulls the cable away again. It has its own switch too.

  <img src="screenshots/charger.gif" width="420" alt="Plugging in: a plug hits the battery, which fills up">
- **Eight more animations** in the same style, each with its own switch: a session ending (with the bell), a
  meeting five minutes away and again when it starts, a drive or card going in and how full it is, the
  battery at 20 and 10 percent, the battery done charging, unlocking the Mac, an AirDrop coming in or
  going out from the Shelf, and a browser download that's finished. The last two are off until you switch
  them on, because macOS then asks whether Brim may see your Downloads folder.

  <img src="screenshots/animations.gif" width="840" alt="Eight animations: a bell swings, a calendar flips to the meeting's time, a drive slides in, an AirDropped photo lands, a battery runs low, another fills up, a padlock opens, and a download drops into a tray">
- **Two spots for dragged files**: drag files to the notch and it opens with **Shelf** (keep them) and
  **AirDrop** (choose who gets them, right away). Files come in at the middle, so the middle belongs to
  the Shelf and AirDrop takes a clear move to the right. Files let go before the notch has opened land on
  the Shelf. Pictures from Photos or a web page work too: Brim keeps a copy, which goes to the Trash
  when you take it off the Shelf. From there one button sends everything; right-click a file to send just that.

  <img src="screenshots/drop-spots.png" width="700" alt="Dragging a file to the notch: a Shelf spot, and an AirDrop spot lit up on the right">
- **Welcome**: a short tour on first launch, with the permissions explained before macOS asks.
  It's under Settings › About later.

  <img src="screenshots/welcome-1.png" width="420" alt="Welcome to Brim"> <img src="screenshots/welcome-3.png" width="420" alt="Permissions, explained">
- **Updates from GitHub**: Brim checks this repo's latest release once a day and offers it in a
  pop-up and in Settings › About. It installs the new version only if it's signed by the same
  developer as the copy you're running, then restarts itself. The new copy is checked in place before
  the old one goes, and the old one comes back if the swap fails. The daily check can be switched off.
- **A calm layout**: the tabs float in a bar below the notch, with the chosen one's name beside its icon. Home, Music, Shelf,
  Notes, Clipboard and Mirror have the whole width to themselves. Tabs glide in from the side they're on, and nothing in the panel is ever drawn
  outside it while it opens. With Reduce Motion on, they fade instead.
- **Focus timer**: 25-minute sessions, short breaks, and a long break after every fourth session. The
  remaining time and a progress line along the edge show *beside the notch*. It keeps counting across
  relaunches. Breaks can start by themselves; the next session always waits for you.
- **Shelf**: files parked on the notch, with previews, to drag out into any app. The right-click
  menu has Open, Show in Finder, AirDrop, Copy Path and Remove. Files that no longer exist are
  forgotten; files on a disk that's only disconnected stay.
- **Next up** (optional, asks for Calendar access): what's on now and next, with a **Join** button when
  the event has a Zoom, Meet, Teams, Webex or FaceTime link. A reminder peeks out *beside the notch* 10,
  5 and 1 minutes before.
- **Notes**: a scratchpad in the notch, saved as you type. Long notes scroll, and Clear can be undone.
- **Glance column**: beside Focus, Next up and Tools. It has this week with today marked and one line
  below it: a meeting that starts within 15 minutes, or else what's playing. Click it to go there. Brim asks a player over
  AppleScript only if it's already running, so it never launches one, and macOS asks once for permission.
- **Tools**: live **CPU and memory** bars (from Mach host statistics, no permission needed), and Keep Awake for 30 min, 1 h, 2 h or until you turn it off, using a public power assertion.
  **Pick Colour** uses the system loupe and copies the hex code, and keeps the last six picks; click one
  to copy it again, or right-click for RGB. **Screenshot** copies an area to the clipboard.
- **Mirror**: a small, mirrored camera preview for checking yourself before a call. The camera runs
  only while the Mirror tab is on screen, and stops the moment the notch closes or you switch tabs.
- **Battery**: beside the notch while it's open; hover over it for the time left, or why macOS is holding the
  charge (Optimized Battery Charging or a charge limit).
- **Gestures and feel**: hover to open, with a trackpad tick. Two-finger swipe **up** closes it, and it
  stays closed while your pointer rests there. Swipe **down** on the notch opens it at once, and
  **left** or **right** turns to the next or previous tab.
- **⌃⌥B** opens or closes it from the keyboard. Then **←** and **→** change tabs, **1** to **9** pick one,
  **Space** plays or pauses (or starts the timer, on Focus) and **Esc** closes. Closing gives the
  keyboard back to the app you were in. Carbon hot keys need no Accessibility permission.
- **Settings window**: the menu bar icon has just two items, **Settings…** (⌘,) and **Quit Brim**.
  ⌘Q in Settings only closes that window.
  Settings has General (login, trackpad feedback, clipboard history, colour, what shows beside the notch, calendar, shortcuts,
  shelf), Home (its apps), Tabs (which of the nine the notch shows; swiping skips the others), Animations (a switch and a Play button for each), Music (source, and the artwork style with a
  live preview of each) and Focus (session length).
- **Peeks** *beside the notch*: session finished, files added, meetings. A priority queue decides which
  one shows.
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
  can look the song up in Apple's public iTunes Search catalogue (artist and title only) and pick the
  exact match, if you switch that on.
- **A paused song stays.** Music can report a paused stream as stopped; while the player is still
  open, Brim keeps the last song on screen, paused, instead of emptying the player. The glow colour is the cover's average, drawn into a 1×1 bitmap and
  made brighter.
- **Now Playing** parses one tab-separated line per player. Spotify reports milliseconds and Music
  seconds, and AppleScript writes numbers with the user's decimal comma. All of that is tested.
- **Headphones** are noticed by Core Audio's device list, and their levels come from `system_profiler`,
  which is asked again every half second until they're all in. The animation is a function of time, so
  any frame can be drawn on its own; that's how the picture above was made.
- **One animation at a time**: headphones and the charger answer something a hand just did, so they show
  at once. The others wait for their turn, for the open notch to close, or for the Mac to be unlocked,
  and are dropped when they're old news. Drives come from `NSWorkspace` and Disk Arbitration, without
  looking at the files on them; disk images and network folders don't count. Locking and unlocking are
  two system notifications Apple doesn't document.
- **AirDrop and downloads** are told apart by the mark macOS puts on every file from elsewhere: it names
  the app that brought it and when. So renaming, moving or unzipping a file isn't taken for a new one.
  Brim reads names, sizes and that mark, and never opens the files.
- **Swipes** are read from scroll events, once per gesture. Momentum is ignored, and "natural
  scrolling" is undone with `isDirectionInvertedFromDevice`, so "up" always means your fingers moved
  up. Mouse wheels work too.
- **Meeting reminders** fire at the latest mark that's due. A Mac waking at T-3 gets one "5 min"
  reminder, not a backlog of stale ones.
- **Peeks** start their clock only when shown. A message hidden behind "Focus done" still gets its full
  three seconds afterwards.

All of this logic is in `BrimKit`, as pure value types with injected time. **119 tests**:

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
In 1.5 the notes no longer add to it each time they're shown (`BRIM_BENCH=soak` opens the notch 96 times and
logs the memory as it goes).

What changed:
- **No global mouse watching while closed.** A small window over the notch notices the pointer or a
  file drag arriving. Only then does Brim follow the mouse, until it closes again.
- **A clock that sleeps.** Brim ticks every 0.5 s while open. Closed, with nothing on screen, it works out
  when something is next due (the timer's end, a reminder) and sleeps until then, a minute at most. A
  test runs a whole focus session with a meeting in it on fewer than 35 wake-ups.
- **Previews made elsewhere.** The Shelf asks Quick Look for its pictures in the background and keeps
  them. Looking icons up while drawing used to hold the notch up for 90 ms.
- **Events instead of polling.** The one exception is the clipboard history: macOS doesn't announce copies, so while
  it's on, Brim looks at one number about once a second. Battery changes come from an IOKit run-loop source and track changes
  from Music and Spotify notifications, volume from Core Audio, and brightness from the display's
  registry entry. CPU and memory are sampled only while Tools is on screen.
- **Measured, not guessed.** `BRIM_BENCH=1` runs the notch through everything and logs processor time,
  wake-ups and late frames for each part.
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

## Legal

- [MIT License](LICENSE): free to use, change and share, without any warranty.
- [Privacy](PRIVACY.md): no account, no analytics. What stays on your Mac, what leaves it, and how to turn
  that off. Lyrics and cover lookup send song titles out, so they're off until you switch them on.
- [Notices](NOTICE.md): the services Brim can use, and trademarks. Brim isn't affiliated with Apple or any
  other company it names.
