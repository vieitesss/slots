# Markup uses PaperKit, not our own model

**Markup** is drawn and stored with PaperKit, Apple's system Markup framework, limited to rectangle, ellipse, line, arrow, text, freehand pen, highlighter, and loupe. It is the Markup users already know from macOS screenshots, and it gives selection, resize handles, text editing, undo, and the toolbar for free. Because it ships with macOS it does not break the rule of no third-party packages, but it does tie stored Markup to a format Apple owns and versions.

## Considered Options

- **Our own Markup model** (`Codable` shapes drawn with SwiftUI `Canvas`). Rejected for v1: we would own a readable, testable format, but we would also have to build selection, handles, text editing, undo, and the toolbar. It stays the fallback if PaperKit proves too rigid on macOS.

## Consequences

- Each **Shot** keeps its untouched original image and a cached flattened image next to the PaperKit data. Output (copy, drag, thumbnail) uses the flattened image.
- If the stored Markup comes from a newer PaperKit version than the running macOS can read, the **Shot** shows the flattened image and its Markup is read-only.
- Moving away from PaperKit later means converting every stored **Shot**'s Markup, or flattening it.
