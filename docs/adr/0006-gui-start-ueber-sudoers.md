# ADR 0006: GUI-Start auf dem Mac über einen eng begrenzten sudoers-Eintrag

Status: vorgeschlagen (ZKG-15, Korrekturen ZKG-18 nach Review ZKG-16, ACL-Entscheid ZKG-21, Nachreview offen; Weg C vom Nutzer gewählt, Installation und Test offen)

## Kontext

Die Engine braucht den WindowServer; per ssh als `teambuild` (uid 503, kein Admin) startet sie nicht (ZKG-14). Die GUI-Sitzung gehört `stefafn` (uid 501, Admin).

## Akzeptiertes Risiko: die enge sudoers-Grenze begrenzt `teambuild` nicht

Nutzer am 26.11.2026: Die ACL für `teambuild` bleibt; die Freigabe auf `Zero-K.app` stammt von ihm.

Befund (26.11.2026, 13:29, mit `ls -lde` gelesen, nicht ausprobiert; weitere Pfade nicht vollständig geprüft): `user:teambuild allow list,add_file,search,add_subdirectory,delete_child,…,file_inherit,directory_inherit` auf `/Users/stefafn`, `/Users/stefafn/Library` und `/Applications/Zero-K.app/Contents/Resources/data/{AI,base,fonts}`.

Folge: `teambuild` darf in `/Users/stefafn` schreiben und kann damit Code ablegen, der als `stefafn` (Admin) läuft, etwa Shell-Startdateien, LaunchAgents, Widgets oder KI-Bibliotheken der Engine, ganz ohne diesen sudoers-Eintrag. Über das Admin-Konto ist mittelbar auch root erreichbar (etwa durch eine untergeschobene Passwortabfrage). Wer `teambuild` oder seinen SSH-Schlüssel kontrolliert, ist deshalb wie `stefafn` selbst zu behandeln. Wrapper und sudoers-Regel verhindern Fehlbedienung, sie sind keine Sicherheitsgrenze gegen `teambuild`.

## Entscheidung

- `/usr/local/libexec/zkg-gui` (root:wheel 0755) kennt nur `start-zk`, `start-godot`, `stop`, `status`.
- `/private/etc/sudoers.d/zkg-gui` (0440) erlaubt `teambuild` genau diese vier Aufrufe als root ohne Passwort, mit `env_reset, !env_keep, !env_check` für den Wrapper (die Listen aus der macOS-sudoers gelten dort nicht).
- Gestartet wird mit `launchctl bootstrap gui/501` aus root-eigenen plist-Dateien (feste Labels `local.zkg.zk`, `local.zkg.godot`). Der Prozess läuft als `stefafn` in dessen GUI-Sitzung; `stop` entlädt nur diese Jobs. Nach dem Start prüft der Wrapper reale und effektive uid des Prozesses; ohne PID oder bei anderer uid als 501 entlädt er den Job sofort. Zwischen Start und Prüfung liegt etwa eine Sekunde; dass die Jobs als 501 laufen, ist erst durch den Test belegt. Statt `launchctl asuser 501`, weil `asuser` allein die Benutzer-ID nicht wechselt (Prozess liefe als root) und eine eigene PID-Verwaltung bräuchte.
- Aller ausgeführte Code (Godot.app, Client, Widget, Startskript, plist) liegt root-eigen unter `/usr/local/share/zkg-gui` bzw. wird von dort kopiert. Quellen werden einmalig bei der Installation aus dem Ordner von `teambuild` gelesen und gegen feste SHA-256 geprüft.
- Spieldaten kommen aus dem Zero-K-Datenordner von `stefafn` (`--isolation-dir`, als Lesezugriff gedacht), nicht aus der Kopie von `teambuild`. Ob die Engine dort trotzdem schreibt (Cache, Lock), ist offen; Testschritt: `find` mit Zeitmarke als `stefafn` vor und nach einem Lauf.
- Vor dem ersten Schreibschritt prüft der Installer `Zero-K.app` und den Datenordner: Eigentümer nur root oder `stefafn`, nichts gruppen- oder weltschreibbar, keine ACL mit `allow` für ein anderes Konto als `teambuild`, Symlinks nur innerhalb dieser beiden Bäume; in der Elternkette ist Gruppenschreibrecht nur für `wheel`/`admin` zulässig. Sonst bricht er ab. `allow`-Einträge für genau `user:teambuild` führen nur zu einer Warnung. Von `teambuild` selbst angelegte Dateien in diesen Bäumen haben einen fremden Eigentümer und führen weiterhin zum Abbruch.
- Die root-eigenen Pfade (Wrapper, `share`, `var`, sudoers-Datei), ihre Elternordner und `/private/var/root` dürfen keine `allow`-ACL tragen, auch nicht für `teambuild`; der Installer prüft das vor dem Schreiben und vor beziehungsweise direkt nach der Rechtevergabe.

## Dateirechte

| Pfad | Eigentümer, Modus | stefafn-Prozess | teambuild |
| --- | --- | --- | --- |
| `/usr/local/libexec/zkg-gui`, `/usr/local/share/zkg-gui` | root:wheel, 0755/0644 | liest, führt aus | liest |
| `/usr/local/var/zkg-gui` | root:wheel 0755 | liest | liest |
| darunter `zk-write/`, `logs/` | stefafn:staff 0755, Umask 022 | schreibt | liest |

`teambuild` soll das Write-Dir nicht beschreiben (der Datenordner ist ihm laut ACL ohnehin offen): Dort geladene KI-Bibliotheken und Widgets wären Code im Konto `stefafn`. Der Ordner ist für alle lokalen Konten lesbar. Jede Neuinstallation löscht `/usr/local/var/zkg-gui` samt Logs und legt ihn neu an.

## Risiko des Eintrags selbst

Die folgende Liste beschreibt nur, was der sudoers-Eintrag hinzufügt. Was `teambuild` insgesamt kann, steht oben beim akzeptierten Risiko.

Kann:
- Die zwei festen Programme jederzeit starten und beenden, solange `stefafn` an der Konsole angemeldet ist: Fenster oder Vollbild erscheinen, Fokus und Ton werden gestört, CPU und RAM belegt (8 GiB, parallel zu einem laufenden Spiel).
- Logs und Write-Dir lesen; sie können Pfade, Widgetnamen und Spieldaten aus dem Konto `stefafn` enthalten.
- Als beliebiger lokaler Prozess mit den laufenden Programmen sprechen: Port 47800 (Godot lauscht ohne Authentisierung; wer den Port vorher belegt, erhält die Daten des Widgets) und Spielserver 127.0.0.1:8452.
- Die einzige Verbindung des Godot-Clients zuerst belegen: das Widget aussperren, `hello` und Status fälschen und Daten ohne Zeilenende senden. Seit c73f755 trennt der Client, wenn eine unvollständige Zeile 4 MiB übersteigt. `hello` im Test beweist deshalb nichts gegenüber `teambuild` selbst. Ein Weg zur Codeausführung ist nicht bekannt (nur `JSON.parse_string`, laut Review ZKG-16).

Über Wrapper und sudoers nicht möglich (Entwurfsziel, durch Test zu belegen): eigene Argumente, Dateien oder Umgebungsvariablen an Wrapper oder Jobs übergeben; andere Befehle als root oder `stefafn` ausführen; andere Prozesse beenden.

Restrisiken:
- Der Wrapper läuft als root. Ein Fehler darin trifft das ganze System; jede Änderung braucht ein Review.
- Seit c73f755 nimmt das Widget `command` (nur `move` für eigene Einheiten, mit Prüfung) vom Socket an. Jeder lokale Prozess, der Port 47800 zuerst belegt, kann so die Einheiten des Testgefechts bewegen und den Sichtstand lesen.
- Das Spiel lädt Inhalte und lokale Widgets aus dem Datenordner von `stefafn`; Zero-K.app gehört `stefafn`. `teambuild` kann laut ACL Teile davon ändern (siehe oben). Die übrigen Rechte prüft der Installer nur zum Zeitpunkt der Installation; der Wrapper erkennt spätere Änderungen nicht.
- `launchd` öffnet die Logdateien in einem Ordner, den `stefafn` beschreibt; ob als root, ist offen. Ein Prozess von `stefafn` (Admin) könnte dort einen Link setzen, also mittelbar auch `teambuild` (siehe oben).
- Die Prüfsummen binden den Stand vom 26.11.2026, sie belegen keine Herkunft. Godot ist zusätzlich gegen die offizielle SHA512-Liste (Mac-Datei gleich) und bei der Installation gegen die Signatur-Team-ID geprüft; die Karte hat keinen Herkunftsnachweis.
- Wer den Installer vor dem Aufruf ändern kann, wird root. Deshalb nie aus einem Pfad ausführen, den `teambuild` beschreiben kann (sein Ordner, `/Users/stefafn`), sondern nur die root-eigene Kopie nach Prüfsummenvergleich.

## Ablauf für den Nutzer

Voraussetzung: Installer und Stand c73f755 (`branch/`) liegen unter `/Users/teambuild/zk-godot-test/`. Im Terminal als `stefafn`:

1. `/usr/bin/sudo /usr/bin/install -o root -g wheel -m 700 /Users/teambuild/zk-godot-test/zkg-gui-install.sh /private/var/root/zkg-gui-install.sh`
2. `/usr/bin/sudo /usr/bin/shasum -a 256 /private/var/root/zkg-gui-install.sh` und mit dem Sollwert aus der Meldung des Teams vergleichen (nicht mit einer Datei auf dem Mac).
3. Nur bei Gleichheit: `/usr/bin/sudo /bin/bash /private/var/root/zkg-gui-install.sh`

Grenze: Weil `teambuild` die Shell-Umgebung von `stefafn` verändern kann, schützt dieser Ablauf vor Verwechslung und Austausch der Datei, nicht vor einem bereits böswilligen `teambuild`.

## Bildschirmaufnahme

Dieser Eintrag erteilt keine macOS-Freigabe „Bildschirmaufnahme“. Screenshots des Fensters per ssh wären ein eigener Entscheid (TCC-Freigabe durch den Nutzer) und sind nicht Teil dieses ADR.

## Alternative (nur Vergleich)

SSH-Schlüssel direkt für `stefafn`: weniger Bauteile, aber `teambuild`-Nutzer erhielten eine volle Shell im Admin-Konto mit allen Daten; den GUI-Start müsste man trotzdem über `launchctl` lösen. Verworfen. Wegen der ACL ist der Sicherheitsabstand zu dieser Alternative gering.

## Folgen

- Neue Stände von Client, Widget, Karte oder Godot brauchen neue Prüfsummen und einen erneuten Root-Schritt des Nutzers. Das ist Absicht.
- Rückbau: `sudo /bin/bash /private/var/root/zkg-gui-install.sh --remove` (entfernt Recht, Jobs, Wrapper, `share` und `var`; Godot-Nutzerdaten im Konto `stefafn` bleiben).
