# Markup tools prototype

> **PROTOTYPE. Throwaway code.** This answers one question for the wayfinder ticket "What should the Markup tools look like and how should they behave?" (issue #11). Do not build on it.

The prototype puts working Markup tools into the editor layout chosen in "How should the editor be laid out and sized?" (issue #10). That layout is one glass sheet with the Shot, the Comment, and a control row, plus a tool column on the left. It runs on macOS 26 with real Liquid Glass.

Markup is our own `Codable` model, in image points, drawn with a SwiftUI `Canvas` over an unchanged image. Copy uses the same drawing code to produce the flattened image.

## Variants

All three variants share the tools, the keys, the drawing, and undo. They differ in how a mark gets selected and where its style is set.

| Variant | Picking marks | Tool after a mark | Where style lives |
| --- | --- | --- | --- |
| A: Select tool · style popover | Only the Select tool (V) picks marks. A drawing tool draws over existing marks. | Stays on until Esc or V. | A colour swatch in the column opens a popover with colour, weight, fill, and loupe zoom. |
| B: No Select tool · palette in column | Any tool picks a mark you click. Dragging on empty space draws. ⌥-drag draws over a mark. | Always some drawing tool. | A palette sits in the column under the tools, always visible. |
| C: One-shot tools · bar at the mark | Like A. | Returns to Select after one mark. Click the tool again, or press its key again, to keep it on (lock glyph). | A glass bar appears above the selected mark: colour, weight, fill or zoom, and Delete. The swatch popover is also there. |

## Run

From the repository root (or the `prototype/markup-tools` worktree):

```sh
swift run --package-path prototypes/markup-tools
```

Grant Screen Recording permission to see real screen content in the Shot. Without it, the Shot shows a drawn stand-in screen.

| Flag | Effect |
| --- | --- |
| `--variant A` | Start on variant A, B, or C. The default is C, the chosen one. |
| `--size medium` | Start at a Shot size: `tiny`, `small`, `medium`, `wide`, `tall`, or `full`. |
| `--saved` | Open a saved Shot rather than a new one. |
| `--crop both` | Start on a crop design: `margin`, `redraw`, or `both`. The default is `both`. |
| `--shots DIR` | Self-check: draw and move marks through the pointer code, capture each variant with sample Markup and each crop design, write `flattened.png` and `markup.json` to `DIR`, then quit. Do not use the Mac while it runs. |

## Use the switcher

The black and yellow panel at the bottom-right of the screen is scaffolding, not part of the design. It shows the active tool, the current style, the selected mark, the number of marks, and the undo and redo depth. Use it to:

- Step through the variants, Shot sizes, crop designs, and new or saved Shot.
- Fill the Shot with sample Markup (one mark of every kind), or clear it.
- Log the Markup model as JSON to the terminal.

## Tools and keys

Every key sits under the left hand, so the right hand stays on the mouse.

| Tool | Key | Notes |
| --- | --- | --- |
| Select | V | A and C only. |
| Rectangle | R | Shift draws a square. Filled hides what is under it (the redaction tool). |
| Ellipse | E | Shift draws a circle. Can be filled. |
| Line | S (straight) | Shift snaps to 45°. |
| Arrow | A | Shift snaps to 45°. |
| Text | T | Click to type. Filled gives the text a coloured label. Weight sets the size. |
| Pen | D (draw) | Shift draws a straight stroke. |
| Highlighter | F | Translucent, wide. Shift draws a straight stroke. Starts yellow. |
| Loupe | Z (zoom) | Always round. Magnifies what is under its centre. Zoom is 1.5×, 2×, 3×, or 4×. |
| Crop | C | Starts or cancels a crop. |

| Keys | Action |
| --- | --- |
| ⌫ or Forward Delete | Delete the selected mark. |
| Arrow keys | Nudge the selected mark by 1 pt. Shift nudges by 10 pt. |
| Return | Edit the selected text mark. While editing, Return or Esc finishes. |
| Esc | Cancel crop, else deselect, else go back to Select (A and C). In the Comment, leave it. |
| Tab / ⇧Tab | Move into the Comment from the Shot, or back out to the Shot. |
| ⌘Z / ⌘⇧Z | Undo or redo Markup, crop, and Re-capture. In the Comment, they undo typing instead. |
| ⌥⌘← / ⌥⌘→ | Previous or next variant. |
| ⌥⌘↑ / ⌥⌘↓ | Previous or next Shot size. |
| ⌘↩ / ⌘⌫ / ⌘1 to ⌘5 | Done, Discard, and destination Slot, as in the layout prototype. |

Behaviour shared by every variant:

- A new mark becomes selected.
- Drag a handle to resize. Shapes have eight handles; lines and arrows have one at each end; text has one that scales the font.
- Double-click a text mark to edit it. With the Text tool, a single click on a text mark edits it.
- An empty text mark is removed when editing ends.
- Each tool remembers its own style: colour, weight, fill, and zoom. Changing the style with no mark selected sets it for the next mark of the active tool (or the last tool picked). Changing it while a mark is selected restyles that mark and becomes its tool's style.
- One undo stack covers drawing, moving, resizing, restyling, deleting, text edits, applying a crop, and Re-capture. It lasts until Done.
- The editor opens with nothing focused, so letter keys pick tools. Tab or a click moves into the Comment; Tab or Esc leaves it.

## Crop designs

All three share the same box. It is drawn above the Shot and is not clipped to it, so handles at the image edge stay whole. Corners have 30 pt hit squares with white brackets. Each whole edge is a 16 pt band that resizes that side. Dragging inside the box moves it. Thirds guide the eye.

| Design | What changes |
| --- | --- |
| `margin` | While cropping, the image shrinks to leave 22 pt of room on every side, so a handle at the image edge has space to grab. |
| `redraw` | The image keeps its size. Dragging anywhere outside the box draws a new box from that point. |
| `both` | Room around the image, and dragging outside the box draws a new one. Dragging in the room clamps to the image edge. |

## What is simulated

- **Copy** puts the flattened image (Markup drawn in, crop applied, full resolution) and the Comment on the clipboard.
- **Crop** keeps the whole image and all Markup underneath. Markup outside the crop is hidden, not deleted. While cropping, the whole image shows with its Markup.
- **Re-capture** swaps in another part of the screen, keeps the Comment, and clears Markup and crop. The Undo chip and ⌘Z undo the same step and restore them. The chip shows while Re-capture is the last change.
- **Done**, **Discard**, and the Slots behave as in the layout prototype.

## Decisions from trying it

- Variant C: one-shot tools that return to Select after one mark, a lock on a second press, and a style bar at the selected mark.
- Tool keys sit under the left hand.
- Each tool remembers its own style.
- Re-capture joins the undo stack. The Undo chip and ⌘Z both undo it.
- The editor opens with nothing focused. Tab reaches the Comment.
- Crop: room around the image while cropping, and dragging outside the box draws a new one (`both`).
