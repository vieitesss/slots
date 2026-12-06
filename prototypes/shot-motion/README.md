# PROTOTYPE: Shot motion (throwaway)

Answers one question: **how should the Shot move between capture, Preview, and editor?**
Not production code. Nothing is saved; Slots are counters in memory.

**Verdict:** variant C (Morph) at 1× speed, with filing flying the Shot into the menu bar icon.
See [How should the Shot move between capture, Preview, and editor?](https://github.com/vieitesss/slots/issues/12).

## Run

```sh
swift run --package-path prototypes/shot-motion
```

Optional flags: `--motion A|B|C|D`, `--speed 0.2|0.5|1|1.5`, `--play` (plays the whole flow once at launch).
Grant Screen Recording when asked. Without it, demo captures use a drawn stand-in image.

## Motion variants

| | Name | What travels |
|-|-|-|
| A | Fade only | Nothing. Each surface fades out and the next fades in where it belongs. The baseline. |
| B | Fly | The Shot alone flies capture → Preview → editor; glass and panes fade in after it lands. Done flies it into the menu bar icon. |
| C | Morph | The glass travels with the Shot: the Preview card forms around it where it was captured, then morphs into the editor sheet while panes fade in. On Done the glass shrinks into the icon with it. |
| D | Arc | The Shot lifts (shadow, slight scale), curves, settles with a soft overshoot. Editor panes stagger in: sheet, tools, Comment, controls. |

Discard (B, C, D) drops the Shot a little, shrinks it, and fades it. Every way of filing (Done, a Slot button, copy, the 5 s auto-file) flies it into the menu bar icon, which briefly shows a tray glyph and then the Current Slot number.

## Controls

| Key | Action |
|-|-|
| ⌘⇧2 | Capture (direct crosshair: drag a region, click a window in Space mode, F or Return for full screen, Esc cancels) |
| ⌥⌘D | Demo capture of a random spot; sizes cycle tiny, small, medium, wide, full screen |
| ⌥⌘R | Replay the last Shot from the same spot |
| ⌥⌘O | Open the editor from the Preview (or click the Preview) |
| ⌥⌘P | Play the whole flow: capture, Preview, editor, type a Comment, Done |
| ⌥⌘← / ⌥⌘→ | Previous / next motion variant |
| ⌥⌘↓ / ⌥⌘↑ | Slower / faster (0.2× is for studying a curve) |
| ⌘↩ / ⌘⌫ / ⌘1–⌘5 | In the editor: Done, Discard, choose destination |

The black and yellow switcher panel is scaffolding, not design. It shows the phase, filed counts, and how long each transition took.

## Simulated

- Markup tools are inert icons; there is no Canvas.
- Copy writes PNG plus Comment to the pasteboard, then files the Shot into the Current Slot.
- A new capture while a Shot is still out files that Shot into the Current Slot at once.
