# Engine probes for Trinity Watch

Test only. The probes cheat; never copy them into a game installation. At least 5 GB of free memory.

```
python3 tools/zkg_run.py --wait 45 --timeout 125 -- python3 zk-widgets/trinity_watch/tests/run.py \
    --engine <engine dir> --data <game data dir> --out <new empty dir> --timeout 115 \
    [--scenes opening,instant,alreadyopen,resight,nosight,spectator]
```

- Without `--scenes` all scenes above run. The exit code is 0 only if the run finished, every check passed and
  neither widget raised a Lua error.
- `--scenes net --net` starts a second engine which joins over localhost as a team mate (`probe_mate.lua`).
- `--port` (default 27968) is the local game port.
- `--mutate OLD NEW` replaces one text in a copy of the widget (negative control). The controls of the main README:

| Scenes | Replace | By |
| --- | --- | --- |
| nosight | `not sp.IsUnitInLos(unitID, myAllyTeam) or sp.GetUnitIsBeingBuilt(unitID) ~= false` | `false` |
| spectator | `active = not sp.GetSpectatingState()` | `active = true` |
| alreadyopen | `and growth > -MOVING` | (empty) |
| opening | `silo.warned = true` | `silo.warned = false` |
| opening,resight | `return -x, y, z` | `return x, y, z` |
