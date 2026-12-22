# westernwand's Paintbrush

A simple paint app for macOS, written in Swift. It's a spiritual successor to [Paintbrush](https://sourceforge.net/projects/paintbrush/) by Michael Schreiber, with layers and real transparency added.

> **Status: nearly ready.** The features for version 1 are built, and the first release is being prepared. Until it's out, the install steps below don't work yet, but you can build the app yourself. [PLAN.md](PLAN.md) shows what's planned and what's done.

## Features

- The original's tools: brush, eraser, line, curve, shapes, fill, airbrush, eyedropper, text and selection.
- Layers with opacity and blend modes, kept out of the way until you need them.
- Real transparency throughout.
- Layered project files, made of ordinary PNG images and a small JSON file.
- Import and export of layered [OpenRaster](https://www.openraster.org) files (`.ora`), plus export to PNG, JPEG, TIFF, BMP, GIF and HEIC.

## Requirements

- macOS 27 or later
- A Mac with Apple silicon

## Install

With [Homebrew](https://brew.sh):

```
brew install --cask westernwand/tap/westernwands-paintbrush
```

Or download the zip from the [Releases page](https://github.com/westernwand/paintbrush/releases), open it, and move the app to your Applications folder.

### Opening it the first time

The app isn't notarized by Apple, which needs a paid developer account, so macOS blocks it the first time:

1. Try to open the app, and close the warning.
2. Go to System Settings > Privacy & Security, and scroll down.
3. Choose Open Anyway next to the app's name, and confirm.

You may need to do this again after an update.

## Development

You need Swift 6.4 and the macOS 27 SDK. The Command Line Tools are enough, and Xcode is optional:

```
xcode-select --install
```

Build and open the app:

```
scripts/build-app.sh
open "build/westernwand's Paintbrush.app"
```

Run tests with `scripts/test.sh`, which passes its arguments to `swift test`. It also works around a problem where the Command Line Tools intermittently can't find the Swift Testing macros.

To make a release, push a version tag such as `v1.2.0`. GitHub tests and builds it, and drafts a release to publish by hand. `scripts/release.sh 1.2.0` does the same build locally, and puts the files in `dist/`. After publishing, `scripts/update-cask.sh 1.2.0` points the Homebrew cask at the new release.

The source of the [original Paintbrush](https://sourceforge.net/projects/paintbrush/), in Objective-C, is kept under the tag [`legacy-reference`](https://github.com/westernwand/paintbrush/tree/legacy-reference/legacy).

## License

Free software under the GNU General Public License, version 3 or (at your option) any later version. See [LICENSE](LICENSE) for the terms and [CREDITS.md](CREDITS.md) for the people whose work this builds on.
