#!/bin/bash
# ZKG-80: baut spring-headless (macOS arm64) aus dem gepinnten Mac-Fork und packt es mit seinen Bibliotheken.
# Aufruf: build.sh <Arbeitsordner> [all|fetch|build|diag|package]. fetch holt nur die Quellen (Netz), build baut
# ohne Netz. diag und package arbeiten ohne Neubau auf dem vorhandenen Bauordner: diag vergleicht
# --version ungepackt, im Paket und im Paket mit SDL3; package packt neu und prueft.
# Braucht die Homebrew-Pakete aus .github/workflows/headless-mac.yml und Xcode oder die Command Line Tools.
# Lokal auf dem Mac nie direkt aufrufen, sondern ueber start-local.sh (Sandbox, Vorpruefung).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="${1:?Arbeitsordner fehlt}"
PHASE="${2:-all}"
case "$PHASE" in all | fetch | build | diag | package) ;; *) echo "Unbekannte Phase: $PHASE" >&2; exit 2 ;; esac
BREW_PREFIX="${BREW_PREFIX:-/opt/homebrew}"
mkdir -p "$WORK/logs" "$WORK/out"
WORK="$(cd "$WORK" && pwd)"

ENGINE_URL=https://github.com/smallketchup82/RecoilEngine.git
ENGINE_REV=199b752a79f5c9211d88986c98bef1482ea2f1f9
ENGINE_VERSION=2026.07.04
# Nur wegen scripts/bundle-libraries.py (Bibliotheken einsammeln und neu signieren).
PACKAGER_URL=https://github.com/smallketchup82/ZkMacOS.git
PACKAGER_REV=b690dbf5f5707b6ea0b7d601291e9b4d5d66c3f6

[ "$(uname -s)-$(uname -m)" = Darwin-arm64 ] || { echo 'Nur macOS arm64.' >&2; exit 1; }

PKG="$WORK/out/spring-headless-$ENGINE_VERSION-macos-arm64"
# sdl2-compat oeffnet SDL3 erst zur Laufzeit.
SDL3="$BREW_PREFIX/opt/sdl3/lib/libSDL3.dylib"

built_binary() { find "$WORK/build" -maxdepth 2 -type f -name spring-headless | head -1; }

# version_run <Name> <Binary>: nur --version, mit Liste der geladenen Bibliotheken, hoechstens DIAG_SECONDS.
# DYLD_* erst hier setzen: macOS entfernt es beim Start von Systemprogrammen wie env oder bash.
version_run() {
	local log="$WORK/logs/diag-$1.txt" pid n=0
	DYLD_PRINT_LIBRARIES=1 "$2" --version > "$log" 2>&1 &
	pid=$!
	while kill -0 "$pid" 2>/dev/null; do
		if [ "$n" -ge "${DIAG_SECONDS:-60}" ]; then
			echo "diag $1: Zeitgrenze, beendet"
			kill -KILL "$pid" 2>/dev/null || true
			break
		fi
		sleep 1
		n=$((n + 1))
	done
	RC=0
	wait "$pid" || RC=$?
	echo "diag $1: rc=$RC, Versionszeile: $(grep -c -F "$ENGINE_VERSION" "$log" || true), SDL geladen:"
	grep -E '^dyld.*libSDL' "$log" || echo '  (keine Zeile)'
}

diag() {
	local binary d="$WORK/diag" file without with_sdl3
	binary="$(built_binary)"
	[ -n "$binary" ] || { echo 'spring-headless fehlt im Bauordner (erst build).' >&2; exit 1; }
	[ -x "$PKG/spring-headless" ] || { echo "Paketordner fehlt: $PKG" >&2; exit 1; }
	[ -f "$SDL3" ] || { echo "SDL3 fehlt: $SDL3" >&2; exit 1; }
	rm -rf "$d"
	mkdir -p "$d"
	cp -R "$PKG" "$d/ohne"
	cp -R "$PKG" "$d/mit"
	rm -f "$d/ohne/lib/libSDL3.dylib"
	cp -L "$SDL3" "$d/mit/lib/libSDL3.dylib"
	# Statisch: Signaturen und Ladepfade, nur Auskunft.
	for file in "$d/mit/spring-headless" "$d/mit/lib/"*.dylib; do
		codesign --verify --strict --verbose=2 "$file" || true
	done > "$WORK/logs/diag-codesign.txt" 2>&1
	for file in "$d/mit/spring-headless" "$d/mit/lib/"*.dylib; do
		echo "== ${file#"$d/mit/"}"
		otool -L "$file"
	done > "$WORK/logs/diag-otool.txt" 2>&1 || echo 'diag: otool -L gescheitert (siehe logs/diag-otool.txt)'
	otool -l "$BREW_PREFIX/opt/sdl2/lib/libSDL2-2.0.0.dylib" > "$WORK/logs/diag-sdl2-brew.txt" 2>&1 ||
		echo 'diag: otool -l auf Homebrew-libSDL2 gescheitert'
	echo "diag codesign: $(grep -c 'valid on disk' "$WORK/logs/diag-codesign.txt" || true) gueltig, $(
		grep -c -E 'invalid|not signed|failed' "$WORK/logs/diag-codesign.txt" || true) Fehlerzeilen"
	version_run ungepackt "$binary"
	version_run paket-ohne-sdl3 "$d/ohne/spring-headless"
	without=$RC
	version_run paket-mit-sdl3 "$d/mit/spring-headless"
	with_sdl3=$RC
	if [ "$without" != 0 ] && [ "$with_sdl3" = 0 ] &&
		grep -q -F "$ENGINE_VERSION" "$WORK/logs/diag-paket-mit-sdl3.txt" &&
		grep -E '^dyld.*libSDL3' "$WORK/logs/diag-paket-mit-sdl3.txt" | grep -q -F '/diag/mit/lib/libSDL3.dylib'; then
		echo 'BEFUND: bestaetigt, dem Paket fehlt nur libSDL3.dylib (weiter mit start package).'
		return 0
	fi
	echo "BEFUND: nicht bestaetigt (ohne rc=$without, mit rc=$with_sdl3); Logs unter logs/diag-*.txt."
	return 3
}

package_and_check() {
	local binary
	binary="$(built_binary)"
	[ -n "$binary" ] || { echo 'spring-headless nicht gefunden.' >&2; exit 1; }
	rm -rf "$PKG" "$PKG.tar.gz" "$WORK/out/SHA256SUMS"
	mkdir -p "$PKG"
	PYTHONDONTWRITEBYTECODE=1 python3 "$HERE/package.py" "$WORK/zkmacos/scripts/bundle-libraries.py" "$binary" "$PKG" "$SDL3"
	[ ! -d "$WORK/build/base" ] || cp -R "$WORK/build/base" "$PKG/base"
	cp "$WORK/logs/engine.patch" "$WORK/logs/toolchain.txt" "$PKG/"
	# Nur Versionsabfrage, keine Spielinstanz.
	"$PKG/spring-headless" --version 2>&1 | tee "$WORK/logs/version.txt"
	grep -q "$ENGINE_VERSION" "$WORK/logs/version.txt"
	otool -L "$PKG/spring-headless" > "$WORK/logs/otool.txt"

	cd "$WORK/out"
	tar -czf "$(basename "$PKG").tar.gz" "$(basename "$PKG")"
	shasum -a 256 "$(basename "$PKG").tar.gz" "$(basename "$PKG")/spring-headless" | tee SHA256SUMS
	if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
		{ echo '### spring-headless arm64'; echo '```'; cat SHA256SUMS; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
	fi
}

case "$PHASE" in
diag)
	diag 2>&1 | tee "$WORK/logs/diag-befund.txt"
	exit
	;;
package) package_and_check; exit ;;
esac

checkout() { # url rev ziel
	[ -d "$3/.git" ] || git clone --quiet --filter=blob:none "$1" "$3"
	git -C "$3" checkout --quiet --detach "$2"
	[ "$(git -C "$3" rev-parse HEAD)" = "$2" ]
}
if [ "$PHASE" != build ]; then
	checkout "$ENGINE_URL" "$ENGINE_REV" "$WORK/recoil"
	checkout "$PACKAGER_URL" "$PACKAGER_REV" "$WORK/zkmacos"
	git -C "$WORK/recoil" submodule sync --recursive --quiet
	git -C "$WORK/recoil" submodule update --init --recursive --quiet
fi
if [ "$PHASE" = fetch ]; then
	git -C "$WORK/recoil" submodule status --recursive > "$WORK/logs/submodules.txt"
	echo 'Quellen geholt.'
	exit 0
fi
# Ohne Netz nur auf dem gepinnten, vollstaendigen Stand bauen.
[ "$(git -C "$WORK/recoil" rev-parse HEAD)" = "$ENGINE_REV" ] || { echo 'Engine-Stand fehlt (erst fetch).' >&2; exit 1; }
[ "$(git -C "$WORK/zkmacos" rev-parse HEAD)" = "$PACKAGER_REV" ] || { echo 'Packager-Stand fehlt (erst fetch).' >&2; exit 1; }
SUBMODULES="$(git -C "$WORK/recoil" submodule status --recursive)"
if printf '%s\n' "$SUBMODULES" | grep '^[-+U]' >&2; then
	echo 'Submodule unvollstaendig oder abweichend (erst fetch).' >&2
	exit 1
fi

# Das Headless-Ziel hat keinen APPLE-Zweig (ZKG-72 6.1): Frameworks der Mac-Quellen nachlinken.
HEADLESS="$WORK/recoil/rts/builds/headless/CMakeLists.txt"
if ! grep -q 'ZKG-80' "$HEADLESS"; then
	cat "$HERE/headless-apple.cmake" >> "$HEADLESS"
fi
git -C "$WORK/recoil" diff > "$WORK/logs/engine.patch"

# Ohne brew-Aufruf: brew gehoert einem anderen Konto und schreibt eigene Caches und Logs.
GCC_BIN="$BREW_PREFIX/opt/gcc/bin"
CC_PATH="$(find "$GCC_BIN" -name 'gcc-[0-9]*' | sort -V | tail -1)"
[ -n "$CC_PATH" ] || { echo "Kein gcc unter $GCC_BIN." >&2; exit 1; }
CXX_PATH="$GCC_BIN/g++-${CC_PATH##*-}"
{
	sw_vers
	xcode-select -p
	# xcodebuild gibt es nur mit vollem Xcode, nicht mit den Command Line Tools.
	case "$(xcode-select -p)" in *.app/*) xcodebuild -version ;; esac
	xcrun --show-sdk-version
	"$CXX_PATH" --version
	cmake --version
	for keg in "$BREW_PREFIX"/Cellar/*/*; do
		echo "${keg#"$BREW_PREFIX"/Cellar/}"
	done
} > "$WORK/logs/toolchain.txt"

ARGS=(-S "$WORK/recoil" -B "$WORK/build" -G Ninja
	-DCMAKE_C_COMPILER="$CC_PATH" -DCMAKE_CXX_COMPILER="$CXX_PATH"
	-DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache
	-DCMAKE_BUILD_TYPE=RelWithDebInfo -DMAC_EGL_ZINK=OFF
	-DVERSION_OVERRIDE="$ENGINE_VERSION")
printf '%q ' cmake "${ARGS[@]}" > "$WORK/logs/cmake-command.txt"
cmake "${ARGS[@]}" 2>&1 | tee "$WORK/logs/configure.log"
# -k 0: bei Fehlern weiterbauen, damit ein bezahlter Lauf alle Fehlerstellen zeigt und den Cache fuellt.
cmake --build "$WORK/build" --parallel "${BUILD_JOBS:-3}" --target engine-headless basecontent -- -k 0 2>&1 |
	tee "$WORK/logs/build.log"

package_and_check
