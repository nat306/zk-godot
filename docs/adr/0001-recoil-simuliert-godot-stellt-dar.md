# ADR 0001: Recoil simulates, Godot only displays

Status: accepted

## Decision

Recoil runs the entire simulation. Godot only displays the state and sends commands. There is no second simulation in Godot. Nothing is changed in the synchronized Zero-K code; the bridge only reads and passes commands in via the existing paths.

## Consequences

The client cannot break game rules or cause a desync. The display depends on the tick rate of the bridge.
