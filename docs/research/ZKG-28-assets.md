# ZKG-28: Red Comet, commander, shield bot factory and shield bots in Godot

State 2026-11-26, base zk-godot c73f755 (ZKG-24 lies as 819db02 on `task/ZKG-24-m1`, not checked here). Only read: no engine started, nothing on the Mac, nothing written into the repo, nothing converted or upscaled.

Labels: **[file]** read on the files of the test setup · **[source]** stands in the code/document, not executed · **[excerpt]** only from search hits, original not read · **[conclusion]** my inference · **[estimate]** not measured · **[open]**.
**User decision (during the research):** for the prototype it is assumed that the use is legally fine; the check follows later. Originals and derivatives may go into the **private** Git repo (replaces the earlier requirement). The license is therefore only briefly covered in section 8 (no legal advice).

## 0. Recommendation

1. **Own converter** (own component, own code) reads a Zero-K installation and writes an engine-neutral format: glTF 2.0, textures, terrain as height data plus colour texture, JSON manifest (`defid` -> files, scale, texture channels). It runs once on the development computer.
2. **Storage in the private repo under `assets-extern/`** with an origin list per file (section 7). Godot loads from there, and the Mac then needs neither Python nor 7z. Unreal can read the same files [conclusion]. **Git LFS is not necessary.**
3. **Placeholders remain** as a fallback, so that the client runs without `assets-extern/`.
4. **Height data from the SMF**; the widget later delivers only deformations and piece poses.
5. **S3O first**: reconnaissance commander, factory and all shield bots of the factory are S3O; DAE (Strike) later.
6. **Upgrade/rebuild: trial run on exactly one model, Bandit (`shieldraid`, `mbot.s3o`)** (section 9).

## 1. Files present

| What | Location | State [file] |
| --- | --- | --- |
| Map | `zk-godot-test/wd/maps/red_comet.sd7` (7z, 2 656 510 bytes) | md5 `2be4f8b3709359902c056fdb2e67af44`, equal to the entry at [springfiles](https://springfiles.springrts.com/json.php?springname=Red%20Comet&category=map) |
| Game | `wd/packages/ea34cf….sdp` + `wd/pool/xx/*.gz` | Zero-K v1.14.10.3, 8851 entries, about 1.0 GB according to the index (about 600 MB locally in `wd`) |

The rapid format could be read with the Python standard library: SDP is gzip; per entry name length (1 byte), name, MD5 (16), CRC (4), size (4); content in `pool/<2 hex>/<30 hex>.gz`. Individual files were read directly.

## 2. Red Comet

Archive content: `maps/Red Comet.smd` (text), `.smf`, `.smt`. No licence or readme file [file].

| Element | Finding [file] |
| --- | --- |
| SMF header | `spring map file`, version 1, 768 x 512 fields, field width 8 -> **6144 x 4096 elmos** |
| Heights | uint16, 769 x 513 values from offset 92; range -20 to 500; used 2680 to 28085, i.e. about **1.3 to 203** |
| Conversion | `h = min + raw * (max - min) / 65535` ([SMFFormat.h](https://github.com/beyond-all-reason/RecoilEngine/blob/a397adc5ea6a931f861e2b36f6b243df37b5e9be/rts/Map/SMF/SMFFormat.h): 0 = min, 0xffff = max) [source] |
| Texture | SMT `spring tilefile`, 6296 tiles, 32 px, DXT1 with 4 mip levels = 680 bytes; index 192 x 128 -> total image **6144 x 4096** |
| Minimap / metal | 1024 DXT1 in the SMF; metal map 384 x 256, 1382 cells occupied; no metal spot configuration found in the game, only `startboxes/red comet.lua` |
| Features | 17 type names (among them TreeType*), **0 placed** |
| Water | terrain lies above 0, so none visible [conclusion] |
| SMD | light (`SunDir=1 0.7 2`, ambient/sun), fog, sky colour, start positions |

Godot: terrain as a mesh in blocks (for example 64 x 64 fields) from the height values. The colour texture can be assembled without decoding (copy DXT1 blocks); level 0 about 12.6 MB. Godot requires the full chain for data with mipmaps; either load without mips or complete the chain in the converter [conclusion, untested]. Detail texture and skybox are not in the archive; use own ones.

## 3. Units

`defid` in the contract is `UnitDefs[...].name` (`bridge/recoil/zkg_bridge.lua`). Starting commanders are called `dyntrainer_<chassis>_base` (created in `gamedata/modularcomms`; the AI chose `dyntrainer_support_base` in the run). Upgraded commanders get other names and models: mapping better via an additional field (model name from the UnitDef) than via fixed names [conclusion].

| Unit | defid / base | Model | Parts / triangles | Textures (tex1, tex2) | Script (lines) |
| --- | --- | --- | --- | --- | --- |
| Strike commander | `dynstrike1` | `strikecom.dae` (+ `.dae.lua`) | 19 geometries / 7777 | `strikecom.dds`, `_2` 1024 DXT5 | `dynstrike.lua` (690) |
| Recon commander | `dynrecon1` (values of `commrecon1`) | `commrecon.s3o` | 31 / 1876 | `commrecon.dds` 512, `commrecon2` 256 | `dynrecon.lua` (not evaluated; `commrecon.lua` 517) |
| Shield bot factory | `factoryshield` | `factory.s3o` | 17 / 661 | `corvrad_1` 512, `_2` 256; normal map `corvrad_normals.dds` | `factoryshield.lua` (88) |
| Bandit | `shieldraid` | `mbot.s3o` | 12 / 1014 | `m-bot1` 512, `m-bot2` 128 | 196 |
| Thug | `shieldassault` | `thud.s3o` | 21 / 2315 | `Thug_1` 512 (uncompressed), `_2` 512 | 222 |
| Rogue | `shieldskirm` | `storm.s3o` | 29 / 1752 (incl. quads) | `storm` 512, `storm2` 256 | 335 |
| Constructor | `shieldcon` | `conbot.s3o` | 15 / 1184 | `bcore_def_1` 1024, `_2` 512 | 167 |

`factoryshield.dae` and `factoryshield_dae.lua` lie in the package, but the UnitDef uses `factory.s3o`; no reference found in `units/`, `gamedata/`, `luarules/configs/` [file].

### Formats

- **S3O** ([s3o.h](https://github.com/beyond-all-reason/RecoilEngine/blob/master/rts/Rendering/Models/s3o.h)): header `Spring unit`, radius, height, centre, two texture names; tree of parts with name, offset to the parent, vertices (position, normal, UV; 32 bytes), indices; primitives triangles (0), strips (1), quads (2). In the samples, 0 and 2 occur [file].
- **DAE** (Blender 2.82, Z_UP, metres, no animation/skin): hierarchy via node matrices; textures and offsets are in `strikecom.dae.lua` (`tex1`, `tex2`, `invertteamcolor=false`) [file]. Godot's Collada import lies in the editor part (`editor/import/3d/`); the [runtime loading](https://docs.godotengine.org/en/stable/tutorials/io/runtime_file_loading_and_saving.html) names glTF and FBX, not DAE.
- **Texture channels** [source: `ModelFragProg.glsl` in `springcontent.sdz`, `cus_gl4.frag.glsl` in the game]: tex1 RGB = colour, **tex1 A = team colour mask** (`mix(rgb, team, a)`); tex2 R = self-illumination, G = reflection/metal, B = roughness (GL4 shader), A = 1-bit cutout. The GL4 shader overrides G/B in special cases; check on the image before the PBR mapping.
- **UV/flip**: the engine flips DDS on loading (`Bitmap.cpp`); Assimp models have `fliptextures`/`invertteamcolor` with default `true` (`AssParser.cpp`). Prove the V direction, team mask and triangle winding per format with a test image [open].
- **Godot**: DDS at runtime via [`Image.load_dds_from_buffer`](https://github.com/godotengine/godot/blob/4.7-stable/doc/classes/Image.xml) [source].
- **Animation**: the unit scripts are Lua (`Turn`, `Move`, `Spin`, `Sleep`, threads, `include`), states depend on game events; no animation data in the models. The package also has 23 BOS/COB, not for these units.

### Ways for animation

| Way | Assessment |
| --- | --- |
| Piece poses live via the widget: [`Spring.GetUnitPieceList/…PieceMatrix`](https://github.com/beyond-all-reason/RecoilEngine/blob/master/rts/Lua/LuaSyncedRead.cpp) | Recommendation for later: true to the original, no rebuild of the script. New message (v1). The function checks only "type known" (`IsUnitTyped`), also outside the current sight: the widget must restrict to sight. Measure the data volume |
| Own simple animations in the client (walking, aiming) | Prototype: little effort, not true to the original |
| Recorded poses baked as glTF clips | possible, needs a running engine |
| Translate LUS to GDScript | not recommended: large effort, translated GPL code (GPL §0 counts translation as modification) |

## 4. Four ways to load

| Way | Plus | Minus | Effort [estimate] |
| --- | --- | --- | --- |
| A. Godot reads the installation at runtime | no copies | Godot cannot read 7z (only ZIP); S3O/SMF/DAE/SDP parsers in GDScript, rebuilt for Unreal | 5-8 days |
| **B. Converter, result into `assets-extern/`** | engine-neutral, testable without Godot, Mac needs no extra tools | regenerate for a new game version; repo grows | terrain 1-2, S3O->glTF 2-3, Godot loader and team shader 1-2 days; DAE +2 |
| C. Data via the widget | the engine has already opened the archives (`VFS.LoadFile`, specify mode ZIP; default is RAW first); `GetGroundHeight` knows craters | only in a running game; writing via `io` limited to relative paths (`LuaIO::IsSafePath`), in LuaUI unchecked at runtime; 394 000 height values are a lot for the line contract | heights 1-2, file export 2 days |
| D. Own placeholders | in the repo, no external reference | does not look like Zero-K | 0.5-1 day per unit |

C supplements B (deformations, poses). Do not copy code from the engine or the game into the converter; use only format facts [conclusion].

## 5. Export old models, optimise, embellish

### Path S3O/DAE -> glTF

- S3O: own parser (Python, standard library is enough; hierarchy read on six models [file]); per part one node with name and offset, triangulate strips/quads, UV and winding per test image. Hierarchy and names stay, so that poses can be assigned. 2-3 days [estimate].
- Alternative Blender with importer ([blender_s3o_import](https://github.com/sanguinariojoe/blender_s3o_import), [s3o-Blender-plugins-2022](https://github.com/FluidPlay/s3o-Blender-plugins-2022), [Skeletor_S3O](https://github.com/Beherith/Skeletor_S3O); tools GPL-3.0, runnability and headless operation unchecked). Blender is not installed on the host.
- DAE: Blender up to 4.5 LTS has the Collada import, 5.0 no longer [excerpt, [devtalk](https://devtalk.blender.org/t/moving-collada-i-o-to-legacy-status/34621)]. Additionally apply the `.dae.lua` offsets and Z_UP. 1-2 days [estimate].
- Scripts: not convertible, ways in section 3. [blender2lus](https://github.com/Anarchid/blender2lus) goes the other way (Blender -> LUS).
- Team colour/channels: tex1.rgb -> baseColor; tex1.a -> own mask (glTF does not know team colour: shader per engine, mask in the manifest; do not read baseColor alpha as transparency); tex2.r -> emissive (multiplied by colour), tex2.g -> metallic, tex2.b -> roughness (glTF: G = roughness, B = metallic, so reorder), tex2.a -> alphaMode MASK. Normal maps where the UnitDef sets `normaltex`; check the channel direction on the image. Take over deviating names (`_color`/`_refl` at `shieldarty`) from the S3O header.

### Upgrading without GPU (host: 4 cores EPYC, 7.7 GB RAM, virtual graphics; Blender and torch missing)

| Measure | Way | Effort per model [estimate] | Limit |
| --- | --- | --- | --- |
| Bevels, weighted normals, smoothing edges | Blender script per part | script 1 day, then minutes + 1-2 h rework | low poly with overlapping faces: bevels can create errors and UV distortion; silhouette remains |
| Bake normal/AO map | high poly from script, Cycles on CPU | 0.5-1 day | one model feasible, set memory-saving |
| PBR material | channels as above, tune values | 0.5 day | original textures probably contain painted light [conclusion] |
| AI upscaling 512->2048 | [Real-ESRGAN](https://github.com/xinntao/Real-ESRGAN) (code BSD-3, tiled) with PyTorch on CPU | setup 0.5 day, minutes per image | CPU operation not documented in the README, unmeasured; the ncnn binary is described for GPUs |

Upscaling: treat colour channels and masks separately (team mask and tex2 filter classically, not by AI); decode DDS first; DXT artefacts can be amplified and details invented.

## 6. Third option: original only as template, new own model

| Way on this host | Effort per unit [estimate] | Achievable quality | Note |
| --- | --- | --- | --- |
| Blender script / procedural (agent-capable) | first 2-3 days, further 0.5-1; factory/commander rather 1-2 | clean hard-surface shapes with bevels, coherent family, little character | CPU is enough; visual check via render images; reproducible, script lies in the repo |
| By hand (human in Blender) | 2-5 days bot, 4-8 factory/commander | highest, depends on skill | not achievable by agents; more comfortable on a computer with GPU |
| AI locally ([TripoSR](https://github.com/VAST-AI-Research/TripoSR), MIT, README names about 6 GB VRAM) | attempt 0.5-1 day | in my expectation a mesh without parts, large rework [conclusion] | without GPU unproven and memory-critical: not recommended |
| AI as a service | hours + 0.5-1 day rework | variable | account, costs, upload, terms; only after a user decision |

New models sensibly keep part names, dimensions and footprint, so that animation and assignment still fit.

Licence-wise (brief): a derivative is a work "based upon one or more preexisting works" ([17 USC 101](https://www.law.cornell.edu/uscode/text/17/101)); in Germany it is not an adaptation if the new work keeps a "hinreichenden Abstand" ("sufficient distance", [§ 23 UrhG](https://www.gesetze-im-internet.de/urhg/__23.html)). Neither names a fixed threshold. [conclusion] Adopted mesh/UV/texture, tracing, same silhouette and painting, or AI from original render images: treat as derived (obligations as for the original). Rather independent: redesign from a function description without the originals as an image template, creation documented. Purely AI-generated parts are, per the [US Copyright Office](https://www.copyright.gov/newsnet/2025/1060.html) [excerpt], not protectable without sufficient human contribution.

### Comparison

| | Originals 1:1 (converted) | Upgraded originals | New own models |
| --- | --- | --- | --- |
| Look | old, recognisable | somewhat better, silhouette the same | free, depending on effort |
| Before publication | remove or clarify | clarify per model | keepable with real distance |
| Effort 7 models (commander, factory, 5 bots) | once about 4-7 days of tooling | + about 1-3 days per model | about 6-15 days script-based |

## 7. Storage in the private repo

### Sizes [file: sizes from the SDP index, uncompressed]

| Scope | Files | Size |
| --- | --- | --- |
| Map: `red_comet.sd7` / unpacked (smd, smf, smt) | 1 / 3 | 2.7 MB / 6.1 MB |
| Core: recon commander, factory, constructor, bandit, rogue, thug (model, textures, normal maps, script) | 26 | 7.0 MB |
| All 5 starting chassis (level 1), factory, all 11 units of the factory | 73 | 39.3 MB |
| Plus commander models of all levels (without wrecks) with textures and scripts | 98 | 46.5 MB |

Largest single file in it: `benzcom_1.dds` with 5.6 MB.

Converted [estimate, terrain calculated]: height data 0.8 MB; terrain texture BC1 12.6 MB, with mipmaps about 16.8 MB; glTF per model mostly under 1 MB; textures as PNG roughly in the order of the DDS. Core converted together about 30 MB or less. 2048 upscales about 2-10 MB per PNG.

### Git LFS

**No.** GitHub warns from 50 MiB per file, blocks from 100 MiB and ideally recommends repos under 1 GB ([GitHub Docs](https://docs.github.com/en/repositories/working-with-files/managing-large-files/about-large-files-on-github)). Everything here lies far below that. The local repo has no remote entry, `git-lfs` is not installed on the host, `.git` is 1.0 MB [file]. Check LFS only when many large binary files are repeatedly regenerated (upscaling, `.blend`), because every version stays in the history.

### Structure

```
assets-extern/
  README.md           origin, note "remove or clarify before publication"
  HERKUNFT.csv        one line per file
  .gdignore           no Godot editor import; loaded at runtime
  manifest.json       defid -> model, textures, scale, channels
  original/zero-k-1.14.10.3/{objects3d,unittextures,scripts}/
  original/maps/red_comet/
  abgeleitet/{terrain,models}/
```

- `HERKUNFT.csv`: `pfad, sha256, quelle (package/archive, version, original path), autor, lizenz (as far as known, otherwise "ungeklaert"), art (original|abgeleitet), abgeleitet_von, werkzeug/aenderung, datum`. A test fails if a file in `assets-extern/` has no line. (The column names are the literal header names and remain unchanged.)
- Location: repo root, outside `client/` (Godot's `res://`), path configurable in the client (ADR 0003). For an exported client the folder must be attached [open].
- Own new builds and placeholders do **not** belong here (they stay with the own assets); upgraded or rebuilt derivatives do.
- Include only the required files, not the whole game package.
- Removability: deleting the folder does not remove the files from the **Git history**. Before a publication, clean up the history (for example `git filter-repo --path assets-extern --invert-paths`) or publish anew with a clean history. Therefore keep asset commits separate and do not store foreign content outside the folder.
- `.gitignore` excludes `*.log` and `*.import`; no consequences for `assets-extern/`. `assets/README.md` ("no foreign assets in the repo") and ADR 0004 must be adjusted.

## 8. Licence status (brief, check later)

| Source | Stated information |
| --- | --- |
| Zero-K overall | [legal.txt](https://github.com/ZeroK-RTS/Zero-K/blob/7465c1286010c25bf19910fd62adde453d6f854b/legal.txt): "Unless otherwise specified" GPL (v2 or later) or public domain |
| Models | [Objects3d/origin.txt](https://github.com/ZeroK-RTS/Zero-K/blob/7465c1286010c25bf19910fd62adde453d6f854b/Objects3d/origin.txt) (**INCOMPLETE**): Standard Artistic 2.0 / GPL v2+, exceptions per author |
| Bandit, Thug, Rogue | there: maackey (Chris Mackey), CC-BY, without version |
| Constructor | not clearly assigned there |
| Factory | there: "Mr. D - ?" |
| Strike commander | there: "TA Evolva - ?" (DAE re-checked in 2016) |
| Recon/support commander | "Engines of War by bobthedinosaur - Public Domain?"; `EoWcredits.txt`: "flex rights" with attribution |
| Other shield bots, assault/knight commander | not evaluated |
| Textures | no separate list found |
| Map Red Comet | no licence in the archive or springfiles entry; "By NOiZE"; [excerpt] reference to Comet Catcher (Total Annihilation), [forum](https://springrts.com/phpbb/viewtopic.php?p=565209) not retrievable |

Obligations on later distribution, as far as read: [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/legalcode) attribution and note of changes; [GPL v2](https://github.com/ZeroK-RTS/Zero-K/blob/7465c1286010c25bf19910fd62adde453d6f854b/LICENSE) note of changes, same licence, editable source form; [Artistic 2.0](https://github.com/ZeroK-RTS/Zero-K/blob/7465c1286010c25bf19910fd62adde453d6f854b/al2.0.txt) §4 document changes and fulfil a distribution condition. Unreal [excerpt, [EULA](https://www.unrealengine.com/en-US/eula/unreal) not retrievable]: GPL, LGPL, CC BY-SA as examples of incompatible licences.

Open points for the later check:

- Factory (Mr. D) and strike commander (TA Evolva): licence unknown.
- Recon/support: question mark "Public Domain?".
- CC version for maackey; assignment of the constructor and the unevaluated models.
- Licence per texture, normal map and script.
- Map: author confirmation and origin.
- Unreal EULA wording; licence of the Real-ESRGAN model weights.
- Trademarks/names; `ai_policy.md` in the Zero-K repo (not read).

## 9. Trial run (exactly one model)

**Bandit** (`shieldraid`, `mbot.s3o`, `m-bot1.dds`, `m-bot2.dds`): small case with leg animation (12 parts, 1014 triangles, 512 texture, about 0.4 MB including script) and the clearest licence statement of the candidates.

1. Convert to glTF; check the render image for team colour, UV and parts.
2. Variant "upgraded": bevels/normals, PBR, colour texture 2048; before/after from the same camera.
3. Variant "new": procedural after a template (same part names and dimensions), for direct comparison. If it is to be free later, instead from a function brief without sight of the original.
4. Measure: time, peak RAM, file sizes; the user decides on the image comparison.

Scope: about 2-3 days for 1-2, +2 for 3 [estimate]. Approve the Blender/PyTorch installation in advance and limit RAM.

## 10. Open technical points

- V flip, winding, team mask, GL4 channels on the image; loading the 6144 texture on the Mac.
- `dynrecon.lua` and other scripts, weapon/shield effects, wrecks, build progress, icons not examined.
- Which chassis the user chooses: others than the converted ones receive placeholders.

## 11. Follow-up tasks (order)

1. ADR: adjust ADR 0004 and `assets/README.md`; structure `assets-extern/`, manifest and `HERKUNFT.csv`; optional model field per unit in the contract.
2. Terrain converter (SMF/SMT -> heights, colour texture, metal map) with tests on own mini data.
3. Godot: terrain from `assets-extern/`, camera/light according to SMD, fallback to a plane.
4. Converter S3O -> glTF, Bandit first; Godot loader with team colour shader; image check.
5. Further: recon commander, factory, constructor, rogue, thug; `defid` table; then the remaining shield bots.
6. Trial run upgrade/rebuild on the bandit (section 9).
7. Piece poses via the widget (v1), until then simple own animation; later terrain deformation.
8. Optional DAE (strike) and further chassis.
9. Before publication or Unreal: licence check (section 8), clean up the history.
