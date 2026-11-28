# Gauge

A free, open-source system monitor that lives in your macOS menu bar.

- **CPU**: total / user / system, per-core bars, load average, history graph
- **GPU**: utilisation with history (Apple Silicon & most Intel/AMD GPUs)
- **Sensors**: CPU (average + hottest core), GPU, SSD and battery temperatures, thermal state, fan speeds
- **Memory**: app / wired / compressed / cached breakdown, swap, memory pressure
- **Network**: live download/upload, history graph, primary interface, local IP, totals since boot
- **Disk**: every mounted volume's free space, live read/write throughput
- **Battery**: charge, time remaining, health, cycle count, power draw, adapter wattage
- **Bluetooth devices**: battery levels for Magic Keyboard / Mouse / Trackpad and other HID peripherals
- **Top processes**: by CPU or memory, with right-click Quit / Force Quit
- **Menu bar meters**: compact animated mini-bars (per-core CPU, stacked memory, temperature, fan, network), with optional values
- **Themes**: System, Ocean, Sunset, Forest, Lavender, Graphite, Neon, **Match wallpaper** (extracts a palette from your desktop picture), or fully custom colours per metric (the app icon follows the theme too); coloured or monochrome menu bar meters; optional tinted panel
- Refresh rate, launch at login, check for updates (manual, or opt-in daily)

No telemetry and no accounts. The only network request is an update check against GitHub
Releases, made when you click **Check Now** or, if you opt in, once a day. Everything else is read locally from
Mach, sysctl and IOKit APIs. Temperatures come from the IOHIDEventSystem sensor hub on
Apple Silicon (SMC keys on Intel); fan speeds come from the SMC. Neither needs root.

## Download

Grab `Gauge.zip` from the [latest release](https://github.com/Jonathan-KAB/gauge/releases/latest),
unzip it and move **Gauge.app** to Applications. It's a universal app (Apple Silicon and Intel).

Gauge isn't notarized by Apple yet, so macOS blocks it on first launch. To open it, either:

- right-click **Gauge.app** → **Open** → **Open**, or
- try to open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**, or
- run `xattr -cr /Applications/Gauge.app` in Terminal.

## Requirements

macOS 14 Sonoma or later. Builds with just the Xcode **Command Line Tools**; the full Xcode isn't needed.

## Build & run

```sh
./scripts/bundle.sh          # produces build/Gauge.app (universal: arm64 + x86_64)
open build/Gauge.app
# optional: cp -R build/Gauge.app /Applications/
```

During development:

```sh
swift run Gauge              # run from the terminal
swift run Gauge --dump       # print one snapshot of every metric and exit
swift run Gauge --dump --sensors   # …plus every raw temperature sensor
swift run Gauge --snapshot shot.png   # render the popover to an image
swift run Gauge --menubar-png bar.png # render the menu bar readout in every style
swift run Gauge --wallpaper-palette   # show the colours extracted from your wallpaper
swift run Gauge --icon-sheet icons.png # render the app icon for every theme
swift run Gauge --bench               # time each metric reader
```

> Note: with Command Line Tools only, SwiftUI's `@State` macro isn't available,
> so the code uses `@AppStorage` / `@StateObject` instead. Please keep it that way
> so the project stays buildable without Xcode.

## Performance notes

Gauge aims to stay around 1–4% of one core. A few things that matter:

- The menu bar readout is drawn with Core Graphics into a bitmap, not a live SwiftUI view. macOS
  re-snapshots status items for every display/Space on each change, so a SwiftUI view animating at
  120 Hz cost ~20% CPU. Meters tween at ~10 fps for 0.4 s, and only when something visibly moved.
- The popover's view tree only exists while it's open, and the process list is only sampled then.
- Temperatures are read every third tick; volume lists every fifth.
- Turning off "Animate meters" drops idle usage to ~1%.

## Project layout

```
Sources/Gauge/
  GaugeApp.swift        app entry, menu bar label
  Monitor.swift         sampling loop + rolling history
  Readers/              one file per data source (CPU, memory, disk, network, battery, GPU, processes, Bluetooth)
  Theme.swift           colour roles, presets, wallpaper palette extraction
  Views/                popover, settings, menu bar renderer, shared components
```

Adding a metric means writing a reader that returns a plain struct, publishing it
from `Monitor`, and adding a card in `PopoverView`.

## Roadmap ideas

- Manual fan control (needs a privileged helper)
- AirPods and other non-HID Bluetooth battery levels
- Desktop widgets (WidgetKit)
- Long-term history saved to disk
- Per-app network usage

## License

MIT
