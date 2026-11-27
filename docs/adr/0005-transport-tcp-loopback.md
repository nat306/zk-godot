# ADR 0005: Transport TCP on 127.0.0.1

Status: accepted (2026-11-26, ZKG-5)

## Decision

The widget connects via TCP to the Godot process, which listens on 127.0.0.1 (Godot `TCPServer`). The widget passes `"127.0.0.1"` as a literal. Messages are JSON, one per line, in both directions (state out, `command` back).

## Reasons

- `TCPAllowConnect` is `*` by default in the Recoil fork; no change of springsettings.cfg is needed.
- `UDPAllowConnect` is empty by default and can only be enabled via the config.
- Commands need a reliable order; TCP delivers it.

Source: docs/research/ZKG-5-socket-widget.md, fork branch macos/2026.07.04. A real connect on the Mac is still untested.

## Consequences

- The protocol stays transport-neutral. If TCP fails in the test, the fallback is file transfer (the widget writes a snapshot file).
- Zero-K loads own widgets only with an entry "Local Widgets Config" in `LuaUI/Config/ZK_data.lua`; `disable_local_widgets` can block them (format: docs/m1-smoke-test.md, verified headless on Linux).
