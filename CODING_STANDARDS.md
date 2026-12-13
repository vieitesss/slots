# Coding standards

Judgement rules for review. Mechanical rules live in `scripts/check`: a build warning there fails the gate, so these cover only what no compiler catches. Check every rule against every changed file.

## Key routing reads Comment focus everywhere

Every path a key travels (the panel's key handler, a local event monitor, a menu equivalent, a hotkey) asks the same question first: is the Comment being typed in? While it is, the key belongs to the text field, except the keys `PaletteKeyRules` names as working during typing. A new key path, or a change to one, reads the same Comment-focus state as the existing paths, through `PaletteKeyState`, and gets a rule test in `SlotsKit/Tests` for the focused case.

_Look for_: a key handled in one path that skips the focus check the others make; a key that types into the Comment and also fires a panel action.

## A replaced Task or Timer goes quiet

When work is replaced or dismissed (a new capture over an old one, a closed panel, a cancelled drag, a newer render), the old `Task` or `Timer` stops acting. Cancel it where it is replaced, and have it check `Task.isCancelled` or a generation token before every effect it has after an `await` or a delay: before it writes state, moves a window or touches the pasteboard.

_Look for_: a stored `Task` reassigned without the old one cancelled; an effect after an `await` with no cancellation or token check; a `Timer` that outlives the window it animates.

## Traps guard caller contracts only

`precondition` and `fatalError` state a promise between pieces of code, such as a Slot number in 1 through 5 passed by the app's own Slot buttons. Anything a user, a file or another app can supply is validated and handled: `library.json` and `shot.json` from disk, pasteboard and drop contents, typed names and Comments, hotkey bindings from defaults. Handle a bad value with a thrown error, a refused drop, or the default.

_Look for_: a trap, a force unwrap or a `try!` whose input traces back to disk, the pasteboard, a drop, the keyboard or saved defaults.

## Test seams are per instance

A hook that lets a test hold or observe the code (a seam, a clock, a fake pasteboard) belongs to the instance under test, passed in or set on that instance, as `FlattenedCache.holdSeam(for:_:)` is. A `static` seam leaks between tests running in parallel: one test's hold reaches another's Store, and the suite hangs.

_Look for_: a `static var` or global that a test sets; a seam with no scope narrower than the process.

## Comments explain only what code cannot

Keep a comment only for a proven platform or vendor quirk, an issue, RFC or ADR link that explains a constraint, a lint suppression for a faulty rule, or a licence header. Put no `///` on internal symbols. A bare "(ADR 0006)" or "(spec 24)" tag on narration does not count.

_Look for_: a comment that narrates what the next lines do; `///` on an internal symbol.

## Decision rules live in SlotsKit

Put each decision rule (key rules, notice wording, crop box, pixel snap) in a pure SlotsKit type with Swift Testing tests. The Preview, Editor and Palette share one rule for one user-facing behaviour.

_Look for_: a rule computed inline in a view or panel; two surfaces computing the same rule apart.

## Never paper over a flake

Never fix a flaky test with a sleep or a retry. Find what it races with.

_Look for_: an added `Task.sleep`, a delay, or a retry loop in a test.

## Tests own their pasteboard and root

Tests use a UUID-named `NSPasteboard(name:)` and a temp root.

_Look for_: `NSPasteboard.general` or the real library path in a test.

## Test keys through NSApplication

Test ⌘-key equivalents through the real NSApplication path, not by calling `handleKey` directly.

_Look for_: a test that calls `handleKey` for a ⌘ key.

## Flows end once, with one callback

Run an end action (save, discard, finish) at most once, guarded by an "ended" flag. Every path that ends a flow (Esc, empty drag, failed `take()`, eviction, a Hotkey) makes exactly one callback to the caller.

_Look for_: an end path with no callback, or two; an end action with no guard.

## Single-flight async actions

Give a re-entrant async action a single-flight guard: store its Task before the first await.

_Look for_: a Task stored after an `await`; an action that a second click can start twice.

## Pass the owner on every Stage call

Every Stage call passes its owner (ADR 0007).

_Look for_: a Stage call with no owner.

## Delete files after their readers

Delete a Shot's files only after every reader has finished.

_Look for_: a delete that can run while a render, copy or drag still reads the file.

## Invariants live in the owning layer

Enforce an invariant in the layer that owns it: clamp layout indices inside the rule, not at the caller.

_Look for_: a caller clamping or checking what the callee should guarantee.

## State lives in one place

Keep each piece of state in one place. Do not mirror it in an optional that gets cleared early.

_Look for_: a second copy of state that can disagree with the first.

## `@MainActor` on the owner type

Put `@MainActor` on the AppKit owner type, not on each method.

_Look for_: `@MainActor` repeated on methods of one type.

## Constants by name

Refer to another type's value by its constant name (for example `Stage.level + 1`), never by a hard-coded copy.

_Look for_: a literal that copies another type's constant.

## Motion and accessibility

Animations honour Reduce Motion; hover stays instant. Icon-only buttons get `.help` and an accessibility label. Every SF Symbol name exists in the SDK before it is used.

_Look for_: an animation with no Reduce Motion check; an icon button with no label; a symbol name that does not exist.
