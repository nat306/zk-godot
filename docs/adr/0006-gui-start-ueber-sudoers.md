# ADR 0006: GUI start on the Mac via a narrowly limited sudoers entry

Status: proposed (ZKG-15, corrections ZKG-18 after review ZKG-16, ACL decision ZKG-21, follow-up review open; path C chosen by the user, installation and test open)

## Context

The engine needs the WindowServer; started via ssh as `teambuild` (uid 503, no admin) it does not start (ZKG-14). The GUI session belongs to `stefafn` (uid 501, admin).

## Accepted risk: the narrow sudoers limit does not restrict `teambuild`

User on 26.11.2026: the ACL for `teambuild` stays; the release for `Zero-K.app` comes from him.

Finding (26.11.2026, 13:29, read with `ls -lde`, not tried; further paths not fully checked): `user:teambuild allow list,add_file,search,add_subdirectory,delete_child,…,file_inherit,directory_inherit` on `/Users/stefafn`, `/Users/stefafn/Library` and `/Applications/Zero-K.app/Contents/Resources/data/{AI,base,fonts}`.

Consequence: `teambuild` may write in `/Users/stefafn` and can thus place code that runs as `stefafn` (admin), for example shell start files, LaunchAgents, widgets or AI libraries of the engine, entirely without this sudoers entry. Via the admin account, root is also indirectly reachable (for example through a planted password prompt). Whoever controls `teambuild` or its SSH key must therefore be treated like `stefafn` itself. The wrapper and the sudoers rule prevent operating errors; they are not a security boundary against `teambuild`.

## Decision

- `/usr/local/libexec/zkg-gui` (root:wheel 0755) knows only `start-zk`, `start-godot`, `stop`, `status`.
- `/private/etc/sudoers.d/zkg-gui` (0440) allows `teambuild` exactly these four calls as root without a password, with `env_reset, !env_keep, !env_check` for the wrapper (the lists from the macOS sudoers do not apply there).
- Started with `launchctl bootstrap gui/501` from root-owned plist files (fixed labels `local.zkg.zk`, `local.zkg.godot`). The process runs as `stefafn` in its GUI session; `stop` only unloads these jobs. After the start the wrapper checks the real and effective uid of the process; without a PID or with a uid other than 501 it unloads the job immediately. Between start and check lies about one second; that the jobs run as 501 is proven only by the test. Instead of `launchctl asuser 501`, because `asuser` alone does not change the user ID (the process would run as root) and would need its own PID management.
- All executed code (Godot.app, client, widget, start script, plist) lies root-owned under `/usr/local/share/zkg-gui` or is copied from there. Sources are read once during installation from the folder of `teambuild` and checked against fixed SHA-256 values.
- Game data comes from the Zero-K data folder of `stefafn` (`--isolation-dir`, intended as read access), not from the copy of `teambuild`. Whether the engine still writes there (cache, lock) is open; test step: `find` with timestamps as `stefafn` before and after a run.
- Before the first writing step, the installer checks `Zero-K.app` and the data folder: owner only root or `stefafn`, nothing group- or world-writable, no ACL with `allow` for an account other than `teambuild`, symlinks only within these two trees; in the parent chain, group write permission is allowed only for `wheel`/`admin`. Otherwise it aborts. `allow` entries for exactly `user:teambuild` lead only to a warning. Files created by `teambuild` itself in these trees have a foreign owner and still lead to an abort.
- The root-owned paths (wrapper, `share`, `var`, sudoers file), their parent folders and `/private/var/root` may not carry an `allow` ACL, not even for `teambuild`; the installer checks this before writing and before, respectively directly after, the rights are assigned.

## File rights

| Path | Owner, mode | stefafn process | teambuild |
| --- | --- | --- | --- |
| `/usr/local/libexec/zkg-gui`, `/usr/local/share/zkg-gui` | root:wheel, 0755/0644 | reads, executes | reads |
| `/usr/local/var/zkg-gui` | root:wheel 0755 | reads | reads |
| below it `zk-write/`, `logs/` | stefafn:staff 0755, umask 022 | writes | reads |

`teambuild` should not write to the write dir (the data folder is open to it per ACL anyway): KI libraries and widgets loaded there would be code in the account `stefafn`. The folder is readable for all local accounts. Every new installation deletes `/usr/local/var/zkg-gui` including the logs and creates it anew.

## Risk of the entry itself

The following list describes only what the sudoers entry adds. What `teambuild` can do overall is described above under the accepted risk.

Can:
- Start and stop the two fixed programs at any time, as long as `stefafn` is logged in at the console: windows or full screen appear, focus and sound are disturbed, CPU and RAM are used (8 GiB, in parallel to a running game).
- Read the logs and the write dir; they may contain paths, widget names and game data from the account `stefafn`.
- Speak, as any local process, with the running programs: port 47800 (Godot listens without authentication; whoever occupies the port beforehand receives the data of the widget) and the game server 127.0.0.1:8452.
- Occupy the only connection of the Godot client first: lock out the widget, forge `hello` and status and send data without a line end. Since c73f755 the client disconnects when an incomplete line exceeds 4 MiB. `hello` in the test therefore proves nothing against `teambuild` itself. A path to code execution is not known (only `JSON.parse_string`, per review ZKG-16).

Not possible via wrapper and sudoers (design goal, to be proven by test): pass own arguments, files or environment variables to the wrapper or jobs; run other commands as root or `stefafn`; end other processes.

Residual risks:
- The wrapper runs as root. An error in it affects the whole system; every change needs a review.
- Since c73f755 the widget accepts `command` (only `move` for own units, with a check) from the socket. Any local process that occupies port 47800 first can thus move the units of the test battle and read the sight state.
- The game loads content and local widgets from the data folder of `stefafn`; Zero-K.app belongs to `stefafn`. According to the ACL, `teambuild` can change parts of it (see above). The installer checks the other rights only at the time of installation; the wrapper does not detect later changes.
- `launchd` opens the log files in a folder that `stefafn` writes to; whether this is done as root is open. A process of `stefafn` (admin) could set a link there, and thus indirectly also `teambuild` (see above).
- The checksums bind the state of 26.11.2026, they prove no origin. Godot is additionally checked against the official SHA512 list (Mac file equal) and at installation against the signature team ID; the map has no proof of origin.
- Whoever can change the installer before it is called becomes root. Therefore never run it from a path that `teambuild` can write (its folder, `/Users/stefafn`), but only the root-owned copy after a checksum comparison.

## Procedure for the user

Prerequisite: installer and state c73f755 (`branch/`) lie under `/Users/teambuild/zk-godot-test/`. In the terminal as `stefafn`:

1. `/usr/bin/sudo /usr/bin/install -o root -g wheel -m 700 /Users/teambuild/zk-godot-test/zkg-gui-install.sh /private/var/root/zkg-gui-install.sh`
2. `/usr/bin/sudo /usr/bin/shasum -a 256 /private/var/root/zkg-gui-install.sh` and compare with the target value from the team's message (not with a file on the Mac).
3. Only if equal: `/usr/bin/sudo /bin/bash /private/var/root/zkg-gui-install.sh`

Limit: because `teambuild` can change the shell environment of `stefafn`, this procedure protects against mix-ups and exchange of the file, not against a `teambuild` that is already malicious.

## Screen recording

This entry does not grant the macOS permission "Screen recording". Screenshots of the window via ssh would be a separate decision (TCC approval by the user) and are not part of this ADR.

## Alternative (comparison only)

SSH key directly for `stefafn`: fewer components, but `teambuild` users would get a full shell in the admin account with all data; the GUI start would still have to be solved via `launchctl`. Discarded. Because of the ACL, the security gap to this alternative is small.

## Consequences

- New states of client, widget, map or Godot need new checksums and a new root step by the user. This is intended.
- Rollback: `sudo /bin/bash /private/var/root/zkg-gui-install.sh --remove` (removes the right, the jobs, the wrapper, `share` and `var`; Godot user data in the account `stefafn` remain).
