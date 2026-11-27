# Recoil-Bridge (Protokoll v6)

`zkg_bridge.lua` ist ein LuaUI-Widget von Zero-K. Es verbindet sich mit dem Godot-Client auf
`127.0.0.1:47800`, liefert den Zustand und nimmt Befehle fuer eigene Einheiten an. Vertrag:
[`protocol/PROTOCOL.md`](../../protocol/PROTOCOL.md). Es laeuft nur unsynced und aendert keinen
Spielcode.

## Installieren

1. Datei nach `<Datenordner>/LuaUI/Widgets/zkg_bridge.lua` kopieren.
2. Lokale Widgets freischalten (siehe [`docs/m1-smoke-test.md`](../../docs/m1-smoke-test.md)).
3. Erst den Client starten, dann das Match. Ohne Client versucht das Widget alle 2 s zu verbinden.

## Sichtregeln

Weitergegeben wird nur, was die eigene Allianz im Zero-K-Fenster auch saehe.

- Einheiten: eigene, verbuendete, Gegner in Sicht, Radarkontakte. Radar: Radarposition, `dir` 0,
  `team` -1, `defid` nur bei bekanntem Typ, nie `hp` oder `build`.
- `queue`, `producing` und `economy` nur fuer das eigene Team. `hp` fehlt bei Gegnern mit
  verborgenem Schaden.
- `unit_removed` traegt `reason` `destroyed` nur, wenn die Einheit in dem Moment eigen, verbuendet
  oder in Sicht war.
- Ereignisse: Das Zero-K-Gadget filtert nach Ort, reicht aber auch unsichtbare Urheber durch und
  gibt Zuschauern alles. Die Bridge prueft deshalb selbst: Ort in Sicht oder Urheber eigen oder
  verbuendet; `unit` nur, wenn der Urheber eigen, verbuendet oder in Sicht ist (Radar reicht nicht).
- Zuschauer: keine Befehle, kein `economy`, keine eigenen Einheiten, keine Radarkontakte.
- Befehlsziele sind nur gemeldete Einheiten; fremde, unsichtbare und nicht vorhandene Einheiten
  bekommen dieselbe Antwort.

## Verhalten, das ein Client kennen muss

- Commanderwahl: Vor Spielbeginn meldet die Bridge dem Spieler `commanders` (Optionen aus
  `WG.ModularCommAPI` von Zero-K, Wahl aus dem TeamRulesParam `commChoice`) und gibt `commander` als
  `customcomm:<id>` an die Spielregeln weiter, nur fuer das eigene Team und nur angebotene Kennungen.
  Zuschauer, Replays, fester Commander (`staticcomm`) und Missionen bekommen keine Wahl. Wie lange die
  Phase dauert, bestimmt `GameStartDelay` im Startskript (Engine-Vorgabe etwa 4 s).
- Startposition: Nur wenn die Partie sie verlangt (`startPosType` = 2) und das Spiel nicht begonnen
  hat, meldet die Bridge dem Spieler `startbox` (Flaechen und Zero-K-Startpunkte des eigenen
  Allianzteams, eigene Wahl) und gibt `startpos` mit `Spring.RequestStartPosition` weiter. Eine
  Position ausserhalb verwirft die Engine bzw. Zero-K ohne Antwort; gewaehlt ist, was `chosen` meldet.
  Grenze: Mit `startPosType` = 2 und `fixedstartpos` = `1` meldet niemand den Spieler bereit, das Spiel
  bleibt im Vorspiel (PROTOCOL.md, `startbox`).
- Pause: `pause` setzt `/pause 1` oder `/pause 0` im laufenden Spiel (Zuschauer: `spectator`); ob die
  Partie es annimmt, zeigt die naechste `game`-Nachricht. Waehrend der Pause laufen Meldungen weiter
  und Befehle werden angenommen, ausgefuehrt werden sie nach dem Weiterlaufen.
- Jeder Befehl geht zuerst an `widgetHandler:CommandNotify` (ADR 0011 W12). `accepted` mit
  `via: engine` heisst: Die Engine hat ihn angenommen; `via: widget`: ein Widget hat ihn
  uebernommen, wie viele Einheiten ihn bekamen, ist unbekannt. Spielregeln (Zero-K-Gadgets) koennen
  ihn danach still verwerfen; ob er wirkt, zeigen die folgenden Snapshots und `command_descs`.
  Grenze: Ein Widget kann uebernehmen, ohne etwas zu geben (`cmd_mex_placement.lua` ohne bebaubaren
  Platz); das sieht die Bridge nicht, die Zero-K-Oberflaeche verhaelt sich gleich. Fabriken fuehren kein
  `repair`: `cmd_guard_remove.lua` naehme den Befehl an, ohne ihnen etwas zu geben.
- Scheitert `CommandNotify`, antwortet die Bridge `widget_error` und gibt ab da nichts mehr selbst aus;
  bei `factory` koennen fruehere Schritte (20er, 5er, einzelne) schon ausgegeben sein.
- Lebenszeichen: `afk` wird als `AFK<Spielsekunde>` an die Spielregeln gesendet (wie
  `api_lag_monitor.lua`), je Spielsekunde hoechstens einmal. Der Client sendet es nur bei Eingaben;
  ohne Client oder Eingabe stuft `game_lagmonitor.lua` den Spieler nach 38 s als abwesend ein.
- `select` setzt die Engine-Auswahl wie die des Clients; `command_descs` nennt dazu Befehle und
  Zustaende, auch widgeteigene (`source: widget`).
- `group` setzt Kontrollgruppen mit `Spring.SetUnitGroup` (ohne `add` wird die Gruppe vorher ueber
  `Spring.GetGroupUnits` geleert, `group` -1 loest); fremde Einheiten wirken nie. Die Gruppen fuehrt die
  Engine, Aenderungen durch Zero-K-Widgets (`unit_start_state.lua`: Fabrikgruppe nach Zero-K-Option, Verwandlung) erscheinen im
  Snapshot-Feld `group`. `idle` meldet der Snapshot fuer fertige eigene Einheiten ohne Befehl (Fabrik:
  leere Bauschlange).
- `build`: Die Engine rastet die Position ein, `status.pos` ist massgeblich. Ein `staticmex` neben
  einem Metallpunkt kann Zero-K verwerfen; der Client sendet die Koordinaten aus `mex_spots`.
- Reichweite und Gelaende prueft die Bridge nur ueber `Spring.TestBuildOrder`.
- `economy`: `storage` ohne den versteckten Zero-K-Speicher (`HIDDEN_STORAGE`), `current` darauf
  begrenzt. `income`, `expense` und `pull` sind die Rohwerte der Engine; die Korrekturen, die das
  Zero-K-Wirtschaftsfenster zusaetzlich rechnet (Overdrive, Zusatzverbrauch), fehlen.
- Ereignisse gibt es nur fuer Waffen, die das Zero-K-Gadget beobachtet (Licht- und
  Verzerrungseffekte). Hoechstens 256 je Nachricht, Einschlaege verdraengen Muendungsfeuer.
- Stau: ueber 256 KiB Sendepuffer entfallen Snapshots, Ereignisse und ungefragte `command_descs`;
  Antworten auf `command`, `select` und `group` gehen weiter raus. Ueber 4 MiB trennt die Bridge.
- Snapshot-Takt 10 Hz, ab 200 gemeldeten Einheiten 5 Hz.

## Katalog

Typen: die Grundtypen der dynamischen Commander und alles, was von ihnen aus baubar ist. Die
Modul-Varianten (`dynstrike3_010`) meldet die Bridge unter dem Grundtyp (`dynstrike3`), sonst
passt der Katalog nicht unter 256 KiB. Alte feste Commander-Typen, Drohnen und andere nicht
baubare Einheiten fehlen; ein Client muss fuer eine unbekannte `defid` einen Platzhalter zeigen.
`weapons` ohne Doppelte, Schilde und Todesexplosionen. `menu` stammt aus der
Konfiguration des Zero-K-Integral-Menues, je Typ ein Eintrag (Fabriken vor ihren Ablegern); laesst
sich die Konfiguration nicht laden, fehlt `menu`. Groesse und Bauzeit des Katalogs stehen im
`infolog.txt` (`ZKG Bridge: Katalog ...`).

## Pruefen

- Ohne Engine: `python3 tests/test_protocol.py` (Vertrag, Beispiele, Mock; fuehrt dieses Widget
  nicht aus).
- Mit Engine: erst `python3 -B tests/e2e_driver.py`, dann das Match gegen eine Gegner-KI starten
  (Startskript siehe Smoke-Test). Der Treiber spielt den Client, baut Fabrik, Mex und Solar,
  prueft jeden Befehlstyp, Befehlskatalog, Zustandsbefehle, Negativfaelle, Sicht und Reconnect und gibt `PASS`, `FAIL` oder
  `UNGEPRUEFT` aus. `--end-wait <Sekunden>` wartet zusaetzlich auf das Spielende.
