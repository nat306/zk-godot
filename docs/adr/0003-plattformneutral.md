# ADR 0003: Platform-neutral

Status: accepted

## Decision

There is one Godot project (version 4.7.2) for all platforms. The Mac is only a test device, not a development platform. No fixed paths: locations come from configuration, environment or arguments. Platform-specific code lies only in launcher/macos and launcher/windows.

## Consequences

Paths and launchers are to be tested per platform; the code in the client stays platform-free.
