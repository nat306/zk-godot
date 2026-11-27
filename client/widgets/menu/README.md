# Menu (`menu`)

## Purpose

Game menu without a Zero-K window: resume, keep the mouse in the window, quit the client.

## Template

Zero-K v1.14.10.3: `LuaUI/Widgets/gui_epicmenu.lua` (menu bar `MakeMenuBar`, from line 2690; confirmation `MakeExitConfirmWindow`, 2289 to 2356; "Exit to Lobby", 2895 to 2906), `LuaUI/Widgets/api_grabinput.lua` (option "Lock Cursor to Window", lines 37 to 49, on by default in line 41; released on quit, 112), keys from `LuaUI/Configs/zk_keys.lua` (lines 30 to 32 and 185).

## Function

- Button in the top right corner, also without a game; left of it the game clock (status display) and the pause tile ([pause](../pause/README.md)), both of which stay as they are.
- Menu in the middle of the screen with three unlabelled tiles (tooltip on hover): resume, "Keep mouse in window", quit. The map stays usable beside it.
- Quit asks for confirmation (yes / no) and then quits the Godot client (`api.intents.quit`). The game and the bridge keep running.
- F10 (`menu.toggle`) and Shift+Escape (`menu.shiftescape`) open and close. Shift+Escape also cancels like Escape: a running drag gesture (command line, circle, build row), otherwise target selection or placement (with a build tab open both at once, the tab stays); nothing is sent when the mouse button is released afterwards, and the selection stays. Waypoints already sent while dragging (path mode, see [Line formation](../../README.md#line-formation): one unit, or Alt with a movement order) stay; cancelling only stops further ones. F10 and the button cancel nothing. Ctrl+Shift+Escape (`menu.quitforce`) quits without confirmation.
- Escape (`menu.escape`) keeps its previous meanings and belongs to the menu only when there is nothing to cancel: no target selection or placement, and the menu is open or nothing is selected. While a command line is running, Escape first cancels only that line, even with the menu open (`api.intents.cancel_drag`). When open it closes the menu (in the confirmation: no). With a selection and the menu closed, the first Escape clears the selection and the next one opens the menu. If a build tab is open, Escape closes that first ([build_menu](../build_menu/README.md)); Shift+Escape and Ctrl+Shift+Escape work then too.
- Setting `menu.confine_mouse` ("Keep mouse in window"; on by default as in Zero-K, off by default on macOS): while on, the pointer does not leave the window while the application has focus; on focus loss the widget explicitly releases it and confines it again on return; it ends with the widget. The menu tile switches it on every system. A stored choice wins over the default; only a choice that differs from the default is stored. Not verified on a real Mac (default, tile, Cmd+Tab).

Rights: `zustand` (selection for Escape), `absichten` (`quit`, `confine_mouse`, `cancel_drag`, `cancel`).

## Deviation

- ZK always opens the menu with Escape (`crudemenu`); here cancelling and clearing the selection take precedence.
- No resigning (the bridge has no message for it).
- No pause on opening in single player (ZK "Menu pauses in SP"): the client does not know whether it plays alone.
- No settings tree, volume, flag or buttons for other windows; confirmation without pause.
- No repeated grabbing every second: Godot manages the pointer mode.
- Off by default on macOS: with it on, the pointer stuttered badly in a user test. In Godot 4.7.2 `MOUSE_MODE_CONFINED` detaches the pointer from the mouse, moves it by software when the application handles a motion event and drops events older than the last such move (`platform/macos/display_server_macos.mm`, lines 1260 to 1263 and 1297 to 1341); that this causes the stutter is read from the code, not measured. Upstream confirms the stutter ([issue 125028](https://github.com/godotengine/godot/issues/125028)) and fixes it for 4.8 ([pull request 125207](https://github.com/godotengine/godot/pull/125207), marked for a 4.7 backport, in no release up to 4.7.2). Check again on a Mac with a Godot version that contains the fix.
