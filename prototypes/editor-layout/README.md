# Editor layout prototype

> **PROTOTYPE. Throwaway code.** This answers one question for the wayfinder ticket "How should the editor be laid out and sized?" (issue #10). Do not build on it.

It shows four layouts for the editor on macOS 26 with real Liquid Glass. Every layout keeps the direction from the capture-flow prototype:

- The Shot is centred horizontally, near the top of the screen.
- The Comment ("Add a comment") sits directly below the Shot.
- A column of placeholder Markup tools sits to the Shot's left.

The four layouts differ in what surface sits behind the parts and where the controls go.

| Variant | Surface | Where the controls are |
| --- | --- | --- |
| A | One glass sheet holds the Shot, the Comment, and a row of controls. | Slot chips on the left of the row. Re-capture, Copy, Discard, and Done on the right. Crop sits at the bottom of the tool column. |
| B | No container. The screen dims behind the editor. | An action column on the right mirrors the tool column: Done, Copy, Crop, Discard or Re-capture, then the Slots 1 to 5. |
| C | No container. | A glass header bar above the Shot, laid out like a sheet: Discard or Re-capture and Crop on the left, the Slots in the middle, Copy and Done on the right. |
| D | One card: the Shot on top, a chat-style composer below it. | The composer's footer holds a destination menu, crop, re-capture, Discard, Copy, and Done. |

## Run

```sh
swift run --package-path prototypes/editor-layout
```

Grant Screen Recording permission to see real screen content in the Shot. Without it, the Shot shows a drawn stand-in screen.

Optional flags:

| Flag | Effect |
| --- | --- |
| `--variant A` | Start on variant A, B, C, or D. |
| `--size medium` | Start at a Shot size: `tiny`, `small`, `medium`, `wide`, `tall`, or `full`. |
| `--saved` | Open a saved Shot rather than a new one. |
| `--shots DIR` | Self-check: capture every variant at every size into `DIR` as PNG files, then quit. Add `--only AB` to limit the variants. Do not use the Mac while it runs. |

## Use the switcher

A black and yellow panel at the bottom-right of the screen is scaffolding, not part of the design. Use it to:

- Step through the variants, Shot sizes, new or saved Shot, and the small-Shot rule (actual size or enlarge up to 3×).
- Read the size and scale the Shot is shown at.
- Reopen the editor, take another region of the screen, or fill in a long Comment.

## Keys

| Keys | Action |
| --- | --- |
| ⌥⌘← / ⌥⌘→ | Previous or next variant |
| ⌥⌘↑ / ⌥⌘↓ | Previous or next Shot size |
| ⌘↩ | Done |
| ⌘⌫ | Discard (new Shots only) |
| ⌘1 to ⌘5 | Pick the destination Slot (new Shots only) |

## What is simulated

- **Done** on a new Shot files it into the chosen Slot. The next time the editor opens, it shows a saved Shot.
- **Re-capture** hides the editor for a moment and swaps in another part of the screen. It keeps the Comment and clears the crop. An Undo appears afterwards.
- **Copy** puts the image and the Comment on the clipboard.
- **Crop** keeps the whole image underneath.
- **Markup tools** can be selected but do not draw. Their design is a separate ticket.
