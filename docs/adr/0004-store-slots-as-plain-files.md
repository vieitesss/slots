# Store Slots as plain files and JSON, not a database

Slots stores its data as plain files in Application Support. One `library.json` indexes the five **Slots**. Each **Shot** has its own folder holding a lossless original PNG, a `shot.json` with its crop, **Markup**, and **Comment**, and a cached flattened PNG. The data is small: five Slots, ordered lists of Shots, and one image plus a few fields per Shot. The **Markup** model is already `Codable` (ADR 0003). Plain files keep every Shot readable, easy to debug, and easy to back up with ordinary tools.

## Considered Options

- **SwiftData or Core Data.** Rejected: it adds an opaque store and schema migrations, and large image blobs fit a database poorly. Images would have to live outside it anyway, so the database would only hold the index and a few fields.

## Consequences

- We write our own crash safety:
  - Every write is atomic.
  - A Shot's folder is written before `library.json` points at it.
  - Launch deletes files nothing references.
- Each JSON file carries an integer `version`. Older files are migrated on load. A file newer than the app knows is never loaded or overwritten.
- Shots do not move on disk. Moving or reordering a Shot only rewrites `library.json`.
