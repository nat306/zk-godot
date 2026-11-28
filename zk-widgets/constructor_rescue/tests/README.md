# Constructor Rescue: test probes

**Test only. Do not copy any file of this folder into a game installation.** The probes are widgets which turn on
cheats, spawn and destroy units and control the opponent. `run.py` installs them only into a new, private data
folder below `--out`.

| File | Content |
| --- | --- |
| `run.py` | Runs one probe together with the widget under test in the real engine |
| `probe_scenes.lua` | Behaviour scenes (evasion, postponing, orders which never end, evasion limit, delayed orders, wait orders, manual orders, button) |
| `probe_gui.lua` | Visibility and state of the button in the real command panel (needs `--gui` and Xvfb) |

From the root of the repository:

```
python3 tools/zkg_run.py --long --wait 1200 --timeout 900 -- \
  python3 -B zk-widgets/constructor_rescue/tests/run.py \
  --engine <engine folder> --data <game data folder> --libs <library path> --out <new folder> --port <free port> \
  --probe zk-widgets/constructor_rescue/tests/probe_scenes.lua \
  --widget zk-widgets/constructor_rescue/unit_constructor_rescue.lua
```

For the button probe use `probe_gui.lua` and add `--gui`. The runner waits for 5000 MB of available memory.
`--scenes a,b` limits `probe_scenes.lua` to these scenes. All scenes together do not fit into one run of this
time limit; run them in two or more groups. `--mutate OLD NEW` replaces exactly one occurrence in the
widget source as a negative control. Exit code 0 means that the probe finished, reported at least one result, no
check failed and no Lua error line names the widget or the probe.
