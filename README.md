<p align="center">
  <img src="assets/icon/icon_128.png" width="96" alt="Pangolin Scales icon">
</p>

<h1 align="center">Pangolin Scales</h1>

<p align="center"><em>Curves, scale by scale.</em></p>

<p align="center">
  A vector drawing and font editor: draw clean, scalable illustrations as SVG and design your own fonts.<br>
  Free and open source, for Windows, macOS and Linux.
</p>

<p align="center">
  <a href="https://github.com/BrandonHilde/PangolinScales/releases"><strong>Download</strong></a>
  ·
  <a href="GUIDE.md">Guide</a>
  ·
  <a href="DEVELOPING.md">For developers</a>
</p>

![Pangolin Scales with a poster of a pangolin in a mountain valley open](docs/screenshots/scales-editor.png)

## Download

**Version 1.0.0.** If something goes wrong, we'd love to hear about it.

| Your computer | Download |
|---|---|
| **Windows** 10 or 11 | [PangolinScales-1.0.0-windows.zip](https://github.com/BrandonHilde/PangolinScales/releases/download/v1.0.0/PangolinScales-1.0.0-windows.zip) |
| **macOS** 11 or later, Apple silicon (M1 or newer) | [PangolinScales-1.0.0-macos.zip](https://github.com/BrandonHilde/PangolinScales/releases/download/v1.0.0/PangolinScales-1.0.0-macos.zip) |
| **Linux**, 64-bit (Ubuntu 22.04, Fedora 36, Debian 12 or newer) | [PangolinScales-1.0.0-linux.tar.gz](https://github.com/BrandonHilde/PangolinScales/releases/download/v1.0.0/PangolinScales-1.0.0-linux.tar.gz) |

All versions are on the [releases page](https://github.com/BrandonHilde/PangolinScales/releases).

### Getting started

1. **Unzip** the download anywhere you like. Nothing needs installing.
2. **Open** `PangolinScales.exe` (Windows), `Pangolin Scales.app` (macOS) or `PangolinScales` (Linux).
3. **The first time only**, your computer may want to check with you, because the app isn't signed yet:
   - **Windows:** "Windows protected your PC". Click **More info**, then **Run anyway**.
   - **macOS:** it says the app can't be opened. Go to **System Settings > Privacy & Security** and click
     **Open Anyway**. On macOS 14 or earlier, right-click the app and choose **Open**.

Each download has an `INSTALL.txt` with the details, including where your settings are kept.

## What you can do

- **Draw shapes and curves** with a pen tool, freehand drawing that turns your strokes into smooth curves, rectangles,
  ellipses, lines and text. Every point and curve stays editable.
- **Reshape things naturally.** The Sculpt brush pushes edges around like clay, the eraser cuts parts of shapes away,
  and Extend carries on drawing from the end of a line.
- **Combine shapes** with union, subtract, intersect and exclude, and simplify, offset or outline paths.
- **Style it** with solid colors and linear or radial gradients, strokes with dashes, rounded corners and opacity.
- **Design fonts.** Open a `.ttf` or `.otf`, or start a new one, and draw each letter with the same tools, with
  guides for the baseline, x-height and cap height. Then export a TrueType font you can install.
- **Animate** an SVG frame by frame, with onion skin and playback, and export animated GIFs or PNG sequences.
- **Trace** over a photo or sketch placed under your drawing.
- **Draw with a tablet.** Pen pressure and the eraser end work with Wacom, Huion and similar tablets.
- **Open and save SVG** that other apps understand, and export PNG at any size.

![Editing the points of one petal in a rosette of gradients](docs/screenshots/scales-shapes.png)

![Editing the letter A of a font in Pangolin Scales](docs/screenshots/scales-font-editing.png)

Every control tells you what it does when you rest the pointer on it, and **F1** lists all the shortcuts. The
[full guide](GUIDE.md) covers everything in detail.

## Made with Pangolin Scales

![Pangolin Valley, a travel poster](docs/gallery/pangolin-valley.png)

<p align="center">
  <img src="docs/gallery/floating-island.png" width="55%" alt="An isometric floating island with a cottage and a waterfall">
  <img src="docs/gallery/scale-rosette.png" width="42%" alt="A rosette of overlapping scales">
</p>

Open them in Pangolin Scales to see how they're made: [pangolin-valley.svg](docs/gallery/pangolin-valley.svg),
[floating-island.svg](docs/gallery/floating-island.svg) and [scale-rosette.svg](docs/gallery/scale-rosette.svg). An AI
agent drew these through the app's built-in [MCP server](GUIDE.md#ai-agents).

## The Pangolin family

Three editors with the same look and feel, so what you learn in one carries over to the others.

| | | |
|---|---|---|
| <img src="https://raw.githubusercontent.com/BrandonHilde/PangolinPixels/main/assets/icon/icon_64.png" width="48" alt=""> | **[Pangolin Pixels](https://github.com/BrandonHilde/PangolinPixels)**: pixel art and sprite animation | [Download](https://github.com/BrandonHilde/PangolinPixels/releases) |
| <img src="https://raw.githubusercontent.com/BrandonHilde/PangolinPaints/main/assets/icon/icon_64.png" width="48" alt=""> | **[Pangolin Paints](https://github.com/BrandonHilde/PangolinPaints)**: painting, oil paint and photo editing | [Download](https://github.com/BrandonHilde/PangolinPaints/releases) |
| <img src="https://raw.githubusercontent.com/BrandonHilde/PangolinScales/main/assets/icon/icon_64.png" width="48" alt=""> | **[Pangolin Scales](https://github.com/BrandonHilde/PangolinScales)**: vector drawings (SVG) and fonts | [Download](https://github.com/BrandonHilde/PangolinScales/releases) |

## Found a problem? Have an idea?

[Open an issue](https://github.com/BrandonHilde/PangolinScales/issues). Please say which computer you're on and the
version from **Help > About**. A screenshot helps a lot.

## For developers

Pangolin Scales is written in [Odin](https://odin-lang.org) with SDL3. [DEVELOPING.md](DEVELOPING.md) covers building
it, running the tests, and how the release builds are made.

## License

BSD 3-Clause. See [LICENSE](LICENSE).
