# PROTOTYPE: capture flow (throwaway)

Throwaway app for the Wayfinder ticket "How should capture, markup, comment, and save look and feel?".
It is not production code. Delete it once the ticket is resolved.

```sh
swift run --package-path prototypes/capture-flow
# start with specific variants:
swift run --package-path prototypes/capture-flow SlotsCaptureFlowPrototype --capture B --preview C --editor A
```

Press ⌘⇧2 (or use the menu bar icon) to capture. The black panel at the bottom left switches variants.
State is in memory only.

`--selftest` opens every editor and Preview variant on a synthetic Shot, saves window captures and the flattened output to `/tmp/protoshots`, then quits.
