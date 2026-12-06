# PROTOTYPE: Palette Comment and edit (throwaway)

Answers the ticket "How do you comment on and edit a Shot from the palette?". Not production code. State lives in memory and resets on every launch.

It is the keyboard palette from `prototype/slot-browser`, with the other browser variants removed. Double-click no longer opens the editor anywhere. The editor is still the stub; its real layout lives in `prototype/editor-layout`.

## Run

From the repo root:

```sh
swift run --package-path prototypes/palette-comment SlotsPaletteCommentPrototype --open
```

Add `--variant A|B|C` to start on a variant. `--open` opens the palette at launch.

## Controls

- `⌘⇧1` opens the palette. `⌘⇧2` captures into the Current Slot.
- The black panel at the bottom left is scaffolding. Its arrows switch variants, and it shows whether the Comment has focus and the selected Shot's Comment.

## Variants

- **A, Inline Comment + Edit button**: the Comment under the large view is always a text field. `Tab` or a click puts the cursor in it; `⌘↩`, `Esc`, or `Tab` leaves. It saves as you type, and `↩` adds a line, as in the editor. The footer holds `Copy ⌘C` and `Edit ↩` buttons that name their keys.
- **B, Composer + hover toolbar**: the Comment is read-only text. `Tab`, or a click on the Comment, opens a chat-style glass composer over the bottom of the Shot: `↩` saves, `⇧↩` adds a line, `Esc` cancels. Hovering the large view shows a toolbar with Comment, Edit, and Copy.
- **C, Focus in place**: `↩` (or a click on the large view) focuses the Shot inside the palette. The chips and stack go away, the Shot grows, and the cursor is in the Comment. A row holds `Copy ⌘C`, `Edit ⌘E`, and `Done ⌘↩`. `Esc` or `Done` goes back to the stack.

In every variant, the palette opens with no text focus, so `1`–`5`, arrows, and `⌫` keep working until you choose to write.
