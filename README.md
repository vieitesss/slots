# Slots

Slots is a macOS menu bar app for capturing screenshots, marking them up, commenting on them, and copying them into any agent chat.

Every capture becomes a Shot. You file each Shot into one of five numbered Slots, draw Markup over it, attach a Comment, and copy one Shot or a whole Slot. Copied images carry their Comments as text below the image, so the agent reads your notes along with the pixels.

## Requirements

- macOS 26 (Tahoe) or later, on Apple silicon or Intel.
- Screen Recording permission, to capture. Accessibility permission is optional.

## Install

```sh
brew install --cask vieitesss/tap/slots
```

Slots is signed but not notarized by Apple, so macOS blocks the first launch:

1. Open Slots from `/Applications`. macOS says it cannot verify the app. Choose **Done**.
2. Open **System Settings > Privacy & Security**.
3. Scroll to the message about Slots and choose **Open Anyway**.
4. Confirm with your password or Touch ID.

Repeat these steps after each upgrade.

To build from source instead, see [Build from source](#build-from-source).

## Use

On first launch, a welcome card walks you through the permissions and the two Hotkeys.

| Hotkey | Action |
| --- | --- |
| `⌘⇧2` | Capture an area of the screen. |
| `⌘⇧1` | Open the palette. |

You can rebind both in Settings. Clicking the Menu bar icon also opens the palette.

After a capture, a Preview appears in a screen corner until you file the Shot into a Slot or discard it.

In the palette:

| Key | Action |
| --- | --- |
| `1`–`5` | View a Slot. |
| `↑` `↓` | Select the previous or next Shot. |
| `↩` | Edit the selected Shot's Markup. |
| `⌘↩` | Write a Comment on the selected Shot. |
| `Space` | Mark or unmark the selected Shot. |
| `⌘C` | Copy the selected Shot, or the marked Shots. |
| `⌘⇧C` | Copy the whole Slot. |
| `⌘↑` `⌘↓` | Move the selected Shot within its Slot. |
| `⌫` | Delete the selected Shot. `⌘Z` brings it back. |
| `⌘R` | Rename the Slot. |
| `⌘,` | Open Settings. |
| `?` | Show all keys. |
| `Esc` | Close the palette. |

You can also drag a Shot out of the palette into any app that accepts images.

Slots keeps its library in `~/Library/Application Support/io.github.vieitesss.Slots` and the copied images in `~/Library/Caches/io.github.vieitesss.Slots`.

## Uninstall

```sh
brew uninstall --cask slots
```

To also delete your library and settings:

```sh
brew uninstall --zap --cask slots
```

## Build from source

You need Xcode 26 and [just](https://github.com/casey/just).

```sh
git clone https://github.com/vieitesss/slots.git
cd slots
just install
```

`just install` builds the Release app, copies it to `/Applications` and launches it. The project signs with the author's Apple Development team. To build on your own Mac, set your team in Xcode under **Signing & Capabilities**.

## License

[MIT](LICENSE)
