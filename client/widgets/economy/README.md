# Economy bar (`economy`)

## Purpose

Metal and energy of the own team at the top centre, with a warning for metal surplus and energy stall.

## Template

`LuaUI/Widgets/gui_chili_economy_panel2.lua`, Zero-K v1.14.10.3.

## Function

Inventory (in the team's archive, not in the repo): `docs/inventur/gruppe-5-wirtschaft-info-minimap.md`, section «Chili Economy Panel Default».

Rights: `zustand`. No keys, no settings.

- Visible as soon as metal and energy are reported.
- Per row: symbol, stock (whole number), bar stock/storage, storage size, income, expense, balance (income minus expense, red from -0.05).
- Flashing of the bar and warning sign according to the thresholds below (`rules.gd`); test: `tests/test_economy.py`.
- Warning sign below the bar, metal on the left, energy on the right, never both; the middle stays free for the hint line. It shows a triangle and a word and lets the mouse through. The bar itself catches the mouse.
- Without storage, a line with "Kein Lager" (`resbar_no_storage`, "no storage") replaces the bar. It turns red and pulses: without metal storage on a metal warning, without energy storage, depending on how the need is covered (see thresholds), independent of the warning sign.
- Tooltip per row, with the literal lines of `rules.gd:100-106` (English gloss): `Einkommen: ` (income), `Nötig: ` (need), `Bauarbeiten: ` (construction work, metal) or `Ausgaben: ` (expenses, energy), `Gelagert: x / y` (stored / storage) or `Kein Lager` (no storage); if a warning sign is present, the tooltip of the affected row ends with the advice. Short notation from 1000 on with "k".

## Thresholds

Zero-K factory settings; lines of the template (SHA-256 `df2f978b…2d5d`). Balance of the rules: income minus need (`pull`; if it is missing, expenses). The hidden storage (`HIDDEN_STORAGE` = 10000, `LuaRules/Configs/constants.lua:1`) is subtracted by the bridge.

| Rule | Condition | Template |
| --- | --- | --- |
| Metal blinks fast | balance > 0 and stock >= storage | `:860-861` |
| Metal blinks slowly | balance > 0 and stock >= 90 % (`metalFlash` 0.9) | `:375-380`, `:862-864` |
| Energy blinks | stock <= 10 % (`energyFlash` 0.1) and < 1000; fast at balance < 0 | `:388-393`, `:885-890` |
| Warning metal | balance > 0 and stock > 90 % (`metalWarning` 0.9) or no storage; only without energy warning | `:381-386`, `:903`, `:905` |
| Warning energy | stock < 10 % (`energyWarning` 0.1); without storage: energy income < metal income and no metal warning | `:394-399`, `:904`, `:906` |
| No storage | storage <= 1 (at least `MIN_STORAGE` 0.5) | `:21`, `:844-845`, `:908-926` |
| Line without metal storage pulses | metal warning | `:914` |
| Line without energy storage pulses | energy need not covered, and metal covered or covered to a smaller share than energy (share = income / need, without need covered) | `:736-750`, `:922` |
| Blink cycle | step 0.06 s, index 0 to 23; strength slow period 12, fast period 8, line period 12 | `:98`, `:671-709`, `:1223-1232` |
| Short notation | `Format` | `:187-211` |

Words after `LuaUI/Configs/lang/resbars.de.json` (`resbar_no_storage`, `resbar_income`, `resbar_pull`, `resbar_construction`, `resbar_expenses`, `resbar_stored`). Sign and advice shorten `metal_excess_warning` ("Metallüberschuss! …", "metal surplus! …") and `energy_stall_warning` ("Energiemangel! …", "energy stall! …").

## Deviation

- Own design following the theme; bars flash in its warning colour.
- The balance field and the expense column show consumption; Zero-K shows the need there (`:1046-1047`). Warning and flashing already compute with the need, therefore the balance field can be 0 or green while the bar flashes.
- Missing, because the bridge or the protocol does not deliver the data: shared resources (`mReci`, `mSent`), `extraMetalPull`/`extraEnergyPull`, overdrive values (`OD_*`: share of energy income and need, basic yield, waste, efficiency, advice), reserve (display and setting, `set_reserve`), unit value, construction sites and reclaim sums (`stats_history_*`), team and alliance values, wind. Without overdrive values, energy warnings can deviate from Zero-K, and waste triggers no pulsing (`:922`).
- Not yet rebuilt: flow arrows on the bar, settings (thresholds are fixed), extra windows.
