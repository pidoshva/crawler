<p align="center">
  <img src="docs/hero.gif" width="760" alt="crawler walking across a page, highlighting the real words it steps on">
</p>

<h1 align="center">crawler</h1>

<p align="center">
  <b>A little procedural spider that lives on your Mac.</b><br>
  It walks on real inverse-kinematics legs, follows your cursor or roams on its own,<br>
  highlights the actual words it steps on, and plays a soft note with every footstep.
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-0b0b0f?style=flat-square&logo=apple&logoColor=white&labelColor=0b0b0f">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-native-E8703A?style=flat-square&logo=swift&logoColor=white&labelColor=0b0b0f">
  <img alt="Apple Silicon and Intel" src="https://img.shields.io/badge/universal-arm64%20%C2%B7%20x86__64-5CE65C?style=flat-square&labelColor=0b0b0f">
  <img alt="MIT" src="https://img.shields.io/badge/license-MIT-9B30FF?style=flat-square&labelColor=0b0b0f">
  <img alt="installs" src="https://img.shields.io/github/downloads/pidoshva/crawler/total?style=flat-square&label=installs&color=5CE65C&labelColor=0b0b0f">
</p>

<br>

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/pidoshva/crawler/main/install.sh | bash
```

That's it. It downloads `Crawler.app` (1.4 MB, universal), puts it in `~/Applications`, links the
`crawler` command into `~/.local/bin`, and lets the spider out.

To have it highlight words on screen, allow Screen Recording once:

```sh
crawler permissions
```

<br>

## It's a pet

<p align="center"><img src="docs/pet.gif" width="600" alt="the crawler eating a word, then highlighting words as it walks"></p>

Leave it alone for a few seconds and it finds something to do:

| | |
| --- | --- |
| **eats a word** | walks up to a real word and chomps through it letter by letter, crumbs flying, then lets it grow back |
| **wraps a word** | winds silk around a word until it is a little cocoon |
| **spins a web** | spokes first, then the spiral, laid down around itself |
| **grooms** | rubs its front legs together |
| **likes being petted** | wiggle the cursor on it: sparkles and a purr |
| **naps** | after a while it curls its legs in and floats little z's until you come back |

Bites are painted in the page's own background color, sampled from your screen, so the word really
looks gone. Nothing on your screen is changed. It's all an overlay.

<br>

## Five designs

<p align="center"><img src="docs/designs.png" alt="wire, hexapod, circuit, hud and sentinel designs"></p>

```sh
crawler design hexapod      # wire · hexapod · circuit · hud · sentinel
crawler set palette neon    # classic · neon · ember · ice · mono
```

All five walk on the same simulated skeleton: three-bone legs solved with FABRIK, alternating gait
groups, and an energy pulse that runs down each leg as its foot lands.

<br>

## The control panel

<p align="center"><img src="docs/panel.png" width="760" alt="the crawler control panel in a terminal"></p>

Type `crawler`. Settings on the left, and on the right the real simulation running in braille, chasing a
virtual cursor across text and highlighting words just like on your desktop. Every change applies
instantly.

<br>

## Commands

| | |
| --- | --- |
| `crawler` | live control panel |
| `crawler start` · `stop` · `restart` · `status` | run the overlay |
| `crawler mode follow` | `follow` the cursor · `wander` · `shy` (runs away) · `stay` |
| `crawler design <name>` · `crawler designs` | switch designs · see them all in the terminal |
| `crawler summon` · `scatter` · `burst` | come here · teleport · threads and highlights everywhere |
| `crawler sound on\|off\|test` · `theme <name>` · `volume 0.5` | `soft` · `chip` · `glass` · `tick` |
| `crawler set <key> <value>` · `get` · `reset` | `speed`, `size`, `legs`, `count`, `opacity`, … |
| `crawler doctor` | check the install, permission and text reading |
| `crawler autostart on` | start at login |
| `crawler update` · `crawler uninstall` | latest release · remove everything |

There's also a spider in the menu bar with the everyday switches.

<br>

## Sound

Nothing is pre-recorded: a tiny synth generates every sound live. Each leg is a note on a pentatonic
scale, so walking plays a soft arpeggio, panned across your displays. Silk zips, highlights chirp,
bites crunch, petting purrs, and naps hum.

<br>

## Privacy

To find words, the overlay captures a small region around the spider about once a second (never its
own windows) and runs Apple's on-device Vision text recognition. Images are dropped right after each
scan. Nothing is saved, logged or sent anywhere. Without the permission it still crawls; it just
doesn't touch text.

<br>

## How it's built

```
Sources/
  CrawlerKit/        the simulation, shared by the app and the CLI
    Creature.swift     body, gait, stepping, 3-bone FABRIK legs
    World.swift        steering per mode, silk threads, word highlights
    Pet.swift          idle behaviours: eat, wrap, web, groom, nap, petting
    Design.swift       the five designs, as shapes per role
    Config.swift       settings and their metadata, files, IPC
  crawlerd/          Crawler.app, the overlay
    Renderer.swift     Core Animation layers, one click-through window per display
    Synth.swift        AVAudioEngine source node, generated sounds
    ScreenReader.swift ScreenCaptureKit + Vision OCR, samples page colors
    Snapshot.swift     offscreen renders for docs and the app icon
  crawler/           the CLI
    Panel.swift        the control panel
    Canvas.swift       braille renderer for the same shapes
scripts/             bundle, release, local signing, docs media
install.sh           the animated installer
```

The CLI and the app talk through `~/.config/crawler/config.json` plus distributed notifications, so
the panel, the menu bar and a text editor all stay in sync.

<details>
<summary><b>Building from source</b></summary>

<br>

Needs the Swift toolchain (`xcode-select --install`).

```sh
git clone https://github.com/pidoshva/crawler.git
cd crawler
./install.sh          # builds, signs, installs and starts it
```

```sh
make test             # simulation tests
make run              # run the overlay from a debug build, in the foreground
make app              # build/Crawler.app
make media            # re-render the README images
scripts/release.sh    # universal build/Crawler.zip for a GitHub release
```

The app is signed with a local self-signed certificate (`scripts/signing.sh`, kept in its own
keychain), so macOS keeps the Screen Recording permission across rebuilds.

`crawlerd --render out.gif --frames 90 --set:design hud` draws the creature offscreen, which is handy for
checking a change without touching your desktop.

</details>

<br>

<p align="center"><sub>MIT · made with too many legs</sub></p>
