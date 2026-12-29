# DualPane: notes for working on this repo

An iPhone app that shows two panes at once: PDFs, websites and notes. `README.md` describes the features for users.

## Layout

| Path | What |
|---|---|
| `DualPane/App` | App entry point and `RootView` |
| `DualPane/Features` | One folder per screen or pane type |
| `DualPane/Models` | SwiftData models: `Workspace` has two `PaneState`s |
| `DualPane/Services` | File permissions, note files, Obsidian vault |
| `DualPaneTests`, `DualPaneUITests` | Unit and UI tests |
| `Config` | `Info.plist` and build settings. `Local.xcconfig` holds the signing team and is not in git |

The Xcode project uses synchronized folders: files added on disk join the target automatically.

## Working conventions

- Persistence changes must be additive: new `PaneState` and `Workspace` fields are optional or have defaults.
- User-facing text uses plain words.
- Commit subjects are written for users.
