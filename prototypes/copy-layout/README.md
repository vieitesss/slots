# PROTOTYPE: Copy layout (throwaway)

Answers one question: **does the copy layout from
[What exactly gets copied for a shot and for a slot?](https://github.com/vieitesss/slots/issues/6)
paste everywhere, and which Copy Slot layout wins?** See
[Does the final copy layout paste everywhere?](https://github.com/vieitesss/slots/issues/13).

**Verdict:** one file per Shot, always. Every target tested pasted all 5 images of a 5-Shot
Slot. The combined image and the Auto rule are dropped.

Not production code. Shots live in memory. Copies write temp PNGs to
`~/Library/Caches/slots-copy-layout-prototype/Copies/<copy id>/`, which nothing cleans up.

## Run

```sh
swift run --package-path prototypes/copy-layout
```

`--dump <dir>` writes every output PNG (Copy, per-file Copy Slot, combined Copy Slot, and a
shrunk combined image) to `<dir>` and exits, with no window.

## What it does

- **Left:** the Slot. It starts with five sample Shots rendered at 2× with small UI text: a
  full-screen Retina Shot (3024×1964), a window, a small error toast, a tall narrow list with
  no Comment, and a dashboard. Drop image files on the list, or use **Add images…**,
  **Capture region**, or **Full screen** (`screencapture`) to add real Shots. **Presets**
  switches between 5, 3, 2, 1, and 0 Shots.
- **Middle:** the selected Shot's Comment, the five copy actions, and the Copy Slot layout:
  **Combined image**, **One file per Shot**, or **Auto**. Auto picks the combined image only
  when every Shot keeps at least the threshold share of the detail it would keep in its own
  file once the chat shrinks both images to the target long edge. The table shows the numbers.
  **Band tuning** changes the minimum font, the font divisor, the minimum band width, and the
  combined aspect.
- **Right:** the files the last copy wrote, optionally shrunk the way a chat shrinks them, and
  what is on the clipboard now, item by item.

| Key | Action |
|-|-|
| ⌥⌘C | Copy (selected Shot, Comment band, no `x/y`) |
| ⌥⌘I | Copy Image |
| ⌥⌘T | Copy Comment (plain text) |
| ⌥⌘S | Copy Slot (current layout) |
| ⌥⌘K | Copy Slot Comments (plain text) |
| ⌥⌘← / ⌥⌘→ | Previous / next Copy Slot layout |

Every image copy writes one clipboard item per file: a `public.file-url` to the temp PNG plus
the same PNG as `public.png`. No text rides with an image.

## Hand-test matrix

For each target: do all images arrive, is the Comment band readable after the target shrinks
the image, and do the plain-text actions paste as expected?

| Target | Copy | Copy Slot: combined | Copy Slot: per file | Copy Comment / Slot Comments |
|-|-|-|-|-|
| claude.ai (Safari) | | | | |
| claude.ai (Helium) | | | | |
| chatgpt.com | | | | |
| gemini.google.com | | | | |
| x.com | | | | |
| Claude Code (Rex) | | | | |
| Claude Code (Ghostty / iTerm2) | | | | |
| Codex (Cmd+V, Ctrl+V) | | | | |
| Terminal.app | | | | |
| Slack | | | | |
| Claude desktop | | | | |
| ChatGPT desktop | | | | |
| Cursor | | | | |
