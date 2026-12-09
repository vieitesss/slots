# Running Slots

How to build, test and drive the app from an agent session.

## The gate

`scripts/check` is the gate. It builds the signed app into `/tmp/slots-dd-<worktree folder>` and fails on any build error or compiler warning. It then runs `swift test` in `SlotsKit`, which covers the model and the UI-free app rules (palette keys and layout, crop box).

- The pre-commit hook in `.githooks/` runs it. Enable it once per clone with `git config core.hooksPath .githooks`.
- `swift test` under the Command Line Tools sometimes fails before any test runs. The gate reruns it once; a second failure is real.
- A rule that needs no AppKit window belongs in `SlotsKit`, with its tests in `SlotsKit/Tests`. A test left in `/tmp` is lost when the session ends.

## Signing and permissions

- The project signs with the Apple Development certificate of Personal Team `C3HUS95224`, already set in the project.
- Screen Recording and Accessibility grants follow the designated requirement: bundle id `io.github.vieitesss.Slots` plus that certificate. A build from any worktree or DerivedData folder keeps the user's grants.
- Permissions belong to the user. Leave TCC alone: no `tccutil`, no edits to the TCC database. A probe that needs a grant it lacks is a question for the user.

## Live runs

Launch the built binary with its own library and the welcome card skipped:

```sh
/tmp/slots-dd-<worktree>/Build/Products/Debug/Slots.app/Contents/MacOS/Slots \
  -SlotsRoot /tmp/slots-run-<item> -welcomeFinished YES
```

- `-SlotsRoot` puts `library.json`, the Shots and the Copies under that folder. Without it, a run writes into the user's real library in Application Support and Caches.
- `-welcomeFinished YES` sits in the launch-argument domain, so nothing is saved to the user's defaults.
- Find the app with `pgrep -x Slots`. A plain `pgrep Slots` also matches unrelated processes.
- Before reporting done, kill every process you started: the app, and any probe such as the drop receiver. Leave a Slots you did not start alone.

## Probes

`scripts/probes/` holds small Swift scripts for driving and observing a live run. Run each with `swift scripts/probes/<name>.swift`; each file's header says what it prints.

- `windows.swift`: the app's windows and their bounds, in CGEvent coordinates.
- `ax-tree.swift`: the accessibility tree with frames, to locate a chip or card before a click or drag.
- `pasteboard.swift`: what a Copy put on the general pasteboard.
- `drop-receiver.swift`: a window that logs every drop it receives, for testing drags out of the palette.

## Worktrees

The main checkout at `/Users/vieitesprefapp/personal/slots` stays on `main`: never switch it to another branch. Work on a branch in a worktree under `/Users/vieitesprefapp/personal/slots-wt/<item>`, merge it into `main` from the main checkout, then remove the worktree. The gate gives each worktree its own DerivedData folder, so parallel builds never collide.
