# Brim — your MacBook's notch, put to work

[![CI](https://github.com/monsefknk/Brim/actions/workflows/ci.yml/badge.svg)](https://github.com/monsefknk/Brim/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![macOS 14](https://img.shields.io/badge/macOS-14%2B-000?logo=apple)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

Brim turns the notch into a small workspace. Hover over it and it opens into a focus timer and a file
shelf. While it's closed, short "peeks" appear beside it, and a thin line traces the notch's edge as
your focus session runs.

<p align="center"><img src="screenshots/open.gif" width="600" alt="The notch opening into the focus timer"></p>

| Closed: the timer peeks out, progress traced along the edge | Closed: plugging in the charger |
|---|---|
| ![](screenshots/closed-timer.png) | ![](screenshots/closed-charging.png) |

<p align="center"><img src="screenshots/open-shelf.png" width="600" alt="The shelf holding five files"></p>

## Features

- **Focus timer**: 25-minute sessions, short breaks, and a long break after every fourth session. The
  remaining time peeks out beside the notch, and the progress line fills along its edge. It keeps
  counting across relaunches.
- **Shelf**: drop files on the notch to park them, then drag them out into any app. Open, Show in
  Finder and Remove are in the right-click menu. Files that no longer exist are forgotten.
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
- **Peeks** start their clock only when shown. A charging peek hidden behind "Focus done" still gets
  its full three seconds afterwards.

All of this logic is in `BrimKit`, as pure value types with injected time. **22 tests**:

```bash
cd BrimKit && swift test
```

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
