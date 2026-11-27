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
- Escape (`menu.escape`) behält seine bisherigen Bedeutungen und gehört dem Menü nur, wenn es nichts abzubrechen gibt: keine Zielwahl oder Platzierung, und das Menü ist offen oder nichts gewählt. Läuft eine Befehlslinie, bricht Escape zuerst nur sie ab, auch bei offenem Menü (`api.intents.cancel_drag`). Offen schließt es das Menü (in der Rückfrage: Nein). Mit Auswahl und geschlossenem Menü hebt das erste Escape die Auswahl auf, das nächste öffnet das Menü. Ist ein Baureiter offen, schließt Escape erst diesen ([build_menu](../build_menu/README.md)); Shift+Escape und Ctrl+Shift+Escape wirken auch dann.
- Einstellung `menu.maus_festhalten` (ab Werk an wie in Zero-K): der Zeiger verlässt das Fenster nicht, solange die Anwendung den Fokus hat; beim Fokusverlust löst das Widget den Fang ausdrücklich und setzt ihn beim Zurückkommen wieder; mit dem Widget endet er. Auf einem echten Mac (Cmd+Tab) ungeprüft.

Rechte: `zustand` (Auswahl für Escape), `absichten` (`quit`, `confine_mouse`, `cancel_drag`).

## Abweichung

- ZK öffnet mit Escape immer das Menü (`crudemenu`); hier haben Abbrechen und Auswahl aufheben Vorrang.
- Kein Aufgeben (die Bridge hat dafür keine Nachricht).
- Keine Pause beim Öffnen im Einzelspieler (ZK «Menu pauses in SP»): der Client weiß nicht, ob er allein spielt.
- Kein Einstellungsbaum, keine Lautstärke, Flagge oder Knöpfe für andere Fenster; Rückfrage ohne Pause.
- Kein erneutes Greifen im Sekundentakt: den Zeigermodus verwaltet Godot.
