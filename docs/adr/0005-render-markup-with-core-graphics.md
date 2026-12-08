# Render Markup with Core Graphics, not SwiftUI ImageRenderer

The code that draws **Markup** is written once against `CGContext`. The live editor's SwiftUI `Canvas` calls it through `withCGContext`, and export draws the same code into a bitmap context on a background task. Text marks and the **Comment band** use Core Text, so the editor and the copied image match. One function, `render(shot, band:)`, produces the cached flattened image, Copy, and drag-out. We chose this because flattening a full-resolution **Shot**, or every Shot in a **Slot** for Copy Slot, must not stall the UI, and `ImageRenderer` runs only on the main actor.

## Considered Options

- **SwiftUI `GraphicsContext` plus `ImageRenderer`.** The Markup prototypes used it, and the code is simpler to write. Rejected because export would run on the main actor, so a 5K Shot or a 5-Shot Copy Slot would freeze the editor or the palette while it renders.
