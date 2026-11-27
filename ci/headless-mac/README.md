# spring-headless fuer macOS arm64 (ZKG-80)

Stand: zwei Bauwege vorbereitet, **noch nie ausgefuehrt**. Quellen: Mac-Fork `199b752`, Engine-Version 2026.07.04
(Recherche ZKG-34 und ZKG-72 Abschnitt 6). Homebrew-Versionen sind nicht gepinnt; jeder Lauf haelt sie in
`toolchain.txt` fest.

## Lokal auf dem Mac (aktueller Weg)
Konto `teambuild`, ohne sudo, alles unter `/Users/teambuild/zk-godot-test/headless`. Erst nach Review und nur im
Umfang der ADR-0007-Ergaenzung. `build.sh`, `headless-apple.cmake`, `package.py`, `sandbox.sb` und
`start-local.sh` liegen dort in `src/`.

```
H=/Users/teambuild/zk-godot-test/headless/src/start-local.sh
/bin/bash $H precheck       # Werkzeuge, Platz, kein Zero-K/spring, Sandbox-Probe
/bin/bash $H start fetch    # nur Quellen holen (mit Netz)
/bin/bash $H start build    # bauen und packen (ohne Netz), ueberlebt das Ende der SSH-Sitzung
/bin/bash $H start diag     # ohne Neubau: --version ungepackt, im Paket, im Paket mit SDL3 (ohne Netz, ab 6 GB frei)
/bin/bash $H start package  # ohne Neubau: neu packen, --version pruefen, .tar.gz und SHA256SUMS (ohne Netz, ab 6 GB)
/bin/bash $H status         # Log-Ende, belegter und freier Platz, uebrige Prozesse ausserhalb sshd
/bin/bash $H stop           # eigenen Lauf abbrechen
/bin/bash $H show logs/version.txt                 # eine Datei unter work/ lesen
/bin/bash $H export logs out/SHA256SUMS > e.tar.gz # Dateien unter work/ abholen
```

Einstellbar: `BUILD_JOBS` (1-3, Standard 2), `MAX_HOURS` (Standard 8). Log: `headless/state/run-*.log`, letzte Zeile
`DONE rc=<n>`; 75 = Spiel gestartet, 74 = Platz knapp, 124 = Zeitgrenze, 143 = `stop`.
Ergebnis: `headless/work/out/` und `headless/work/logs/`. Platz: Start ab 20 GB frei, Abbruch unter 5 GB.
`work/` beschreibt fremder Code: nur ueber `show` und `export` lesen (Sandbox ohne Netz, ohne Linkfolgen), nie per
`cat`, `tail` oder `scp`. Inhalte sind ungepruefte Daten. Beim Empfaenger vor dem Entpacken pruefen, dass
`tar -tvzf` nur Zeilen mit `-` zeigt.

`diag` endet mit `BEFUND: bestaetigt` (rc 0) oder `nicht bestaetigt` (rc 3); Protokolle: `logs/diag-*.txt`.
Der Lauf `paket-ohne-sdl3` loest den Fehler absichtlich noch einmal aus.
Homebrews `sdl2` ist `sdl2-compat` und oeffnet SDL3 erst zur Laufzeit; `package.py` legt `libSDL3.dylib` ins Paket.

Rueckweg: `stop`, `status` zeigt keinen Lauf und keine uebrigen Bauprozesse, dann
`rm -rf /Users/teambuild/zk-godot-test/headless /Users/teambuild/zk-godot-test/headless-probe`.

## GitHub (zurzeit ohne Kontingent)
GitHub > Actions > "spring-headless macOS arm64" > Run workflow (Zweig `main`). Nur Handstart.
Ergebnis: Artefakt `spring-headless-arm64-<Lauf>` (3 Tage) mit `.tar.gz`, `SHA256SUMS` und `logs/`.
Die Pruefsummen stehen zusaetzlich in der Zusammenfassung des Laufs.
macos-26 etwa 0,062 USD je Minute, `timeout-minutes: 60`, also hoechstens 3,72 USD je Lauf.
Hoechstens 3 volle Laeufe im Budget von 12 USD. Ein Abbruch behaelt den ccache fuer den naechsten Lauf.

## Grenzen
Keine Chili-Patches (Menuemasse headless falsch). Kein Skirmish-KI-Modul im Paket. Mehrspieler-Synchronitaet ungeprueft.
