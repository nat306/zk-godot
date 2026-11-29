#!/bin/bash -p
# zkg-spiel: one game against a bot, started by double click in your own Mac account, without sudo (ZKG-57).
# Game, map and engine version come from the match file content.json of the package, bound by CONTENT_SUM (ZKG-167).
# Liest: Zero-K.app (Grunddaten, Gegner-KI) und Zero-K-Datenordner (Spiel), root-eigener Baum von zkg-gui (nur
# Godot, Karte und Modelle, ZKG-15) und neben dieser Datei die Ordner "programm" (3D-Fenster, Widget,
# Asset-Liste) und "engine" (vom Team gebaute Zero-K-Engine ohne Fenster, ZKG-80/131).
# Die Partie rechnet "engine/spring-headless" ohne Fenster. Die Datei daten/zk-fenster waehlt stattdessen wie
# bisher die Engine aus Zero-K.app mit eigenem Fenster.
# Schreibt: nur in den Ordner "daten" neben dieser Datei; Godot legt zusaetzlich seine
# ueblichen Nutzerdaten unter ~/Library/Application Support/Godot an. Beendet nur selbst gestartete Prozesse und
# eine verwaiste eigene "engine/spring-headless" aus einem frueheren Lauf (sie hat kein Fenster zum Schliessen).
# Einrichtung und Pruefsumme: launcher/macos/README.md. Muss mit bash 3.2 laufen.
set -u
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
LC_ALL=C
export LC_ALL
umask 077

# --- feste Orte und gebundener Stand ---
# MANIFEST_SUM: installierter Testaufbau (zk-godot c2b18a0). PAKET_SUM: Ordner "programm" (zk-godot 92c12adad38a9d024563d9ca6e647de5e2a2a9d3,
# Protokoll v8), gebaut mit launcher/macos/paket.py. ENGINE_SUM: Liste engine.sha256 im Ordner "engine",
# aus launcher/macos/paket.py.
# CONTENT_SUM: SHA-256 of content.json beside this file (launcher/content.json of the commit of this file).
SHARE=/usr/local/share/zkg-gui
APP=/Applications/Zero-K.app
MANIFEST_SUM=c19ce8631170fb2534ba6591976345d1362fe9c5aee9a5cc61d71d6cf539905e
PAKET_SUM=4e9c5bffcae15379950541490530a0c58bf167287e67f4326b3bcc7bf810edc5
ENGINE_SUM=81fb58a371819220f4e9b28c6e45c7ae04511e2ca4881c5868f870832ab8b99c
CONTENT_SUM=cba8b6e564e5c7466c8544911ecb000edea878e3783ea6c19d676aaaef001a22
GODOT_TEAM=6K46PWY5DM
PORT=47800
HOSTPORT=8452
WARTE=90
NACHLAUF=15
# nach so vielen Sekunden ohne Verbindung ein Hinweis (ohne Fenster sieht man das Laden nicht)
GEDULD=300

SPRING=$APP/Contents/MacOS/spring
DATA=$APP/Contents/Resources/data
GODOT=$SHARE/Godot.app/Contents/MacOS/Godot

LOG=
LOCK=
GPID=
EPID=
BERICHT=nein
rc=0
grc=0
verbunden=nein
FENSTER=nein
ENAME="die Zero-K-Simulation"
selbst_beendet=nein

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
  beende "$EPID" "$ENAME"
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
ENGINE=$HIER/engine
MATCH=$HIER/content.json
HEADLESS=$ENGINE/spring-headless
CLIENT=$PROG/client
WIDGET=$PROG/bridge/recoil/zkg_bridge.lua
STAND=$OWN/stand/assets-extern
EINRICHTEN="Bitte den Einrichtungsschritt aus der Anleitung wiederholen."

erlaubende_acl() { ls -lde "$@" 2>/dev/null | grep -Eq '^ *[0-9]+: .* allow '; }
# Eigener, geschuetzter Ort: sonst koennte ein anderes Konto Datei oder Spielordner austauschen.
for p in "$HIER" "$SELBST" "$OWN" "$PROG" "$ENGINE" "$MATCH"; do
  [ -e "$p" ] && [ ! -L "$p" ] || die "$p fehlt oder ist eine Verknuepfung. $EINRICHTEN"
  [ "$(stat -f %u "$p")" = "$ICH" ] || die "$p gehoert nicht dir. $EINRICHTEN"
  [ $(( 8#$(stat -f %Lp "$p") & 8#022 )) -eq 0 ] || die "$p ist fuer andere schreibbar. $EINRICHTEN"
  ls -lde "$p" >/dev/null 2>&1 || die "Rechte nicht lesbar: $p"
  if erlaubende_acl "$p"; then die "$p hat Zusatzrechte fuer andere Konten. $EINRICHTEN"; fi
done
for p in "$HIER" "$SELBST" "$PROG" "$ENGINE" "$MATCH"; do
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
for p in "$PROG" "$ENGINE"; do
  fremd=$(find "$p" \( ! -user "$ICH" -o \( ! -type f ! -type d \) -o -perm -g+w -o -perm -o+w \) -print 2>/dev/null) \
    || die "$p nicht vollstaendig pruefbar."
  [ -z "$fremd" ] || die "Im Ordner $p liegen fremde oder unsichere Eintraege: $(printf '%s\n' "$fremd" | head -n 3)
$EINRICHTEN"
  acls=$(find "$p" -acl -exec ls -lde {} + 2>/dev/null) || die "$p nicht vollstaendig pruefbar."
  if printf '%s\n' "$acls" | grep -Eq '^ *[0-9]+: .* allow '; then
    die "Im Ordner $p liegen Dateien mit Zusatzrechten fuer andere Konten. $EINRICHTEN"
  fi
done
if [ -e "$OWN/zk-fenster" ]; then FENSTER=ja; ENAME="Zero-K"; fi

# Rest eines hart beendeten Laufs: die Simulation ohne Fenster rechnet dann weiter und niemand kann sie
# schliessen. Beendet wird nur genau unsere Programmdatei, nur im eigenen Konto und nur ohne Elternprozess
# (Elternprozess 1): die Simulation eines noch laufenden Starts haengt an dessen Startdatei.
waisen() {
  local liste pid eltern uid cmd
  liste=$(ps -axww -o pid=,ppid=,uid=,comm=) || return 1
  while read -r pid eltern uid cmd; do
    if [ "$eltern" = 1 ] && [ "$uid" = "$ICH" ] && [ "$cmd" = "$HEADLESS" ]; then printf '%s\n' "$pid"; fi
  done <<< "$liste"
}
rest=$(waisen) || die "Prozessliste nicht lesbar."
if [ -n "$rest" ]; then
  for p in $rest; do
    say "Eine Simulation aus einem frueheren Lauf rechnet noch (Prozess $p). Sie wird beendet."
    kill -TERM "$p" 2>/dev/null
  done
  i=0
  while rest=$(waisen) && [ -n "$rest" ] && [ $i -lt $NACHLAUF ]; do sleep 1; i=$((i+1)); done
  # frisch gelesen: nie ein Signal an eine inzwischen neu vergebene Prozessnummer
  rest=$(waisen) || die "Prozessliste nicht lesbar."
  for p in $rest; do
    say "Prozess $p reagiert nicht, wird hart beendet."
    kill -KILL "$p" 2>/dev/null
  done
  [ -z "$rest" ] || sleep 1
fi

# Laeuft schon etwas? Alle Konten. Hier wird nichts beendet.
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

# --- match file (ZKG-167) ---
# Game, map and engine version of this match, in the form of launcher/content.json. The values are input: they reach
# file paths and the engine's start script, so only the characters of launcher/content_check.py pass (same rules,
# ported to /usr/bin/perl with its own JSON::PP; nothing from the file is ever executed). Printable ASCII only.
# Counting the strings of the text finds repeated keys and values that are not texts.
MATCH_PL='
use strict; use warnings;
use JSON::PP ();
sub bad { print "$_[0]\n"; exit 1 }
my $path = $ARGV[0];
bad("not a file") unless -f $path;
open(my $f, "<:raw", $path) or bad("not readable");
my $text = "";
while (length($text) <= 65536) { my $n = read($f, $text, 65537, length $text); bad("not readable") unless defined $n; last unless $n }
bad("file too large") if length($text) > 65536;
bad("only printable ASCII is allowed") if $text =~ /[^\t\n\r\x20-\x7e]/;
my $m = eval { JSON::PP->new->utf8->decode($text) };
bad("not valid JSON") unless defined $m;
sub keys_are { my ($e, @want) = @_; ref($e) eq "HASH" && join(" ", sort keys %$e) eq join(" ", sort @want) }
my $more = ref($m) eq "HASH" && exists $m->{other_maps};
bad("it needs exactly the entries game, map and engine (optional: other_maps)")
  unless keys_are($m, "game", "map", "engine", $more ? "other_maps" : ());
my @others;
if ($more) {
  bad("other_maps must be a list of 1 to 63 map entries")
    unless ref($m->{other_maps}) eq "ARRAY" && @{$m->{other_maps}} >= 1 && @{$m->{other_maps}} <= 63;
  @others = @{$m->{other_maps}};
}
my (@out, %names, %files);
for (["game", "packages", "sdp", $m->{game}], map { ["map", "maps", "sd7|sdz", $_] } $m->{map}, @others) {
  my ($kind, $folder, $ending, $e) = @$_;
  bad("$kind needs exactly the texts name, archive and sha256")
    unless keys_are($e, "name", "archive", "sha256") && !grep { !defined $_ || ref $_ || $_ eq "" } values %$e;
  bad("$kind name has characters that are not allowed")
    unless $e->{name} =~ /\A[A-Za-z0-9](?:[A-Za-z0-9 ._+()-]{0,78}[A-Za-z0-9._+()-])?\z/;
  my ($file) = $e->{archive} =~ m{\A\Q$folder\E/([A-Za-z0-9][A-Za-z0-9._-]{0,99})\z};
  bad("$kind archive must be a file directly in $folder/ with an allowed name and ending")
    unless defined $file && $file =~ /\.(?:$ending)\z/;
  bad("$kind sha256 must be 64 lower case hex digits") unless $e->{sha256} =~ /\A[0-9a-f]{64}\z/;
  if ($kind eq "map") {
    bad("maps need different names") if $names{$e->{name}}++;
    bad("maps need different archives") if $files{lc $e->{archive}}++;
  }
  push @out, @$e{"name", "archive", "sha256"};
}
my $engine = $m->{engine};
bad("engine needs exactly the text version")
  unless keys_are($engine, "version") && defined $engine->{version} && !ref $engine->{version};
bad("engine version must look like NNNN.NN.NN") unless $engine->{version} =~ /\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\z/;
my ($keys, $strings) = (0, 0);
while ($text =~ /"(?:[^"\\]|\\.)*"(\s*:)?/g) { $strings++; $keys++ if defined $1 }
my $n = @others;
bad("a key appears twice or a value is not a text")
  unless $keys == 10 + ($more ? 1 + 3 * $n : 0) && $strings == 17 + ($more ? 1 + 6 * $n : 0);
my @rest = splice(@out, 6);
print "$_\n" for "OK", @out, $engine->{version}, $n, @rest, "END";
'
# Only the file of the package counts. paket.sha256 and engine.sha256 do not list it, so it is bound here.
[ -f "$MATCH" ] || die "The match file $MATCH is not a file."
ist=$(shasum -a 256 < "$MATCH" | cut -d' ' -f1)
[ "$ist" = "$CONTENT_SUM" ] || die "The match file $MATCH differs from the one this start file was built for.
Please repeat the setup step of the guide."
werte=$(env -i PATH="$PATH" LC_ALL=C perl -e "$MATCH_PL" "$MATCH" 2>&1)
mrc=$?
# the maps to choose from: number 0 is "map", the others are "other_maps"
MAP_NAMES=() MAP_ARCHIVES=() MAP_SUMS=()
{ IFS= read -r ok; IFS= read -r SPIEL; IFS= read -r SPIEL_INDEX; IFS= read -r SPIEL_SUM; IFS= read -r 'MAP_NAMES[0]'
  IFS= read -r 'MAP_ARCHIVES[0]'; IFS= read -r 'MAP_SUMS[0]'; IFS= read -r ENGINE_VERSION; IFS= read -r anzahl
  i=1
  while [[ $anzahl =~ ^[0-9]+$ ]] && [ $i -le "$anzahl" ]; do
    IFS= read -r "MAP_NAMES[$i]"; IFS= read -r "MAP_ARCHIVES[$i]"; IFS= read -r "MAP_SUMS[$i]"; i=$((i+1))
  done
  IFS= read -r ende; } <<< "$werte"
[ $mrc -eq 0 ] && [ "$ok" = OK ] && [ "$ende" = END ] || die "The match file $MATCH cannot be used (check ended with code $mrc):
$(printf '%s\n' "$werte" | head -n 3 | cut -c1-300)"
# sets the values of map number $1; KARTE: the map inside the test setup and the asset folder, if they have it
waehle() {
  KARTE_NAME=${MAP_NAMES[$1]}
  KARTE_SUM=${MAP_SUMS[$1]}
  KARTE_DATEI=${MAP_ARCHIVES[$1]##*/}
  KARTE=original/maps/${KARTE_DATEI%.*}/$KARTE_DATEI
}
waehle 0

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

# Engine ohne Fenster: wie der Programmordner an diese Startdatei gebunden (ausfuehrbarer Code).
if [ $FENSTER = nein ]; then
  AUSWEG="Ausweg mit Zero-K-Fenster: touch \"$OWN/zk-fenster\""
  KAPUTT_E="Der Ordner $ENGINE fehlt oder ist veraendert. $EINRICHTEN"
  [ -f "$ENGINE/engine.sha256" ] || die "$KAPUTT_E (Dateiliste fehlt)"
  ist=$(shasum -a 256 < "$ENGINE/engine.sha256" | cut -d' ' -f1)
  [ "$ist" = "$ENGINE_SUM" ] || die "$KAPUTT_E (anderer Stand als diese Startdatei)"
  (cd "$ENGINE" && shasum -a 256 -c engine.sha256 >/dev/null 2>&1) || die "$KAPUTT_E (Pruefsummen weichen ab)"
  soll=$(cut -c67- "$ENGINE/engine.sha256" | sort) || die "$KAPUTT_E"
  ist=$(cd "$ENGINE" && find . -type f ! -name .DS_Store ! -path ./engine.sha256 | sed 's|^\./||' | sort) || die "$KAPUTT_E"
  [ "$ist" = "$soll" ] || die "$KAPUTT_E (zusaetzliche oder fehlende Dateien)"
  [ -x "$HEADLESS" ] || die "$KAPUTT_E (spring-headless nicht ausfuehrbar)"
  # The version of the bundled engine stands in its source notice (bound by ENGINE_SUM).
  gebaut=$(sed -n '1s/.*, version \([0-9][0-9.]*\), .*/\1/p' "$ENGINE/SOURCE.txt" 2>/dev/null)
  [ "$gebaut" = "$ENGINE_VERSION" ] || die "The match needs engine $ENGINE_VERSION, the engine in this package has version ${gebaut:-unknown}. Please tell the team.
$AUSWEG"
  # Grunddaten und Gegner-KI kommen aus Zero-K.app und muessen zur Version der Engine passen.
  version=$(sed -n 's/.*"engine_version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
    "$APP/Contents/Resources/port-build.json" 2>/dev/null | head -n 1)
  if [ -z "$version" ]; then
    say "Hinweis: Die Engine-Version von Zero-K.app ist nicht lesbar. Die Simulation hat Version $ENGINE_VERSION."
  elif [ "$version" != "$ENGINE_VERSION" ]; then
    die "Zero-K.app hat Engine $version, die mitgelieferte Simulation $ENGINE_VERSION. Bitte dem Team melden.
$AUSWEG"
  fi
fi

# --- Zero-K content (ZKG-166) ---
# The engine only warns about a differing game archive and goes on loading, so this file must refuse it. The rules
# are a port of launcher/content_check.py (a Mac has no usable Python without extra software); limits:
# launcher/macos/README.md. /usr/bin/perl is part of macOS and already runs shasum.
# Prints "OK <files>" if every file of the package index lies in pool/ with the size and MD5 the index names,
# otherwise up to three lines with the reason.
POOL_PL='
use strict; use warnings;
use Digest::MD5; use IO::Uncompress::Gunzip qw($GunzipError);
my ($index, $pool) = @ARGV;
sub bad { print "$_[0]\n"; exit 1 }
sub unpack_to {
  my ($path, $limit, $take) = @_;
  my $z = IO::Uncompress::Gunzip->new($path, MultiStream => 1, Transparent => 0, Strict => 1) or return;
  my ($block, $length, $n) = ("", 0, 0);
  while ($length <= $limit && ($n = $z->read($block, 1 << 20)) > 0) { $take->($block); $length += $n }
  return $n < 0 ? undef : $length;
}
my ($data, $max) = ("", 16 * 1024 * 1024);
my $size = unpack_to($index, $max, sub { $data .= $_[0] });
bad("package index not readable") unless defined $size && $size > 0 && $size <= $max;
my ($i, $count, @faults) = (0, 0);
while ($i < length $data) {
  my $n = ord substr($data, $i, 1);
  my $end = $i + 1 + $n;
  bad("package index cut off") if $end + 24 > length $data;
  my $name = substr($data, $i + 1, $n);
  my $md5 = unpack("H32", substr($data, $end, 16));
  my $want = unpack("N", substr($data, $end + 20, 4));
  my $file = "$pool/" . substr($md5, 0, 2) . "/" . substr($md5, 2) . ".gz";
  my $digest = Digest::MD5->new;
  my $got = unpack_to($file, $want, sub { $digest->add($_[0]) });
  if (!defined $got) { push @faults, "$name: pool file $file not readable" }
  elsif ($got != $want || $digest->hexdigest ne $md5) { push @faults, "$name: pool file $file has other content" }
  last if @faults == 3;
  $i = $end + 24; $count++;
}
bad(join "\n", @faults) if @faults;
print "OK $count\n";
'
inhalt_falsch() {
  die "The Zero-K content on this Mac differs from what this version of the game was built for ($SPIEL, map $KARTE_NAME).
$1
Nothing was changed. Zero-K may have updated or damaged its files. Please send this message to the team."
}
summe() { shasum -a 256 < "$1" 2>/dev/null | cut -d' ' -f1; }
# the places the map of the match may come from
orte() { ORTE=("$SHARE/assets-extern/$KARTE" "$ZKDATA/maps/$KARTE_DATEI" "$DATA/maps/$KARTE_DATEI"); }

# --- map choice (ZKG-168) ---
# Only maps of the checked match file are offered, and of those only the ones with a file in one of the places above.
# Presence alone counts here; the checksum of the chosen map is compared below.
if [ ${#MAP_NAMES[@]} -gt 1 ]; then
  angebot= fehlt= i=0
  while [ $i -lt ${#MAP_NAMES[@]} ]; do
    waehle $i; orte; da=nein
    for m in "${ORTE[@]}"; do
      if [ -e "$m" ] || [ -L "$m" ]; then da=ja; fi
    done
    if [ $da = ja ]; then angebot="$angebot $i"; else fehlt="$fehlt${fehlt:+, }$KARTE_NAME"; fi
    i=$((i+1))
  done
  waehle 0
  [ -z "$fehlt" ] || say "Not installed: $fehlt"
  # one installed map is taken without a question; with none the check below speaks for map number 0
  angebot=${angebot# }
  if [ -n "$angebot" ] && [[ $angebot != *" "* ]]; then
    waehle "$angebot"
  elif [ -n "$angebot" ]; then
    say "Maps:"
    nr=0
    for i in $angebot; do
      nr=$((nr+1))
      # the 3D window draws flat ground for a map without graphics in its asset list
      hinweis=
      grep -qF "\"${MAP_NAMES[$i]}\":" "$PROG/assets-extern/manifest.json" 2>/dev/null || hinweis=" (flat terrain)"
      say "  $nr) ${MAP_NAMES[$i]}$hinweis"
    done
    wahl=
    while [ -z "$wahl" ]; do
      printf 'Map [1]: '
      IFS= read -r antwort || die "No map was chosen."
      antwort=${antwort:-1}
      nr=0
      for i in $angebot; do
        nr=$((nr+1))
        [ "$antwort" != "$nr" ] || wahl=$i
      done
      [ -n "$wahl" ] || say "Enter a number from 1 to $nr."
    done
    waehle "$wahl"
  fi
fi

say "Checking the Zero-K game content (takes a moment) ..."
index=$ZKDATA/$SPIEL_INDEX
[ -f "$index" ] || inhalt_falsch "Game: $SPIEL is not installed. Missing file: $index"
ist=$(summe "$index")
[ "$ist" = "$SPIEL_SUM" ] || inhalt_falsch "Game: checksum of $index differs.
Expected sha256 $SPIEL_SUM, found ${ist:-nothing (file not readable)}"
ergebnis=$(env -i PATH="$PATH" LC_ALL=C perl -e "$POOL_PL" "$index" "$ZKDATA/pool" 2>&1)
prc=$?
if [ $prc -ne 0 ] || ! [[ $ergebnis =~ ^OK\ [1-9][0-9]*$ ]]; then
  inhalt_falsch "Game: the files of $SPIEL are not as listed (check ended with code $prc):
$(printf '%s\n' "$ergebnis" | head -n 3 | cut -c1-300)"
fi
# The map comes from the test setup or from a map folder of Zero-K. Every copy that exists must be the expected
# file, because the engine could load any of them.
KARTE_QUELLE=
orte
for m in "${ORTE[@]}"; do
  if [ ! -e "$m" ] && [ ! -L "$m" ]; then continue; fi
  ist=$(summe "$m")
  [ "$ist" = "$KARTE_SUM" ] || inhalt_falsch "Map: checksum of $m differs.
Expected sha256 $KARTE_SUM, found ${ist:-nothing (file not readable)}"
  [ -n "$KARTE_QUELLE" ] || KARTE_QUELLE=$m
done
[ -n "$KARTE_QUELLE" ] || inhalt_falsch "Map: $KARTE_NAME is not installed. No file $KARTE_DATEI in the test setup,
in $ZKDATA/maps or in $DATA/maps"
say "Zero-K content OK: $SPIEL (${ergebnis#OK } files) and the map $KARTE_NAME."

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
say "Match file: $MATCH"
cp "$MATCH" "$LOG/match.json" || die "The log folder cannot be written."
say "Pruefsumme dieser Startdatei: $(cat "$LOG/startdatei.sha256")"
: > "$LOG/marke" || die "Protokoll nicht beschreibbar."

# Asset-Ordner fuer das 3D-Fenster bei jedem Start neu: unveraenderte Daten aus dem Testaufbau, Asset-Liste
# aus dem Programmordner. daten.sha256 bindet die kopierten Daten. Build pictures, command icons, rank icons,
# ground textures and unit sounds come from the program folder (bound by PAKET_SUM, checked above); the installed test setup lacks them.
say "Stelle die Grafikdaten zusammen ..."
rm -rf "$OWN/stand" && mkdir -p "$STAND" \
  && cp -R "$SHARE/assets-extern/abgeleitet" "$SHARE/assets-extern/original" "$STAND/" \
  && cp -R "$PROG/assets-extern/original/." "$STAND/original/" \
  && cp -R "$PROG/assets-extern/abgeleitet/." "$STAND/abgeleitet/" \
  && cat "$PROG/assets-extern/manifest.json" > "$STAND/manifest.json" || die "Grafikdaten nicht kopierbar."
(cd "$STAND" && shasum -a 256 -c "$PROG/daten.sha256" >/dev/null 2>&1) \
  || die "$NEU (Grafikdaten passen nicht zu diesem Stand)"
# the copy just assembled (bound by daten.sha256) if it has this map
if [ -f "$STAND/$KARTE" ]; then KARTE_QUELLE=$STAND/$KARTE; fi
# only the map of this match: an earlier one could carry the same map name
rm -f "$W/maps/"*.sd7 "$W/maps/"*.sdz && cp -f "$KARTE_QUELLE" "$W/maps/$KARTE_DATEI" || die "The map cannot be copied."
cp -f "$WIDGET" "$W/LuaUI/Widgets/zkg_bridge.lua" || die "Widget nicht kopierbar."
# Das Spiel schreibt eigene Einstellungen in diese Datei; nur ersetzen, wenn die Freischaltung fehlt.
Z=$W/LuaUI/Config/ZK_data.lua
if ! grep -q 'Local Widgets Config' "$Z" 2>/dev/null; then
  printf '%s\n' 'return {' '  ["Local Widgets Config"] = {' '    useLocalWidgets = true,' \
    '    useLocalWidgetsFirst = true,' '  },' '}' > "$Z" || die "Widget-Freischaltung nicht schreibbar."
fi
# Sparsame Vorgaben nur beim ersten Start (Wirkung nicht gemessen); spaetere Aenderungen bleiben.
# LogFlushLevel=0: Logzeilen sofort schreiben, sonst fehlen sie, wenn die Engine von aussen beendet wird.
# Die Simulation ohne Fenster hat eine eigene Datei, damit sie die Fenstereinstellungen nicht aendert.
if [ $FENSTER = ja ]; then
  CFG=$W/springsettings.cfg
  if [ ! -e "$CFG" ]; then
    printf '%s\n' 'Fullscreen = 0' 'XResolutionWindowed = 1280' 'YResolutionWindowed = 720' \
      'MacRetinaMode = 0' 'GroundDecals = 0' 'LogFlushLevel = 0' > "$CFG" || die "Einstellungen nicht schreibbar."
  fi
else
  CFG=$W/springsettings-headless.cfg
  if [ ! -e "$CFG" ]; then
    printf '%s\n' 'LogFlushLevel = 0' > "$CFG" || die "Einstellungen nicht schreibbar."
  fi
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
  GameType=$SPIEL;
  MapName=$KARTE_NAME;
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

# Optional memory savings of the 3D window, both off unless the file exists in "daten" (README, Memory options).
OPTIONEN=()
for o in texture-compression shadow-16bit; do
  if [ -e "$OWN/$o" ]; then OPTIONEN+=("--$o=on"); say "3D window option: --$o=on (file $o)."; fi
done

say "Starte das 3D-Fenster ..."
( cd "$LOG" && sauberer_start "$GODOT" --print-fps --path "$CLIENT" --log-file "$LOG/godot-engine.log" \
    -- --assets="$STAND" ${OPTIONEN[@]+"${OPTIONEN[@]}"} ) \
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

if [ $FENSTER = ja ]; then
  say "Starte Zero-K mit eigenem Fenster (Datei zk-fenster; das Laden kann einige Minuten dauern) ..."
  BIN=$SPRING
else
  say "Starte die Zero-K-Simulation ohne Fenster (das Laden kann einige Minuten dauern) ..."
  BIN=$HEADLESS
fi
rm -f "$W/infolog.txt"
# Kein SPRING_WRITEDIR: der Zero-K-Datenordner bleibt Lesequelle.
( cd "$W" && sauberer_start SPRING_DATADIR="$ZKDATA:$DATA" \
    FONTCONFIG_FILE="$APP/Contents/Resources/fontconfig.conf" XDG_CACHE_HOME="$W/cache" \
    "$BIN" --isolation-dir "$ZKDATA" --write-dir "$W" --config "$CFG" "$OWN/script.txt" ) \
  > "$LOG/zero-k.log" 2>&1 < /dev/null &
EPID=$!
BERICHT=ja
say ""
if [ $FENSTER = ja ]; then
  say "Zum Beenden: Zero-K beenden, das 3D-Fenster schliessen oder hier Control-C druecken."
else
  say "Zum Beenden: im Menue des 3D-Fensters beenden, das 3D-Fenster schliessen oder hier Control-C druecken."
  say "Es gibt kein Zero-K-Fenster. Etwa 10 s nach Spielende beenden sich Simulation und 3D-Fenster von selbst."
fi
SECONDS=0
geduld=nein
while lebt "$EPID" && lebt "$GPID"; do
  if [ $verbunden = nein ] && grep -q 'ZKG Bridge: verbunden' "$W/infolog.txt" 2>/dev/null; then
    verbunden=ja
    say "Spiel und 3D-Fenster sind verbunden."
    say "Im 3D-Fenster: Commander waehlen, dann in die Startflaeche klicken. Ohne diesen Klick beginnt das Spiel nicht."
  fi
  if [ $verbunden = nein ] && [ $geduld = nein ] && [ $SECONDS -ge $GEDULD ]; then
    geduld=ja
    say "Noch keine Verbindung nach $GEDULD s. Warte weiter oder druecke Control-C und melde dem Team $LOG"
  fi
  sleep 2
done

if lebt "$EPID"; then
  wait "$GPID" 2>/dev/null
  grc=$?
  [ "$grc" -ne 0 ] || say "Das 3D-Fenster wurde geschlossen."
  beende "$EPID" "$ENAME"
  wait "$EPID" 2>/dev/null
else
  wait "$EPID" 2>/dev/null
  rc=$?
  if [ $FENSTER = ja ]; then
    say "Zero-K wurde beendet (Code $rc)."
  elif [ "$rc" -eq 0 ] && grep -q '<autoquit> Autoquit sending quit command' "$W/infolog.txt" 2>/dev/null; then
    say "Das Spiel ist vorbei: Zero-K hat die Simulation wie vorgesehen kurz nach Spielende beendet."
  else
    # Ohne Fenster beendet sie niemand von Hand: jedes andere eigene Ende ist ein Fehler.
    selbst_beendet=ja
    say "FEHLER: Die Zero-K-Simulation hat sich selbst beendet (Code $rc). Bitte dem Team melden."
    say "Gegner wechseln: Anleitung, Abschnitt Opponent. Ausweg mit Zero-K-Fenster: touch \"$OWN/zk-fenster\""
  fi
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
[ "$rc" -eq 0 ] && [ "$grc" -eq 0 ] && [ $selbst_beendet = nein ] || exit 1
exit 0
