#!/bin/bash -p
# zkg-spiel: ein Spiel 1 gegen Bot auf Red Comet, per Doppelklick im eigenen Mac-Konto, ohne sudo (ZKG-57).
# Liest: Zero-K.app und Zero-K-Datenordner (Engine, Spiel), root-eigener Baum von zkg-gui (nur Godot, Karte
# und Modelle, ZKG-15) und den Ordner "programm" neben dieser Datei (3D-Fenster, Widget, Asset-Liste).
# Schreibt: nur in den Ordner "daten" neben dieser Datei; Godot legt zusaetzlich seine
# ueblichen Nutzerdaten unter ~/Library/Application Support/Godot an. Beendet nur selbst gestartete Prozesse.
# Einrichtung und Pruefsumme: launcher/macos/README.md. Muss mit bash 3.2 laufen.
set -u
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
LC_ALL=C
export LC_ALL
umask 077

# --- feste Orte und gebundener Stand ---
# MANIFEST_SUM: installierter Testaufbau (zk-godot c2b18a0). PAKET_SUM: Ordner "programm" (zk-godot 7ade93731c6d9ef7cc395be5da07e3e1172bd030,
# Protokoll v6), gebaut mit launcher/macos/paket.py.
SHARE=/usr/local/share/zkg-gui
APP=/Applications/Zero-K.app
MANIFEST_SUM=c19ce8631170fb2534ba6591976345d1362fe9c5aee9a5cc61d71d6cf539905e
PAKET_SUM=7c2dba8abebc4ac2390bda7bd9b301b66e214885c3a655f18f7fb97c74fd273a
GODOT_TEAM=6K46PWY5DM
PORT=47800
HOSTPORT=8452
WARTE=90
NACHLAUF=15

SPRING=$APP/Contents/MacOS/spring
DATA=$APP/Contents/Resources/data
GODOT=$SHARE/Godot.app/Contents/MacOS/Godot
KARTE=original/maps/red_comet/red_comet.sd7

LOG=
LOCK=
GPID=
EPID=
BERICHT=nein
rc=0
grc=0
verbunden=nein

# Fremde Namen und Logzeilen koennen Terminal-Steuerzeichen enthalten.
sauber() { tr -c '[:print:]\n' '?'; }
say() {
  printf '%s\n' "$*" | sauber
  if [ -n "$LOG" ]; then printf '%s %s\n' "$(date +%H:%M:%S)" "$*" | sauber >> "$LOG/start.log"; fi
}
die() {
  say ""
  say "ABBRUCH: $*"
  say "Es wurde kein Spiel gestartet oder das Spiel wird jetzt beendet. Dieses Fenster darfst du schliessen."
  exit 1
}

# Nur eigene, noch laufende Kinder dieses Skripts: eine wiederverwendete PID hat einen anderen Elternprozess.
lebt() {
  [ -n "$1" ] && [ "$(ps -o ppid= -p "$1" 2>/dev/null | tr -d ' ')" = "$$" ] \
    && case "$(ps -o stat= -p "$1" 2>/dev/null)" in Z*|'') false ;; *) true ;; esac
}
beende() { # PID Name
  local i=0
  lebt "$1" || return 0
  say "Beende $2 ..."
  kill -TERM "$1" 2>/dev/null
  while lebt "$1" && [ $i -lt $NACHLAUF ]; do sleep 1; i=$((i+1)); done
  if lebt "$1"; then
    say "$2 reagiert nicht, wird hart beendet."
    kill -KILL "$1" 2>/dev/null
    sleep 1
  fi
}
# Laeuft nach jedem Ende eines Spielstarts genau einmal, auch nach Control-C oder geschlossenem Terminal.
berichten() {
  local da
  [ $BERICHT = ja ] || return 0
  BERICHT=nein
  cp -f "$W/infolog.txt" "$LOG/infolog.txt" 2>/dev/null
  if grep -q 'ZKG Bridge: verbunden' "$LOG/infolog.txt" 2>/dev/null; then verbunden=ja; fi
  say "Verbindung Spiel und 3D-Fenster in diesem Lauf: $verbunden"
  if [ "$rc" -ne 0 ]; then
    say "Letzte Fehlerzeile der Engine:"
    say "$(grep -E 'Fatal|Error' "$LOG/infolog.txt" 2>/dev/null | tail -n 1 | cut -c1-300)"
  fi
  if [ "$grc" -ne 0 ]; then
    say "FEHLER: Das 3D-Fenster ist abgestuerzt oder mit einem Fehler beendet worden (Code $grc)."
    say "Bitte dem Team melden. Siehe $LOG/godot.log und $LOG/godot-engine.log"
  fi
  # Kontrolle, ob die Engine trotz eigenem Schreibordner etwas im Zero-K-Ordner veraendert hat (nur lesen).
  if find "$ZKDATA" -newer "$LOG/marke" -print > "$LOG/zero-k-ordner-geaendert.txt" 2>/dev/null; then
    say "Im Zero-K-Ordner waehrend des Laufs geaenderte Eintraege: $(grep -c . "$LOG/zero-k-ordner-geaendert.txt")"
  else
    say "Zero-K-Ordner nicht vollstaendig kontrollierbar."
  fi
  da=$(laeuft) || true
  if [ -n "$da" ]; then say "Hinweis: Es laeuft noch (wird nicht beendet):
$da"; fi
  say "Protokolle: $LOG"
  say "Fertig. Dieses Fenster darfst du schliessen."
}
aufraeumen() {
  trap '' HUP INT TERM QUIT
  trap - EXIT
  beende "$EPID" "Zero-K"
  beende "$GPID" "das 3D-Fenster"
  berichten
  if [ -n "$LOCK" ]; then rm -f "$LOCK/pid"; rmdir "$LOCK" 2>/dev/null; fi
}
trap aufraeumen EXIT
# Ein geschlossenes Terminalfenster darf das Aufraeumen nicht durch Schreibfehler abbrechen.
trap '' PIPE
trap 'exit 130' HUP INT TERM QUIT

# --- Pruefungen vor dem ersten Schreibschritt ---
[ "$(id -u)" -ne 0 ] || die "Bitte ohne sudo starten (Doppelklick genuegt)."
ICH=$(id -u)
[ -n "${HOME:-}" ] && [ -d "$HOME" ] || die "Benutzerordner nicht gefunden."
HIER=$(cd "$(dirname "$0")" 2>/dev/null && pwd -P) || die "Ort dieser Datei nicht lesbar."
SELBST=$HIER/$(basename "$0")
OWN=$HIER/daten
PROG=$HIER/programm
CLIENT=$PROG/client
WIDGET=$PROG/bridge/recoil/zkg_bridge.lua
STAND=$OWN/stand/assets-extern
EINRICHTEN="Bitte den Einrichtungsschritt aus der Anleitung wiederholen."

erlaubende_acl() { ls -lde "$@" 2>/dev/null | grep -Eq '^ *[0-9]+: .* allow '; }
# Eigener, geschuetzter Ort: sonst koennte ein anderes Konto Datei oder Spielordner austauschen.
for p in "$HIER" "$SELBST" "$OWN" "$PROG"; do
  [ -e "$p" ] && [ ! -L "$p" ] || die "$p fehlt oder ist eine Verknuepfung. $EINRICHTEN"
  [ "$(stat -f %u "$p")" = "$ICH" ] || die "$p gehoert nicht dir. $EINRICHTEN"
  [ $(( 8#$(stat -f %Lp "$p") & 8#022 )) -eq 0 ] || die "$p ist fuer andere schreibbar. $EINRICHTEN"
  ls -lde "$p" >/dev/null 2>&1 || die "Rechte nicht lesbar: $p"
  if erlaubende_acl "$p"; then die "$p hat Zusatzrechte fuer andere Konten. $EINRICHTEN"; fi
done
for p in "$HIER" "$SELBST" "$PROG"; do
  case ",$(stat -f %Sf "$p")," in *,uchg,*) ;; *) die "$p ist nicht gesperrt. $EINRICHTEN" ;; esac
done
# Einzige erlaubte Verknuepfungen (ZKG-75): fontconfig der Engine (belegt mit 2.18.3) legt in zk-write/fontcache
# <hash>-le64.cache-<alt> an, die auf <hash>-le64.cache-<neu> im selben Ordner zeigen. $1 Verknuepfung, $2 Ordner.
# Das Ziel muss ein blosser Dateiname mit demselben <hash> sein (kein "/"): so fuehrt auch eine Kette nie hinaus.
FC_LINK='
[ "${1%/*}" = "$2" ] && [[ ${1##*/} =~ ^([0-9a-f]{32}-le64\.cache-)[0-9]+$ ]] || exit 1
vorn=${BASH_REMATCH[1]}
ziel=$(readlink -n "$1" && echo .) || exit 1
ziel=${ziel%.}
[[ $ziel == "$vorn"* && ${ziel#"$vorn"} =~ ^[0-9]+$ ]]
'
# Der Eigentuemer wird fuer jeden Eintrag geprueft, auch fuer diese Verknuepfungen.
fremd=$(find "$OWN" \( ! -user "$ICH" -o \( -type l ! -exec /bin/bash -p -c "$FC_LINK" fc-link {} "$OWN/zk-write/fontcache" \; \) \) \
  -print 2>/dev/null) || die "$OWN nicht vollstaendig pruefbar."
[ -z "$fremd" ] || die "Im Spielordner liegen fremde Dateien oder Verknuepfungen: $(printf '%s\n' "$fremd" | head -n 3)"
acls=$(find "$OWN" -acl -exec ls -lde {} + 2>/dev/null) || die "$OWN nicht vollstaendig pruefbar."
if printf '%s\n' "$acls" | grep -Eq '^ *[0-9]+: .* allow '; then
  die "Im Spielordner liegen Dateien mit Zusatzrechten fuer andere Konten."
fi
fremd=$(find "$PROG" \( ! -user "$ICH" -o \( ! -type f ! -type d \) -o -perm -g+w -o -perm -o+w \) -print 2>/dev/null) \
  || die "$PROG nicht vollstaendig pruefbar."
[ -z "$fremd" ] || die "Im Programmordner liegen fremde oder unsichere Eintraege: $(printf '%s\n' "$fremd" | head -n 3)
$EINRICHTEN"
acls=$(find "$PROG" -acl -exec ls -lde {} + 2>/dev/null) || die "$PROG nicht vollstaendig pruefbar."
if printf '%s\n' "$acls" | grep -Eq '^ *[0-9]+: .* allow '; then
  die "Im Programmordner liegen Dateien mit Zusatzrechten fuer andere Konten. $EINRICHTEN"
fi

# Laeuft schon etwas? Alle Konten. Es wird nichts beendet.
laeuft() {
  local liste pid user cmd
  # -ww: sonst kuerzt macOS den Programmpfad auf die Fensterbreite und Treffer fehlen.
  liste=$(ps -axww -o pid=,user=,comm=) || return 1
  while read -r pid user cmd; do
    case "$cmd" in
      "$APP"/*|"$GODOT") ;;
      *) case "${cmd##*/}" in spring|spring-headless|spring-dedicated|Zero-K) ;; *) continue ;; esac ;;
    esac
    printf '%s (Prozess %s, Konto %s)\n' "${cmd##*/}" "$pid" "$user"
  done <<< "$liste"
}
da=$(laeuft) || die "Prozessliste nicht lesbar."
[ -z "$da" ] || die "Zero-K oder ein Testlauf laeuft bereits:
$da
Bitte normal beenden und dann erneut doppelklicken."
tcp_belegt() { ( exec 3<>"/dev/tcp/127.0.0.1/$PORT" ) 2>/dev/null; }
if tcp_belegt; then die "Anschluss $PORT ist belegt (laeuft schon ein Testlauf?). Bitte beenden oder dem Team melden."; fi
udp=$(netstat -an -p udp 2>/dev/null) || die "Netzwerkliste nicht lesbar."
if printf '%s\n' "$udp" | awk -v p="$HOSTPORT" '$1 ~ /^udp/ && $4 ~ ("[.:]" p "$") { f=1 } END { exit !f }'; then
  die "Anschluss $HOSTPORT ist belegt (laeuft schon ein Spiel?)."
fi

[ -x "$SPRING" ] || die "Zero-K fehlt: $SPRING"
[ -d "$DATA/base" ] && [ -d "$DATA/fonts" ] || die "Grunddaten der Engine fehlen unter $DATA (base, fonts)."
[ -f "$APP/Contents/Resources/fontconfig.conf" ] || die "fontconfig.conf fehlt in Zero-K.app."
ZKDATA="$HOME/Library/Application Support/Zero-K"
[ -d "$ZKDATA" ] || die "Zero-K-Datenordner fehlt: $ZKDATA (Zero-K einmal normal starten)."
case "$ZKDATA$APP" in *:*) die "Doppelpunkt im Pfad nicht unterstuetzt." ;; esac

# Programmteile: root-eigen, fuer andere nicht aenderbar, Inhalt wie vom Team gebunden.
NEU="Der Testaufbau unter $SHARE fehlt oder ist veraendert. Bitte dem Team melden."
d=$SHARE
while :; do
  [ -d "$d" ] && [ ! -L "$d" ] || die "$NEU ($d)"
  [ "$(stat -f %u "$d")" = 0 ] || die "$NEU ($d gehoert nicht root)"
  [ $(( 8#$(stat -f %Lp "$d") & 8#022 )) -eq 0 ] || die "$NEU ($d ist schreibbar)"
  if erlaubende_acl "$d"; then die "$NEU ($d hat Zusatzrechte)"; fi
  [ "$d" = / ] && break
  d=$(dirname "$d")
done
hit=$(find "$SHARE" \( ! -user 0 -o \( ! -type l \( -perm -g+w -o -perm -o+w \) \) \) -print 2>/dev/null) || die "$NEU"
[ -z "$hit" ] || die "$NEU (unsichere Rechte: $(printf '%s\n' "$hit" | head -n 3))"
acls=$(find "$SHARE" -acl -exec ls -lde {} + 2>/dev/null) || die "$NEU"
if printf '%s\n' "$acls" | grep -Eq '^ *[0-9]+: .* allow '; then die "$NEU (Zusatzrechte im Baum)"; fi
say "Pruefe den Testaufbau (dauert einige Sekunden) ..."
[ -f "$SHARE/zkg-manifest.sha256" ] || die "$NEU (Dateiliste fehlt)"
ist=$(shasum -a 256 < "$SHARE/zkg-manifest.sha256" | cut -d' ' -f1)
[ "$ist" = "$MANIFEST_SUM" ] || die "$NEU (anderer Stand als diese Startdatei; neue Startdatei noetig)"
(cd "$SHARE" && shasum -a 256 -c zkg-manifest.sha256 >/dev/null 2>&1) || die "$NEU (Pruefsummen weichen ab)"
[ -s "$SHARE/assets-extern/$KARTE" ] || die "$NEU (Karte fehlt)"
[ -x "$GODOT" ] || die "$NEU (Godot fehlt)"
codesign --verify --deep --strict "$SHARE/Godot.app" >/dev/null 2>&1 || die "$NEU (Godot-Signatur ungueltig)"
sig=$(codesign -dv "$SHARE/Godot.app" 2>&1) || die "$NEU (Godot-Signatur nicht lesbar)"
grep -qx "TeamIdentifier=$GODOT_TEAM" <<< "$sig" || die "$NEU (Godot-Signatur von anderem Herausgeber)"

# Programmordner: Dateiliste an diese Startdatei gebunden, Inhalt geprueft, keine zusaetzliche Datei
# (Godot wuerde z. B. eine hineingelegte override.cfg lesen).
KAPUTT="Der Ordner $PROG fehlt oder ist veraendert. $EINRICHTEN"
[ -f "$PROG/paket.sha256" ] || die "$KAPUTT (Dateiliste fehlt)"
ist=$(shasum -a 256 < "$PROG/paket.sha256" | cut -d' ' -f1)
[ "$ist" = "$PAKET_SUM" ] || die "$KAPUTT (anderer Stand als diese Startdatei)"
(cd "$PROG" && shasum -a 256 -c paket.sha256 >/dev/null 2>&1) || die "$KAPUTT (Pruefsummen weichen ab)"
soll=$(cut -c67- "$PROG/paket.sha256" | sort) || die "$KAPUTT"
ist=$(cd "$PROG" && find . -type f ! -name .DS_Store ! -path ./paket.sha256 | sed 's|^\./||' | sort) || die "$KAPUTT"
[ "$ist" = "$soll" ] || die "$KAPUTT (zusaetzliche oder fehlende Dateien)"
for f in "$WIDGET" "$CLIENT/project.godot" "$PROG/daten.sha256" "$PROG/assets-extern/manifest.json"; do
  [ -s "$f" ] || die "$KAPUTT ($f fehlt)"
done

# --- ab hier wird geschrieben, nur unter $OWN ---
# Bekannte Luecke: Starten zwei Laeufe fast gleichzeitig, kann der zweite die noch leere Sperre des ersten
# fuer einen Rest halten und entfernen.
if ! mkdir "$OWN/lauf.lock" 2>/dev/null; then
  alt=$(cat "$OWN/lauf.lock/pid" 2>/dev/null)
  case "$alt" in ''|*[!0-9]*) alt= ;; esac
  if [ -n "$alt" ] && kill -0 "$alt" 2>/dev/null; then die "Diese Startdatei laeuft bereits (Prozess $alt)."; fi
  # Rest eines hart beendeten Laufs; die Prozess- und Anschlusspruefung oben war leer.
  rm -f "$OWN/lauf.lock/pid"
  rmdir "$OWN/lauf.lock" 2>/dev/null
  mkdir "$OWN/lauf.lock" 2>/dev/null || die "Sperre nicht anlegbar: $OWN/lauf.lock"
fi
LOCK=$OWN/lauf.lock
echo "$$" > "$LOCK/pid" || die "Spielordner nicht beschreibbar."

W=$OWN/zk-write
L=$OWN/logs/$(date +%Y%m%d-%H%M%S)-$$
mkdir -p "$L" "$W/maps" "$W/LuaUI/Widgets" "$W/LuaUI/Config" "$W/cache" || die "Spielordner nicht beschreibbar."
LOG=$L
say "Protokolle: $LOG"
shasum -a 256 < "$SELBST" | cut -d' ' -f1 > "$LOG/startdatei.sha256"
say "Pruefsumme dieser Startdatei: $(cat "$LOG/startdatei.sha256")"
: > "$LOG/marke" || die "Protokoll nicht beschreibbar."

# Asset-Ordner fuer das 3D-Fenster bei jedem Start neu: unveraenderte Daten aus dem Testaufbau, Asset-Liste
# aus dem Programmordner. daten.sha256 bindet die kopierten Daten. Build pictures and command icons come from
# the program folder (bound by PAKET_SUM, checked above); the installed test setup does not have them.
say "Stelle die Grafikdaten zusammen ..."
rm -rf "$OWN/stand" && mkdir -p "$STAND" \
  && cp -R "$SHARE/assets-extern/abgeleitet" "$SHARE/assets-extern/original" "$STAND/" \
  && cp -R "$PROG/assets-extern/original/." "$STAND/original/" \
  && cat "$PROG/assets-extern/manifest.json" > "$STAND/manifest.json" || die "Grafikdaten nicht kopierbar."
(cd "$STAND" && shasum -a 256 -c "$PROG/daten.sha256" >/dev/null 2>&1) \
  || die "$NEU (Grafikdaten passen nicht zu diesem Stand)"
cp -f "$STAND/$KARTE" "$W/maps/red_comet.sd7" || die "Karte nicht kopierbar."
cp -f "$WIDGET" "$W/LuaUI/Widgets/zkg_bridge.lua" || die "Widget nicht kopierbar."
# Das Spiel schreibt eigene Einstellungen in diese Datei; nur ersetzen, wenn die Freischaltung fehlt.
Z=$W/LuaUI/Config/ZK_data.lua
if ! grep -q 'Local Widgets Config' "$Z" 2>/dev/null; then
  printf '%s\n' 'return {' '  ["Local Widgets Config"] = {' '    useLocalWidgets = true,' \
    '    useLocalWidgetsFirst = true,' '  },' '}' > "$Z" || die "Widget-Freischaltung nicht schreibbar."
fi
# Sparsame Vorgaben nur beim ersten Start (Wirkung nicht gemessen); spaetere Aenderungen bleiben.
# LogFlushLevel=0: Logzeilen sofort schreiben, sonst fehlen sie, wenn die Engine von aussen beendet wird.
if [ ! -e "$W/springsettings.cfg" ]; then
  printf '%s\n' 'Fullscreen = 0' 'XResolutionWindowed = 1280' 'YResolutionWindowed = 720' \
    'MacRetinaMode = 0' 'GroundDecals = 0' 'LogFlushLevel = 0' > "$W/springsettings.cfg" || die "Einstellungen nicht schreibbar."
fi

# Gegner: CircuitAI, wenn sie fuer Apple-Chips in Zero-K.app liegt, sonst die im Spiel enthaltene CAI.
KI=1052188CircuitAINormal64
KIDIR=$DATA/AI/Skirmish/$KI/stable
KIVERSION='    Version=stable;'
if [ -e "$OWN/bot-cai" ]; then
  say "Gegner: CAI (gewaehlt durch die Datei bot-cai)."
  KI=CAI
elif [ -f "$KIDIR/AIInfo.lua" ] && [ -f "$KIDIR/libSkirmishAI.dylib" ] && [ -d "$DATA/AI/Interfaces/C/0.1" ] \
    && file -b "$KIDIR/libSkirmishAI.dylib" 2>/dev/null | grep -q 'arm64'; then
  say "Gegner: CircuitAI (Stufe Normal). Reagiert er nicht oder stuerzt das Spiel ab: Anleitung, Abschnitt Gegner."
else
  say "Gegner: CAI (CircuitAI fuer diesen Mac nicht gefunden)."
  KI=CAI
fi
[ "$KI" != CAI ] || KIVERSION=
# StartPosType=2: der Spieler waehlt im 3D-Fenster Commander und Startposition. Das Spiel beginnt erst nach der
# Wahl der Position (init_auto_ready.lua meldet ihn dann bereit). Nie mit der Modoption fixedstartpos=1
# verbinden: dann bleibt das Spiel im Vorspiel (protocol/PROTOCOL.md, startbox).
cat > "$OWN/script.txt" <<S || die "Startskript nicht schreibbar."
[GAME]
{
  GameType=zk:stable;
  MapName=Red Comet;
  IsHost=1;
  HostIP=127.0.0.1;
  HostPort=$HOSTPORT;
  MyPlayerName=Spieler;
  StartPosType=2;
  GameStartDelay=15;
  NumPlayers=1;
  NumTeams=2;
  NumAllyTeams=2;
  [PLAYER0]
  {
    Name=Spieler;
    Team=0;
    Spectator=0;
  }
  [AI0]
  {
    Name=Bot;
    ShortName=$KI;
$KIVERSION
    Team=1;
    Host=0;
  }
  [TEAM0]
  {
    TeamLeader=0;
    AllyTeam=0;
    RgbColor=0 0 1;
    Side=Cybernetic;
  }
  [TEAM1]
  {
    TeamLeader=0;
    AllyTeam=1;
    RgbColor=1 0 0;
    Side=Cybernetic;
  }
  [ALLYTEAM0]
  {
    NumAllies=0;
  }
  [ALLYTEAM1]
  {
    NumAllies=0;
  }
}
S
cp -f "$OWN/script.txt" "$LOG/script.txt"

# Saubere Umgebung: nichts aus Shell-Startdateien erreicht Engine oder Godot.
sauberer_start() {
  exec env -i HOME="$HOME" USER="${USER:-}" LOGNAME="${LOGNAME:-}" PATH="$PATH" TMPDIR="${TMPDIR:-/tmp}" \
    LANG=en_US.UTF-8 "$@"
}

say "Starte das 3D-Fenster ..."
( cd "$LOG" && sauberer_start "$GODOT" --print-fps --path "$CLIENT" --log-file "$LOG/godot-engine.log" \
    -- --assets="$STAND" ) \
  > "$LOG/godot.log" 2>&1 < /dev/null &
GPID=$!
i=0
until lsof -a -p "$GPID" -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; do
  sleep 1
  lebt "$GPID" || die "Das 3D-Fenster wurde sofort beendet. Siehe $LOG/godot.log"
  i=$((i+1))
  [ $i -lt $WARTE ] || die "Das 3D-Fenster wartet nach $WARTE s nicht auf das Spiel. Siehe $LOG/godot.log"
done

# Zweite Pruefung direkt vor der Engine: inzwischen koennte Zero-K gestartet worden sein.
da=$(laeuft) || die "Prozessliste nicht lesbar."
da=$(grep -v "(Prozess $GPID, " <<< "$da") || true
[ -z "$da" ] || die "Inzwischen laeuft Zero-K:
$da"

say "Starte Zero-K (das Laden kann einige Minuten dauern) ..."
rm -f "$W/infolog.txt"
# Kein SPRING_WRITEDIR: der Zero-K-Datenordner bleibt Lesequelle.
( cd "$W" && sauberer_start SPRING_DATADIR="$ZKDATA:$DATA" \
    FONTCONFIG_FILE="$APP/Contents/Resources/fontconfig.conf" XDG_CACHE_HOME="$W/cache" \
    "$SPRING" --isolation-dir "$ZKDATA" --write-dir "$W" --config "$W/springsettings.cfg" "$OWN/script.txt" ) \
  > "$LOG/zero-k.log" 2>&1 < /dev/null &
EPID=$!
BERICHT=ja
say ""
say "Zum Beenden: Zero-K beenden, das 3D-Fenster schliessen oder hier Control-C druecken."
while lebt "$EPID" && lebt "$GPID"; do
  if [ $verbunden = nein ] && grep -q 'ZKG Bridge: verbunden' "$W/infolog.txt" 2>/dev/null; then
    verbunden=ja
    say "Spiel und 3D-Fenster sind verbunden."
    say "Im 3D-Fenster: Commander waehlen, dann in die Startflaeche klicken. Ohne diesen Klick beginnt das Spiel nicht."
  fi
  sleep 2
done

if lebt "$EPID"; then
  wait "$GPID" 2>/dev/null
  grc=$?
  [ "$grc" -ne 0 ] || say "Das 3D-Fenster wurde geschlossen."
  beende "$EPID" "Zero-K"
  wait "$EPID" 2>/dev/null
else
  wait "$EPID" 2>/dev/null
  rc=$?
  say "Zero-K wurde beendet (Code $rc)."
  # Hat sich das 3D-Fenster selbst beendet, zaehlt sein Code; ein laufendes beenden wir gleich selbst.
  if ! lebt "$GPID"; then
    wait "$GPID" 2>/dev/null
    grc=$?
  fi
fi
EPID=
beende "$GPID" "das 3D-Fenster"
GPID=
berichten
[ "$rc" -eq 0 ] && [ "$grc" -eq 0 ] || exit 1
exit 0
