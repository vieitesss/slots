# Hotkeys use Carbon `RegisterEventHotKey`, with no package

**Hotkeys** register through Carbon `RegisterEventHotKey` directly, with no
package.

- Only ⌘ or ⌃ combinations, or a bare F1-F20, are accepted. Capture can never
  be cleared. On a duplicate, Capture wins. Recording a new **Hotkey** suspends
  the live ones.
- The **Preview**'s hover keys (⌘S, ⌘C, 1-5) are temporary hot keys, added on
  hover and removed on leave.

## Considered Options

- Taking key focus from the frontmost app for the **Preview**'s keys.
