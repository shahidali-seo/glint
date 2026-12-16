# Glint

A small Lightshot-style screenshot tool for macOS on Apple Silicon. It lives in the menu bar: press a shortcut, drag over part of the screen, mark it up, then copy or save it.

Native Swift and AppKit, no dependencies. Requires macOS 14 or later.

## Build and run

Needs only the Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh
```

```bash
pkill -x Glint; rm -rf /Applications/Glint.app; cp -R build/Glint.app /Applications/ && open /Applications/Glint.app
```

Opening Glint shows a welcome window with the shortcut, or with the steps to allow Screen Recording if it isn't allowed yet. It doesn't appear when Glint opens at login.

## Use

| Action | How |
| --- | --- |
| Take a screenshot | ⇧⌘9, or the menu bar icon |
| Select an area | Drag. Drag the handles to resize, drag inside to move |
| Select the whole screen | ⌘A |
| Annotate | Pen, line, arrow, rectangle, marker, text. Click the tool again to put it down |
| Undo | ⌘Z |
| Copy | ⌘C |
| Save as PNG | ⌘S |
| Cancel | Esc |

Screenshots stay on your Mac. There is no upload feature and the app makes no network requests.

## Test

```bash
./test.sh
```

Sends synthetic mouse and keyboard events to the overlay and checks the exported pixels. It also writes `build/test-*.png` previews to look at.

## Permission stops working after a rebuild

The app is signed ad hoc, so macOS treats each build as a new app. Reset the old permission, then allow it again:

```bash
tccutil reset ScreenCapture app.glint.screenshot
```

Sharing the app with other people without Gatekeeper warnings needs an Apple Developer ID certificate and notarization.

## Hosting

This is a desktop app, so it isn't hosted anywhere. This repository is the source copy.
