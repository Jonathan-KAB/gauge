<p align="center">
  <img src="docs/banner.webp" alt="Gauge: a free, open-source system monitor for the macOS menu bar" width="100%">
</p>

<p align="center">
  <a href="https://github.com/Jonathan-KAB/gauge/releases/latest"><img src="https://img.shields.io/github/v/release/Jonathan-KAB/gauge?style=flat-square&label=release&color=3b82f6" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-1f2937?style=flat-square&logo=apple" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/universal-Apple%20Silicon%20%2B%20Intel-1f2937?style=flat-square" alt="Universal binary">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-22c55e?style=flat-square" alt="MIT license"></a>
</p>

<p align="center">
  <b><a href="https://jonathan-kab.github.io/gauge/">Website</a></b>
  &nbsp;·&nbsp; <b><a href="https://github.com/Jonathan-KAB/gauge/releases/latest">Download</a></b>
  &nbsp;·&nbsp; <a href="#features">Features</a>
  &nbsp;·&nbsp; <a href="#privacy">Privacy</a>
  &nbsp;·&nbsp; <a href="#build-from-source">Build from source</a>
</p>

Gauge keeps an eye on your Mac from the menu bar: compact animated meters up top, and a
Control Center–style panel with the full picture one click away. No accounts, no telemetry, no root.

## Features

| | |
|---|---|
| **Processor** | Total, user and system load, per-core bars, load average, history graph |
| **Graphics** | GPU utilisation with history (Apple Silicon and most Intel/AMD GPUs) |
| **Memory** | App, wired, compressed and cached breakdown, swap, memory pressure |
| **Sensors** | CPU, GPU, SSD and battery temperatures, thermal state, fan speeds |
| **Network** | Live download and upload, history graph, interface, local IP, totals since boot |
| **Storage** | Free space on every volume, live read and write throughput |
| **Battery** | Charge, time remaining, health, cycle count, power draw, adapter wattage |
| **Devices** | Battery levels for Magic Keyboard, Mouse, Trackpad and other Bluetooth accessories |
| **Top processes** | By CPU or memory, with right-click Quit and Force Quit |

**Menu bar meters.** Tiny animated bars (per-core CPU, stacked memory, temperature, fan, network)
that stay narrow enough to survive the notch, with optional values beside them.

**Themes.** System, Ocean, Sunset, Forest, Lavender, Graphite and Neon, plus **Match Wallpaper**,
which pulls a palette from your desktop picture, and fully custom colours per metric. Colours adapt
for light and dark mode. The app icon follows the theme too, in five designs (Horizon, Classic, Sunrise,
Surface and a frosted Clear one that Gauge switches to when macOS icons are set to Clear).

## Install

1. Download `Gauge.zip` from [the website](https://jonathan-kab.github.io/gauge/) or the [latest release](https://github.com/Jonathan-KAB/gauge/releases/latest).
2. Unzip it and move **Gauge.app** to Applications.
3. Gauge isn't notarized yet, so macOS blocks the first launch. Right-click **Gauge.app** and
   choose **Open**, or allow it under **System Settings → Privacy & Security → Open Anyway**.

Requires macOS 14 Sonoma or later. Gauge checks for new versions from **Settings → General**.
The first time a new version opens, it shows what changed since the version you had, and
**What's New** in Settings shows it at any time. Every change is listed in [CHANGELOG.md](CHANGELOG.md).

<p align="center">
  <a href="https://github.com/Jonathan-KAB/gauge/releases/latest"><img src="docs/qr.webp" alt="QR code linking to the latest Gauge release" width="220"></a><br>
  <sub>Scan to open the latest release on another device.</sub>
</p>

## Privacy

Everything is read locally from Mach, sysctl and IOKit. Temperatures come from the IOHIDEventSystem
sensor hub on Apple Silicon (SMC keys on Intel), and fan speeds from the SMC; neither needs root.

The only network request is the update check, a plain GET to GitHub Releases. It runs when you click
**Check Now**, or once a day if you opt in. Nothing about your Mac is sent.

## Build from source

Only the Xcode **Command Line Tools** are needed; full Xcode isn't.

```sh
./scripts/bundle.sh      # builds build/Gauge.app (universal: arm64 + x86_64)
open build/Gauge.app
```

<details>
<summary><b>Developer flags</b></summary>

```sh
swift run Gauge                          # run from the terminal
swift run Gauge --dump [--sensors]       # print every metric (and raw sensors) once
swift run Gauge --bench                  # time each metric reader
swift run Gauge --snapshot shot.png      # render the panel to an image
swift run Gauge --menubar-png bar.png    # render the menu bar meters in every style
swift run Gauge --icon-sheet icons.png   # render every icon design in every theme
swift run Gauge --wallpaper-palette      # show the colours taken from your wallpaper
swift run Gauge --banner banner.png -theme.id system         # render the README banner (PNG; also the social preview)
swift run Gauge --qr qr.png -theme.id system                 # render the download QR code (PNG, transparent)
```

The README shows WebP copies so the page loads quickly (~180 KB instead of ~3 MB). After
rendering, convert them with `cwebp` (`brew install webp`):

```sh
cwebp -q 85 banner.png -o docs/banner.webp
sips -Z 660 qr.png --out qr660.png && cwebp -q 90 -alpha_q 100 qr660.png -o docs/qr.webp
```

### Releasing

Add each change under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md) as you go. The app bundles
this file and shows it after an update, so write for people using Gauge. To release:

1. Rename `[Unreleased]` to `[x.y.z] - yyyy-mm-dd` and set `VERSION` in `scripts/bundle.sh`.
2. `scripts/bundle.sh && ditto -c -k --keepParent build/Gauge.app build/Gauge.zip`
3. `scripts/release-notes.sh x.y.z > notes.md && gh release create vx.y.z build/Gauge.zip --notes-file notes.md`

With Command Line Tools only, SwiftUI's `@State` macro isn't available, so the code uses
`@AppStorage` and `@StateObject` instead. Please keep it that way so the project builds without Xcode.

</details>

<details>
<summary><b>Project layout</b></summary>

```
Sources/Gauge/
  main.swift            entry point and command-line modes
  AppDelegate.swift     app lifecycle, Settings window
  Monitor.swift         sampling loop and rolling history
  Readers/              one file per data source (CPU, memory, disk, network, battery, GPU,
                        sensors, SMC, processes, Bluetooth)
  Theme.swift           colour roles, presets, wallpaper palette, light/dark adaptation
  UpdateChecker.swift   GitHub Releases check
  Views/                panel, settings, menu bar renderer, shared components
```

Adding a metric means writing a reader that returns a plain struct, publishing it from `Monitor`,
and adding a module to `PopoverView`.

</details>

<details>
<summary><b>Performance notes</b></summary>

Gauge aims to stay around 1–4% of one core.

- The menu bar meters are drawn with Core Graphics into a bitmap, not a live SwiftUI view. macOS
  re-snapshots status items for every display and Space on each change, so an animating SwiftUI
  view cost about 20% CPU. Meters tween at ~10 fps for 0.4 s, and only when something visibly moved.
- The panel's views only exist while it's open, and processes are only sampled then.
- Temperatures are read every third tick, volumes every fifth.
- Turning off **Animate changes** brings idle usage down to about 1%.

</details>

## Roadmap

- Manual fan control (needs a privileged helper)
- AirPods and other non-HID Bluetooth battery levels
- Desktop widgets
- Long-term history saved to disk
- Per-app network usage

## License

[MIT](LICENSE)
