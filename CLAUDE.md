# DualPane: notes for working on this repo

An iPhone app that shows two panes at once: PDFs, websites and notes. `README.md` describes the features for users.

## Layout

| Path | What |
|---|---|
| `DualPane/App` | App entry point and `RootView` |
| `DualPane/Features` | One folder per screen or pane type |
| `DualPane/Models` | SwiftData models: `Workspace` has two `PaneState`s |
| `DualPane/Services` | File permissions, note files, Obsidian vault, backup, `Updater` |
| `DualPaneTests`, `DualPaneUITests` | Unit and UI tests |
| `scripts` | IPA packaging, `build.json` (read by the in-app update check), `apps.json` (SideStore/AltStore source) |
| `.github/workflows/build.yml` | Unit tests and the IPA. A push to `main` refreshes the `nightly` release; a `v*` tag makes a full release |
| `Config` | `Info.plist` and build settings. `Local.xcconfig` holds the signing team and is not in git |

The Xcode project uses synchronized folders: files added on disk join the target automatically.

## Build and test

```bash
xcodebuild -project DualPane.xcodeproj -scheme DualPane \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath build/dd test
scripts/package-ipa.sh      # unsigned IPA into dist/
```

## Working conventions

- Pushing to `main` publishes a nightly that people install, so keep `main` building and tested.
- The app usually runs inside LiveContainer. There, app extensions, App Intents, custom URL schemes and document types don't register, updating restarts the process, and several apps can share one app group.

- Persistence changes must be additive: new `PaneState` and `Workspace` fields are optional or have defaults.
- User-facing text uses plain words.
- Commit subjects become the in-app "What's New" list. Write them for users.
