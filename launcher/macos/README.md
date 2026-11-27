Starter for macOS (test machine).

# Play against the bot with a double-click (ZKG-57)

Status: tested on Linux with imitated Mac commands (`python3 tests/test_zkg_spiel.py`). An earlier version (ZKG-57) ran during the first play test on the Mac; **this version has never been run there.**

`zkg-spiel.command` starts a game of 1 against a bot on Red Comet: the 3D window (Godot) and Zero-K side by side. You start it in your own account, without sudo and without a password. The messages in the Terminal window are in German; this guide quotes them with their meaning.

## Before you use it: what you allow by doing this

- The start file, the 3D window, Zero-K and the opponent bot run **without a sandbox** (without an isolated area) **with all rights of your account**. Technically they could read, change and delete your files and send them over the network. That they do not do this is a promise by the team, not a technical lock.
- The account `teambuild`, through which the team works, may still write into parts of your account. It **can therefore still have programs run in your account**. Checksum and lock only protect against the start file being confused with another one or replaced without being noticed, not against this.

## What you need

- Zero-K is in Applications (`/Applications/Zero-K.app`) and has been started normally at least once.
- The test setup from last time is still installed (`/usr/local/share/zkg-gui`, version c2b18a0). Only Godot, the map, and the graphics data and models come from it. It is not changed.
- The team has put the package at `/Users/teambuild/zk-godot-test/start/zkg-spiel-paket.tar.gz`. It contains the start file, the new version of the 3D window and the bridge (the connecting piece inside Zero-K), and the original Zero-K build pictures and command icons with their legal notice (`legal.txt`).

## Set up once

If a game is already running: quit it first. Open the program "Terminal", copy the whole block, paste it, press Return. Take the block from **the team's message to you**, not from a file on the Mac. It has to match the checksums in that message.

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

At the end it must say `FERTIG: Pruefsummen stimmen` ("done: checksums match"). Then the folder `ZKG-Spiel` in your home folder opens. If it says `ABBRUCH` ("aborted"), start nothing. An earlier version is replaced, your folder `daten` (settings, logs) stays. If the game is still running, the block aborts without changing anything. If the package is missing or its checksum does not match, the earlier version is not replaced.

What the block does: it copies the package into a folder that belongs to you, removes the rights of other accounts to it, compares the checksum, only then removes the earlier version, unpacks, locks the start file, the folder `programm` and the game folder against changes, and compares the checksum of the start file.

## Play

1. Quit Zero-K if it is running. Close other large programs (the Mac has only 8 GB of memory).
2. In the folder `ZKG-Spiel`, **double-click `zkg-spiel.command`**. A Terminal window shows what is happening.
3. Wait: it first checks the files, then the 3D window appears, then Zero-K. Loading can take a few minutes. If macOS asks for a permission, read the question and tell the team what was asked.
4. When the Terminal says `Spiel und 3D-Fenster sind verbunden` ("game and 3D window are connected"), you can begin. **You play in the 3D window.** Zero-K runs alongside and computes the game; do not minimise it if the game then stutters. Before the game begins you choose two things there, see the next point.
5. **First the commander, then the start position** (both in the 3D window, you do not need any menu of Zero-K):
   - The commander selection appears in the middle: click a tile. It then folds away. The cross closes it without a choice (then you get the Strike); the tile at the right edge opens it again.
   - A hint says `Startposition anklicken` ("click a start position"). Left-click the ground **inside the marked start area** (lines on the terrain, rings are recommended points; move the camera there if necessary). A green ring with a mast shows the accepted spot. A click outside the area does nothing.
   - **Without a start position the game does not begin**, so you can take your time. It begins about 20 seconds after the first accepted click. Until then you can still change the position and the commander.
6. To quit: use the menu in the 3D window (below), **or** quit Zero-K, **or** close the 3D window, **or** press Control-C in the Terminal. The other part is ended as well. Wait for `Fertig` ("finished").

If Zero-K is already running, the start aborts with a message. Nothing is ended that the file did not start itself.

## Menu and Esc

The menu is modelled on Zero-K's: open it with the button in the top right corner, with F10 or with Shift+Esc. It shows three tiles without labels; hold the pointer over a tile to see its name:

- **Resume** closes the menu.
- **Keep mouse in window** is on by default: the pointer does not leave the window while the game is in front. How this behaves with Cmd+Tab has not been checked on a Mac.
- **Quit** asks `Quit?` (`Yes, quit` or `No`) and closes the 3D window; the start file then ends Zero-K too.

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
| Command buttons and keys | buttons bottom left, or M move, A fight (attack-move), P patrol, F attack, R repair, S stop, E reclaim. Target commands wait for a left-click; Shift appends; holding Space puts the command at the front of the queue |
| Unit states | K cloak, H movement, Control+R repeat, Control+Q priority, O on/off |
| Spread a group along a line | hold the right button and drag a line (after M, A or P the left button works too): every selected unit gets its own point, rings show the targets while you drag; Shift on release appends. A single unit follows the line as a path. For an attack line, press F and drag with Alt held. Another mouse button or Esc discards the line |
| Area commands | press F, R or E, then drag a circle with the left button |
| Build | select a constructor, choose a tab (X economy, C defence, V special, B factories, N mobile builds) or click it, pick a building (in an open tab the keys QWERTY / ASDFGH / ZXCVBN pick the buttons, by their position: on a German keyboard Y and Z are swapped, the buttons show your letter), left-click the map; Shift = several. `[` / `]` rotate (also by position: Ü and + on a German keyboard), as do Insert / forward delete (Fn+Delete on a Mac keyboard); R does not rotate. Right-click or Esc cancels |
| Build several | Shift-drag with the left button for a row (with Control straight, with Alt a filled rectangle, with Alt+Control only its border; occupied places are skipped). Without Shift, dragging places one building where you release. Z / X or Shift+wheel change the spacing. Metal extractors snap to metal spots and are placed one at a time |
| Factory | selecting a factory opens its units (N); click a unit: +1, with Shift +5, with Control or Command +20 (with Control and Shift +100), with Alt directly after the unit being built; right-click removes |
| Camera | arrow keys or the pointer at the window edge; drag with the middle button; two fingers on the trackpad; wheel, pinch or Page Up / Page Down to zoom; Alt+Left / Alt+Right rotate; Control+Tab shows the whole map. W A S D do not move the camera |
| Minimap | top left (the arrow button moves it to the bottom right): left or middle button, also dragged, moves the camera; right-click gives commands; the eye button switches the fog on the minimap |
| Fog | Control+L |
| Pause | the tile left of the game clock; resume with the same tile or by clicking the `PAUSE` banner (Mac keyboards have no Pause key) |
| Show frame rate | Control+Shift+B (top right, below the clock; again to hide it) |

At the top: metal and energy in the middle; game clock, pause tile and menu button on the right. The command and build menu is at the bottom left, the selection panel next to it. When the game is over, the end screen has a button to quit.

## What is still missing

- Menu bar, game menu and build menu follow Zero-K but are rebuilt, with differences. Build pictures and command icons are Zero-K's originals.
- There are **no animations from Zero-K**. Walking units show only a simple rebuilt walk cycle; wind generator and radar turn.
- The new functions of this version (among them commander and start position selection, pause, lines dragged with the mouse, range rings, economy warnings, new right-click commands, the away signal to Zero-K, the game menu with keeping the mouse in the window, the build menu with the original pictures, and a second start) have not been tried on your Mac yet. Tell the team what does not work, is too small or stutters (with the numbers shown by Control+Shift+B).

## Check before a start (if you want to be sure)

```bash
shasum -a 256 ~/ZKG-Spiel/zkg-spiel.command
```

The long string must be exactly the one in the team's message. The file also shows a checksum itself when it starts; a replaced file could fake that display, however. Rely on the command above.

The start file checks the folder `programm` itself against its built-in list at every start.

Whether folder and file are still locked is shown, as a substitute, by this command (it changes nothing):

```sh
ls -leOd ~ ~/ZKG-Spiel
```

The line for `ZKG-Spiel` should say `uchg` (locked), and no line with `allow` should follow below it. Below the line for your home folder there are lines with `teambuild` and `allow` as long as that account has the rights described above. The command only shows these settings. It does not prove that the lock on your Mac really prevents every change; that has never been tried.

## Opponent (Gegner)

If present, CircuitAI (level Normal) plays. It has never been started on this Mac. If the opponent stays idle or the game crashes, switch to the simpler bot CAI:

```bash
touch ~/ZKG-Spiel/daten/bot-cai
```

Back to CircuitAI: `rm ~/ZKG-Spiel/daten/bot-cai`

## If something does not work

The Terminal window names the reason after `ABBRUCH:`. If the 3D window crashes during the game, it says `FEHLER:` ("error") there and the game is ended. The logs of each run are in `ZKG-Spiel/daten/logs/<date-time-number>/`. Send the team the message and, if needed, this folder. It can contain your user name and paths.

## What the file touches

- Writes into `~/ZKG-Spiel/daten`. Godot additionally creates its usual files under `~/Library/Application Support/Godot`.
- Aborts if there are entries of other accounts or links in `daten`. The only exception: the version links that the engine's font manager (fontconfig) creates in `daten/zk-write/fontcache` and that point to a file in the same folder.
- At every start it puts the graphics data (about 90 MB) afresh into `~/ZKG-Spiel/daten/stand`: data and models from `/usr/local/share/zkg-gui`, build pictures and command icons from `~/ZKG-Spiel/programm`.
- Reads Zero-K, your Zero-K folder, `~/ZKG-Spiel/programm` and `/usr/local/share/zkg-gui`. After each run, `zero-k-ordner-geaendert.txt` in the log folder says whether anything in the Zero-K folder changed during the run (it should be empty).
- This list describes what the file is meant to do. What it would be able to do is stated above under "Before you use it" (details: ADR draft 0009 in the team's records).

## Entfernen

```bash
chflags -R nouchg ~/ZKG-Spiel && rm -rf ~/ZKG-Spiel
```

This removes the game (the heading *Entfernen* is German for "remove"). It also works if the setup was aborted and the start file is missing. Godot's files under `~/Library/Application Support/Godot` stay.

## For the team

Delivering a new version:

1. If client, widget or asset list change: set `STAND` in `launcher/macos/paket.py` to the new commit, and in the start file update `PAKET_SUM` (`paket.py` prints the value) together with commit and protocol version in the comment above it. `paket.py` also puts the folders named in `ICONS` (build pictures, command icons, `legal.txt`) into the package.
2. Commit, then `python3 launcher/macos/paket.py <new folder> --installiert <folder branch/ from zkg-bundle.sh>`. The folder holds package, checksums, user block and this guide (`ANLEITUNG.md`).
3. If a copy script sits next to the package, compare `sha256sum kopieren.sh` with the sum in the copy plan before the first call: `SHA256SUMS` covers neither script nor plan. Copy `zkg-spiel-paket.tar.gz` to `/Users/teambuild/zk-godot-test/start/` and read the checksum back there (copy plan; addition to ADR 0007 in ADR 0009, the user has agreed to this location).
4. Send the user `nutzer-block.sh` in the chat, plus the two points from "Before you use it" word for word.

Checks during the first play test on the Mac (can only be settled there):

- Play twice in a row: end the first game (wait for `Fertig`), then double-click again. The second start checks the folders that engine and font manager created during the first; the links in `fontcache` are only verified with Linux (fontconfig 2.18.3). Send the team the output of this command after the first and, also in case of `ABBRUCH`, after the second start (it changes nothing; which of the folders is used at all is open):

  ```sh
  ls -l ~/ZKG-Spiel/daten/zk-write/fontcache ~/ZKG-Spiel/daten/zk-write/cache
  ```

- Commander and start position selection: verified only with the Linux engine without a window. If the Zero-K window shows its own selection menu, or the game does not start after the click in the 3D window, tell the team.
- Game menu: whether "Keep mouse in window" releases the pointer on Cmd+Tab and grabs it again on return.

The start file binds the test setup under `/usr/local/share/zkg-gui` through `MANIFEST_SUM` and the folder `programm` through `PAKET_SUM`. If either changes, a new start file is needed.
