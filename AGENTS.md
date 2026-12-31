# AGENTS.md

Guidance for AI agents working in this repository.

## Layout

- `ios/Daypad/`: the SwiftUI app. The `Daypad` target builds it for iPhone and `DaypadMac` builds it for the Mac.
- `ios/DaypadMac/`: the Mac app's sidebar, text pages for the Tasks page's panes, sections and lists (built on the `swift-vim-mode` package), row keys, in-row typing and shortcut list.
- `ios/DaypadWidget/`: the iPhone widget.
- `ios/PadCLI/`: the `pad` command (`list`, `add`, `tick`, `untick`, `rm`).
- `ios/Shared/`: code shared by all of them. `ios/DaypadTests/`: unit tests. `ios/DaypadUITests/`: iPhone UI tests and the accessibility audit at the largest text size.
- [docs/sync.md](docs/sync.md): the file layout and how the apps and `pad` start days and merge conflicts. Read it before changing `ios/Shared/Box.swift` or `ios/Shared/Pad.swift`.

## Commands

- `make test`: run the unit and UI tests in the iPhone simulator. CI runs it on every pull request and push to `main`.
- `make mac`: build, install and open `Daypad.app`, and install `pad`.

## Build and test

The Xcode project is generated from `ios/project.yml` by xcodegen and is not tracked.

`cd ios && make test` works in a normal terminal. In a sandboxed agent shell it fails with `external macro implementation type ... could not be found`, because Swift macro plugins cannot run there. Run this from `ios/` instead:

```bash
xcodegen generate >/dev/null && xcodebuild -project Daypad.xcodeproj -scheme Daypad -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build -IDEPackageSupportDisableManifestSandbox=1 OTHER_SWIFT_FLAGS='$(inherited) -Xfrontend -disable-sandbox' test
```

The run passed when the output contains `** TEST SUCCEEDED **`. No git hook runs the tests, so run them locally after any Swift change.

To check that the Mac app and `pad` still build, run this from `ios/`:

```bash
xcodegen generate >/dev/null && xcodebuild -project Daypad.xcodeproj -scheme DaypadMac -destination 'platform=macOS' -derivedDataPath build -IDEPackageSupportDisableManifestSandbox=1 CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- CODE_SIGN_ENTITLEMENTS= OTHER_SWIFT_FLAGS='$(inherited) -Xfrontend -disable-sandbox' build
```

## Rules

- Pass `-disable-sandbox` and `-IDEPackageSupportDisableManifestSandbox=1` on the command line only. Never add them to `ios/project.yml` or a Makefile.
- Use the simulator only. `make ios` and `make -C ios install` install on a physical iPhone, and `make mac` installs on the owner's Mac. Leave them to the repo owner.
- After driving the simulator with `axe`, release any held touch, then stop the helper it leaves running: `pkill -f "axe hid-broker --udid <UDID>"`. Exit code 1 means none was running. Do this before you report done.
- Every new field on `Prefs` in `ios/Shared/Model.swift` must be optional, so existing `prefs.json` files still decode.
- Daypad has other users. Rex, AeroSpace and Neovim behavior belongs in the owner's own config. Daypad only offers general hooks, such as `daypad://` links and `pad`.
- Task, section and list screens should match. When you change spacing, text size or row actions on one, change the others too, or say why not.
- Before you replace or move a view, list its gestures, haptics, menu actions and layout. Keep each one unless the request removes it, and report any you drop.
- No code comments in Swift.
- US spelling in code, strings and docs.
- Conventional Commit subjects, for example `feat(ios): ...` or `fix: ...`.
- Do not run `git add`, `git commit` or `git push`. The repo owner commits.
