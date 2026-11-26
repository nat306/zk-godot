Starter für macOS (Testgerät).

# Spiel gegen den Bot per Doppelklick (ZKG-57)

Stand: auf Linux mit nachgebauten Mac-Befehlen getestet (`python3 tests/test_zkg_spiel.py`). **Auf dem Mac noch nie ausgeführt.**

`zkg-spiel.command` startet ein Spiel 1 gegen Bot auf Red Comet: das 3D-Fenster (Godot) und Zero-K nebeneinander. Du startest es in deinem eigenen Konto, ohne sudo und ohne Passwort.

## Was du brauchst

- Zero-K liegt in Programme (`/Applications/Zero-K.app`) und wurde schon einmal normal gestartet.
- Der Testaufbau vom letzten Mal ist noch installiert (`/usr/local/share/zkg-gui`, Stand c2b18a0). Daraus kommen Godot, 3D-Fenster, Widget und Karte.
- Das Team hat die Datei nach `/Users/teambuild/zk-godot-test/start/zkg-spiel.command` gelegt.

## Einmal einrichten

Programm "Terminal" oeffnen, den ganzen Block kopieren, einfuegen, Eingabetaste. Nimm den Block aus der **Nachricht des Teams an dich**, nicht aus einer Datei auf dem Mac. Er muss zur Pruefsumme in der Nachricht passen.

```bash
(
Z="$HOME/ZKG-Spiel"; F="$Z/zkg-spiel.command"
S=PRUEFSUMME
if [ -e "$Z" ] || [ -L "$Z" ]; then
  [ -d "$Z" ] && [ ! -L "$Z" ] && [ -O "$Z" ] || { echo "ABBRUCH: $Z ist nicht dein Ordner, dem Team melden"; exit 1; }
  chflags nouchg "$Z" && { [ ! -f "$F" ] || chflags nouchg "$F"; } || exit 1
else
  mkdir -m 700 "$Z" || exit 1
fi
chmod -N "$Z" && chmod 700 "$Z" && rm -f "$F" &&
cp -X /Users/teambuild/zk-godot-test/start/zkg-spiel.command "$F" && chmod -N "$F" && chmod 400 "$F" &&
{ [ -d "$Z/daten" ] || mkdir "$Z/daten"; } && [ ! -L "$Z/daten" ] && [ -O "$Z/daten" ] &&
chmod -N "$Z/daten" && chmod 700 "$Z/daten" &&
chflags uchg "$F" "$Z" &&
[ "$(shasum -a 256 < "$F" | cut -d' ' -f1)" = "$S" ] &&
chflags nouchg "$F" && chmod 500 "$F" && chflags uchg "$F" &&
echo "FERTIG: Pruefsumme stimmt ($S)" && open "$Z" ||
echo "ABBRUCH: nicht starten, dem Team melden"
)
```

Am Ende muss `FERTIG: Pruefsumme stimmt` stehen. Dann oeffnet sich der Ordner `ZKG-Spiel` in deinem Benutzerordner. Bei `ABBRUCH` nichts starten.

Was der Block tut: Er kopiert die Datei in einen Ordner, der dir gehoert, nimmt anderen Konten die Rechte daran, sperrt Datei und Ordner gegen Aenderungen und vergleicht die Pruefsumme.

## Spielen

1. Zero-K beenden, falls es laeuft. Andere grosse Programme schliessen (der Mac hat nur 8 GB Speicher).
2. Im Ordner `ZKG-Spiel` **doppelt auf `zkg-spiel.command` klicken**. Ein Terminalfenster zeigt, was passiert.
3. Warten: zuerst erscheint das 3D-Fenster, dann Zero-K. Das Laden kann einige Minuten dauern. Fragt macOS nach einer Erlaubnis, lies die Frage und sag dem Team, was gefragt wurde.
4. Steht im Terminal `Spiel und 3D-Fenster sind verbunden`, geht es los.
5. Im 3D-Fenster kannst du bisher eigene Einheiten anklicken und bewegen. Bauen und alles andere geht im Zero-K-Fenster. Zero-K nicht minimieren, falls das Spiel dann stockt.
6. Beenden: Zero-K beenden **oder** das 3D-Fenster schliessen **oder** im Terminal Control-C. Das jeweils andere wird mit beendet. Warte auf `Fertig`.

Laeuft Zero-K schon, bricht der Start mit einer Meldung ab. Es wird nichts beendet, was die Datei nicht selbst gestartet hat.

## Vor einem Start pruefen (wenn du sicher sein willst)

```bash
shasum -a 256 ~/ZKG-Spiel/zkg-spiel.command
```

Die lange Zeichenfolge muss genau der aus der Nachricht des Teams entsprechen. Die Datei zeigt beim Start auch selbst eine Pruefsumme an; eine ausgetauschte Datei koennte diese Anzeige aber faelschen. Verlass dich auf den Befehl oben.

## Gegner

Wenn vorhanden, spielt CircuitAI (Stufe Normal). Sie wurde auf diesem Mac noch nie gestartet. Bleibt der Gegner untaetig oder stuerzt das Spiel ab, auf den einfacheren Bot CAI umstellen:

```bash
touch ~/ZKG-Spiel/daten/bot-cai
```

Zurueck zu CircuitAI: `rm ~/ZKG-Spiel/daten/bot-cai`

## Wenn etwas nicht klappt

Das Terminalfenster nennt den Grund hinter `ABBRUCH:`. Die Protokolle jedes Laufs liegen in `ZKG-Spiel/daten/logs/<Datum-Uhrzeit>/`. Schick dem Team die Meldung und bei Bedarf diesen Ordner. Er kann deinen Benutzernamen und Pfade enthalten.

## Was die Datei anfasst

- Schreibt in `~/ZKG-Spiel/daten`. Godot legt zusaetzlich seine ueblichen Dateien unter `~/Library/Application Support/Godot` an.
- Liest Zero-K, deinen Zero-K-Ordner und `/usr/local/share/zkg-gui`. Nach jedem Lauf steht in `zero-k-ordner-geaendert.txt`, ob sich im Zero-K-Ordner waehrenddessen etwas geaendert hat (soll leer sein).
- Der Schutz hilft gegen Verwechslung und heimlichen Austausch der Datei. Er hilft nicht, solange das Konto `teambuild` in anderen Teilen deines Kontos schreiben darf (siehe ADR-Entwurf 0009 in der Ablage des Teams).

## Entfernen

```bash
chflags nouchg ~/ZKG-Spiel ~/ZKG-Spiel/zkg-spiel.command && rm -rf ~/ZKG-Spiel
```

## Fuer das Team

Neue Fassung ausliefern:

1. `sha256sum launcher/macos/zkg-spiel.command` im gepruefteten Commit bilden.
2. Datei nach `/Users/teambuild/zk-godot-test/start/zkg-spiel.command` kopieren (liegt im erlaubten Ordner, ADR 0007) und dort die Pruefsumme zuruecklesen.
3. Dem Nutzer im Chat den Block oben schicken, `PRUEFSUMME` durch den Wert aus Schritt 1 ersetzt.

Die Datei bindet den Stand unter `/usr/local/share/zkg-gui` ueber `MANIFEST_SUM`. Wird dort ein neuer Stand installiert, braucht es eine neue Startdatei mit neuer Pruefsumme.
