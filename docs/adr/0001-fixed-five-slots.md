# A fixed set of five Slots

Slots has exactly five **Slots**, numbered 1–5, that always exist and may be empty. Users rename them and clear them, but never create or delete them. A fixed set removes every creation, naming, and deletion decision from the capture flow, so filing a **Shot** is a choice among five known places instead of a choice that may also create a new one.

## Considered Options

- **User-created Slots** that are deleted when their last **Shot** leaves. Rejected: every capture would need "new or existing?", Slots would need generated names, and empty-Slot edge cases (moving the last Shot out, deleting the **Current Slot**) would need confirmations and fallbacks.
- **A configurable count (3–5).** Rejected for v1: it adds a setting and an edge case (shrinking the count while the removed Slots still hold Shots) for little gain.

## Consequences

- Reusing a Slot for a new task needs an explicit **Clear Slot** action, which deletes its Shots and resets its name to "Slot N".
- Slot numbers 1–5 are stable, so they can map to number keys and hotkeys.
