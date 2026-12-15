<p align="center"><img src="docs/icon.png" width="128" alt="Platine icon"></p>

<h1 align="center">Platine</h1>

<p align="center">
Your music in the notch, on the desktop and on the lock screen of your Mac.<br>
Free, open source, no account, no tracking.
</p>

<p align="center"><b>English</b> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a></p>

<p align="center"><img src="docs/appareils.gif" width="480" alt="Platine's players in motion: turntable, cassette, radio, CD, reel-to-reel, jukebox…"></p>

<p align="center"><a href="https://github.com/TEK-nologies/platine/releases/latest/download/Platine.zip"><b>Download for Mac</b></a> · or in Terminal:</p>

```bash
curl -fsSL https://raw.githubusercontent.com/TEK-nologies/platine/main/install.sh | bash
```

<p align="center"><a href="https://ko-fi.com/teknologie"><img src="https://img.shields.io/badge/Ko--fi-offer%20a%20disc-FF8C32?logo=kofi&logoColor=white" alt="Ko-fi"></a></p>

<p align="center">
macOS 14.2 or later · Apple Silicon and Intel · Spotify, Apple Music and YouTube videos in your browser
</p>

---

> **Independent project.** Platine is written from scratch in Swift. It is not affiliated with Needle, Apple or Spotify,
> and contains no code, images or resources from any other app. Showing music in the notch is an idea many apps share
> (see [Inspirations](#inspirations)); how Platine works is explained below, file by file.
>
> **Languages:** English, French and Spanish (the app follows your Mac's language).

## What it does

| | |
|---|---|
| **The island** | An island in the notch (or at the top of the screen on Macs without one). It springs open on hover: artwork, title, scrubbable progress bar, controls, current lyric line. Tabs: Calendar (click an event to open it), Weather, Timer and stopwatch (the timer can stop the music when it ends), Shelf (drop files, AirDrop), Mirror, System. Preview on every new track, volume and charging HUDs. |
| **The turntable** | A belt-drive record player on your desktop, drawn in Core Animation: motor pulley, platter that spins up and slows down, counterweighted tonearm that moves with the song, damped cue lever, needle-drop sound. With the mouse: spin the record to scrub, drop the arm to jump to a moment, raise the cue lever to pause, 33/45 rpm. The record slides in and out of its sleeve when the song changes. |
| **Lyrics** | Time-synced (LRCLIB), in 5 styles including word-by-word karaoke. On the desktop they fade away when your cursor gets close, so they never get in the way. |
| **The Stage** | Full-screen lyrics (⌃⌥L) over the drifting, blurred artwork: Apple Music–style scrolling (click a line to jump there), constellations where the whole song becomes a star map, or giant karaoke that pulses with the beat. |
| **Auto lyric sync** | On the first listen, Platine compares the energy of the vocal band with the start of each lyric word and the gaps between lines, and shifts the lyrics for that song if the result is clear. Manual nudges always win. |
| **Lock screen** | A spinning record and the lyrics, placed between macOS's clock and password field, without duplicating Apple's player (experimental). |
| **Face Unlock** | Unlock with the webcam: Face ID–style ring, guided enrollment and an anti-photo check (experimental, see [Security](#security)). |
| **Built for macOS** | Shortcuts app actions, Siri and Spotlight ("What's playing?", play/pause, next, sleep timer); global hotkeys ⌃⌥P (island), ⌃⌥Space (play/pause), ⌃⌥L (Stage); "Now playing" card for Apple's share menu (Messages, AirDrop…); per-song lyric offset; a live `now-playing.json` for your scripts (tmux, SketchyBar…). |
| **And more** | Beat Glow (screen edge glowing to the beat), keyboard sounds, listening diary, `platine://` links for Raycast/Alfred. |

<p align="center">
<img src="docs/bienvenue.png" width="420" alt="Welcome assistant">
<img src="docs/autorisations.png" width="420" alt="Permissions">
</p>

**Also:** next to the turntable, nine more players (cassette deck, radio, CD player, portable CD, reel-to-reel, jukebox, MiniDisc, click-wheel player, MP3 stick), in four sober finishes (black, graphite, silver, white) where colour comes from the album art, and a look per macOS Focus mode (System Settings › Focus › Focus Filters › Platine: device, finish and wallpaper).

<p align="center"><img src="docs/appareils.png" width="860" alt="Platine's players"></p>

<p align="center"><img src="docs/ile-minuteur-chrono.png" width="420" alt="Timer, running timer and stopwatch in the island"></p>

## Install

### One line (recommended)

```bash
curl -fsSL https://raw.githubusercontent.com/TEK-nologies/platine/main/install.sh | bash
```

It downloads the latest release, checks its SHA-256, copies **Platine.app** to Applications and opens it. Because the
file comes through `curl` and not a browser, macOS shows no "downloaded app" warning. The script is short:
[read it](install.sh) before running it.

### By hand

1. Download `Platine.zip` from [Releases](../../releases) and unzip it. Drag **Platine.app** into **Applications**.
2. First launch: the app is not notarized by Apple (a free project, no paid developer account), so macOS warns you.
   Open **System Settings › Privacy & Security** and click **Open Anyway**, or run
   `xattr -dr com.apple.quarantine /Applications/Platine.app`.
3. The welcome assistant detects your Mac (notch or not, camera, installed players) and walks you through permissions.

### Build it yourself

Requirements: Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
git clone https://github.com/Ethan187-afk/platine.git && cd platine
./build.sh
cp -R Platine.app /Applications/ && open /Applications/Platine.app
```

`build.sh` produces a universal binary (Apple Silicon + Intel). If it finds an "Apple Development" certificate in your
keychain it signs with it, so macOS keeps your permissions between versions. Otherwise it signs ad hoc and you'll need
to grant Accessibility again after each update.

Tests: `xcodebuild -project Platine.xcodeproj -scheme Platine -derivedDataPath build test`

## Support

Platine is free and open source, and will stay that way. The only official builds are on [Releases](../../releases) (see [SECURITY.md](SECURITY.md)); the app only ever opens Ko-fi and GitHub. If you like it: star the repository, tell a friend, or open an
[issue](../../issues) with a bug or an idea. **Settings › Support Platine** in the app has the same links (and a way to
leave a tip on [Ko-fi](https://ko-fi.com/teknologie)).

## How Platine compares

Compared with [Boring Notch](https://github.com/TheBoredTeam/boring.notch), the most popular free notch app (checked on its
GitHub page and README, December 2026). We only list what we could verify; if something is out of date, open an
[issue](../../issues).

| | Platine | Boring Notch |
|---|---|---|
| Price, account, tracking | Free, no account, no tracking | Free, no account |
| License | MIT | GPL-3.0 |
| Music in the notch, calendar, shelf + AirDrop, mirror | Yes | Yes |
| Music **on the desktop** (10 original players, 4 finishes) | Yes | Not in its feature list |
| Time-synced lyrics (5 styles, word-by-word karaoke, auto-sync) | Yes | Not in its feature list |
| Music on the **lock screen** | Yes (experimental) | Listed as planned |
| Weather, timer and stopwatch in the island | Yes | Weather listed as planned |
| Face Unlock with the webcam | Yes (experimental) | No |
| Languages | English, French, Spanish | Community translations (Crowdin) |
| What it sends over the network | Listed in [Privacy](#privacy) | See its repository |

**Where others are ahead:** Boring Notch has far more users and contributors (about 11,000 stars, against a brand-new
project here), a longer history, and a polished installer. Platine is young and not notarized by Apple. We think the
honest pitch is not "the best" but "the one that puts your music everywhere on the Mac, with nothing hidden": the code,
the network requests and the security limits are all written down in this page.

## Permissions

Platine only asks for what you use. Everything is managed in **Settings › Permissions**: each button triggers the
macOS prompt, or opens the right System Settings pane if you declined earlier. The page shows the real state, for
example audio capture only counts as granted once sound actually arrives.

| Permission | What for |
|---|---|
| Automation (Spotify, Music) | Read the current track and control playback |
| Audio recording | Animate the island and Beat Glow to the real beat, and auto-sync lyrics. Sound is analysed live, never recorded |
| Accessibility | Keyboard sounds in every app; Face Unlock typing your password |
| Camera | Face Unlock and the mirror. While the Mac is locked with Face Unlock on, it watches for up to a minute, then turns off until you touch the keyboard or mouse |
| Calendar, Location, Bluetooth | Agenda, local weather, AirPods battery |

## Something wrong?

**Settings › This Mac** (or `platine://diagnostic`) shows your Mac (model, chip, macOS), displays, cameras, USB
devices, audio output, installed players, the state of each permission, and a list of checks. Each problem says
**who is responsible**: Platine, a macOS setting, the Mac itself, or another app / the network.
**Copy report** gives you text to paste into an [issue](../../issues), with no serial number, user name or password.

## How it works

| Module | Files | Technique |
|---|---|---|
| Now playing | `Music/MusicController.swift` | AppleScript (one queue and a 2 s timeout per app so nothing ever blocks) + Spotify/Music notifications; YouTube videos in browser tabs, controlled with media keys |
| Auto lyric sync | `Music/LyricsAutoSync.swift` | Vocal-band energy (300–3000 Hz, 20 frames/s, no audio kept) correlated with word onsets and gaps between lines; applied only if the peak is clear and both halves of the listen agree |
| Lyrics | `Music/LyricsStore.swift`, `Views/LyricsView.swift` | Public [LRCLIB](https://lrclib.net) API. Supports enhanced LRC (per-word timing); otherwise each word gets a duration estimated from its syllables and punctuation. Size-capped disk cache |
| Beat | `Music/AudioLevelMonitor.swift` | Core Audio process tap (macOS 14.2), active only during playback, with automatic retry if the device doesn't start |
| Island | `Island/` | Borderless `NSPanel` above the menu bar; enlarged just before each SwiftUI animation then shrunk back to the island, so clicks pass through and the Mac never composites a big window |
| Turntable | `Desktop/TurntableView.swift` | Core Animation layers (record, pulley, belt, arm): almost nothing spins on the CPU |
| Stage | `Views/LyricsStage.swift` | Full-screen SwiftUI window with three layouts; the constellation lays out the whole song as a sky and glides the camera along it |
| Lock screen | `LockScreen/` | Private SkyLight framework: the window is moved to a space above the lock screen's |
| Face Unlock | `FaceUnlock/` | Vision (face landmarks) and a locally computed feature print; password verified with OpenDirectory then stored in the Keychain; typed via Accessibility |
| Shortcuts, Siri | `App/PlatineIntents.swift`, `Core/HotKey.swift` | Apple App Intents; global hotkeys through the Carbon API (no permission needed) |
| This Mac | `Core/SystemInfo.swift`, `Core/Permissions.swift` | IOKit (model, USB), AVFoundation (cameras), Core Audio (output), TCC/AppleEvents (permissions) |
| Sounds | `Core/UISound.swift` | Synthesised at launch (no audio files) |
| Icon | `tools/make-icon.swift` | Drawn in Core Graphics: `./tools/make-icon.sh` |

Measured on a Mac mini: ~6–7 % of one core while playing (island + turntable + lyrics), 0–1 % when paused, ~125 MB.

## Security

- **Face Unlock is not Face ID.** A webcam only sees in 2D: a good photo or video of you can fool it, even with the
  anti-photo check (blink or head movement). If your Mac or keyboard has **Touch ID**, use that instead.
- Your login password is only saved after being verified, in the macOS Keychain. The face print stays on your Mac.
  No image is ever saved or sent.
- Face Unlock only types on the lock screen, never into administrator prompts (another app could trigger one). Keys go
  to `loginwindow` alone and the lock is re-checked before each one. The typing method is adapted from
  [Glance](https://github.com/jonnyoo/glance) (MIT, © Jonathan Zhou).
- Enrolling a face, turning Face Unlock on or loosening recognition requires Touch ID or your Mac password.
- Release builds use the Hardened Runtime.
- The lock screen and brightness features rely on private macOS APIs: an update may disable them (the app won't
  crash, the feature just goes away).

## Privacy

No account, no analytics, no tracking. Network requests, and what they send:

- **LRCLIB** (lyrics): track title, artist, album and duration.
- **Open-Meteo** (weather): your approximate location or the city you chose.
- **Apple's geocoder** (the name of your city, only with automatic location): your location.
- **iTunes Search API** (missing artwork): track title and artist.
- **Spotify and YouTube image servers** (artwork and thumbnails): the image being displayed.

The diagnostic log (`~/Library/Application Support/Platine/`) stays on your Mac and may contain track titles.

## Inspirations

Apps that showed a Mac can have its own island: [boring.notch](https://github.com/TheBoredTeam/boring.notch),
[DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit), [NotchDrop](https://github.com/Lakr233/NotchDrop),
[LyricsX](https://github.com/ddddxxx/LyricsX), and paid apps like Needle. Platine borrows usage ideas (an island in
the notch, lyrics, a turntable), not code or assets: everything is written from scratch.
Thanks to [LRCLIB](https://lrclib.net) and [Open-Meteo](https://open-meteo.com) for their free APIs, and to
[AudioCap](https://github.com/insidegui/AudioCap) for documenting audio capture on macOS 14.2.

## License

[MIT](LICENSE). Spotify, Apple Music, Face ID and Touch ID are trademarks of their respective owners.
