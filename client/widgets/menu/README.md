# Menü (`menu`)

## Zweck

Spielmenü ohne Zero-K-Fenster: weiterspielen, Maus im Fenster festhalten, den Client beenden.

## Vorlage

Zero-K v1.14.10.3: `LuaUI/Widgets/gui_epicmenu.lua` (Menüleiste `MakeMenuBar`, ab Zeile 2690; Rückfrage `MakeExitConfirmWindow`, 2289 bis 2356; «Exit to Lobby», 2895 bis 2906), `LuaUI/Widgets/api_grabinput.lua` (Option «Lock Cursor to Window», Zeilen 37 bis 49, ab Werk an in Zeile 41; beim Beenden gelöst, 112), Tasten aus `LuaUI/Configs/zk_keys.lua` (Zeilen 30 bis 32 und 185).

## Funktion

- Knopf in der rechten oberen Ecke, auch ohne Partie; links davon Spieluhr (Statusanzeige) und Pausenkachel ([pause](../pause/README.md)), die beide bleiben, wie sie sind.
- Menü in der Bildmitte mit drei Kacheln ohne Beschriftung (Hinweis beim Zeigen): Weiterspielen, «Maus im Fenster festhalten», Beenden. Daneben bleibt die Karte bedienbar.
- Beenden fragt nach (Ja / Nein) und beendet dann den Godot-Client (`api.intents.quit`). Die Partie und die Bridge laufen weiter.
- F10 und Shift+Escape (`menu.toggle`) öffnen und schließen. Ctrl+Shift+Escape (`menu.quitforce`) beendet ohne Rückfrage.
- Escape (`menu.escape`) keeps its previous meanings and belongs to the menu only when there is nothing to cancel: no target selection or placement, and the menu is open or nothing is selected. While a command line is running, Escape first cancels only that line, even with the menu open (`api.intents.cancel_drag`). When open it closes the menu (in the confirmation: no). With a selection and the menu closed, the first Escape clears the selection and the next one opens the menu. If a build tab is open, Escape closes that first ([build_menu](../build_menu/README.md)); Shift+Escape and Ctrl+Shift+Escape work then too.
- Setting `menu.maus_festhalten` (on by default as in Zero-K): the pointer does not leave the window while the application has focus; on focus loss the widget explicitly releases it and confines it again on return; it ends with the widget. Not verified on a real Mac (Cmd+Tab).

Rights: `zustand` (selection for Escape), `absichten` (`quit`, `confine_mouse`, `cancel_drag`).

## Abweichung

- ZK öffnet mit Escape immer das Menü (`crudemenu`); hier haben Abbrechen und Auswahl aufheben Vorrang.
- Kein Aufgeben (die Bridge hat dafür keine Nachricht).
- Keine Pause beim Öffnen im Einzelspieler (ZK «Menu pauses in SP»): der Client weiß nicht, ob er allein spielt.
- Kein Einstellungsbaum, keine Lautstärke, Flagge oder Knöpfe für andere Fenster; Rückfrage ohne Pause.
- Kein erneutes Greifen im Sekundentakt: den Zeigermodus verwaltet Godot.
