# Privacy

*Last changed: 29 December 2026, for Brim 1.6.*

Brim has no account, no ads, no analytics and no server of its own. Its author never receives anything
about you or your Mac.

## What stays on your Mac

| What | Why | Kept? |
|---|---|---|
| Notes, the list of files on the Shelf, picked colours, the timer, settings | So they're there next time | In Brim's preferences on your Mac, until you remove them |
| Copies of pictures you drop from Photos or a web page, which arrive without a file of their own | So they can wait on the Shelf | In `~/Library/Application Support/Brim`, until they leave the Shelf and go to the Trash (or, if only sent with AirDrop, until Brim next starts) |
| Calendar events (only if you allow it) | Next up and meeting reminders | No |
| Camera picture (only if you allow it, while Mirror is open) | The mirror | No, never recorded |
| What Music, Spotify or YouTube Music is playing (only if you allow it) | The player | No |
| Addresses of open browser tabs (only if you choose YouTube Music as the source and allow it) | To find the YouTube Music tab. The others are passed over | No |
| Up to 20 texts you copied (only if you switch on the clipboard history). What an app marks as private, as password managers do, is skipped; an app that doesn't mark it can't be told apart | To copy them again | No: only in memory, until Brim quits or you switch it off |
| The list of apps in your Dock, and the ones you add | The row of apps on Home | Only the row, in Brim's preferences |
| Screenshots and colours you take from Tools | They go to your clipboard. Brim doesn't look at the screenshots | Only the colours |
| Names, sizes and origin marks of files in Downloads (only if you switch on AirDrop or Download finished) | Their animations. The files are never opened | No |
| Names and battery levels of Bluetooth headphones, names and free space of drives, charging, when the Mac was locked | Their animations | No |

## What leaves your Mac

Lyrics and cover lookup are off for new users. If you used Brim before 1.4, they stay as you had them.

Brim contacts these services directly. Like any website, each of them sees your IP address and handles it
under its own privacy policy.

| Service | What it's sent | When | Turn it off |
|---|---|---|---|
| GitHub (`api.github.com`) | A request for Brim's newest version | About once a day, and when you ask | Settings › About |
| LRCLIB (`lrclib.net`) | The song's title, artist, album and length | When a song plays and lyrics are on | Settings › Music |
| Apple (`itunes.apple.com`) | The song's title and artist | When the player has no cover and cover lookup is on | Settings › Music |
| Your player's image server (Spotify's or YouTube's, for example) | A request for the cover the player points to | When a song with such a cover plays | Quit the player |

If you install an update from inside Brim, it's downloaded from GitHub. AirDrop is done by macOS, and
meeting links open in your browser.

## Removing everything

Quit Brim, delete the app, then run this in Terminal:

```bash
defaults delete dev.portfolio.brim; rm -rf ~/Library/"Application Support"/Brim
```

Permissions can be taken back in System Settings › Privacy & Security.

## Questions and changes

Open an [issue](https://github.com/monsefknk/Brim/issues) (issues are public, so leave out anything
private). Changes to this page show in its history on GitHub.
