# Slots

A macOS app for capturing what is on screen, marking it up, and copying it into any agent chat.

## Language

**Shot**:
One screen image captured by Slots, together with its **Markup** and optional **Comment**.
_Avoid_: Screenshot (in the model), capture, image

**Markup**:
Shapes, arrows, text, and freehand strokes drawn on top of a **Shot**'s image. Each piece stays editable on its own; the image underneath is never changed.
_Avoid_: Annotation, drawing

**Comment**:
Free text attached to a **Shot**, kept separate from its pixels.
_Avoid_: Note, caption, annotation

**Comment band**:
The strip under a copied image where its **Comment**, or a **Slot**'s **Comments**, are drawn as text.
_Avoid_: Caption

**Slot**:
One of a fixed set of numbered, renamable places, holding an ordered list of zero or more **Shots**. Each **Shot** belongs to exactly one **Slot**.
_Avoid_: Collection, album, folder

**Current Slot**:
The one **Slot** that a newly captured **Shot** goes into by default.
_Avoid_: Active slot, default slot, selected slot

**Preview**:
The small floating image of a just-captured **Shot**, shown in a screen corner until the **Shot** is filed into a **Slot** or discarded.
_Avoid_: Thumbnail, toast, popup

**Menu bar icon**:
The app's icon in the macOS menu bar, the always-available entry point to Slots.
_Avoid_: Toolbar icon, tray icon, status item

**Hotkey**:
A system-wide keyboard shortcut that triggers a Slots action whatever app is in front. Keys that work only inside a Slots window are not **Hotkeys**.
_Avoid_: Global shortcut, keybinding
