Starter for macOS (test machine).

# Play against the bot with a double-click (ZKG-57)

Status: tested on Linux with imitated Mac commands (`python3 tests/test_zkg_spiel.py`), and the start file once with the real Linux engine without a window (`tests/zkg_spiel_run.py`). Earlier versions ran during play tests on the Mac. About an earlier package, the first with the engine without a window, the user reported on 2026-11-27 that the matter with the window now worked (the team reads this as: the game starts without the Zero-K window) and that the mouse stutters badly while "Keep mouse in window" is on. No logs reached the team, so how much else works there is open. **This version has never been run there.** The team itself has only asked the Mac engine in this package for its version number on the Mac (inside a sandbox).

`zkg-spiel.command` starts a game of 1 against a bot, on a map of its match file (delivered: Red Comet, or one of 26 matchmaker maps whose files are on the Mac): the 3D window (Godot) and, in the background, the Zero-K engine **without a window of its own** (`spring-headless`, built by the team). The original Zero-K window no longer opens. You start it in your own account, without sudo and without a password. The messages in the Terminal window are in German; this guide quotes them with their meaning.

## Before you use it: what you allow by doing this

- **The package contains an engine program that the team built itself** (`engine/spring-headless` and the libraries in `engine/lib`). It is not an official Zero-K build, it is not signed by a known developer and not checked by Apple. It runs **without a sandbox, with all rights of your account**. It was compiled on this Mac from the published sources of a third-party Mac version of the engine (see `engine/SOURCE.txt`) with one small change by the team; the libraries are copies from Homebrew on this Mac. Nobody has reviewed the whole engine source or those libraries.
- The start file, the 3D window, the engine and the opponent bot run **without a sandbox** (without an isolated area) **with all rights of your account**. Technically they could read, change and delete your files and send them over the network. That they do not do this is a promise by the team, not a technical lock.
- The account `teambuild`, through which the team works, may still write into parts of your account. It **can therefore still have programs run in your account**. Checksum and lock only protect against the start file being confused with another one or replaced without being noticed, not against this.

## What you need

- Zero-K is in Applications (`/Applications/Zero-K.app`) and has been started normally at least once. The engine of that app must have version 2026.07.04, the same as the engine in the package: base content and opponent come from the app.
- Your Zero-K folder contains the game version **Zero-K v1.14.10.3** with unchanged files; the start file checks this (see "Zero-K content check"). Whether your Mac has it is not known to the team.
- The test setup from last time is still installed (`/usr/local/share/zkg-gui`, version c2b18a0). Only Godot, the map, and the graphics data and unit models come from it (wreck models and some pictures are in the package). It is not changed.
- The team has put the package at `/Users/teambuild/zk-godot-test/start/zkg-spiel-paket.tar.gz`. It contains the start file, the engine without a window with its license and source notice (folder `engine`), a new version of the 3D window and of the bridge (the connecting piece inside Zero-K) compared with the previous package (see "What is still missing"), the original Zero-K build pictures and command icons with their legal notice (`legal.txt`), and the ground textures of the new look (from [ambientCG](https://ambientcg.com), CC0 1.0; origin listed in `programm/assets-extern/HERKUNFT.csv`).

## Set up once

If a game is already running: quit it first. Open the program "Terminal", copy the whole block, paste it, press Return. Take the block from **the team's message to you**, not from a file on the Mac. It has to match the checksums in that message.

```bash
(
Z="$HOME/ZKG-Spiel"; F="$Z/zkg-spiel.command"; R="$Z/programm"; E="$Z/engine"; C="$Z/content.json"; A="$Z/paket.tar.gz"
S=PRUEFSUMME_STARTDATEI
P=PRUEFSUMME_PAKET
if [ -e "$Z" ] || [ -L "$Z" ]; then
  [ -d "$Z" ] && [ ! -L "$Z" ] && [ -O "$Z" ] || { echo "ABBRUCH: $Z ist nicht dein Ordner, dem Team melden"; exit 1; }
  Q=$(cd "$Z" >/dev/null && pwd -P) || { echo "ABBRUCH: $Z nicht lesbar, dem Team melden"; exit 1; }
  L=$(ps -xww -o command=) || { echo "ABBRUCH: Prozessliste nicht lesbar, dem Team melden"; exit 1; }
  case "$L" in *zkg-spiel.command*|*"$Z/"*|*"$Q/"*) echo "ABBRUCH: Das Spiel laeuft noch. Nichts geaendert. Erst beenden (auch spring-headless in der Aktivitaetsanzeige), dann den Block erneut einfuegen."; exit 1 ;; esac
  chflags nouchg "$Z" || { echo "ABBRUCH: Sperre nicht loesbar, dem Team melden"; exit 1; }
else
  mkdir -m 700 "$Z" || exit 1
fi
chmod -N "$Z" && chmod 700 "$Z" && rm -f "$A" &&
cp -X /Users/teambuild/zk-godot-test/start/zkg-spiel-paket.tar.gz "$A" && chmod -N "$A" && chmod 600 "$A" &&
[ "$(shasum -a 256 < "$A" | cut -d' ' -f1)" = "$P" ] ||
{ rm -f "$A"; [ ! -f "$F" ] || chflags uchg "$Z"; echo "ABBRUCH: Paket fehlt oder passt nicht zur Pruefsumme. Eine vorhandene Fassung wurde nicht ersetzt. Dem Team melden"; exit 1; }
{ [ ! -f "$F" ] || chflags nouchg "$F"; } && { [ ! -f "$C" ] || chflags nouchg "$C"; } && { [ ! -d "$R" ] || [ -L "$R" ] || chflags -R nouchg "$R"; } &&
{ [ ! -d "$E" ] || [ -L "$E" ] || chflags -R nouchg "$E"; } &&
rm -rf "$F" "$R" "$E" "$C" &&
( umask 077 && tar -xzf "$A" -C "$Z" zkg-spiel.command programm engine content.json ) && rm -f "$A" &&
chmod -R -N "$F" "$R" "$E" "$C" && chmod 400 "$F" "$C" &&
{ [ -d "$Z/daten" ] || mkdir "$Z/daten"; } && [ ! -L "$Z/daten" ] && [ -O "$Z/daten" ] &&
chmod -N "$Z/daten" && chmod 700 "$Z/daten" &&
chflags -R uchg "$R" "$E" && chflags uchg "$C" "$F" "$Z" &&
[ "$(shasum -a 256 < "$F" | cut -d' ' -f1)" = "$S" ] &&
chflags nouchg "$F" && chmod 500 "$F" && chflags uchg "$F" &&
echo "FERTIG: Pruefsummen stimmen ($S)" && open "$Z" ||
echo "ABBRUCH: nicht starten, dem Team melden"
)
```

At the end it must say `FERTIG: Pruefsummen stimmen` ("done: checksums match"). Then the folder `ZKG-Spiel` in your home folder opens. If it says `ABBRUCH` ("aborted"), start nothing. An earlier version is replaced, your folder `daten` (settings, logs) stays. If the game is still running, the block aborts without changing anything. If the package is missing or its checksum does not match, the earlier version is not replaced.

What the block does: it copies the package into a folder that belongs to you, removes the rights of other accounts to it, compares the checksum, only then removes the earlier version, unpacks, locks the start file, the folders `programm` and `engine` and the game folder against changes, and compares the checksum of the start file.

## Play

1. Quit Zero-K if it is running. Close other large programs (the Mac has only 8 GB of memory).
2. In the folder `ZKG-Spiel`, **double-click `zkg-spiel.command`**. A Terminal window shows what is happening.
3. Wait: it first checks the files and the Zero-K content, then the 3D window appears, then the engine starts in the background. **There is no Zero-K window**; the 3D window waits until the game has loaded, which can take a few minutes. After 5 minutes without a connection the Terminal says so. If macOS asks for a permission or refuses to open `spring-headless`, read the message, do not change any security setting, and tell the team what it said.
4. When the Terminal says `Spiel und 3D-Fenster sind verbunden` ("game and 3D window are connected"), you can begin. **You play in the 3D window.** The engine computes the game in the background. Before the game begins you choose two things there, see the next point.
5. **First the commander, then the start position** (both in the 3D window, you do not need any menu of Zero-K):
   - The commander selection appears in the middle: click a tile. It then folds away. The cross closes it without a choice (then you get the Strike); the tile at the right edge opens it again.
   - A hint says `Startposition anklicken` ("click a start position"). Left-click the ground **inside the marked start area** (lines on the terrain, rings are recommended points; move the camera there if necessary). A green ring with a mast shows the accepted spot. A click outside the area does nothing.
   - **Without a start position the game does not begin**, so you can take your time. It begins about 20 seconds after the first accepted click. Until then you can still change the position and the commander. Below the hint, the 3D window shows what the game is waiting for (`Starting`, `Waiting for players`) and then `Game starts in` with the remaining seconds.
6. To quit: use the menu in the 3D window (below), **or** close the 3D window, **or** press Control-C in the Terminal, **or** close the Terminal window. The engine is ended as well; it has no window of its own. **When the game is over**, Zero-K ends the engine by itself about 10 seconds later, and the 3D window closes with it, so the end screen is only visible that long (the Terminal says `Das Spiel ist vorbei`, "the game is over"). Wait for `Fertig` ("finished").

If the Terminal was force-quit or crashed, **first close the old 3D window if it is still open**. The engine may keep computing invisibly. The next double-click on `zkg-spiel.command` ends it (it says `Eine Simulation aus einem frueheren Lauf rechnet noch`, "a simulation of an earlier run is still computing") and then starts a new game. If the old 3D window is still open, that double-click ends the leftover engine and then aborts with `Zero-K oder ein Testlauf laeuft bereits` ("Zero-K or a test run is already running"): close the 3D window and double-click again. You can also end `spring-headless` in the program "Activity Monitor".

If Zero-K or another engine is already running, the start aborts with a message. Nothing is ended that the file did not start itself; the one exception is that leftover engine: only the program `ZKG-Spiel/engine/spring-headless`, only in your account and only if the start file that launched it is gone.

## Match file

Game, map and engine version are not written into the start file. It reads them at every start from one match file, `ZKG-Spiel/content.json` from the package (form of `launcher/content.json`; fields and allowed characters: `launcher/README.md`, "Match file"). The file is locked like the start file, and the start file holds its SHA-256 (`CONTENT_SUM`) because the lists `paket.sha256` and `engine.sha256` do not cover it. No other match file is read; in particular a `daten/match.json` has no effect.

The Terminal shows the file (`Match file:`), and a copy goes into the log folder. A file that is not the one of the start file stops the start with `The match file ... differs`. Repeat the setup step then.

- The map file is taken from the test setup or from a `maps` folder of Zero-K or its app; every copy found must have the checksum of the match file.
- If the match file lists further maps (`other_maps`), the Terminal asks for the map before the content check: a numbered list and `Map [1]:`. Type a number and press Return; Return alone takes number 1. Only maps of the match file whose file is in one of the places above are listed, the others are named after `Not installed:`. With one installed map there is no question. `(flat terrain)` marks a map without converted graphics in the package: the 3D window shows flat ground there. The chosen map must have the checksum of the match file, as above. Nothing remembers the choice.
- `engine.version` must be the version of the engine in the package (first line of `engine/SOURCE.txt`) and of Zero-K.app. The window mode uses the engine of the app and does not compare versions.
- Not part of the match file: the places of Zero-K.app and the Zero-K data folder, opponent AI, faction (`Cybernetic`) and the widget setting for Zero-K. The 3D window has graphics only for the converted maps and units of the package; another game or map has not been tried with it.
- Whoever delivers the start file decides which content counts as expected: the start file binds the match file, and the setup block compares the checksums of start file and package.
- The names are not checked against the archives. `Zero-K content OK: <game> ... and the map <map>` proves only that the files have the expected checksums; the names are copied from the match file. It does not show that the engine loads exactly these archives under these names.

## Zero-K content check

Before anything is written or started, the start file compares your Zero-K content with the state this package was built for. It says `Checking the Zero-K game content` and then `Zero-K content OK` with the number of files. It reads the whole game package, so this takes a moment (not measured on a Mac).

If something differs it aborts with `ABBRUCH: The Zero-K content on this Mac differs ...`, followed by a line that starts with `Game:` or `Map:` and names the file:

| Message | Meaning |
| --- | --- |
| `Game: ... is not installed` | The package index of the game of the match is not in your Zero-K folder (for example only a newer version was downloaded) |
| `Game: checksum of ... differs` | That index file is damaged or was changed |
| `Game: the files of ... are not as listed` | Files of the game in `pool/` are missing, damaged or changed (at most three are named); `check ended with code` other than 1 means the check itself could not run |
| `Map: checksum of ... differs` | A copy of the map file (delivered: `red_comet.sd7`) in the test setup, your Zero-K folder or the app is not the expected map |
| `Map: ... is not installed` | None of these places has the map file |

Send the message to the team. The check changes and repairs nothing, and there is no switch to skip it; the window mode below is checked as well.

The match asks for the game by its name (delivered: `Zero-K v1.14.10.3`), no longer for `zk:stable`: newer versions may lie beside it in your folder, but the checked one is played.

Limits: only the game package of the match file and files with the map's file name in the `maps` folders are looked at. Another archive that gives itself the same game or map name is not detected (`launcher/content_check.py` refuses every additional archive, which a normal Zero-K folder cannot satisfy). The engine program and base content of the app, widgets and settings are not checked here. The files are bound by MD5 through an index bound by SHA-256, which finds damage and differences, not a deliberately built collision. Files changed after the check are not noticed. The delivered values come from the files of the team's Linux test host; they are not published by Zero-K.

## Back to the Zero-K window (fallback)

If the engine without a window does not work, this switches to the previous way: the engine inside Zero-K.app with its own window.

```bash
touch ~/ZKG-Spiel/daten/zk-fenster
```

Back to the engine without a window: `rm ~/ZKG-Spiel/daten/zk-fenster`. In window mode you can also quit Zero-K itself to end the game; do not minimise it if the game stutters.

**Window mode also needs the folder `ZKG-Spiel/engine`**: the start file checks that it is there, yours and locked in both modes. The fallback does not help if that folder is missing or its permissions are wrong; repeat the setup block then.

## Memory options of the 3D window (A/B test)

Two memory savings are **off** by default. Each one is switched on by a file, separately, and counts from the next start:

```bash
touch ~/ZKG-Spiel/daten/texture-compression
touch ~/ZKG-Spiel/daten/shadow-16bit
```

Off again: `rm ~/ZKG-Spiel/daten/texture-compression` or `rm ~/ZKG-Spiel/daten/shadow-16bit`. The start file hands `--texture-compression=on` or `--shadow-16bit=on` to the 3D window and says so in the Terminal (`3D window option: ...`). This needs a start file **and** a 3D window in the package that know these options (ZKG-172); an older start file ignores the files. How much memory they save on a Mac and whether they cost frames there is not known: compare memory and the numbers shown by Control+Shift+B with and without each one, in the same game situation (procedure: `docs/m1-memory-ab.md` in the repository; the team sends it on request).

## Menu and Esc

The menu is modelled on Zero-K's: open it with the button in the top right corner, with F10 or with Shift+Esc. It shows three tiles without labels; hold the pointer over a tile to see its name:

- **Resume** closes the menu.
- **Keep mouse in window** is off by default on macOS: the pointer can leave the window. The tile switches it on and off at once; while it is on, the pointer does not leave the window while the game is in front. On the Mac the pointer stuttered badly with it on (your report), so leave it off. That the new default ends the stutter, and how the setting behaves with Cmd+Tab when on, has not been checked on a Mac. If you switched it off before, it stays off.
- **Quit** asks `Quit?` (`Yes, quit` or `No`) and closes the 3D window; the start file then ends the engine too.

Ctrl+Shift+Esc quits at once, without asking. Opening the menu does not pause the game. There is no way to resign and there are no settings or volume controls in the menu.

Esc does one thing per press, the first that applies:

1. A build tab is open (not the factory one): back to the commands; a line being dragged, a target selection or a placement is discarded.
2. A line being dragged, a target selection or a placement: cancel it.
3. The menu is open: close it.
4. Something is selected: clear the selection.
5. Otherwise: open the menu.

## Controls in the 3D window

Right-click means the right mouse button or a two-finger click. On the Mac, **Control-click is not a right-click**: as in Zero-K it belongs to selecting.

| What | How |
| --- | --- |
| Select units | left-click; Shift adds or removes; drag a box (combat units come before constructors and buildings); double-click = all of this type on screen (with Control: on the whole map); Control-click = all of this type on screen; Control+A = everything |
| Control groups | Control+digit sets a group; digit selects it; Shift+digit adds it to the selection; digit twice moves the camera there; Shift+Q takes the selection out of its groups |
| Find constructors | Control+C commander; Control+B all idle constructors; Z next idle constructor |
| Right-click | attack an enemy, reclaim, guard a factory or constructor, repair a damaged unit, build an extractor near a free metal spot, otherwise move; Shift appends |
| Command buttons and keys | buttons bottom left, or M move, A fight (attack-move), P patrol, F attack, R repair, S stop. Target commands wait for a left-click; Shift appends; holding Space puts the command at the front of the queue |
| More target commands | for selections that can do them: J jump (arc and range follow the pointer), E reclaim, G area guard, T set target circle (otherwise resurrect), L load, U unload, D manual fire (otherwise air manual fire, otherwise place beacon), W metal extractors in a circle. They have buttons bottom left as well; the buttons for area guard and set target circle are hidden, their keys work. A single click cannot pick a wreck: reclaim and resurrect wrecks with a circle |
| Unit states | K cloak, H movement, Control+R repeat, Control+Q priority, O on/off; the state buttons bottom left do the same. Movement behaviour (including roam) and fire behaviour (including return fire) step through all three values. The retreat button is switched off with a right click only |
| Spread a group along a line | hold the right button and drag a line (after M, A or P the left button works too): every selected unit gets its own point, rings show the targets while you drag; Shift on release appends. A single unit follows the line as a path (Alt with a movement command does the same for a group). Control with the line: group speed, all move at the pace of the slowest; a later line without Control lifts this again. For an attack line, press F and drag with Alt held. A right drag that starts on a unit you could guard becomes a movement line. The line can also be dragged on the minimap. Another mouse button or Esc discards the line |
| Avoid anti air | a state button among those bottom left, to the right of the commands (symbol: a flight path around a gun), shown while your selection contains own aircraft; it has no key. On: the aircraft is steered around enemy anti-air that has been seen and does not fly into its range, even if you order a target there. It is set per aircraft, on by default for the Owl only, off for all others; a mixed selection shows it in yellow |
| Area commands | press F or R, or one of G E T L U W, then drag a circle with the left button (a drag after J draws a line for several jumpers) |
| Build | select a constructor, choose a tab (X economy, C defence, V special, B factories, N mobile builds) or click it, pick a building (in an open tab the keys QWERTY / ASDFGH / ZXCVBN pick the buttons, by their position: on a German keyboard Y and Z are swapped, the buttons show your letter), left-click the map; Shift = several. `[` / `]` rotate (also by position: Ü and + on a German keyboard), as do Insert / forward delete (Fn+Delete on a Mac keyboard); R does not rotate. Right-click or Esc cancels |
| Build several | Shift-drag with the left button for a row (with Control straight, with Alt a filled rectangle, with Alt+Control only its border; occupied places are skipped). Without Shift, dragging places one building where you release. Z / X or Shift+wheel change the spacing. Metal extractors snap to metal spots and are placed one at a time |
| Factory | selecting a factory opens its units (N); click a unit: +1, with Shift +5, with Control or Command +20 (with Control and Shift +100), with Alt directly after the unit being built; right-click removes |
| Camera | arrow keys or the pointer at the window edge; drag with the middle button; two fingers on the trackpad; wheel, pinch or Page Up / Page Down to zoom; Alt+Left / Alt+Right rotate; Control+Tab shows the whole map. W A S D do not move the camera |
| Minimap | top left (the arrow button moves it to the bottom right): left or middle button, also dragged, moves the camera; right-click or a dragged line gives commands; the eye button switches the fog on the minimap |
| Fog | Control+L |
| Pause | the tile left of the game clock; resume with the same tile or by clicking the `PAUSE` banner (Mac keyboards have no Pause key) |
| Show frame rate | Control+Shift+B (top right, below the clock; again to hide it) |

At the top: metal and energy in the middle; game clock, pause tile and menu button on the right. The command and build menu is at the bottom left, the selection panel next to it. When the game is over, the end screen has a button to quit; after about 10 seconds the window closes by itself.

## What is still missing

- Menu bar, game menu and build menu follow Zero-K but are rebuilt, with differences. Build pictures and command icons are Zero-K's originals.
- There are **no animations from Zero-K**. Walking units show only a simple rebuilt walk cycle; wind generator and radar turn.
- Of the engine without a window on your Mac, the team only has the short report named at the top. Whether it loads and computes a whole game reliably, whether the opponent bot plays and how much memory it needs there is **not known**. The mouse stutter was reported with "Keep mouse in window" on; the team's explanation (the way Godot 4.7.2 keeps the pointer inside a window on macOS) is read from the code, not measured. In a test on Linux the engine without a window (together with CircuitAI) kept about one processor core busy and used up to about 4.8 GB of memory. **The engine needs a lot of working memory** and the Mac has only 8 GB, which the 3D window and everything else share; the Mac may differ. Tell the team what you see.
- **Compared with the previous package, the start file, the 3D window and the bridge are new** (zk-godot 92c12ad; before: e86882c). The engine and the data taken from the test setup are the same. New are, among other things: warnings when a unit is attacked or a nuclear missile is launched, reply sounds of selected and ordered units, a player list with a menu to give units, metal and energy to allies, icons above units (experience rank; fire and movement state only if switched on, while Shift is held), the remaining build time, a count while dragging a build order, the coverage of anti-nukes and the range of missile silos. New since the package before that one (4c8e053) are also: chat and game messages (Enter writes a message, Alt+Enter to the allies, Control+Enter to all, Esc closes the input), previews of weapon range, blast radius and decloak distance, more of Zero-K's default hotkeys and selection keys, and groups that new units can join by themselves. New since the still older package (0368ce6) are also: wrecks and debris with scorch marks, smoother edges, a marker under the pointer and for the selection box, camera positions (keys to be bound), smoother camera movement, Control+F5 to hide the interface, a camera setting that puts your own team at the bottom (with a Flip tile), switches for unit behaviour, retreat zones, ferry routes and Newton firezones, further handling of Control group movement and guard removal, larger maps, a check of your Zero-K game files before the start, the choice among the maps of the match file, and the two memory options above. The new look has been checked on Linux with software rendering only: **how it looks on a Mac, how fast it runs there and how much memory it needs is not known**, and the start file offers no switch for the graphics tier, so the 3D window always uses its default tier `high` (of `low`, `medium`, `high`, `hero`: textured ground, glow, ambient occlusion and up to 32 effect lights; ambient occlusion and scorch marks only if Godot runs with its Forward+ renderer and not with the OpenGL fallback). If the game stutters, report the numbers shown by Control+Shift+B. The delivered match file lists Red Comet and 26 matchmaker maps; the start file asks only if at least two of their files are on the Mac (see "Match file"). The package and the test setup contain no map files of the 26 and no converted graphics for them, so they must lie in a `maps` folder of Zero-K and the 3D window shows flat ground there; none of them has been played on a Mac. The 3D window itself offers no map choice.
- The end screen is visible for only about 10 seconds; then the engine and the 3D window close.
- The new functions of this and earlier versions (among them the new look, Avoid anti air, the further target commands, the time until the game starts, the extended line formation, roam and return fire, commander and start position selection, pause, range rings, economy warnings, new right-click commands, the away signal to Zero-K, the game menu with its new default for keeping the mouse in the window, the build menu with the original pictures, and a second start) have not been confirmed on your Mac yet. Tell the team what does not work, is too small or stutters (with the numbers shown by Control+Shift+B).

## Check before a start (if you want to be sure)

```bash
shasum -a 256 ~/ZKG-Spiel/zkg-spiel.command
```

The long string must be exactly the one in the team's message. The file also shows a checksum itself when it starts; a replaced file could fake that display, however. Rely on the command above.

The start file checks the folders `programm` and `engine` itself at every start. The file contents of `engine` are compared with the built-in list only when the engine is used (not in window mode); the folder itself, its owner, rights and lock are checked in both modes.

Whether folder and file are still locked is shown, as a substitute, by this command (it changes nothing):

```sh
ls -leOd ~ ~/ZKG-Spiel
```

The line for `ZKG-Spiel` should say `uchg` (locked), and no line with `allow` should follow below it. Below the line for your home folder there are lines with `teambuild` and `allow` as long as that account has the rights described above. The command only shows these settings. It does not prove that the lock on your Mac really prevents every change; that has never been tried.

## Opponent (Gegner)

If present in Zero-K.app, CircuitAI (level Normal) plays. The team has no confirmation that it has played on this Mac with the engine without a window. If the opponent stays idle or the engine ends by itself, switch to the simpler bot CAI:

```bash
touch ~/ZKG-Spiel/daten/bot-cai
```

Back to CircuitAI: `rm ~/ZKG-Spiel/daten/bot-cai`

## If something does not work

The Terminal window names the reason after `ABBRUCH:`. If the 3D window crashes or the engine ends by itself during the game, it says `FEHLER:` ("error") there and the game is ended. If it keeps failing, first try the other bot (above), then window mode (above). The logs of each run are in `ZKG-Spiel/daten/logs/<date-time-number>/`. Send the team the message and, if needed, this folder. It can contain your user name and paths.

## What the file touches

- Writes into `~/ZKG-Spiel/daten`. Godot additionally creates its usual files under `~/Library/Application Support/Godot`.
- Aborts if there are entries of other accounts or links in `daten`. The only exception: the version links that the engine's font manager (fontconfig) creates in `daten/zk-write/fontcache` and that point to a file in the same folder.
- At every start it puts the graphics data (over 100 MB) afresh into `~/ZKG-Spiel/daten/stand`: data and unit models from `/usr/local/share/zkg-gui`, wreck models, build pictures, command icons, ground textures and unit sounds from `~/ZKG-Spiel/programm`.
- The engine writes into `~/ZKG-Spiel/daten/zk-write` (its own settings file `springsettings-headless.cfg`).
- Reads Zero-K.app, your Zero-K folder (including every file of the game package), `~/ZKG-Spiel/engine`, `~/ZKG-Spiel/programm` and `/usr/local/share/zkg-gui`. After each run, `zero-k-ordner-geaendert.txt` in the log folder says whether anything in the Zero-K folder changed during the run (it should be empty).
- This list describes what the file is meant to do. What it would be able to do is stated above under "Before you use it" (details: ADR draft 0009 in the team's records).

## Entfernen

```bash
chflags -R nouchg ~/ZKG-Spiel && rm -rf ~/ZKG-Spiel
```

This removes the game (the heading *Entfernen* is German for "remove"). It also works if the setup was aborted and the start file is missing. Godot's files under `~/Library/Application Support/Godot` stay.

## License of the engine

The engine in the folder `engine` is Recoil (Spring), free software under the GNU General Public License, version 2 or later, without any warranty. The folder contains the license text (`COPYING`) and `SOURCE.txt`, which names the exact source state (repository `https://github.com/smallketchup82/RecoilEngine`, commit `199b752a79f5c9211d88986c98bef1482ea2f1f9`), the team's change (`engine.patch`), the build options and the libraries in `engine/lib`.

## For the team

Delivering a new version:

1. If client, widget or asset list change: set `STAND` in `launcher/macos/paket.py` to the new commit, and in the start file update `PAKET_SUM` (`paket.py` prints the value) together with commit and protocol version in the comment above it. `paket.py` also puts the folders named in `ICONS` (build pictures, command icons, rank icons, `legal.txt`), `TEXTURES` (ground textures), `WRECKS` (converted wreck models) and `SOUNDS` (unit sounds) into the package. Whatever is newer than the installed test setup must travel that way: `--installiert` fails for it. An asset folder that the client newly reads below `original/` or `abgeleitet/` belongs into these lists; `python3 tests/test_zkg_spiel.py -k AssetList` fails for a missing one.
   A new game version or map: change `launcher/content.json` (further maps: `launcher/map_list.py`, see `launcher/README.md`), set `CONTENT_SUM` in the start file (`paket.py` prints the value) and check by hand that each `name` belongs to its archive. `paket.py` aborts if the file is not valid, the start file binds another one or the packaged map data holds another file of one of its maps (`maps_not_packaged` names the maps the package has no data of). A map that the package and test setup lack must lie in a `maps` folder of Zero-K, and the 3D window needs its converted graphics.
2. Commit, then `python3 launcher/macos/paket.py <new folder> --engine <spring-headless-<version>-macos-arm64.tar.gz from ZKG-80> --installiert <folder branch/ from zkg-bundle.sh>`. The engine version comes from `content.json`. A new engine binary cannot come from that file alone: it needs its archive, `ENGINE_ARCHIV` in `paket.py`, `ENGINE_SUM` in the start file, `engine/SOURCE.txt` (first line names the version) and `engine.version` in `content.json`. The folder holds package, checksums, user block and this guide (`ANLEITUNG.md`).
3. If a copy script sits next to the package, compare `sha256sum kopieren.sh` with the sum in the copy plan before the first call: `SHA256SUMS` covers neither script nor plan. Copy `zkg-spiel-paket.tar.gz` to `/Users/teambuild/zk-godot-test/start/` and read the checksum back there (copy plan; addition to ADR 0007 in ADR 0009, the user has agreed to this location).
4. Send the user `nutzer-block.sh` in the chat, plus the section "Before you use it" word for word.

Checks during the first play test on the Mac (can only be settled there):

- Play twice in a row: end the first game (wait for `Fertig`), then double-click again. The second start checks the folders that engine and font manager created during the first; the links in `fontcache` are only verified with Linux (fontconfig 2.18.3). Send the team the output of this command after the first and, also in case of `ABBRUCH`, after the second start (it changes nothing; which of the folders is used at all is open):

  ```sh
  ls -l ~/ZKG-Spiel/daten/zk-write/fontcache ~/ZKG-Spiel/daten/zk-write/cache
  ```

- Engine without a window (no logs from the Mac yet): does the Terminal reach `Spiel und 3D-Fenster sind verbunden`; does macOS block the program or a library; does CircuitAI move; do commander and start position selection work and does the game start; mouse behaviour and frame rate (Control+Shift+B); after quitting, no `spring-headless` left in Activity Monitor; Control-C and closing the Terminal end it; if possible the CPU and memory of `spring-headless` from Activity Monitor. The log folder holds `infolog.txt` and `zero-k.log`.
- Commander and start position selection are verified only with the Linux engine without a window. If the game does not start after the click in the 3D window, tell the team.
- Game menu: "Keep mouse in window" is off at the first start (unless a choice was stored) and the pointer moves smoothly. Only with the setting switched on: whether it releases the pointer on Cmd+Tab and grabs it again on return.

The start file binds the test setup under `/usr/local/share/zkg-gui` through `MANIFEST_SUM`, the folder `programm` through `PAKET_SUM`, the folder `engine` through `ENGINE_SUM` and the match file `content.json` through `CONTENT_SUM`. If any of them changes, a new start file is needed.
