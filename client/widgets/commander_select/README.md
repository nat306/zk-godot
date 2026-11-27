# Commander choice (`commander_select`)

## Purpose

Choose your own commander before the match starts. Without a choice, Zero-K sets the Strike trainer.

## Template

`LuaUI/Widgets/init_startup_info_selector.lua` with `LuaUI/Configs/startup_info_selector.lua`, Zero-K v1.14.10.3.

## Function

- Visible as long as the bridge reports `commanders` with `open` = true (player, before the match starts, no fixed commander, no mission); it disappears when the match starts.
- One tile per option: picture, role sign, name. The faint tick shows the default, the green one the choice confirmed by the game rules.
- Clicking a tile chooses (`api.intents.choose_commander`) and folds the window. The cross folds it without a choice. The tile at the right edge opens it again; choosing again is possible until the match starts.
- Without graphics (headless), the tile shows the role sign instead of the picture, unless the foreign assets provide a build picture.

## Deviation

- Zero-K chassis pictures only from the converted foreign assets (the widget in the repository holds no picture, W9), otherwise model pictures of the client.
- No module tooltips (`showModules`, off in the original) and no hiding of the trainers from five options (`hideTrainers`, off in the original).
- No camera move to the start position on closing, no action key.
- A window with two or more rows of tiles is not centred: it starts below the start countdown (`start_countdown`) as far as the screen allows.
- The time window before the match starts is set by the start script (`GameStartDelay`), not by the widget.
