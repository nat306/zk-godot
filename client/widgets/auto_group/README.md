# Auto group (`auto_group`)

## Purpose

New units join the control group chosen for their type.

## Template

`unit_auto_group.lua`, Zero-K v1.14.10.3. Only the behaviour is rebuilt.

## Function

- Alt+digit (`auto_group.set0` to `set9`): the types of the selection get this group, the selection joins it.
- Alt+backquote (`auto_group.remove`): the selected types lose their automatic group, the selection leaves its group.
- Ctrl+backquote (`auto_group.remove_nearest`): the selected unit nearest the pointer leaves its group and is selected alone.
- `auto_group.clear` (no default key): forget all types.
- A new unit of a type with a group joins unless it already has one: buildings when finished, mobile units when first idle, units that appear finished at once. A unit handed over or captured joins at once, even unfinished.
- Setting `add_all` (default off): Alt+digit and Alt+backquote also take all own units of those types (when assigning only finished ones, which are then selected).
- Setting `immediate` (default off): mobile units join when finished.
- Spectators: no effect. Every new greeting of the bridge (new map or reconnect) clears the types.

## Deviation

- The types are not kept across client starts (Zero-K `loadgroups`).
- No chat messages, and no stop order for units stuck in a fight order after leaving the factory.
- Group numbers over units are drawn by the core.
