# Quayside

A free, open-source Dock for the Mac, with live widgets beside your apps.

![The Quayside dock, with Notes magnified under the pointer](docs/dock.png)

- **Your apps**, starting with the ones already in your Mac's Dock. Icons grow under the pointer.
- **Nine widgets.** Click one for its quick job, or press and hold to open its card.
- **Fits your screen.** With many apps the icons shrink, so the bar never runs off the edge.
- **Stays out of the way.** It hides in full-screen apps, and can hide when a window needs the room.
- **Private.** No account, no tracking, no network access.

<img src="docs/clock.png" width="240" alt="Clock card"> <img src="docs/calculator.png" width="240" alt="Calculator card"> <img src="docs/activity.png" width="240" alt="Activity card">

## Build it

You need macOS 14 or later and Apple's command line tools with the macOS 26 SDK (`xcode-select --install`), or Xcode 26.

```sh
bash build.sh run
```

This makes `build/Quayside.app` and opens it. To keep it, drag it into Applications.

`bash build.sh test` builds the app and runs its checks.

## Use it

| To | Do this |
|---|---|
| Open an app | Click it |
| Pin an app | Drop it on the dock, or right-click a running app and choose Keep in Dock |
| Remove an app or widget | Right-click it |
| Change the order | Drag it |
| Open files with an app | Drop them on the app |
| Move files to the Trash | Drop them on the Trash |
| Open a widget's card | Press and hold it |
| Change settings or quit | Use the dock icon in the menu bar |

| Widget | A click | Its card |
|---|---|---|
| Now Playing | Plays or pauses | Previous, play, next |
| Clock | Opens Calendar | This month and world clocks |
| Battery | Opens Battery settings | Time left and charge cycles |
| Activity | Opens Activity Monitor | CPU, memory, storage |
| Timer | Starts or pauses | Presets and reset |
| Quick Note | Opens the card | A note, saved as you type |
| Calculator | Opens the card | A calculator that also takes the keyboard |
| Color Picker | Picks a color from the screen | The colors you picked |
| Password | Copies a new password | Length and symbols |

## Your Mac's own Dock

Quayside hides Apple's Dock while it is open. Before that, it saves your Dock settings in a small script. The script runs
when you quit, and also if Quayside crashes or is force quit. To keep both docks, turn off **Replace the Mac Dock** in Settings.

While hidden, Apple's Dock waits on the left edge, very small. In a full-screen app macOS can still bring it out there if you
push the pointer against that edge.

If your Dock is ever missing, open Quayside and quit it, or run:

```sh
sh ~/Library/Application\ Support/Quayside/restore-dock.sh
```

## Permissions

macOS asks the first time you open Downloads, and the first time you control Music or Spotify. Nothing else needs permission.

## Known limits

- No notification badges, window previews or minimized windows.
- The Trash icon always looks empty, because macOS does not let apps look inside it.
- Now Playing works with Music and Spotify, and shows a song from its next play, pause or track change.
- The dock is on the main display only.
- `build.sh` signs the app for your own Mac. To give the app itself to other people without a macOS warning, sign it with an
  Apple Developer ID (`SIGN_ID="Developer ID Application: …" bash build.sh`) and notarize it.

## License

[MIT](LICENSE). Quayside is not affiliated with Apple.
