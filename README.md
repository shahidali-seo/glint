<img src="docs/icon.png" width="96" height="96" alt="Glint icon">

# Glint

A free, open source screenshot tool for Macs with Apple silicon. Press ⇧⌘9, drag over part of your screen, mark it up, then copy, save, pin or share it.

**Website:** https://mandato.agency/glint/ · **[Download](https://github.com/shahidali-seo/glint/releases/latest/download/Glint.zip)** · [Usage guide](https://mandato.agency/glint/usage/) · [Privacy](https://mandato.agency/glint/privacy/) · [Terms](https://mandato.agency/glint/terms/)

![The Glint overlay on a sample window](docs/glint-overlay.png)

## Features

- Select an area, click a window, or take the whole screen
- Pen, line, arrow, rectangle, highlighter, text, numbered steps and blur
- Adjustable border width, text size and blur strength
- Copy text and QR codes from a screenshot, read on your Mac
- Pin a screenshot on top of other windows
- Save in one click to a Google Drive, Dropbox, OneDrive, Box or iCloud Drive folder
- Share to X, LinkedIn, WhatsApp, Facebook or Reddit, or with the Mac share menu
- No account, no tracking, no network connections

Requires macOS 14 or later. Native Swift, no dependencies.

## Install

1. [Download Glint.zip](https://github.com/shahidali-seo/glint/releases/latest/download/Glint.zip), unzip it and move Glint to Applications.
2. Open it. macOS will say it can't check the app, because Glint isn't notarized by Apple.
3. Open System Settings > Privacy & Security and click **Open Anyway**.
4. Turn on Glint under Screen Recording, then quit and reopen it.

## Shortcuts

| Keys | What it does |
| --- | --- |
| ⇧⌘9 | Take a screenshot |
| ⌘A | Select the whole screen |
| ⌘C / ⌘S | Copy the image / save it as a PNG |
| ⌘T | Copy the text in the image |
| ⌘P | Pin to the screen |
| ⌘U | Save to your cloud folder |
| ⌘= / ⌘− | Larger / smaller text, border or blur |
| ⌘Z / Esc | Undo / cancel |

## How cloud saving works

Glint writes the file to a folder that your cloud service's own Mac app syncs. That app does the upload, so Glint needs no sign-in and never sees your account. Choose the folder under **Cloud Folder** in the menu.

## Build from source

Needs only the Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh
```

```bash
pkill -x Glint; rm -rf /Applications/Glint.app; cp -R build/Glint.app /Applications/ && open /Applications/Glint.app
```

Builds are signed ad hoc, so macOS treats each one as a new app and may keep asking for Screen Recording access. Reset it, then allow it again:

```bash
tccutil reset ScreenCapture app.glint.screenshot
```

| Path | What it holds |
| --- | --- |
| `Sources/OverlayView.swift` | Selection, drawing and the toolbar |
| `Sources/Annotation.swift` | The tools and how each mark is drawn |
| `Sources/CaptureController.swift` | Screen capture, saving, cloud and sharing |
| `Tools/icon.swift` | Draws the app icon |
| `Tools/demo/` | Renders the picture above with the real overlay |

## Test

```bash
./test.sh
```

Sends synthetic mouse and keyboard events to the overlay and checks the exported pixels.

## Not there yet

Scrolling capture, GIF recording, opening an existing image and a custom shortcut. Ideas and pull requests are welcome in [Issues](https://github.com/shahidali-seo/glint/issues). Please don't post private screenshots there.

## Licence

[MIT](LICENSE). The website lives at mandato.agency; releases are hosted here on GitHub.
