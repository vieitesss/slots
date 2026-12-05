# Markup uses our own model drawn with SwiftUI Canvas

**Markup** is stored in our own `Codable` model and drawn with SwiftUI `Canvas`. The Markup tools are designed from scratch to fit the editor: a vertical column beside the **Shot**. That design is the reason for owning the model. PaperKit only offers its own toolbar and its own editing UI, and the editor we want does not look like Apple's Markup.

## Considered Options

- **PaperKit**, Apple's system Markup framework. We chose it first because it gives selection, resize handles, text editing, undo, and a toolbar for free. A prototype on macOS 26 showed it works: the canvas and toolbar rendered, Markup serialised, and flattened output matched the canvas. We dropped it after judging that prototype, because the tools are to be designed from scratch and PaperKit's look cannot be replaced. It would also have tied stored Markup to a format Apple owns and versions.

## Consequences

- We build selection, handles, text editing, and undo ourselves. The tools ticket decides how each one behaves.
- We own a readable, testable Markup format.
- Each **Shot** still keeps its untouched original image plus a cached flattened image for output (copy, drag, thumbnail).
