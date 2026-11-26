# ADR 0007: SSH-Zugriff des Teams auf den Test-Mac

Status: angenommen (Nutzer, 2026-11-26: „adr ok“)
Datum: 2026-11-26

## Kontext

Der Mac des Nutzers ist Testgerät. Der Zugang läuft per SSH als `teambuild`. Die Grenze ist nur organisatorisch: Hauptsitzung und Rollen auf dem Linux-Host haben denselben Zugang, und `teambuild` hat auf Wunsch des Nutzers weite ACL-Rechte in `/Users/stefafn` (siehe ADR 0006). `team-systemadministration` verlangt dafür eine Freigabe von Zielhost und Befehlsumfang durch den Nutzer.

## Entscheidung

Zielhost 100.90.164.57 (Tailscale), Benutzer `teambuild`, nur für Projekt ZKG.

Lesen:
- Metadaten (Name, Eigentümer, Rechte, ACL, Symlinkziel) in `/Applications/Zero-K.app`, im Ordner `/Users/stefafn/Library/Application Support/Zero-K` und in deren Elternordnern.
- Inhalte und Prüfsummen unter `/Users/teambuild/zk-godot-test`; nach der Installation Status und Logs unter `/usr/local/var/zkg-gui`.
- Prozesse nur nach Namen (eigene Prozesse, ob Zero-K läuft), keine fremden Kommandozeilen.

Schreiben:
- Nur unter `/Users/teambuild/zk-godot-test`: Projektstand (`branch/`), Installer, Test- und Prüfskript, Testlogs. Rückweg: vorherigen Stand sichern und zurückkopieren.

Testlauf, erst nach der Installation durch den Nutzer und nach seinem Okay je Lauf:
- `sudo -n /usr/local/libexec/zkg-gui start-zk|start-godot|stop|status` und `zkg-gui-test.sh`. Rückweg: `stop`.

Nicht erlaubt: anderes `sudo`, Rechte oder ACLs ändern, Dateien außerhalb der genannten Orte anlegen, ändern oder löschen (die vorhandene ACL erlaubt es technisch), persönliche Dateien lesen, SSH-Schlüssel oder Tokens lesen, fremde Prozesse beenden.

## Folgen

- Spielt der Nutzer, laufen nur nach seinem Okay gedrosselte Prüfungen mit Zeitgrenze und keine Starts.
- Die Freigabe gilt unbefristet bis zum Widerruf durch den Nutzer (Änderung vom 2026-11-26, Nutzer: „SSH-Freigabe gilt einfach so lange, wie du die brauchen kannst. Die gilt für immer.“; vorher längstens bis Ende Phase 1). Zielhost, Befehlsumfang und Verbote bleiben unverändert.
- Die Einhaltung beruht auf Regeln, nicht auf technischer Sperre. Der Nutzer akzeptiert das.
- Ändernde Schritte brauchen vorab einen Plan mit Rückweg im Review.
- Frühere Aufträge (ZKG-10, -13, -14, -19) liefen ohne dieses ADR per SSH, ZKG-14 auch schreibend. Die Freigabe gilt nicht rückwirkend; die Abweichung ist hier festgehalten.
