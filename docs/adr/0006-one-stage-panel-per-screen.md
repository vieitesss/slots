# One stage panel per screen hosts every transient surface

Capture, the **Preview**, the editor, and the palette are all drawn on one transparent, borderless, non-activating `NSPanel` per screen, called the stage. They are not separate windows. The **Shot** travels between these surfaces with the glass around it (the Morph motion), and that only looks right when one view moves inside one window. Settings and the welcome window are ordinary SwiftUI `Window` scenes.

## Consequences

- The stage takes mouse clicks only over a visible surface. It toggles `ignoresMouseEvents` by hit region, so the rest of the screen stays clickable while a Preview or the editor is showing.
- A Slot's name hint draws in its own click-through, never-key panel one level above the stage, so it can hang past the edge of the window holding the chip.
- The stage becomes key without activating Slots, the way Spotlight does. When the editor or palette closes, keystrokes return to the app that was in front. Slots activates only for Settings and the welcome window.
- The stage must not be ordered out between Shots, and its window animations stay off (`animationBehavior = .none`). Otherwise AppKit's fade hides the start of the next flight.
