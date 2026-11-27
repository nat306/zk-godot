# spring-headless for macOS arm64 (ZKG-80)

Status: two build paths prepared, **never run yet**. Sources: Mac fork `199b752`, engine version 2026.07.04 (research ZKG-34 and ZKG-72 section 6). Homebrew versions are not pinned; each run records them in `toolchain.txt`.

## Locally on the Mac (current path)
Account `teambuild`, without sudo, everything under `/Users/teambuild/zk-godot-test/headless`. Only after review and only within the scope of the ADR 0007 supplement. `build.sh`, `headless-apple.cmake`, `package.py`, `sandbox.sb` and `start-local.sh` lie there in `src/`.

```
H=/Users/teambuild/zk-godot-test/headless/src/start-local.sh
/bin/bash $H precheck       # tools, space, no Zero-K/spring, sandbox probe
/bin/bash $H start fetch    # only fetch the sources (with network)
/bin/bash $H start build    # build and pack (without network), survives the end of the SSH session
/bin/bash $H start diag     # without rebuild: --version unpacked, in the package, in the package with SDL3 (without network, from 6 GB free)
/bin/bash $H start package  # without rebuild: repack, check --version, .tar.gz and SHA256SUMS (without network, from 6 GB)
/bin/bash $H status         # log end, used and free space, remaining processes outside sshd
/bin/bash $H stop           # cancel own run
/bin/bash $H show logs/version.txt                 # read one file under work/
/bin/bash $H export logs out/SHA256SUMS > e.tar.gz # fetch files from under work/
```

Adjustable: `BUILD_JOBS` (1-3, default 2), `MAX_HOURS` (default 8). Log: `headless/state/run-*.log`, last line `DONE rc=<n>`; 75 = game started, 74 = space short, 124 = time limit, 143 = `stop`.
Result: `headless/work/out/` and `headless/work/logs/`. Space: start from 20 GB free, abort below 5 GB.
Foreign code writes to `work/`: read it only via `show` and `export` (sandbox without network, without following links), never via `cat`, `tail` or `scp`. Contents are unchecked data. Before unpacking on the recipient side, check that `tar -tvzf` shows only lines beginning with `-`.

`diag` ends with `BEFUND: bestaetigt` (rc 0, "finding confirmed") or `BEFUND: nicht bestaetigt` (rc 3, "finding not confirmed"); logs: `logs/diag-*.txt`.
The run `paket-ohne-sdl3` deliberately triggers the error again.
Homebrew's `sdl2` is `sdl2-compat` and opens SDL3 only at runtime; `package.py` places `libSDL3.dylib` into the package.

Way back: `stop`; `status` shows no run and no remaining build processes; then
`rm -rf /Users/teambuild/zk-godot-test/headless /Users/teambuild/zk-godot-test/headless-probe`.

## GitHub (currently without quota)
GitHub > Actions > "spring-headless macOS arm64" > Run workflow (branch `main`). Manual start only.
Result: artifact `spring-headless-arm64-<run>` (3 days) with `.tar.gz`, `SHA256SUMS` and `logs/`.
The checksums are additionally in the summary of the run.
macos-26 costs about 0.062 USD per minute, `timeout-minutes: 60`, so at most 3.72 USD per run.
At most 3 full runs within the budget of 12 USD. An abort keeps the ccache for the next run.

## Limits
No Chili patches (menu sizes wrong headless). No skirmish AI module in the package. Multiplayer synchronization unchecked.
