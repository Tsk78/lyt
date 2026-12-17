<p align="center"><img src="docs/icon.png" alt="" width="128"></p>

<h1 align="center">Lyt</h1>

<p align="center">
  <b>Your Mac, lit by the music you're playing.</b><br>
  The edges of the screen glow in the album's colours and pulse with the beat, and the lyrics play along word by word.
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111?logo=apple&logoColor=white">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-2ea44f">
</p>

<p align="center">
  <img src="docs/hero.jpg" alt="Lyt: the edges of a Mac screen glowing in the colours of the album that's playing" width="900">
</p>

---

Lyt lives in the menu bar and follows **Spotify** or **Apple Music**. It needs no account, no microphone and no cloud
service: the beat comes from the sound your Mac is already playing, and nothing is recorded or saved. The one
exception you can choose: sign in to Spotify to see your queue on the turntable's shelf.

## Features

### The light
A soft glow around the whole screen, above every app, in two colours taken from the album cover (or your own).
It breathes with the beat, steps around the notch, and rests when the music stops. Thickness, spread, colours,
animation and which displays it lights are all yours to set, and one switch turns it off.

### Now playing
A window where the cover fills the frame and slowly drifts, with the title over it and controls that actually drive
the player: back 15 s, previous, play/pause, next, forward 15 s.

### Lyrics, word by word
<p align="center"><img src="docs/lyrics.jpg" alt="Lyrics in the Thread style, with a map card for a city named in the song" width="820"></p>

Seventeen styles, from one big line to scenes. Most change their layout from one section of the song to the next,
so a verse and the chorus never look quite the same:

<p align="center"><img src="docs/styles.jpg" alt="All seventeen lyric styles side by side" width="900"></p>

| | |
|---|---|
| **Focus** · one line, large, words lighting up as they're sung | **Thread** · the song as a chat; verses on one side, the hook on the other |
| **Wall** · big type painted on a wall seen at an angle | **Fisheye** · the current line in a lens, the rest curving away |
| **Trace** · a pen line that draws itself and lights a point per line | **Stars** · each line a constellation, one star per word |
| **Code** · the song written as Swift: a file per part, a console it prints to, a debugger stepping word by word | **Alerts** · each line arrives as a notification |
| **Payments** · each line a transfer with its own note | **Map** · a 3D map that flies to places the song names |
| **Search** · each line types itself into a search box that guesses the rest | **Departures** · a split-flap board, letters flapping in as they're sung |
| **Calendar** · lines as events in a day, a red now line running through | **Memo** · a recording: waveform, clock and a live transcript |
| **Film** · letterboxed, the line as a subtitle with scene and timecode | **Ink** · one large word at a time, brushed in, then soaking away |
| **Rain** · written in the fog on a rainy window; a splash clears it to a new view | |

- **Timing that holds up.** Word-timed lyrics where they exist; when a song only has plain lyrics, Lyt can listen
  on-device (Apple's speech recognition, macOS 26+) and time the lines itself, then remember it for next time.
  Seeking is noticed within half a second.
- **Timing from Spotify's lyrics.** With Spotify's own lyrics open, Lyt can follow the line Spotify highlights and
  time a plain-lyrics song in one listen. It reads Spotify's window on your Mac (Accessibility permission, off until
  you allow it); nothing is sent.
- **Sync by hand.** When the timing is a guess, press Sync beside the note and tap ↓ as each line starts (↑ takes one
  back). It's kept for that song and gets better each time you play it.
- **Click to seek.** Click any line, in any style, and the song jumps there.
- **Hindi in Latin letters.** Romanised lyrics are picked when they exist, and Devanagari is written the way people
  type it when they don't (a switch in Aesthetics).
- **Reactions.** Words like *heart*, *rain*, *stars*, *fire* or *dance*, and their Hindi and Punjabi equivalents, get a small animated emoji as they're sung.
- **Your look.** Size, font, text and highlight colours, or colours matched to the cover.

### Turntable
<p align="center"><img src="docs/turntable.jpg" alt="The turntable window: a record with the cover as its label, a tonearm, lyrics beside it, and the songs up next on a shelf below" width="820"></p>

A record with the cover as its label. Drag the arm onto the record to play and lift it to pause, with needle-drop
sound, crackle and trackpad haptics. Choose the record's colour and finish, or switch to a clock for a Mac left on a
desk.

The shelf below holds either your recently played records or Spotify's queue. Point at a record to see its name on
the shelf's edge; in the queue, each one shows its place in line and when it starts, and clicking skips ahead to it.
Spotify keeps its queue out of AppleScript, so Up next asks you to sign in once with the client ID of a free Spotify
developer app (with Web API, and `http://127.0.0.1:43117/callback` as its redirect URI). The developer app's owner
needs Spotify Premium. macOS then asks once whether Lyt may use the sign-in it saved in your Keychain; choose Always
Allow. A build you sign ad hoc counts as a new app, so it asks again after each rebuild.

### Desktop vinyl
<p align="center"><img src="docs/vinyl.jpg" alt="A desk scene as the wallpaper: a turntable playing the current album, its sleeve on a ledge, a lamp" width="820"></p>

A record player on your desktop, under your icons: three rooms rendered in Blender (Afternoon, Late Night and a
close-up Deck), with the current cover on the sleeve, the record spinning and stopping with the music, and the lyrics
on the wall or as subtitles. It can also sit on your own wallpaper with no room around it.

### Lock screen and screen saver
<p align="center"><img src="docs/lock.jpg" alt="A click-wheel player card with wired earbuds, and the lyric line beside it" width="820"></p>

An optional player card on the lock screen: a click-wheel player with wired earbuds whose cords lead to the line
being sung. Tap the wheel to skip or pause, and drag round it for volume. The password field works as usual.
A screen saver shows the playing song full screen, with the lyrics and a clock.

### Settings
<p align="center"><img src="docs/panel.png" alt="The menu-bar panel, with Light, Rooms, Lock and General tabs" width="320"></p>

Everything is in the menu-bar panel: what's playing, whether each player can be read, and four tabs of settings.
Lyt can also keep the Mac awake while music plays, show itself in the Dock and start at login.

## Install

There's no signed download yet. Build it yourself in about a minute:

```bash
brew install xcodegen
git clone https://github.com/Tsk78/lyt.git
cd lyt
xcodegen generate
xcodebuild -project Lyt.xcodeproj -scheme Lyt -configuration Release -derivedDataPath build build
open build/Build/Products/Release/Lyt.app
```

The first time, macOS asks whether Lyt may control Spotify or Music (to read what's playing and send play, pause
and skip) and whether it may capture system audio (for the beat). Both can be changed later in System Settings ›
Privacy & Security. To time songs from Spotify's lyrics, Lyt also asks for Accessibility, only when you turn that on.

**Try it without a player:** start it with a made-up demo song, its own cover and its own lyrics, to see every
feature without Spotify or Music. The demo never changes your settings.

```bash
LYT_DEMO=1 build/Build/Products/Release/Lyt.app/Contents/MacOS/Lyt --open-player --open-lyrics
```

## Privacy

- Audio is analysed in memory for the beat and, for plain lyrics, for timing. Nothing is recorded, saved or sent.
- To find lyrics, the song's title, artist and length go to [LRCLIB](https://lrclib.net).
- Only if you sign in to Spotify for the turntable's Up next shelf, Lyt asks Spotify's Web API for your queue. It asks
  only to read what's playing, keeps the sign-in in your Keychain and never logs it.
- Covers come from the player's own artwork link; when there's none, the artist and album are looked up on Apple's
  iTunes Search.
- Nothing else leaves your Mac.
- Timing from Spotify's lyrics is read from Spotify's window on your Mac, through Accessibility. Spotify's text isn't
  saved or logged; only the timing is kept.
- Timing learned for a song is saved locally, in `~/Library/Application Support/io.github.tsk78.lyt/`.

## A note on the lock screen

macOS has no public way to draw on the lock screen. The lock-screen card uses undocumented system calls, so it's
**off by default**, it's loaded only when you turn it on, and if a macOS update removes those calls the card simply
doesn't appear. Everything else uses public APIs.

## Project layout

| Folder | What's in it |
|---|---|
| `Lyt/` | The app: menu-bar panel, light, windows, lyric styles, turntable, desktop vinyl, lock screen |
| `LytCore/` | A Swift package with the logic and its tests: lyrics parsing and timing, colour picking, seeking, layout plans |
| `LytSaver/` | The screen saver, bundled in the app and installed from the panel |
| `Scenes/` | The Blender script that builds and renders the desktop-vinyl rooms |
| `tools/` | Small scripts for preparing data |

```bash
cd LytCore && swift test    # the core tests
```

## Credits

Lyt began as a native rewrite of the idea behind [backlit](https://github.com/VedSoni-dev/backlit), a browser app by
Vedant Soni, from which three small pieces of maths were ported. City names come from [GeoNames](https://www.geonames.org)
(CC BY 4.0). Lyrics come from [LRCLIB](https://lrclib.net). The Rain style's window views are photos from
[Unsplash](https://unsplash.com), credited in `Lyt/RainViews/CREDITS.md`. Details are in [NOTICE.md](NOTICE.md).

## Licence

[MIT](LICENSE)
