#!/bin/bash
# ZKG-80: lokaler Bau von spring-headless auf dem Mac, Konto teambuild, ohne sudo (bash 3.2).
# Aufruf: start-local.sh precheck | start [fetch|build|all] | status | stop
# Alles liegt unter ROOT; Rueckweg: stop, dann ROOT loeschen. Gilt erst mit freigegebener ADR-0007-Ergaenzung.
set -euo pipefail

OWNER=teambuild
TESTDIR=/Users/teambuild/zk-godot-test
ROOT="$TESTDIR/headless"
SRC="$ROOT/src"
STATE="$ROOT/state"
WORK="$ROOT/work"
BREW_PREFIX=/opt/homebrew
BREW_PACKAGES='cmake ninja ccache gcc pkgconf sdl2 devil minizip sevenzip freetype fontconfig openal-soft libogg libvorbis'
BUILD_JOBS="${BUILD_JOBS:-2}"
MAX_HOURS="${MAX_HOURS:-8}"
MIN_FREE_START_GB=20
MIN_FREE_RUN_GB=5
INTERVAL=15

# Vor dem ersten Werkzeugaufruf: nichts ins Konto oder in den System-Temp schreiben.
export PATH="$BREW_PREFIX/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export HOME="$ROOT/home" TMPDIR="$ROOT/tmp" xcrun_nocache=1 LC_ALL=C
umask 077

say() { printf '%s %s\n' "$(date '+%F %T')" "$*"; }
die() { echo "ABBRUCH: $*" >&2; exit 1; }

check_place() {
	[ "$(uname -s)-$(uname -m)" = Darwin-arm64 ] || die 'Nur macOS arm64.'
	[ "$(id -un)" = "$OWNER" ] && [ "$(id -u)" != 0 ] || die "Nur als Konto $OWNER, nie als root."
	local path
	for path in /Users "/Users/$OWNER" "$TESTDIR" "$ROOT" "$SRC" "$STATE" "$WORK" "$HOME" "$TMPDIR" "$ROOT/ccache"; do
		[ ! -L "$path" ] || die "Symlink im Pfad: $path"
	done
	[ -d "$TESTDIR" ] && [ -O "$TESTDIR" ] || die "Testordner fehlt oder gehoert nicht $OWNER: $TESTDIR"
	[ "$(cd "$(dirname "$0")" && pwd -P)" = "$SRC" ] || die "Skript muss unter $SRC liegen."
}

# Gibt "PID Name" laufender Spielprozesse aller Konten aus (nur Namen). $1: eigene PIDs, die nicht zaehlen.
# Rueckgabe 2, wenn die Prozessliste nicht lesbar ist (gilt wie "Spiel laeuft").
game_processes() {
	local list
	list="$(ps -axc -o pid= -o comm=)" || return 2
	[ -n "$list" ] || return 2
	printf '%s\n' "$list" | awk -v own=" ${1:-} " '{
		pid = $1; name = $0
		sub(/^[ \t]*[0-9]+[ \t]+/, "", name); sub(/[ \t]+$/, "", name)
		if (index(own, " " pid " ")) next
		low = tolower(name)
		if (low ~ /^(zero-?k|zkmacos|spring($|-)|springrts)/) print pid " " name
	}'
}

free_gb() { df -Pk "$ROOT" | awk 'NR == 2 { printf "%d\n", $4 / 1048576 }'; }

# PID und alle Nachfahren, nur aus Prozessen des eigenen Kontos (PID und Eltern-PID).
tree() {
	ps -x -U "$OWNER" -o pid= -o ppid= | awk -v top="$1" '
		{ parent[$1] = $2 }
		END {
			seen[top] = 1; out = top
			do {
				more = 0
				for (p in parent) if (!(p in seen) && (parent[p] in seen)) { seen[p] = 1; out = out " " p; more = 1 }
			} while (more)
			print out
		}'
}

started() { ps -o lstart= -p "$1" 2>/dev/null || true; }

# Beendet nur die eigenen Prozesse unter $1: erst TERM, nach 20 s KILL fuer dieselben (PID und Startzeit).
kill_tree() {
	local pids pid marks="$STATE/kill.$$" n=0 alive round
	# Erst anhalten, damit waehrend des Einsammelns keine neuen Prozesse entstehen.
	for round in 1 2 3; do
		pids="$(tree "$1")"
		for pid in $pids; do kill -STOP "$pid" 2>/dev/null || true; done
	done
	: > "$marks"
	for pid in $pids; do
		printf '%s|%s\n' "$pid" "$(started "$pid")" >> "$marks"
	done
	for pid in $pids; do kill -TERM "$pid" 2>/dev/null || true; done
	for pid in $pids; do kill -CONT "$pid" 2>/dev/null || true; done
	while [ "$n" -lt 20 ]; do
		alive=0
		for pid in $pids; do
			if kill -0 "$pid" 2>/dev/null; then alive=1; fi
		done
		[ "$alive" = 1 ] || break
		sleep 1
		n=$((n + 1))
	done
	for pid in $pids; do
		if [ -n "$(started "$pid")" ] && grep -qxF "$pid|$(started "$pid")" "$marks"; then
			say "KILL $pid"
			kill -KILL "$pid" 2>/dev/null || true
		fi
	done
	rm -f "$marks"
}

# Lesbarer Ort der Apple-Werkzeuge: Command Line Tools oder die ausgewaehlte Xcode.app.
developer_root() {
	local dir
	dir="$(xcode-select -p)" || return 1
	case "$dir" in
	/Library/Developer/CommandLineTools) echo "$dir" ;;
	/Applications/*.app/Contents/Developer) echo "${dir%/Contents/Developer}" ;;
	*) return 1 ;;
	esac
}

# sandboxed <net|nonet> <Befehl...>: bereinigte Umgebung, alle Schreibpfade unter ROOT.
sandboxed() {
	local profile devroot
	devroot="$(developer_root)" || die 'Unbekannter Ort der Entwicklerwerkzeuge.'
	profile="$(cat "$SRC/sandbox.sb")"
	if [ "$1" = nonet ]; then
		profile="$profile
(deny network*)"
	fi
	shift
	cd "$WORK"
	exec /usr/bin/env -i \
		PATH="$PATH" HOME="$HOME" TMPDIR="$TMPDIR" USER="$OWNER" LOGNAME="$OWNER" SHELL=/bin/bash LC_ALL=C \
		XDG_CACHE_HOME="$HOME/.cache" XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share" \
		CCACHE_DIR="$ROOT/ccache" CCACHE_BASEDIR="$WORK" CCACHE_MAXSIZE=2G CCACHE_COMPILERCHECK=content \
		GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 GIT_ALLOW_PROTOCOL=https \
		PYTHONDONTWRITEBYTECODE=1 PYTHONNOUSERSITE=1 SPRING_WRITEDIR="$ROOT/spring-write" \
		xcrun_nocache=1 BREW_PREFIX="$BREW_PREFIX" BUILD_JOBS="$BUILD_JOBS" \
		/usr/bin/sandbox-exec -D ROOT="$ROOT" -D SRC="$SRC" -D STATE="$STATE" -D DEVROOT="$devroot" -p "$profile" "$@"
}

# Die Sandbox muss im Bauordner schreiben lassen und daneben (noch im Testordner) Lesen und Schreiben sperren.
probe_sandbox() {
	local outside ok=1
	outside="$(mktemp "$TESTDIR/.zkg80-probe.XXXXXX")"
	echo probe > "$outside"
	(sandboxed nonet /bin/sh -c ': > "$1" && rm "$1"' sh "$TMPDIR/probe") || ok=0
	if (sandboxed nonet /bin/cat "$outside") > /dev/null 2>&1; then ok=0; fi
	if (sandboxed nonet /bin/sh -c 'echo x >> "$1"' sh "$outside") > /dev/null 2>&1; then ok=0; fi
	if (sandboxed nonet /bin/sh -c ': > "$1"' sh "$SRC/.probe") > /dev/null 2>&1; then ok=0; fi
	[ "$(cat "$outside")" = probe ] || ok=0
	rm -f "$outside" "$SRC/.probe"
	[ "$ok" = 1 ]
}

running_pid() { # PID des laufenden eigenen Laufs, sonst Rueckgabe 1
	local pid since
	[ -f "$STATE/run.pid" ] || return 1
	{ read -r pid && read -r since; } < "$STATE/run.pid" || return 1
	case "$pid" in '' | *[!0-9]*) return 1 ;; esac
	[ -n "$since" ] && [ "$(started "$pid")" = "$since" ] || return 1
	echo "$pid"
}

# Vorpruefung; $1=run laesst die Pruefung auf einen laufenden Lauf aus (der Lauf prueft sich selbst).
precheck() {
	local failed=0 package tool games rc free
	bad() { echo "FEHLT: $*"; failed=1; }
	check_place
	mkdir -p "$STATE" "$WORK" "$HOME" "$TMPDIR" "$ROOT/ccache"
	case "$BUILD_JOBS" in 1 | 2 | 3) ;; *) bad "BUILD_JOBS muss 1, 2 oder 3 sein (ist $BUILD_JOBS)" ;; esac
	case "$MAX_HOURS" in '' | *[!0-9]*) bad 'MAX_HOURS muss eine ganze Zahl sein' ;; esac
	for tool in build.sh headless-apple.cmake package.py sandbox.sb start-local.sh; do
		[ -f "$SRC/$tool" ] && [ ! -L "$SRC/$tool" ] || bad "$SRC/$tool"
	done
	# Zuerst ohne git und Compiler: /usr/bin/git oeffnet ohne Entwicklerwerkzeuge einen Installationsdialog.
	developer_root > /dev/null 2>&1 || die 'Weder Xcode noch Command Line Tools am ueblichen Ort (xcode-select -p).'
	for package in $BREW_PACKAGES; do
		[ -d "$BREW_PREFIX/opt/$package" ] || { [ "$package" = sdl2 ] && [ -d "$BREW_PREFIX/opt/sdl2-compat" ]; } ||
			bad "Homebrew-Paket $package"
	done
	for tool in cmake ninja ccache; do
		[ -x "$BREW_PREFIX/bin/$tool" ] || bad "$BREW_PREFIX/bin/$tool"
	done
	for tool in /usr/bin/sandbox-exec /usr/bin/git; do
		[ -x "$tool" ] || bad "$tool"
	done
	command -v python3 > /dev/null || bad python3
	free="$(free_gb)"
	[ "$free" -ge "$MIN_FREE_START_GB" ] || bad "freier Platz ${free} GB, noetig ${MIN_FREE_START_GB} GB"
	rc=0
	games="$(game_processes)" || rc=$?
	[ "$rc" = 0 ] || bad 'Prozessliste nicht lesbar'
	[ -z "$games" ] || bad "Zero-K/spring laeuft: $(echo $games)"
	if [ "${1:-}" != run ] && running_pid > /dev/null; then bad "Lauf aktiv, PID $(running_pid)"; fi
	[ "$failed" = 0 ] || die 'Vorpruefung nicht bestanden.'
	probe_sandbox || die 'Sandbox-Probe nicht bestanden.'
	say "Vorpruefung bestanden (frei ${free} GB, RAM $(($(sysctl -n hw.memsize) / 1073741824)) GB, Jobs ${BUILD_JOBS})."
}

# run_phase <fetch|build>: Bau in der Sandbox, waehrenddessen Spiel, Platz und Zeit ueberwachen.
run_phase() {
	local net=nonet games rc
	[ "$1" != fetch ] || net=net
	say "PHASE $1 ($net)"
	(sandboxed "$net" /usr/bin/nice -n 10 /bin/bash "$SRC/build.sh" "$WORK" "$1") &
	CHILD=$!
	while kill -0 "$CHILD" 2>/dev/null; do
		rc=0
		games="$(game_processes "$(tree "$CHILD")")" || rc=$?
		if [ "$rc" != 0 ] || [ -n "$games" ]; then
			# Zweiter Blick: die eigene kurze Versionsabfrage kann zwischen beiden Listen entstehen.
			sleep 3
			rc=0
			games="$(game_processes "$(tree "$CHILD")")" || rc=$?
		fi
		if [ "$rc" != 0 ] || [ -n "$games" ]; then
			stop_run 75 "Zero-K/spring laeuft oder Prozessliste unlesbar: $(echo $games)"
		fi
		[ "$(free_gb)" -ge "$MIN_FREE_RUN_GB" ] || stop_run 74 "weniger als ${MIN_FREE_RUN_GB} GB frei"
		[ "$SECONDS" -lt $((MAX_HOURS * 3600)) ] || stop_run 124 "Zeitgrenze ${MAX_HOURS} h"
		sleep "$INTERVAL" &
		wait $! || true
	done
	rc=0
	wait "$CHILD" || rc=$?
	CHILD=
	return "$rc"
}

stop_run() { # rc Grund
	trap '' TERM INT HUP
	say "ABBRUCH: $2"
	[ -z "$CHILD" ] || kill_tree "$CHILD"
	exit "$1"
}

run() { # intern, von start unter nohup aufgerufen
	CHILD=
	trap 'rc=$?; say "DONE rc=$rc"' EXIT
	trap 'stop_run 143 "Signal (stop)"' TERM INT HUP
	precheck run
	if [ "$1" != build ]; then run_phase fetch; fi
	if [ "$1" != fetch ]; then run_phase build; fi
}

start() {
	local phase="${1:-all}" log pid
	case "$phase" in fetch | build | all) ;; *) die "Unbekannte Phase: $phase" ;; esac
	precheck
	log="$STATE/run-$(date '+%Y%m%d-%H%M%S')-$phase.log"
	export BUILD_JOBS MAX_HOURS
	# Eigene Prozessgruppe, damit der Lauf das Ende der SSH-Sitzung uebersteht.
	set -m
	nohup /bin/bash "$SRC/start-local.sh" _run "$phase" < /dev/null > "$log" 2>&1 &
	pid=$!
	set +m
	printf '%s\n%s\n' "$pid" "$(started "$pid")" > "$STATE/run.pid"
	echo "Gestartet: PID $pid"
	echo "Log: $log"
	echo "Abbruch: /bin/bash $SRC/start-local.sh stop"
}

status() {
	local pid log last=
	check_place
	if pid="$(running_pid)"; then echo "laeuft, PID $pid"; else echo 'kein Lauf aktiv'; fi
	for log in "$STATE"/run-*.log; do
		[ ! -f "$log" ] || last="$log"
	done
	if [ -n "$last" ]; then
		echo "Log: $last"
		tail -n 15 "$last"
	fi
	if [ -d "$ROOT" ]; then
		du -sk "$ROOT" | awk '{ printf "Belegt: %.1f GB\n", $1 / 1048576 }'
		echo "Frei: $(free_gb) GB"
	fi
}

stop() {
	local pid n=0
	check_place
	pid="$(running_pid)" || { echo 'kein Lauf aktiv'; return 0; }
	kill -TERM "$pid"
	while running_pid > /dev/null; do
		[ "$n" -lt 60 ] || die "PID $pid laeuft nach 60 s noch."
		sleep 1
		n=$((n + 1))
	done
	echo "Beendet: PID $pid"
}

case "${1:-}" in
precheck) precheck ;;
start) start "${2:-all}" ;;
_run) run "${2:?Phase fehlt}" ;;
status) status ;;
stop) stop ;;
*)
	echo 'Aufruf: start-local.sh precheck | start [fetch|build|all] | status | stop' >&2
	exit 2
	;;
esac
