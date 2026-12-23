# Plan: wpaint, a Swift successor to Paintbrush

This file is the project's living plan and its source of truth. When a decision changes or a step is finished, update this file in the same commit. Mark finished items `(done)`.

The original SourceForge code sat in `legacy/` while its features were rebuilt, and is kept at the tag `legacy-reference`. It is a reference: we port behaviour from it, not code structure. Layers and real transparency are new features designed into the engine from day one, but the default experience stays simple.

## Repo layout
- `Packages/PaintCore/`: a Swift package holding the drawing engine (documents, layers, tools, file I/O). It builds with `swift build`, tests with `scripts/test.sh`, and only needs the Command Line Tools.
- `App/`: the Mac app (AppKit shell, SwiftUI for panels and settings), with its interface built in code. It stays buildable with SwiftPM and the Command Line Tools, and Xcode is optional for debugging.
- `scripts/`: developer scripts. `scripts/test.sh` runs `swift test` and works around the Command Line Tools intermittently not finding the Swift Testing macro plugin.
- Root: `README.md`, `LICENSE` (GPLv3), `CREDITS.md` (credits Michael Schreiber's Paintbrush), `.gitignore`.

## Milestone 0: setup
- Commit the `legacy/` move (done).
- Create the GitHub repos `westernwand/wpaint` and `westernwand/homebrew-tap`, and push `main` (done). The old SVN side lines are archived as the tags `archive/svn-1.x`, `archive/svn-2.0` and `archive/svn-3.0`.
- Add `PLAN.md` and `CLAUDE.md` (done).
- Add the README, LICENSE, CREDITS and .gitignore (done).
- Add `.gitattributes` with `legacy/** linguist-vendored`, plus a `legacy/README.md` marking it read-only (done).
- Name: **wpaint** (called "westernwand's Paintbrush" up to `v0.1.0`; renamed on 2026-12-23). Bundle ID `io.github.westernwand.wpaint`, Homebrew cask token `wpaint`, repo `westernwand/wpaint`, Swift package and executable `wpaint`. Decided: minimum macOS 27 (Liquid Glass design; builds need the macOS 27 SDK, so Xcode 27 or its Command Line Tools locally and on CI runners), GPLv3, our own package (`.wpaint`) as the native format with OpenRaster (`.ora`) for import and export, and Apple silicon (arm64) only: no Intel builds. macOS 27 doesn't run on Intel Macs anyway, so this costs no users.
- Tooling: the installed Command Line Tools (Swift 6.4, macOS 27.3 SDK) already build SwiftUI/AppKit and run Swift Testing. Optional: `brew install gh` + `gh auth login` to manage releases from the terminal. Xcode 27.3 is installed too (done), but stays optional: it's for the visual debugger, Instruments and SwiftUI previews, and the Command Line Tools remain the active toolchain.

## Milestone 1: PaintCore engine (Swift 6, tested) (done)
- Document model: an ordered stack of layers. Each layer has its own RGBA bitmap (premultiplied, sRGB), position, scale/rotation, opacity, blend mode, visibility and lock (done).
- In v1 every layer is a raster (pixel) layer. The layer type is designed so other kinds, such as editable text after v1, can be added without changing undo or the file format's structure.
- Rendering: Core Graphics for everything it can do (compositing, blending, transforms, shapes, text). Bitmaps share their pixels with Core Graphics without copying. Our own pixel code is only for what it doesn't offer, such as flood fill, color picking and undo comparisons.
- Compositor: flattens the visible layers over a transparent base for display and export. Redraws only the changed area, and shares big redraws between processor cores (done).
  - Blend modes: normal, multiply, screen, overlay, darken, lighten, color dodge, color burn, hard light, soft light and difference, all available in OpenRaster. Core Graphics' versions of soft light, dodge and burn differ from the W3C formulas, so layered files can look slightly different in other apps.
- Everything is transparency-aware: tools draw into the active layer, and the eraser erases to real alpha (and can lock alpha).
- Undo: per-operation records (the changed pixel region of a layer, or a layer-stack change) (done).
  - `DocumentEditor` finds what changed by comparing the document before and after each step, so tools don't record anything themselves. A drag is one step.
  - History is limited by memory (512 MB by default), not by a number of steps.
- Drawing operations, hard-edged like the original (done). The tools in Milestone 3 connect them to the mouse.
  - Shapes: line, curve, rectangle, rounded rectangle and ellipse, with an outline, a fill or both, plus Shift snapping to squares and 45° lines.
  - Freehand strokes for the pencil, brush and eraser. A see-through colour stays even where a stroke crosses itself.
  - Airbrush with the original's spread and density.
  - Flood fill with a tolerance. It replaces pixels, as the original did, so see-through colours can be filled with.
  - Color picking from the active layer or from all layers.
  - Any of them can paint, erase to transparent, or keep the layer's alpha. Locked and hidden layers can't be drawn on.
- Native file format: a package, `.wpaint` (a folder that macOS shows as one file) (done).
  - `document.json`: format version, canvas size, and each layer's properties (name, position, scale, rotation, resampling, opacity, blend mode, visibility, lock).
  - `layers/<layer ID>.png`: each layer's own pixels, before its transform.
  - `preview.png`: the flattened image, so the work can be recovered without the app.
  - Saving rewrites only the layers that changed. Files from a newer format version are refused with a clear message, not opened with parts missing.
- OpenRaster (`.ora`) import and export. It stores only a whole-pixel position per layer, so export applies scale and rotation to the pixels (done).
  - Layer groups are taken apart on import if the image looks the same without them, and merged into one layer if not. The import reports anything it had to change, so the app can tell the user.
- Flattened import and export: PNG, JPEG, TIFF, BMP, GIF and HEIC via ImageIO, keeping alpha where the format supports it (done).
- Unit tests use Swift Testing (`import Testing`). XCTest is avoided because it needs full Xcode. Tests cover: flood fill with tolerance, shape rasterization, airbrush spray, color picking, compositing and blend math, `.wpaint` round-trip, `.ora` import and export.

## Milestone 2: app shell (built, needs trying out by hand)
- Files change only when the user saves. Closing or quitting with unsaved changes asks first. A hidden copy of unsaved changes is kept in case of a crash, and deleted after saving or closing (done). This replaces autosave/Versions, decided on 2026-12-23.
- NSDocument app with UTType declarations: `.wpaint` as the native type (exported, `io.github.westernwand.wpaint.document`, conforming to `com.apple.package`), and `.ora` for import and export (done).
  - Other images, including `.ora`, open as a new, untitled project. Saving can then never flatten layers into the original file. File > Export writes the other formats.
- Canvas view: Retina-correct, nearest-neighbor pixels at high zoom, pinch/fit zoom, centered canvas, optional grid (done). At 100%, one image pixel is one point.
- Checkerboard behind transparent areas (done).
- New-image dialog with a background choice: white, background color, or transparent (done).
- A starter toolbar with the brush, eraser, color and line width, so the app can be tried early (done). Milestone 3 adds the other tools, and Milestone 5 the real palette.
- `scripts/build-app.sh` builds the app bundle and signs it ad hoc (done).

## Milestone 3: tool parity with legacy (built, needs trying out by hand)
- Pencil/brush, eraser, line, curve, rectangle, rounded rectangle, ellipse (stroke / fill / both) (done). As in the original, Shift snaps lines and shapes, Option swaps the two colors, and a curve takes three drags.
  - A curve can have one bend instead of two, which takes two drags. Its ends and bends are marked while it's being drawn. Any of these points can be dragged until Return, another tool or a new curve finishes it.
- Fill bucket (with an adjustable tolerance, unlike the legacy hard-coded 0), eyedropper (current layer or all layers), airbrush, zoom (done).
- Text tool, same behaviour as legacy (done):
  - Click the canvas to open a text-entry sheet with a rich-text box and the system Font and Color panels.
  - The box supports any font and size, mixed bold/italic/underline/colors, kerning, ligatures, baseline and multi-line text. The Format menu has the styles.
  - "Place…" previews the text under the cursor, and a click stamps it into the active layer as pixels. It can't be edited after that; undo removes it.
  - The legacy preview bug, where the text didn't appear until the mouse moved, is fixed.
- Rectangle selection with real alpha: move, Option-drag to copy, cut, copy, paste and delete. The legacy color-key "transparent selection" mode is kept as an option (done).
  - A label next to the selection shows its size in pixels.
  - Moving leaves a transparent hole, not the background color.
  - Each move is its own undo step. The original made one step of everything until you clicked elsewhere.
- "Clear Image" (clears the current layer) as a menu command, replacing the bomb tool (done).
- A tool palette at the side of the window, with colors and the chosen tool's options (done). Each tool has a letter key, `[` and `]` change the width, and X swaps the colors. Milestone 5 refines its look.

## Milestone 4: layers UI (built, needs trying out by hand)
- Layers panel, hidden until there is a second layer or a layered file is opened (done). View > Show Layers and a toolbar button also show and hide it.
- Add, duplicate, delete, reorder, rename, show/hide, lock (done).
- Opacity and blend mode per layer (done).
- Merge Down, Merge Visible, Flatten Image (done). Locked layers can't be merged, and flattening discards hidden layers.
- Add Layer from File, by menu or drag-and-drop. Paste as New Layer, also in the Layer menu and panel as Add Layer from Clipboard (done). An image larger than the canvas is scaled to fit, with Free Transform open so it can be resized; Escape cancels adding it. Smaller images keep their size.
- Free Transform on a layer or selection: scale, rotate, flip, with Shift to keep proportions. Resampling choice: nearest-neighbor or smooth (done).
  - It can be adjusted freely until it's applied. The result then becomes ordinary pixels, so transforming again starts from those.
  - In the app, every layer's pixels cover at least the whole canvas, so tools can draw anywhere on any layer. Layers in opened files are converted to that.
- Undo covers every layer operation (done).

## Milestone 5: modern macOS UI (built, needs trying out by hand)
- Tool palette with SF Symbols, foreground/background color wells with alpha, line width, and keyboard shortcuts per tool (done).
- Dark Mode, toolbar, Settings window, full-screen, accessibility labels (done). VoiceOver can name every control and read the canvas and selection size, but not what is painted.
- Grid spacing and color, in Settings (done). The grid is the same in every window, and lines closer than 6 points on screen aren't drawn.

## Milestone 6: image operations (built, needs trying out by hand)
- Resize the image or canvas (affects all layers), flip/rotate the image or a layer, invert colors, crop to selection (done).
  - Image-wide changes include hidden and locked layers, so that everything keeps fitting together.
  - Making the canvas smaller keeps what is outside in the layers. Cropping discards it.
  - Invert Colors changes the selection or the current layer. The original had only one layer to invert.
- Copy/paste (copy merged or the current layer), including growing the canvas when pasting a larger image (done). Paste asks first.
- Export dialog with format, quality and a working alpha option. Warn when an export will flatten the layers (done). The choices are remembered.
- Print support (done). The paper turns to suit the image, and an option in the print window shrinks large images to fit one page, as in the original.

## Retire legacy/ (done)
- Check that every legacy tool and menu command has an equivalent in the new app, or a documented reason it was dropped (done).
  - Added after comparing: New from Clipboard, size presets, a right-click menu on the canvas, Option-Up/Down for the line width, and Bigger, Smaller, Copy/Paste Style, Paste and Match Style, and spelling for text.
  - Dropped: the default file format (projects always save as `.wpaint`), the number of undos (limited by memory instead), hiding the toolbox (it's part of the window), the update check and moving to Applications (Homebrew does both), Find and Jump to Selection (they only worked on text), and Page Setup (the print window has the paper size and orientation).
  - Donate, Forums and Contact became one link to the GitHub page. Help waits for the release.
- Tag the last commit that contains it as `legacy-reference` (done).
- Remove the folder in a normal commit, with its `.gitattributes` entry (done).
- Never rewrite history to purge it: the converted SVN lineage and the `archive/svn-*` tags stay, and `git checkout legacy-reference` brings the code back.
- Update CREDITS and README to point at the tag and the original SourceForge project (done).

## Milestone 7: ship on GitHub via Homebrew (free first)
- `v0.1.0` was published on 2026-12-22, before the features were tried out by hand.
- `v0.1.1` was published on 2026-12-23, with the new name and fixes from the first hand checks (saving, closing, undo and opening images). The other checks continue, and their fixes go into the next version.
- Public GitHub repo. GitHub Actions' free macOS runners build and run `scripts/test.sh` on every push (done, in `.github/workflows/tests.yml`). Everything runs in one job, because GitHub is short of Macs and cancels jobs that wait 15 minutes for one. It uses the `xcode-27` runner, which has macOS 27, with the Command Line Tools rather than Xcode.
- Keep the whole app buildable with SwiftPM and the Command Line Tools: interface built in code, no `.xib` or storyboard files. This keeps the free build-from-source route open.
- `scripts/release.sh 1.2.0` tests, builds, signs and zips a release into `dist/`, with its checksum. It works on a local Mac too, so the shortage of runners can't block a release; the files are then attached to a release by hand (done).
- Release workflow on a version tag such as `v1.2.0` or `v1.2.0-beta.1`: run that script (arm64 only, ad-hoc signed, which is free), and attach the files to a draft GitHub release, to be published by hand (done, in `.github/workflows/release.yml`; tried with `v0.1.0-beta.1`). The tag sets the app's version number. GitHub had no free Mac for `v0.1.0` or `v0.1.1`, so both were built with the script on a local Mac and published by hand.
- An app icon: a pixel art hand painting a rainbow wave on a tilted page, a nod to early Mac paint apps, drawn from scratch (done). `swift scripts/draw-icon.swift` redraws it.
- Own tap `westernwand/homebrew-tap` with `Casks/wpaint.rb`. For `v0.1.0` it was `westernwands-paintbrush`; `cask_renames.json` moves people over. Install with `brew install --cask westernwand/tap/wpaint`, which adds the tap automatically.
- `scripts/update-cask.sh 1.2.0` updates the cask's version and sha256 after a release is published (done). Doing it automatically needs a key that lets this repo's workflow write to the tap.
- Cask contents:
  - `url` pointing at GitHub Releases, plus `sha256`.
  - `livecheck` with `:github_latest`.
  - `depends_on macos:` set to macOS 27, plus `depends_on arch: :arm64`.
  - A `zap` stanza that removes preferences, container and saved state.
  - `caveats` explaining the first-launch approval.
- First launch, unnotarized: macOS blocks the app once. Users approve it in System Settings, under Privacy & Security, with "Open Anyway". The README documents this, and quarantine is never stripped automatically.
- Free alternative: a formula in the same tap that builds from source with `swift build`. It has no Gatekeeper prompt because local builds aren't quarantined. It's slower to install, and users link the app into /Applications once.
- Updates: `brew upgrade`. Sparkle 2 is optional; its EdDSA update signing is free.
- CI checks: `brew audit --cask --strict --online`, `brew style`, and a test install on the macOS runner.
- Paid upgrade, if adoption warrants it ($99/yr Apple Developer Program): Developer ID signing and notarization. That gives a launch with no prompt and makes the app eligible for the official `homebrew/cask` repo, which rejects casks that fail Gatekeeper.
- Later: localization (String Catalog), help book, tablet pressure, layer masks and adjustment layers.

## After v1: editable text layers
- A text layer kind that keeps its attributed text and layout, renders with Core Text and caches the result. It stays sharp when transformed.
- Type directly on the canvas, and click a text layer to edit it again. A text inspector covers alignment, line spacing, box wrapping, an anti-aliasing on/off switch, and outline/shadow.
- Rasterize Layer converts a text layer to pixels. Merging, flattening and flattened exports rasterize text automatically. Text layers get a "T" badge in the layers panel.
- In `.wpaint`, a text layer saves its editable text and also a rendered PNG. Exporting to `.ora` keeps only the rendered pixels.

## Decisions needed
- Free route: prebuilt cask (one-time approval) or build-from-source formula, or both.
