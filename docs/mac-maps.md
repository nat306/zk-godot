# Map files for the map choice on the Mac

Which files the macOS start file (`launcher/macos/zkg-spiel.command`) needs for the maps of the delivered match file (`launcher/content.json`), and what is not known (ZKG-174).

## Rules of the start file

- A map is offered only if its file lies in `~/Library/Application Support/Zero-K/maps` or in `/Applications/Zero-K.app/Contents/Resources/data/maps`, or, for Red Comet, in the installed test setup (`/usr/local/share/zkg-gui/assets-extern/original/maps/red_comet`). The file name must be the one below. With one such map there is no question.
- The SHA-256 of the chosen map must be the one of the match file, and every copy of it in these places must have it. There is no separate checksum for the Mac: the check compares file contents, which do not depend on the operating system.
- The package contains none of these map files. Converted graphics exist for Red Comet only (from the test setup); the 3D window shows flat ground for the others.

## Files

Sizes and checksums of the 26 further maps were compared on 2026-11-29 with the files on the team's Linux host (26 of 26 equal), downloaded from `https://zero-k.info/content/maps/<file>`. The checksum of `red_comet.sd7` equals the file in the repository (`assets-extern/original/maps`).

| No. | Map | File | Bytes | SHA-256 (`content.json`) |
| --- | --- | --- | --- | --- |
| 1 | Red Comet | `red_comet.sd7` | 2656510 | `56c22d33c1ee9c7b3595c23559ca22ea7f7089013c8b09543a526a2d7d007208` |
| 2 | Agalta v1.0 | `Agalta_v1.0.sd7` | 47957337 | `479c42a7390afd6dfe397ae2f8c3a88e35e63cb4fea2ac8929ffd315553c3a23` |
| 3 | Akilon Wastelands ZK v1 | `akilon_wastelands_zk_v1.sd7` | 56124180 | `f47c65220f30e92e98190236a83af127323d419c0c7dc79696939577b2d6c5cb` |
| 4 | Anvilwood v1.1 | `Anvilwood_v1.1.sd7` | 17673857 | `aaf27449738fe51e19829db5bc14f9d563524b024f8daa2fa46701a1078bfd81` |
| 5 | Argent Strata 1.1 | `ArgentStrata1.1.sd7` | 61268181 | `7453bc71f51f03e0c3633345d7bd06185c12af4a6417fab2123d3b0d81fe1413` |
| 6 | Banana Republic v1.0.1 | `banana_republic_v1.0.1.sd7` | 22395745 | `18716786d23dfd892eb16a7366e39bada43876797b59c2b1e11a0d7418376837` |
| 7 | Calamity 1.1 | `calamity_1.1.sd7` | 43580971 | `e7eb575740241217aaee7c7615425934ca913dd951150a44b9829c17fcf483d5` |
| 8 | Canis River v1.4 | `canis_river_v1.4.sd7` | 62455594 | `e87897b7543d31d2619a2990e41ac5e72e9d4a9a77c166c35b710cd878ac28e1` |
| 9 | Chicken Nuggets v5 | `chicken_nuggets_v5.sd7` | 17749681 | `724c172bcde565a17289f367678654385a07fe3d90f8dc8b234cc36c37b83091` |
| 10 | Cobalt Dream v1.1 | `Cobalt_Dream_v1.1.sd7` | 23367504 | `cf405a49eab985f9be0f45ecbee25aa541f86c7f2ca2f22afb7f563088a43623` |
| 11 | Cold Snap 2 | `cold_snap_2.sd7` | 27547391 | `7979fd3117a951fb58e86709e4f0862f6a5c23fa7eb4846d7168262ee31061ab` |
| 12 | Comet Catcher Redux v3.1 | `comet_catcher_redux_v3.1.sd7` | 34023778 | `e47ed691d42e9981926020eb523c5c257b1b9ee83a6b29a1702cef9f05332d81` |
| 13 | Eye Of Horus 1.7 | `eye_of_horus_1.7.sd7` | 55815136 | `2d3be2b6df94a3c12b736fa10ff416950bc379a94fced84b7e11370d5a4627a2` |
| 14 | Fairyland 1.31 | `fairyland_1.31.sd7` | 20521977 | `26958ae48725f63f2e603651b03a19a6c1d14c32af983cfe14f5c881305968df` |
| 15 | Fallendell_V4 | `fallendell_v4.sd7` | 45727190 | `d107e8fcd3267e97781702ddc3335e8d00dd095da96adac77a88e98c86ba636f` |
| 16 | Faultline v1.0 | `Faultline_v1.0.sd7` | 29329196 | `67ba62e5a529620e24b384d4554230d0b89d408cc8da9ab974b8e52e956c082e` |
| 17 | FrostyCove v1.13 | `FrostyCove_v1.13.sd7` | 14189212 | `6c6191fa16f5f169a36bee9bf69119f6908fc2b5797250e2de4455ba6e882e63` |
| 18 | Hexian Arena v3 | `hexian_arena_v3.sd7` | 17744346 | `d6eaa72f21826d3af5a6fb861bbe16ab94868a39913fcfdbc6a5390241387a10` |
| 19 | Hide and Seek 2.2.3 | `HideandSeek2.2.3.sd7` | 90857347 | `5f21c6624a2c292df5c0312156e62ce58028c3319452f47a71312fae990cb829` |
| 20 | Isidis crack 1.1 | `isidis_crack_1.1.sd7` | 54413265 | `4885656fe3cb4abc968836ba0be64d903bb9204d5f8077f0b4d2c7452be1243a` |
| 21 | Rainbow Comet v1.25 | `RainbowCometv1.25.sd7` | 77134913 | `24d3b99e382d8046617c303ee8db8a0b822943010199a274957921df4a7da293` |
| 22 | Random Plateaus v1.1 | `randomplateus_v1_1.sdz` | 33710752 | `37cf44469d5dfc108fb04e732a253e153a1bb7204123c77a710859ddd782b05b` |
| 23 | Red Comet Remake 1.7 | `red_comet_remake_1.7.sd7` | 32722262 | `06488403441e4b570cac64fb54a49a62887194879dac9cacc2015f7ba25fa8c5` |
| 24 | Shimmershore v1.1 | `Shimmershore_v1.1.sd7` | 22217846 | `cb957ccacd9ea1616833026fd83729f2985b298ff533a3c199e60d808a095c5d` |
| 25 | Skate Park v1.00 | `Skatepark_V1.00.sd7` | 70772394 | `3fb4e71b1373b29336d66a1a6a175a4d23050e123096c7e5ef203dde27169cfa` |
| 26 | TitanDuel 2.2 | `titanduel_2.2.sd7` | 24365705 | `f4bab56ff85e9f5b8a259309045416792d1a9be37dc95fe3f960b8d9ede350a5` |
| 27 | Vantage v1.2 | `vantage_v1.2.sd7` | 21514074 | `cb33c8f97718def49150bf34d7a5b6b3bebeab9415a44dfb0c91244fd7a29d21` |

The 26 further maps are 1025179834 bytes together. Their numbers in the Terminal are consecutive over the installed maps only, so they match this column only if all files are there.

## What the Mac has (read only)

```bash
for d in "$HOME/Library/Application Support/Zero-K/maps" /Applications/Zero-K.app/Contents/Resources/data/maps; do
  echo "== $d"; [ -d "$d" ] && (cd "$d" && ls | grep -E '[.]sd[7z]$' | while read -r f; do shasum -a 256 "$f"; done)
done
```

A map is usable if a line shows the file name and checksum of the table.

## Not known

- Which of these files the user's Mac has, and whether they are identical to the ones above. Zero-K.info does not publish these checksums; if the file on the Mac differs, the start file refuses that map.
- Whether the engine of the package loads each of the 26 maps and whether it needs further archives from a Zero-K folder for one of them: not tried on a Mac, and this table was not derived from an engine run. The start file checks the map file and the game, not dependencies of a map.
- The licences of the map files are unresolved in the team's conversion report, so the team does not put them or graphics made from them into the package.
