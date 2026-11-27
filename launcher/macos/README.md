Starter für macOS (Testgerät).

# Spiel gegen den Bot per Doppelklick (ZKG-57)

Stand: auf Linux mit nachgebauten Mac-Befehlen getestet (`python3 tests/test_zkg_spiel.py`). Eine fruehere Fassung (ZKG-57) lief beim ersten Spieltest auf dem Mac; **diese Fassung wurde dort noch nie ausgeführt.**

`zkg-spiel.command` startet ein Spiel 1 gegen Bot auf Red Comet: das 3D-Fenster (Godot) und Zero-K nebeneinander. Du startest es in deinem eigenen Konto, ohne sudo und ohne Passwort.

## Bevor du es benutzt: was du damit erlaubst

- Die Startdatei, das 3D-Fenster, Zero-K und der Gegner-Bot laufen **ohne Sandbox** (ohne abgeschotteten Bereich) **mit allen Rechten deines Kontos**. Technisch koennten sie deine Dateien lesen, aendern, loeschen und ins Netz senden. Dass sie das nicht tun, ist eine Zusage des Teams, keine technische Sperre.
- Das Konto `teambuild`, ueber das das Team arbeitet, darf weiterhin in Teile deines Kontos schreiben. Es **kann dadurch weiter Programme in deinem Konto ausfuehren lassen**. Pruefsumme und Sperre schuetzen nur davor, dass die Startdatei verwechselt oder unbemerkt ausgetauscht wird, nicht davor.

## Was du brauchst

- Zero-K liegt in Programme (`/Applications/Zero-K.app`) und wurde schon einmal normal gestartet.
- Der Testaufbau vom letzten Mal ist noch installiert (`/usr/local/share/zkg-gui`, Stand c2b18a0). Daraus kommen nur noch Godot, die Karte und die Grafikdaten. Er wird nicht veraendert.
- Das Team hat das Paket nach `/Users/teambuild/zk-godot-test/start/zkg-spiel-paket.tar.gz` gelegt. Darin sind die Startdatei und der neue Stand von 3D-Fenster und Verbindungsstueck.

## Einmal einrichten

Wenn schon ein Spiel laeuft: erst beenden. Programm "Terminal" oeffnen, den ganzen Block kopieren, einfuegen, Eingabetaste. Nimm den Block aus der **Nachricht des Teams an dich**, nicht aus einer Datei auf dem Mac. Er muss zu den Pruefsummen in der Nachricht passen.

```bash
(
Z="$HOME/ZKG-Spiel"; F="$Z/zkg-spiel.command"; R="$Z/programm"; A="$Z/paket.tar.gz"
S=PRUEFSUMME_STARTDATEI
P=PRUEFSUMME_PAKET
if [ -e "$Z" ] || [ -L "$Z" ]; then
  [ -d "$Z" ] && [ ! -L "$Z" ] && [ -O "$Z" ] || { echo "ABBRUCH: $Z ist nicht dein Ordner, dem Team melden"; exit 1; }
  Q=$(cd "$Z" >/dev/null && pwd -P) || { echo "ABBRUCH: $Z nicht lesbar, dem Team melden"; exit 1; }
  L=$(ps -xww -o command=) || { echo "ABBRUCH: Prozessliste nicht lesbar, dem Team melden"; exit 1; }
  case "$L" in *zkg-spiel.command*|*"$Z/"*|*"$Q/"*) echo "ABBRUCH: Das Spiel laeuft noch. Nichts geaendert. Erst beenden, dann den Block erneut einfuegen."; exit 1 ;; esac
  chflags nouchg "$Z" || { echo "ABBRUCH: Sperre nicht loesbar, dem Team melden"; exit 1; }
else
  mkdir -m 700 "$Z" || exit 1
fi
chmod -N "$Z" && chmod 700 "$Z" && rm -f "$A" &&
cp -X /Users/teambuild/zk-godot-test/start/zkg-spiel-paket.tar.gz "$A" && chmod -N "$A" && chmod 600 "$A" &&
[ "$(shasum -a 256 < "$A" | cut -d' ' -f1)" = "$P" ] ||
{ rm -f "$A"; [ ! -f "$F" ] || chflags uchg "$Z"; echo "ABBRUCH: Paket fehlt oder passt nicht zur Pruefsumme. Eine vorhandene Fassung wurde nicht ersetzt. Dem Team melden"; exit 1; }
{ [ ! -f "$F" ] || chflags nouchg "$F"; } && { [ ! -d "$R" ] || [ -L "$R" ] || chflags -R nouchg "$R"; } &&
rm -rf "$F" "$R" &&
( umask 077 && tar -xzf "$A" -C "$Z" zkg-spiel.command programm ) && rm -f "$A" &&
chmod -R -N "$F" "$R" && chmod 400 "$F" &&
{ [ -d "$Z/daten" ] || mkdir "$Z/daten"; } && [ ! -L "$Z/daten" ] && [ -O "$Z/daten" ] &&
chmod -N "$Z/daten" && chmod 700 "$Z/daten" &&
chflags -R uchg "$R" && chflags uchg "$F" "$Z" &&
[ "$(shasum -a 256 < "$F" | cut -d' ' -f1)" = "$S" ] &&
chflags nouchg "$F" && chmod 500 "$F" && chflags uchg "$F" &&
echo "FERTIG: Pruefsummen stimmen ($S)" && open "$Z" ||
echo "ABBRUCH: nicht starten, dem Team melden"
)
```

Am Ende muss `FERTIG: Pruefsummen stimmen` stehen. Dann oeffnet sich der Ordner `ZKG-Spiel` in deinem Benutzerordner. Bei `ABBRUCH` nichts starten. Eine fruehere Fassung wird dabei ersetzt, dein Ordner `daten` (Einstellungen, Protokolle) bleibt. Laeuft das Spiel noch, bricht der Block ab, ohne etwas zu aendern. Fehlt das Paket oder passt seine Pruefsumme nicht, wird die fruehere Fassung nicht ersetzt.

Was der Block tut: Er kopiert das Paket in einen Ordner, der dir gehoert, nimmt anderen Konten die Rechte daran, vergleicht die Pruefsumme, entfernt erst dann die fruehere Fassung, packt aus, sperrt Startdatei, Ordner `programm` und Spielordner gegen Aenderungen und vergleicht die Pruefsumme der Startdatei.

## Spielen

1. Zero-K beenden, falls es laeuft. Andere grosse Programme schliessen (der Mac hat nur 8 GB Speicher).
2. Im Ordner `ZKG-Spiel` **doppelt auf `zkg-spiel.command` klicken**. Ein Terminalfenster zeigt, was passiert.
3. Warten: Es prueft erst die Dateien, dann erscheint das 3D-Fenster, dann Zero-K. Das Laden kann einige Minuten dauern. Fragt macOS nach einer Erlaubnis, lies die Frage und sag dem Team, was gefragt wurde.
4. Steht im Terminal `Spiel und 3D-Fenster sind verbunden`, geht es los. **Gespielt wird im 3D-Fenster.** Zero-K laeuft daneben mit und rechnet das Spiel; nicht minimieren, falls das Spiel dann stockt. Vor dem Spielbeginn waehlst du dort zwei Dinge, siehe naechster Punkt.
5. **Erst den Commander, dann den Startplatz** (beides im 3D-Fenster, das Menue von Zero-K brauchst du nicht):
   - In der Mitte erscheint die Commanderwahl: eine Kachel anklicken. Sie klappt dann ein. Das Kreuz schliesst sie ohne Wahl (dann bekommst du den Strike); die Kachel am rechten Rand oeffnet sie wieder.
   - Oben steht `Startposition anklicken`. Linksklick auf den Boden **in der markierten Startflaeche** (Linien auf dem Gelaende, Ringe sind empfohlene Punkte; notfalls die Kamera dorthin bewegen). Ein gruener Ring mit Mast zeigt die angenommene Stelle. Ein Klick ausserhalb der Flaeche bewirkt nichts.
   - **Ohne Startplatz beginnt das Spiel nicht**, du kannst dir also Zeit lassen. Nach dem ersten angenommenen Klick beginnt es etwa 20 Sekunden spaeter. Bis dahin kannst du Startplatz und Commander noch aendern.
6. Beenden: Zero-K beenden **oder** das 3D-Fenster schliessen **oder** im Terminal Control-C. Das jeweils andere wird mit beendet. Warte auf `Fertig`.

Laeuft Zero-K schon, bricht der Start mit einer Meldung ab. Es wird nichts beendet, was die Datei nicht selbst gestartet hat.

## Bedienung im 3D-Fenster

| Was | Wie |
| --- | --- |
| Einheit waehlen | Linksklick; mit Umschalt dazu; Rahmen ziehen; Doppelklick = alle gleichen |
| Bewegen, Angreifen, Reparieren, Bewachen | Rechtsklick (Mac: auch Control-Klick) auf Boden, Gegner oder eigene Einheit; mit Umschalt anhaengen. Auf Fabrik oder Bauer bewacht er; mit Bauern auf einen freien Metallpunkt baut er den Extraktor |
| Gruppe auf einer Linie verteilen | rechte Taste gedrueckt halten und eine Linie ziehen (Mac: auch mit Control, am Trackpad der bequemere Weg): jede ausgewaehlte Einheit bekommt einen eigenen Punkt, die Ringe zeigen die Ziele schon beim Ziehen; mit Umschalt beim Loslassen anhaengen. Fuer Kampfbewegung oder Patrouille erst F oder P, dann mit linker oder rechter Taste ziehen. Eine einzelne Einheit faehrt die Linie als Weg ab. Andere Maustaste oder Esc verwirft die Linie |
| Befehle | Knoepfe unten links oder Tasten M (bewegen), F (Kampfbewegung), P (Patrouille), T (angreifen), R (reparieren), X (halt) |
| Bauen | Bauer waehlen, Gebaeude im Menue anklicken, auf die Karte linksklicken; Umschalt = mehrere; `[` `]` oder R dreht; Rechtsklick oder Esc bricht ab |
| Mehrere in einer Reihe bauen | im Baumodus mit gedrueckter linker Taste ziehen: gruene Plaetze werden gebaut, rote (belegt) ausgelassen; mit Umschalt beim Loslassen anhaengen und weiterbauen. Rechtsklick oder Esc verwirft die Reihe. Metallextraktoren nur einzeln |
| Fabrik | Einheit im Menue anklicken: +1, mit Umschalt +5, mit Control oder Command +20, mit Alt direkt hinter den laufenden Bau; Rechtsklick nimmt heraus |
| Kamera | mit mittlerer Maustaste ziehen, zwei Finger auf dem Trackpad, W A S D oder Pfeile; Q und E drehen; Rad oder Zwei-Finger-Zoom; Leertaste zeigt die Auswahl |
| Bildrate anzeigen | Taste **B** (oben links; nochmal B blendet aus) |
| Abbrechen | Esc |
| Pause | Knopf oben rechts neben der Spielzeit; weiter mit demselben Knopf oder dem Feld `PAUSE` (die Mac-Tastatur hat keine Pause-Taste) |

Oben links steht die Spielzeit, oben in der Mitte Metall und Energie.

## Was noch fehlt

- Das Menue unten links ist **noch nicht das Menue von Zero-K**, sondern ein eigenes, einfaches.
- Es gibt **keine Animationen aus Zero-K**. Laufende Einheiten zeigen nur ein einfaches, nachgebautes Gangbild, Windrad und Radar drehen sich.
- Die neuen Funktionen dieser Fassung (Commander- und Startplatzwahl, Pause, Linien ziehen mit der Maus, Reichweitenringe, Wirtschaftswarnungen, neue Rechtsklick-Befehle, Abwesenheitsmeldung an Zero-K, zweiter Start) wurden noch nicht auf deinem Mac ausprobiert. Sag dem Team, was nicht geht, zu klein ist oder ruckelt (mit der Zahl hinter Taste B).

## Vor einem Start pruefen (wenn du sicher sein willst)

```bash
shasum -a 256 ~/ZKG-Spiel/zkg-spiel.command
```

Die lange Zeichenfolge muss genau der aus der Nachricht des Teams entsprechen. Die Datei zeigt beim Start auch selbst eine Pruefsumme an; eine ausgetauschte Datei koennte diese Anzeige aber faelschen. Verlass dich auf den Befehl oben.

Den Ordner `programm` prueft die Startdatei bei jedem Start selbst gegen ihre eingebaute Liste.

Ob Ordner und Datei noch gesperrt sind, zeigt dir ersatzweise dieser Befehl (er aendert nichts):

```sh
ls -leOd ~ ~/ZKG-Spiel
```

In der Zeile zu `ZKG-Spiel` soll `uchg` (gesperrt) stehen, und darunter soll keine Zeile mit `allow` folgen. Unter der Zeile zu deinem Benutzerordner stehen Zeilen mit `teambuild` und `allow`, solange das Konto die oben genannten Rechte hat. Der Befehl zeigt nur diese Einstellungen. Er beweist nicht, dass die Sperre auf deinem Mac wirklich jede Aenderung verhindert; das wurde noch nie ausprobiert.

## Gegner

Wenn vorhanden, spielt CircuitAI (Stufe Normal). Sie wurde auf diesem Mac noch nie gestartet. Bleibt der Gegner untaetig oder stuerzt das Spiel ab, auf den einfacheren Bot CAI umstellen:

```bash
touch ~/ZKG-Spiel/daten/bot-cai
```

Zurueck zu CircuitAI: `rm ~/ZKG-Spiel/daten/bot-cai`

## Wenn etwas nicht klappt

Das Terminalfenster nennt den Grund hinter `ABBRUCH:`. Stuerzt das 3D-Fenster waehrend des Spiels ab, steht dort `FEHLER:` und das Spiel wird beendet. Die Protokolle jedes Laufs liegen in `ZKG-Spiel/daten/logs/<Datum-Uhrzeit>/`. Schick dem Team die Meldung und bei Bedarf diesen Ordner. Er kann deinen Benutzernamen und Pfade enthalten.

## Was die Datei anfasst

- Schreibt in `~/ZKG-Spiel/daten`. Godot legt zusaetzlich seine ueblichen Dateien unter `~/Library/Application Support/Godot` an.
- Bricht ab, wenn in `daten` Eintraege anderer Konten oder Verknuepfungen liegen. Einzige Ausnahme: die Versions-Verknuepfungen, die die Schriftverwaltung der Engine (fontconfig) in `daten/zk-write/fontcache` anlegt und die auf eine Datei im selben Ordner zeigen.
- Legt bei jedem Start die Grafikdaten (etwa 80 MB) neu nach `~/ZKG-Spiel/daten/stand`.
- Liest Zero-K, deinen Zero-K-Ordner, `~/ZKG-Spiel/programm` und `/usr/local/share/zkg-gui`. Nach jedem Lauf steht in `zero-k-ordner-geaendert.txt`, ob sich im Zero-K-Ordner waehrenddessen etwas geaendert hat (soll leer sein).
- Diese Liste beschreibt, was die Datei tun soll. Was sie duerfte, steht oben unter "Bevor du es benutzt" (Einzelheiten: ADR-Entwurf 0009 in der Ablage des Teams).

## Entfernen

```bash
chflags -R nouchg ~/ZKG-Spiel && rm -rf ~/ZKG-Spiel
```

Das geht auch, wenn beim Einrichten abgebrochen wurde und die Startdatei fehlt. Die Dateien von Godot unter `~/Library/Application Support/Godot` bleiben.

## Fuer das Team

Neue Fassung ausliefern:

1. Aendert sich Client, Widget oder Asset-Liste: `STAND` in `launcher/macos/paket.py` auf den neuen Commit setzen und in der Startdatei `PAKET_SUM` (`paket.py` nennt den Wert) samt Commit und Protokollfassung im Kommentar darueber nachziehen.
2. Commit, dann `python3 launcher/macos/paket.py <neuer Ordner> --installiert <Ordner branch/ aus zkg-bundle.sh>`. Der Ordner enthaelt Paket, Pruefsummen, Nutzerblock und Anleitung.
3. Liegt neben dem Paket ein Kopierskript, vor dem ersten Aufruf `sha256sum kopieren.sh` gegen die Summe im Kopierplan vergleichen: `SHA256SUMS` deckt Skript und Plan nicht ab. `zkg-spiel-paket.tar.gz` nach `/Users/teambuild/zk-godot-test/start/` kopieren und dort die Pruefsumme zuruecklesen (Kopierplan; Ergaenzung zu ADR 0007 in ADR 0009, dem Ablageort hat der Nutzer zugestimmt).
4. Dem Nutzer im Chat `nutzer-block.sh` schicken, dazu die zwei Punkte aus "Bevor du es benutzt" im Wortlaut.

Pruefschritte beim ersten Spieltest auf dem Mac (nur dort klaerbar):

- Zweimal nacheinander spielen: das erste Spiel beenden (`Fertig` abwarten), dann erneut doppelklicken. Der zweite Start prueft die Ordner, die Engine und Schriftverwaltung beim ersten angelegt haben; die Verknuepfungen in `fontcache` sind nur mit Linux (fontconfig 2.18.3) belegt. Dem Team die Ausgabe dieses Befehls nach dem ersten und, auch bei `ABBRUCH`, nach dem zweiten Start schicken (er aendert nichts; welcher der Ordner ueberhaupt benutzt wird, ist offen):

  ```sh
  ls -l ~/ZKG-Spiel/daten/zk-write/fontcache ~/ZKG-Spiel/daten/zk-write/cache
  ```

- Commander- und Startplatzwahl: belegt nur mit der Linux-Engine ohne Fenster. Zeigt das Fenster von Zero-K dabei ein eigenes Auswahlmenue oder startet das Spiel nach dem Klick im 3D-Fenster nicht, dem Team melden.

Die Startdatei bindet den Testaufbau unter `/usr/local/share/zkg-gui` ueber `MANIFEST_SUM` und den Ordner `programm` ueber `PAKET_SUM`. Aendert sich eines davon, braucht es eine neue Startdatei.
