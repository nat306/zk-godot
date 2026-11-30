# metal_features

## Purpose

Shows where metal lies: wrecks and rocks are coloured by the amount of metal they hold.

## Template

`LuaUI/Widgets/gui_metal_features_gl4.lua` (enabled by default), `WG.selectionEntirelyCons` from `LuaUI/Widgets/api_shared_functions.lua`, overlay shader of `gfx_highlight_api_gl4.lua`.

## Function

| Option | Default | Original | Here |
| --- | --- | --- | --- |
| `showhighlight` / `show` | `constructors` | radio button: always, withecon, constructors (default), conorecon, conandecon, reclaiming | `always`, `constructors`, `reclaiming`; the same default |
| (all modes) | | shown while the active command is Reclaim or Resurrect | same, while the target of `reclaim` or `resurrect` is chosen |
| `constructors` | | selection not empty and every unit builds `staticmex` or has `select_show_eco` | same; the four `select_show_eco` types are listed in the code |
| `pregamehighlight` / `pregame` | on | shown before game frame 1 | same |
| `disableWithUi` / `hide_with_ui` | on | off while the interface is hidden | same |
| `minmetal` | 1 (1 to 200) | declared and read, but the GL4 widget always highlights from more than 1 metal | no setting; threshold more than 1 metal |
| colour | | `r = 1 - 1000/(1000+m)`, `g = 1000/(1000+m) - 80/(80+m)`, `b = 80/(80+m)` | same (`view/wrecks.gd` `metal_color`) |
| overlay | | alpha 0.45, edge alpha 0.3, edge exponent 0.5, running stripes 0.35 | same values in `view/wreck.gdshader`, added to the lit wreck (`SRC_ALPHA, ONE`), see Deviation |

The metal comes from the optional `snapshot.features.res` of the bridge, only for features the player can see (the engine rule, also for spectators).

## Deviation

- The highlight is added as emitted light of the wreck, in the linear colour space of the renderer before tone mapping (the colour is taken as a linear value); the original adds to the finished screen colours. Brightness and tint therefore differ. Pixels were not compared.
- No economy overlay yet, so the modes `withecon`, `conorecon` and `conandecon` are missing.
- Rocks have no models in the client: a rock with more than 1 metal is a simple faceted mark, visible only while highlighting.
- The colour follows the metal a feature holds now; the original keeps the colour from the moment the highlight was switched on.
- At most 4000 wrecks and 4000 other features with metal or energy are reported.
