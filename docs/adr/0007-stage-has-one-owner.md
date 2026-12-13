# The stage has one owner at a time, and a new owner evicts the old one

ADR 0006 puts every transient surface on one stage panel per screen. Only one
flow owns that stage at a time: capture, the **Preview** or the editor claims
it, and a new claim evicts the current owner. The evicted flow ends itself:
capture cancels, the **Preview** files its **Shot**, and the editor acts as
**Save**. `clear` and `takeMouse` from a stale owner do nothing.

## Consequences

- Every stage call passes its owner, so a flow that was evicted cannot clear or
  take the mouse from the flow that replaced it.
