# ADR 0007: SSH access of the team to the test Mac

Status: accepted (user, 2026-11-26: "adr ok")
Date: 2026-11-26

## Context

The user's Mac is a test device. Access runs via SSH as `teambuild`. The boundary is only organizational: the main session and roles on the Linux host have the same access, and `teambuild` has, at the user's request, broad ACL rights in `/Users/stefafn` (see ADR 0006). `team-systemadministration` requires a release of target host and command scope by the user for this.

## Decision

Target host 100.90.164.57 (Tailscale), user `teambuild`, only for project ZKG.

Reading:
- Metadata (name, owner, rights, ACL, symlink target) in `/Applications/Zero-K.app`, in the folder `/Users/stefafn/Library/Application Support/Zero-K` and in their parent folders.
- Contents and checksums under `/Users/teambuild/zk-godot-test`; after the installation status and logs under `/usr/local/var/zkg-gui`.
- Processes only by name (own processes, whether Zero-K runs), no foreign command lines.

Writing:
- Only under `/Users/teambuild/zk-godot-test`: project state (`branch/`), installer, test and check script, test logs. Way back: back up the previous state and copy it back.

Test run, only after the installation by the user and after his okay for each run:
- `sudo -n /usr/local/libexec/zkg-gui start-zk|start-godot|stop|status` and `zkg-gui-test.sh`. Way back: `stop`.

Not allowed: other `sudo`, changing rights or ACLs, creating, changing or deleting files outside the named places (the existing ACL allows it technically), reading personal files, reading SSH keys or tokens, ending foreign processes.

## Consequences

- If the user plays, only throttled checks with a time limit run after his okay, and no starts.
- The release applies indefinitely until revoked by the user (change of 2026-11-26, user: "SSH access applies as long as you need it. It applies forever."; before that at most until the end of phase 1). Target host, command scope and prohibitions remain unchanged.
- Compliance rests on rules, not on a technical lock. The user accepts this.
- Changing steps need a plan with a way back in the review beforehand.
- Earlier tasks (ZKG-10, -13, -14, -19) ran via SSH without this ADR, ZKG-14 also with write access. The release does not apply retroactively; the deviation is recorded here.
