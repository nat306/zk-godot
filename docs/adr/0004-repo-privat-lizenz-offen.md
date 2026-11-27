# ADR 0004: Repo private, license open, third-party assets only in assets-extern/

Status: accepted; changed 2026-11-26 (ZKG-31, user decision in ZKG-28; ZKG-45, private GitHub repo); repo moved 2026-11-27 to the team account (ZKG-123).

## Decision

The repo lies privately at https://github.com/nat306/zk-godot (team account, moved there on 2026-11-27). The earlier repo snoke/zk-godot is named only as history. The user agreed on 2026-11-26 that everything, including original assets and derivatives, may go into private Git (ZKG-3; replaces the earlier requirement "only local"). The repo becomes public only with the explicit consent of the user. The license is open and will be decided later.

For the prototype, the user assumes that the use of the Zero-K content is legally fine; the check follows later. Therefore:

- Third-party assets (originals from Zero-K and maps) and files derived from them lie exclusively in `assets-extern/` at the repo root, each file with one line in `assets-extern/HERKUNFT.csv` (path, SHA-256, source, author, license note, kind, derived from, tool). `tests/test_assets.py` fails if a line is missing or a hash does not match.
- They are generated only by our own converter `tools/zk_assets/` (format facts, no code from engine or game). Only the required files, not the whole game package.
- Own assets and placeholders remain under `assets/` or in the client; the client runs without `assets-extern/` using placeholders.
- Asset commits stay separate from code commits, so that the folder can be removed with its history before a publication (`git filter-repo --path assets-extern --invert-paths`). Exception in the existing history: the asset commit 24ee08b (ZKG-35) also deletes `client/view/terrain_edge.gdshader` together with its `.uid`; removing the folder does not affect that deletion.

## Consequences

A publication is possible only after the user's consent and a license decision; before that, remove `assets-extern/` or clarify each file (open points: research ZKG-28, section 8). An exported client needs the folder attached or specified via `--assets=` / `ZKG_ASSETS`.
