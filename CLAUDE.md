# wpaint

A new Swift paint app for macOS, a spiritual successor to the original Paintbrush (sourceforge.net/p/paintbrush, by Michael Schreiber).

## Start here
- `PLAN.md` is the living plan and the source of truth for scope, milestones and decisions. Read it before starting work.
- When a step is finished or a decision changes, update `PLAN.md` in the same commit.
- Work through the milestones in order unless the user says otherwise.

## Fixed decisions (change only if the user asks)
- Name: **wpaint**, all lowercase, even at the start of a sentence. It was called "westernwand's Paintbrush" up to `v0.1.0`. "Paintbrush" now only means Michael Schreiber's original app.
- Bundle ID `io.github.westernwand.wpaint`. Cask token `wpaint`. Swift package and executable `wpaint`.
- Platform: macOS 27 minimum, Apple silicon (arm64) only, with no Intel builds and no availability checks for older macOS.
- License: GPLv3. Keep the original copyright notices and credit the original app in CREDITS.md.
- Rendering: Core Graphics. Write our own pixel code only for what it doesn't offer (flood fill, color picking, undo comparisons).
- Native format: our own package, `.wpaint` (a folder that macOS shows as one file; layout in PLAN.md). OpenRaster (`.ora`) is import and export only. PNG, JPEG, TIFF, BMP, GIF and HEIC are flattened exports.
- v1 text tool behaves like the legacy one: placed text becomes pixels. Editable text layers come after v1.
- Distribution is free:
  - GitHub repo `westernwand/wpaint`, plus the tap `westernwand/homebrew-tap` (cloned at `~/homebrew-tap`).
  - The cask is ad-hoc signed. There is no Apple Developer Program account.
  - Never strip quarantine automatically.

## Toolchain constraints
- The Command Line Tools (Swift 6.4, macOS 27.3 SDK) are the active toolchain. Don't switch it with `xcode-select -s`.
- Xcode 27.3 is installed but optional, for Instruments, the view debugger and SwiftUI previews. To use it for one command, prefix `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
- Run tests with `scripts/test.sh` (it passes arguments to `swift test`). Plain `swift test` fails intermittently with the Command Line Tools: `plugin for module 'TestingMacros' not found`.
- Test the engine with `scripts/test.sh --package-path Packages/PaintCore` and the app with `scripts/test.sh --package-path App`. `scripts/build-app.sh` puts the app in `build/`.
- Everything must build and test with the Command Line Tools alone:
  - Build the interface in code. No `.xib`, storyboard or asset catalog (those need Xcode).
  - Tests use Swift Testing (`import Testing`). XCTest is unavailable without Xcode.
  - In SwiftUI, don't use `@State`: its macro plugin only comes with Xcode. Use an `@Observable` model with `@Bindable`.
  - Use `iconutil` / `sips` for icons.

## Repo layout
- The original Paintbrush 2.x Objective-C source (SVN r165) was removed after feature parity. Read it at the tag `legacy-reference`, for example `git show legacy-reference:legacy/SWDocument.m`. Never rewrite history to purge it.
- `Packages/PaintCore/`: the engine (documents, layers, tools, file I/O).
- `App/`: the Mac app (AppKit shell, SwiftUI panels).

## History notes
- Converted from SourceForge SVN with one commit per revision. Each converted commit has a `git-svn-id:` trailer naming the SVN path and revision.
- The SVN side lines are archived as the tags `archive/svn-1.x`, `archive/svn-2.0` and `archive/svn-3.0`.
- `git log --follow legacy-reference -- legacy/<file>` traces a file back through its SVN history.
