# DualPane

Two things on one iPhone screen: any mix of **PDFs, websites and notes**, side by side or stacked. Notes can live in DualPane or be Markdown files in your Obsidian vault.

Everything stays on the device. There is no account, no server and no third-party code.

<p align="center"><img src="DualPane/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" alt="DualPane icon"></p>

## Features

- **Two panes, any content.** Drag the divider to resize, swap the panes, or double-tap a pane's header to fill the screen with it.
- **Workspaces.** Save as many pairs of panes as you like and switch between them.
- **Edge to Edge** uses the whole screen in portrait and landscape, with small see-through controls.
- **Web pane** with address bar and Google search. Videos play inside the pane.
- **PDF pane** that remembers your page.
- **Notes pane** that saves as you type, to DualPane or straight to a Markdown file.

## Notes, Obsidian and Apple Notes

Every notes pane starts as a note stored in DualPane. The **•••** button on the notes bar has the rest:

- **Open Markdown or Text…** edits an existing `.md` or text file in place.
- **Save a Markdown Copy…** exports the note without changing where it's stored.
- **Share to Apple Notes…** opens the share sheet with the note's text.
- **Make Internal Copy** stops editing the file and keeps the text in DualPane.

DualPane checks a file right before each save. If another app changed it, you choose whether to reload it, overwrite it, or save your version as a copy.

### Connect an Obsidian vault in iCloud

1. Set a pane to **Notes**, then **••• → Connect Obsidian Vault…**.
2. Go to **iCloud Drive → Obsidian** and select the *named vault folder inside it*, not the outer `Obsidian` folder.
3. Use **Open from [vault name]…** to search the vault or create a note.
4. **Open in Obsidian** jumps to the same note in the Obsidian app.

Apple Notes doesn't let other apps edit its notes, so that link is copy-only: share from DualPane to Notes, or export an Apple Note as Markdown and open the file in DualPane.

## Build

Requirements: Xcode 26 or later. The app runs on iOS 17 and newer.

To run it on your own iPhone, create `Config/Local.xcconfig` with your signing team, then open `DualPane.xcodeproj` and press **Run**:

```
DEVELOPMENT_TEAM = YOURTEAMID
```

Run the tests:

```bash
xcodebuild -project DualPane.xcodeproj -scheme DualPane \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath .build test
```

UI tests launch the app with `--ui-testing`, which uses temporary data and never touches saved workspaces.

## License

MIT. See [LICENSE](LICENSE).
