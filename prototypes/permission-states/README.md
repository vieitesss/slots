# PROTOTYPE: Permission states (throwaway)

Answers the ticket "How should the welcome window, drag bar, and missing-permission states look?". Not production code. State lives in memory and resets on every launch. The app icon is a placeholder until "What should the app icon look like?" is settled.

## Verdict

Chosen on 2026-12-07:

- **Welcome window: A, Paged card.** Three steps in order: Permissions (Accessibility, then Screen Recording), Shortcuts, Open at login. Then Done.
- **Drag bar: B, Side tab.** The same bar serves Accessibility and Screen Recording.
- **Warning mark: A, Orange dot.**
- **Capture panel: A, Centre HUD.**
- The drag bar keeps both its "Checking…" state and its "Not showing up yet" state.
- Slots asks for Accessibility, first and optional, so it can bring System Settings to the front and centre it. This reverses "What happens on first launch?", which had one welcome window and no Accessibility.

## Run

From the repo root:

```sh
swift run --package-path prototypes/permission-states SlotsPermissionPrototype
```

Flags:

- `--welcome A|B|C`, `--bar A|B|C`, `--mark A|B|C`, `--panel A|B|C` start each surface on a variant.
- `--granted` starts with Screen Recording on.
- `--ax` starts with Accessibility on.
- `--no-welcome` skips the Welcome window at launch.
- `--step 1|2|3` opens the Welcome window on that step.
- `--drag-flow` starts the drag flow at launch.

## Controls

- `⌘⇧2` captures. Without Screen Recording it shows the missing-permission panel. With it, a toast says the crosshair would start.
- `⌘⇧1` is the Open palette hotkey. It shows a toast.
- Left-click on the Menu bar icon shows a toast. Right-click opens the menu, which has "Allow Screen Recording…" while the permission is missing.
- The black panel at the bottom left is scaffolding:
  - The arrows switch the variant of each surface.
  - **Welcome** reopens the Welcome window.
  - **Drag flow** opens System Settings at Screen Recording and shows the drag bar.
  - **Grant now** and **Revoke** flip the simulated Screen Recording permission. **AX** flips the simulated Accessibility permission.
  - **Drop takes** or **Drop stalls** decides what a drop does. "Takes" grants after 1.8 s. "Stalls" shows the stalled state after 5 s.
  - **Slot N** cycles the Current Slot shown in the Menu bar icon.
  - **⌘⇧2 held** and **⌘⇧1 held** pretend another app holds the default hotkey.

The drag carries only a string, so System Settings rejects it, and the real Screen Recording list never changes. The prototype treats a drag that ends over the System Settings window as a drop. "Allow…" really opens System Settings, but the permission itself is simulated.

Every "Allow…" brings the System Settings window to the front, whether it was behind other windows, minimised, off screen, or closed. When Slots has Accessibility, the window is also centred on the screen under the pointer. Moving another app's window needs Accessibility, so:

- The Welcome window's first step asks for Accessibility first, then Screen Recording. Accessibility is optional, and Continue does not wait for it.
- The Accessibility grant itself opens System Settings without centring it. Every later grant, including Screen Recording, opens it centred.
- Without Accessibility, the prototype quits System Settings and opens it again. That brings the window to the front, but macOS puts it back where it was last saved, not in the centre.

Accessibility is simulated (the **AX** toggle). The centring is real. It works only when the prototype runs from a terminal that really has Accessibility.

## Variants

### Welcome window

The Welcome window is a sequence of three steps. Every variant shows the same steps in the same order:

1. **Permissions**: Accessibility, then Screen Recording. Continue is always enabled. While Screen Recording is off, a line says it can be turned on later from the Menu bar icon.
2. **Shortcuts**: the Capture and Open palette recorders. Continue is disabled until the Capture hotkey is registered.
3. **Open at login**: the toggle, then Done. Done collapses the window into the Menu bar icon.

Steps 2 and 3 have Back. Return presses Continue or Done. Each step slides in from the side it comes from. After a grant, the Welcome window comes back in front of System Settings.

- **A, Paged card**: one centred card. The icon and title on top, the step below, page dots and the buttons at the bottom.
- **B, Sidebar steps**: the icon, name, and pitch on the left, above a list of the three steps. Passed steps get a check. The current step's content and buttons are on the right.
- **C, Hangs from icon**: a narrow panel under the Menu bar icon, with a tail and a three-segment progress bar. The permissions are full-width banners, with Screen Recording in orange. The hotkeys are large keycaps.

### Drag bar

- **A, Strip under window**: a wide capsule centred under the System Settings window.
- **B, Side tab**: a narrow tab at the right edge of the window, with chevrons that point into it.
- **C, Chip over list**: a small chip inside the window, over the app list, with a bobbing arrow.

Each bar has four states: waiting, checking, stalled, and granted. The same bar serves both permissions; only the granted line names the permission.

### Warning mark

- **A, Orange dot**: an orange dot on the top-right corner of the `N.square` icon.
- **B, Template notch**: a notch cut out of the icon's corner, holding a small `!`. It stays a template image.
- **C, Trailing triangle**: a small warning triangle after the icon.

### Capture panel

- **A, Centre HUD**: a glass panel in the middle of the screen, with Not now and Allow….
- **B, Hangs from icon**: a small panel under the Menu bar icon.
- **C, Cursor toast**: a pill at the cursor that fades after 4 s unless hovered.

In every variant, `Esc` closes the panel, `↩` starts the drag flow, and a click outside closes it.
