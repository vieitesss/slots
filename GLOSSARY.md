# Slots

A macOS app for capturing what is on screen, marking it up, and copying it into any agent chat.

## Language

**Shot**:
One screen image captured by Slots, together with its **Markup** and optional **Comment**.
_Avoid_: Screenshot (in the model), capture, image

**Markup**:
Shapes, arrows, text, and freehand strokes drawn on top of a **Shot**'s image. Each piece stays editable on its own; the image underneath is never changed.
_Avoid_: Annotation, drawing

**Mark**:
One piece of **Markup** in the **Editor**: a shape, arrow, text or stroke.
_Avoid_: Annotation, item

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

**Palette**:
The panel the **Menu bar icon** or the Open palette **Hotkey** opens. It shows the **Slot chips**, the **Current Slot**'s stack of **Shots**, a large view and the **Comment** field.
_Avoid_: Slot browser, library window, picker, tray

**Select**:
Pick **Shots** in the **Palette** to **Copy** together.
_Avoid_: Mark, check, pick

**Editor**:
The sheet where a **Shot** gets **Markup**, a crop and its **Comment**.
_Avoid_: Annotator, edit window

**Control row**:
The **Editor**'s button row. It shortens in three steps: full, compact, icons.
_Avoid_: Toolbar

**Save**:
The **Editor** action that files a new **Shot** into the chosen **Slot**, or keeps the edits to a saved **Shot**.
_Avoid_: Done

**Copy + Save / Copy + Discard**:
Copy the **Shot** as shown, then **Save** it, or then discard it. Copy + Discard is for **Pending Shots** only. ⌘C runs Copy + Save.
_Avoid_: Copy and close

**Pending Shot**:
A captured **Shot** that is not yet filed into a **Slot**. Discarding it deletes it.
_Avoid_: Draft

**Copy**:
A PNG drawn at copy or drag time, never stored with the **Shot**. The kinds are Copy Image, Copy Comment, Copy Slot and Copy Slot Comments.
_Avoid_: Export, render, clip

**Drag-out**:
Dragging a **Shot** or a **Slot chip** into another app. It gives exactly what the matching **Copy** gives.

**Copy pill**:
The short notice at the bottom of the screen that says whether a **Copy** worked ("Image copied", "Couldn't copy").
_Avoid_: Toast (that is the delete-undo toast), notice, banner

**Re-capture**:
Retake the image of a saved **Shot**. The **Comment** and the **Shot**'s place in its **Slot** stay. **Markup** and crop are cleared. One undo restores all three.
_Avoid_: Retake, replace image

**Slot chip**:
The numbered chip for one **Slot**.

**Slot name hint**:
The callout that shows a **Slot**'s full name over or under its **Slot chip**.
_Avoid_: Tooltip

**Clear Slot**:
Delete all of a **Slot**'s **Shots**, after a confirmation, and reset its name to "Slot N".
_Avoid_: Empty, reset Slot

**QR content**:
The decoded content of a QR code in a **Shot**: a link (http or https only) or text.

**Grant**:
Give Slots a macOS permission, such as Screen Recording.
_Avoid_: Allow, enable

**Grant flow**:
The bar beside System Settings that asks the user to drag Slots into a permission list.
_Avoid_: Permission prompt

**Welcome card**:
The first-launch card with three steps: Permissions, Shortcuts, Open at login.
_Avoid_: Onboarding, setup wizard
