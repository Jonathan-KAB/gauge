# Changelog

What changed in each version of Gauge. This file ships inside the app, which shows it after an
update and under **Settings → General → What's New**, so write entries for the people using Gauge.
`scripts/release-notes.sh <version>` turns a version's section into its GitHub release notes.

## [0.1.7] - 2026-12-21

### Added
- **What's New**: the first time a new version opens, Gauge shows what changed since the version you had. **What's New** in **Settings → General** and on the **About** tab shows it at any time. The notes come with the app, so this needs no network connection.

### Changed
- **Update offers list every release since yours**, formatted and scrollable, instead of only the newest release's notes as plain text.

## [0.1.6] - 2026-12-10

### Fixed
- **Panel icons no longer flicker**: the icons in the panel's section headers (Processor, Graphics, Memory…) could briefly vanish, most noticeably with pale themes like Graphite.
- **Tidier menu bar spacing**: the meters now sit evenly in their menu bar highlight instead of floating with extra space at each end.

## [0.1.5] - 2026-12-03

### Added
- **Horizon app icon**: a big dial rising over the bottom edge, like a speedometer coming up over the horizon.
- **Icon designs**: pick Horizon, Classic, Sunrise, Surface or Clear in **Settings → Appearance**. Each one takes the theme's colours.
- **Clear icon**: a frosted-glass design that Gauge switches to when macOS icons are set to Clear (can be turned off).

### Changed
- **Custom colours** now open in a tidy **Edit Colours…** sheet, grouped like the panel, with clean rounded swatches.

## [0.1.4] - 2026-11-28

### Fixed
- **Settings pop-ups**: **Refresh every** and **Style** no longer show cut off ("2" instead of "2 seconds") when Settings first opens.

## [0.1.3] - 2026-11-28

### Added
- **The app icon follows your theme**: pick Ocean, Sunset, Forest, Lavender, Graphite, Neon, Wallpaper or Custom and Gauge's icon is redrawn in those colours in the About tab, its dialogs and the app switcher. The System theme keeps the original icon.

## [0.1.2] - 2026-11-28

### Changed
- **Raised panel design**: the panel's modules sit on lighter tiles with a soft drop shadow and a faint highlight along the top edge, so they stand out from the background. The round header buttons and coloured icon badges get the same lift, in light and dark mode.

## [0.1.1] - 2026-11-28

### Added
- **Check for updates**: use **Settings → General → Check Now** or the button on the About tab, or turn on a daily automatic check (off by default). When a new version is out, a banner in the panel lets you download it, skip that version or decide later. The check is Gauge's only network request and sends nothing about your Mac.

### Changed
- **Readable colours in light mode**: theme colours adapt to the background, so pale palettes like Graphite, Lavender or your wallpaper theme stay clearly visible on light panels and menu bars. Warning colours darken to amber instead of olive.

## [0.1.0] - 2026-11-28

First release of Gauge, a free and open-source system monitor for the macOS menu bar.

### Added
- **Menu bar meters**: compact animated bars for per-core CPU, memory, temperature, fan speed and network, with optional values.
- **Panel**: CPU, GPU, memory, sensors (CPU, GPU, SSD and battery temperatures, and fans), network, storage, battery, Bluetooth device batteries and top processes.
- **Themes**: System, Ocean, Sunset, Forest, Lavender, Graphite, Neon, one matched to your wallpaper, or your own colours.
- Launch at login, adjustable refresh rate, and a colour or monochrome menu bar.
