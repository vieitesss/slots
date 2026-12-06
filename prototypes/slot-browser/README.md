# PROTOTYPE: Slot browser (throwaway)

Answers the ticket "How should the menu bar icon and slot browser look and feel?". Not production code. State lives in memory and resets on every launch.

## Run

From the repo root:

```sh
swift run --package-path prototypes/slot-browser
```

Optional flags: `SlotsBrowserPrototype --variant A|B|C|D --open`.

Needs macOS 26 and Screen Recording permission for capture.

## Controls

- `⌘⇧1` opens Slots. It stands in for the shortcut the user records.
- `⌘⇧2` captures into the Current Slot.
- Click the menu bar icon to open the current variant. Right-click it for Capture and Quit.
- The black panel at the bottom left is scaffolding. Its arrows switch variants. Its toggles control whether viewing a Slot makes it Current and whether the icon shows the Current Slot number.

## Variants

- **A, Menu bar panel**: a glass panel under the icon. It has five Slot tabs and a grid of the viewed Slot.
- **B, Edge shelf**: a panel that slides in from the right edge. It shows all five Slots as filmstrips.
- **C, Native menu + window**: a real NSMenu with Slot submenus, plus a sidebar window.
- **D, Keyboard palette**: a compact centred palette with a Preview. On the left, a flat narrowing stack: the selected Shot is centred at full size, and each Shot further away is smaller and half hidden behind the one in front. Hovering a Shot brings it to the front at full size where it is; the others re-layer behind it. Scrolling over the stack moves the selection. Driven from the keyboard: `1`–`5` Slot, `↑↓` Shot, `⌘↑↓` reorder, `↩` edit, `⌘C` copy, `⌘⇧C` copy Slot, `⌫` delete, `⌘Z` undo, `⌘R` rename, `?` key hints, `Esc` close.

Capture hides the system cursor and draws its own cross, with dashed guide lines meeting at its centre. The app activates during capture so the cursor stays a cross, then hands focus back before grabbing.

All variants share the editor stub, drag-out, drag to reorder or move, Move to, delete with undo, rename, and Clear Slot with confirmation.
