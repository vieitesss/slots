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
