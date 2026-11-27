# debug_perf

## Purpose

Measure the performance of the client.

## Template

`LuaUI/Widgets/dbg_widget_profiler_new.lua` (Zero-K v1.14.10.3, off by default there) as the next counterpart.

## Function

Inventory (in the team's archive, not in the repo): `docs/inventur/abdeckung.tsv`, row `dbg_widget_profiler_new.lua`. The template is not read there (default off); it has no section in the group files.

Once per second, a log line `perf: fps=… worst_ms=… units=… snapshot_age_ms=…`, also when the display is hidden. The action `debug_perf.toggle` (default Ctrl+Shift+B; B belongs to the factory tab in Zero-K) shows and hides frame rate and longest frame at the top right, below the status display; initially off. Rights: `zustand`. If the widget is switched off, the log line is omitted as well.

## Deviation

The template measures time and memory per Lua widget; that is missing here entirely. Only the client as a whole is measured.
