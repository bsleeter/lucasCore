# Fire severity patches: prototype (2026-11-28, Pyrome 27)

Projected fire picks each burned cell's severity type on its own (ST-Sim's `SelectTransitionPathway`: the Fire group's types weighted by
probability x multipliers at that cell), so severity is speckled. ST-Sim's Transition Pathway Autocorrelation does not help: a spread
cell copies a burned neighbour's type, so a whole fire takes its first cell's severity (`GrowTransitionEvent`, ApexRMS/stsim).

Prototype: relabel a projection's burned cells (result 46, iteration 1) from a smooth random field, thresholded at the year's severity
mix over all land cells (as stage 9 would write the per-type maps before the fire is placed); classes ordered Low < Medium < High so
high-severity cores sit inside moderate. Field = 0.5 x broad (9.6 km) + fine (1.8 km) + 0.6 x cell noise, fitted to the record (result 38).

| | High: same-severity neighbours | Medium | Low | High: area-weighted patch (ha) | Medium patch (ha) |
|---|---|---|---|---|---|
| Record (history 38) | 0.61 | 0.50 | 0.82 | 1,740 | 2,549 |
| Projection now (46) | 0.19 | 0.25 | 0.60 | 37 | 80 |
| Prototype | 0.60 | 0.42 | 0.82 | 844 | 778 |

The year's mix is unchanged (high 17%, medium 23%, low 59%). `severity-compare.png`: the record's largest fire year (2020), the
projection's (2031), and the prototype on the same 2031 fires. Files: `patch-stats.R` (the statistics; writes stats-base.rds),
`prototype.R` (the field, the table and the figure), `severity-patch-stats.csv`.

Open: in the record, high-severity patches are larger and follow terrain; a fitted covariate (slope, topographic position, canopy
cover) in the field would add that. In stage 9 the field becomes each severity type's spatial multiplier map per drawn year and
iteration; weights should be strong but not 0 (a cell whose state class lacks its type would otherwise be skipped by the fire, and the
fuel treatment severity shift needs room to act); the climate fire branch needs its own version.

## With terrain (2026-11-28)

`terrain.R` builds elevation, slope, aspect (northness, eastness) and topographic position (elevation minus the mean within 1 km and
3 km) on the model grid from LANDFIRE 30 m elevation. `fit-terrain.R` fits an ordered logit of severity (Low < Medium < High) on them
with the year as a factor, over the record's 101,468 burned cell-years. In the record, high severity is 20% at middle elevations
against 11-12% at the extremes, 20% on north-facing slopes against 14% on south, 19% on upper slopes and ridges against 11% in
valleys, and higher on moderate-steep than on gentle slopes. Terrain alone ranks high-severity cells above the rest with AUC 0.64.

`prototype-terrain.R`: field = 0.75 x the terrain predictor (standardized, 3x3 mean) + 0.5 x broad (9.6 km) + fine (1.8 km) +
0.6 x cell noise. Terrain is where fires burn too, so splitting the field over all land put 26% high severity under the fires
(the year's mix: 17%): the split is weighted by each cell's chance of burning (here the projection's burn frequency over its
5 iterations; in stage 9, the fire group's pattern map).

| | Terrain AUC | High: same-severity neighbours | Medium | Low | High patch (ha) | Medium patch (ha) | High share |
|---|---|---|---|---|---|---|---|
| Record | 0.64 | 0.61 | 0.50 | 0.82 | 1,740 | 2,549 | 0.16 |
| Projection now | 0.51 | 0.19 | 0.25 | 0.60 | 37 | 80 | 0.17 |
| Random field only | 0.52 | 0.59 | 0.42 | 0.82 | 797 | 852 | 0.16 |
| Random field + terrain | 0.64 | 0.62 | 0.43 | 0.83 | 822 | 822 | 0.16 |

`severity-compare-terrain.png`: the record (2020), the projection now (2031), and both prototypes on the same 2031 fires.
Patches are still about half the record's size: the record's largest years (2020, the Creek Fire) burned with large high-severity
runs that terrain and a stationary field do not reproduce; a field scale that grows with the year's burned area, or vegetation
(canopy cover, forest type at the fire) as a covariate, are the next things to try.

Run order, from this folder: `patch-stats.R` (stats-base.rds), `terrain.R` (terrain-p27.tif), `fit-terrain.R` (terrain-eta.tif), then `prototype-terrain.R`.

## With vegetation and fuels (2026-11-28)

`fit-fuels.R` adds each burned cell's state in the year before its fire (the historical run's yearly maps): forest type, stand age,
carbon pools (live biomass, dead wood, litter, snags) and years since its last fire. In the record:

- time since fire: 4% high severity within 10 years of a fire, 10% at 11-20 years, 23% at 21-39, 17% with no fire since 1986
- forest type: 5% high in lodgepole pine, 11% fir/spruce/hemlock, 17-20% oak, mixed conifer and ponderosa, 25% Douglas-fir, 32%
  pinyon-juniper; shrubland 4%, grassland 3%
- fuels: 9% to 24% high across litter quintiles, 10% to 21% across live biomass, 12% to 19% across dead wood

AUC for high severity on half the cells held out of the fit: terrain 0.64; + type and age 0.69; + carbon pools 0.70; all
(terrain, type, age, pools, time since fire) 0.74; all but terrain 0.72.

`proto-fuels.R` computes the full model's predictor each projection year from result 46's state, age and pools in the year before
(iteration 1; its carbon maps are the iteration mean) and its own fires; `prototype-fuels.R` adds it to the random field.

| | Model AUC | High: same-severity neighbours | Medium | Low | High patch (ha) | Medium patch (ha) | High share |
|---|---|---|---|---|---|---|---|
| Record | 0.74 | 0.61 | 0.50 | 0.82 | 1,740 | 2,549 | 0.16 |
| Projection now | 0.50 | 0.19 | 0.25 | 0.60 | 37 | 80 | 0.17 |
| Field + full model (0.85), broad 0.5, noise 0.3 | 0.76 | 0.63 | 0.48 | 0.84 | 855 | 767 | 0.17 |

`severity-compare-fuels.png`: the record (2020), the projection now (2031), field + terrain, field + the full model.

In ST-Sim the two parts would enter differently. The static part (random field and terrain) is a map stage 9 writes before the run.
The dynamic part has to change with the run: Transition Multipliers by state class, age range and time since the Fire group (TST),
and Transition Multipliers by Stock for the carbon pools, each a weight on a severity type. Those are soft weights, not a split at
the year's mix, so the year's mix has to be checked after a run (or the multipliers calibrated so it holds).

## ST-Sim test (2026-11-28, P27 library)

`stsim-maps.R` writes one weight map per severity type, iteration and year (2024-2050, 5 iterations; 405 maps, 322 MB). ST-Sim uses
the per-type weights both for a cell's chance of burning and for the type a burned cell takes, so each cell's weights keep
sum_k sbar_k w_k = 1 at the record's long-run mix sbar (16% high, 23% medium, 61% low): w_k = P_k(z) / sbar_k, with P_k the field z
split at the long-run mix (weighted by the setup's fire pattern map) with a soft edge (0.15 sd). z = 0.85 x the full model at the
history's end state (2023; static through the run) + the random field. The climate result still sets each year's mix through its
multipliers on the types.

In the library: scenario 54 is a copy of Projection Setup result 40 with its severity type maps (Projection-Fire-Severity.tif, all 1)
replaced by these (`stsim-setup-copy.R`); scenario 55 is a copy of the SSP2-4.5 projection (25) depending on 54, climate result 43
and Build 37; its result is 56 (38 minutes). `analyze-run.R 56` compares it with result 46 (same inputs, uniform severity maps):

| | High: same-severity neighbours | Medium | Low | High patch (ha) | Medium patch (ha) | High | Medium | Low |
|---|---|---|---|---|---|---|---|---|
| Record (38) | 0.61 | 0.50 | 0.82 | 1,740 | 2,549 | 16% | 23% | 61% |
| Projection now (46, all iterations) | 0.18 | 0.26 | 0.60 | 36 | 83 | 16% | 25% | 59% |
| Patch test (56, all iterations) | 0.63 | 0.45 | 0.82 | 931 | 796 | 18% | 25% | 57% |

Burned area: 402 km2 a year in both (ratio 1.001). The yearly high-severity share follows the original run's (correlation 0.88,
mean difference 2.2 points). `stsim-test-56-maps.png`: the record (2020), result 46 and result 56 in iteration 1's largest fire year.

To do before stage 9: the high share runs 2 points above the original (18% against 16%); calibrate it (the soft edge and the split
weights) against the climate result's yearly mix. Fuels and time since fire are taken at 2023 and do not change through the run;
dynamic versions would be Transition Multipliers by state class, age and time since fire, and by Stock.

## Dynamic vegetation and fuels, and a reburn rule (2026-11-28)

Carbon pools could enter ST-Sim only through Transition Multipliers by Stock, which sum every stock pool with a table query for
every transition type of every cell each year (ST-Sim's `StockFlowTransformer.OnApplyingTransitionMultipliers`): too slow for a
600,000-cell run. Without them the record's held-out AUC is 0.715 (0.739 with them), so the dynamic part is state class, age class
and time-since-fire class (`fit-dyn.R`), as Transition Multipliers on the severity types (new multiplier types "Fire Severity:
State Class", "Fire Severity: Age", "Fire Severity: Time Since Fire"), with a Fire time-since-transition group and its initial map
(years since the record's last fire at 2023). The static maps keep terrain and the random field (soft edge 0.2). Tuned offline on
result 46's fires (`tune-dyn.R`, `tune-dyn2.R`): multipliers x3 with a per-type correction (high 0.87, medium 1.76, low 0.75)
folded into the time-since-fire rows.

The record (2000-2023) burns land 1-5 years after a fire at 0.23 times the rate the FSim pattern predicts, 0.85 at 6-10 years;
the original projection at 1.3 and 1.0 (`reburn.R`). The reburn rule: a Fire-group multiplier by time since fire ("Fire: Reburn"),
0.23 at 0-5 years, 0.85 at 6-10, 1 after, times 1.16 so the expected burned area at the start holds (`reburn-rows.R`).

Library: setup 57 / projection 58 / result 59 (dynamic); setup 62 / projection 63 / result 64 (dynamic + reburn). Note: scenarios
made while a run is going are lost when it finishes (setup 60 / projection 61 were; remade as 62 / 63).

| | Record | Original (46) | Dynamic (59) | Dynamic + reburn (64) |
|---|---|---|---|---|
| High: same-severity neighbours | 0.61 | 0.18 | 0.60 | 0.60 |
| Low: same-severity neighbours | 0.82 | 0.60 | 0.84 | 0.84 |
| Mix high / medium / low | 16 / 23 / 61% | 16 / 25 / 59% | 16 / 24 / 61% | 17 / 25 / 59% |
| Burned area, km2 a year | - | 402 | 340 | 346 |
| Burned within 10 years: share of burned area | 5% | 40% | 31% | 20% |
| Burn rate 1-5 years after a fire, relative to the FSim pattern | 0.23 | 1.3 | - | 0.31 |
| High severity on land burned within 10 years | 4% | 16% | 7% | 7% |
| High severity 21-39 years after a fire | 23% | 16% | 35% | 34% |
| High severity: grassland / shrubland | 3 / 5% | 16 / 16% | 1 / 5% | 2 / 7% |
| High severity: pinyon-juniper / lodgepole / fir | 32 / 5 / 11% | 16 / 15 / 16% | 70 / 1 / 5% | 67 / 1 / 5% |

To calibrate next: the burned area runs 14% low (the severity multipliers, not area-neutral, lower burn probability where they
favour low severity, on top of the reburn rule); forest-type and time-since-fire effects overshoot at x3 (x1.5-2 for type and age).

## Calibration (2026-11-28)

Expected burned area (`area-factor.R`): the sum over cells of the FSim pattern x sum_k sbar_k w_k m_k x reburn, at the 2023
state, against the original setup's. It predicts 0.82 for run 59 (observed 0.85) and 0.96 for run 64 (observed 0.86); the gap
(0.90) is the build-up of recently burned land through the run, taken as an empirical correction.

Strengths cut to x1.5 for state class and age, x2 for time since fire; per-type factors retuned offline (`tune-dyn3.R`: high 0.99,
medium 1.41, low 0.85 normalized; offline mix 16.6 / 22.8%, high same-severity neighbours 0.59). Reburn rows rescaled to
0.30 / 1.12 / 1.32 (0-5 / 6-10 / 11+ years), 1 / (0.842 x 0.90) (`calib-inputs.R`). Library: setup 65 / projection 66 / result 67
(40 min).

| | Record | Original (46) | Dynamic + reburn (64) | Calibrated (67) |
|---|---|---|---|---|
| High: same-severity neighbours | 0.61 | 0.18 | 0.60 | 0.58 |
| Medium: same-severity neighbours | 0.50 | 0.26 | 0.47 | 0.44 |
| Mix high / medium / low | 16 / 23 / 61% | 16 / 25 / 59% | 17 / 25 / 59% | 15 / 24 / 62% |
| Burned area, km2 a year | - | 402 | 346 | 403 |
| Burned within 10 years: share of burned area | 5% | 40% | 20% | 26% |
| Burn rate 1-5 / 6-10 years after a fire, relative to the FSim pattern | 0.23 / 0.85 | 1.3 / 1.0 | 0.31 / 0.80 | 0.44 / 1.06 |
| High severity on land burned within 10 years | 4% | 16% | 7% | 8% |
| High severity 11-20 / 21-39 years after a fire | 10 / 23% | 16 / 16% | 15 / 34% | 14 / 26% |
| High severity: grassland / shrubland | 3 / 5% | 16 / 16% | 2 / 7% | 5 / 10% |
| High severity: pinyon-juniper / lodgepole / fir | 32 / 5 / 11% | 16 / 15 / 16% | 67 / 1 / 5% | 33 / 2 / 6% |
| High severity: Douglas-fir / mixed conifer / ponderosa | 25 / 20 / 20% | 16 / 16 / 16% | 28 / 19 / 20% | 22 / 17 / 16% |

Burned area now holds (403 against 402) and the forest-type overshoot is gone (pinyon-juniper 33% against 32%); patches hold.
Left: the high share runs a point low (14.8%; raise the high factor about 8%); recently burned land reburns too often (0.44
relative at 1-5 years against 0.23), because the severity multipliers are not area-neutral within a time-since-fire class, so
the 0-5 row should drop to about 0.16 and 6-10 to about 0.9, with the area compensation redone; lodgepole and fir stay low
(2 / 6% against 5 / 11%).

### Pass 2

High factor x1.08; reburn rows 0.16 / 0.92 / 1.35 (the 0-5 and 6-10 rows scaled by the record's relative rate over run 67's,
then the area compensation redone: `calib2-inputs.R`). Library: setup 68 / projection 69 / result 70 (39 min).

| | Record | Original (46) | Calibrated (67) | Pass 2 (70) |
|---|---|---|---|---|
| High / medium: same-severity neighbours | 0.61 / 0.50 | 0.18 / 0.26 | 0.58 / 0.44 | 0.59 / 0.44 |
| Mix high / medium / low | 16 / 23 / 61% | 16 / 25 / 59% | 15 / 24 / 62% | 16 / 24 / 59% |
| Burned area, km2 a year | - | 402 | 403 | 394 |
| Burn rate 1-5 / 6-10 years after a fire, relative to the FSim pattern | 0.23 / 0.85 | 1.3 / 1.0 | 0.44 / 1.06 | 0.26 / 1.18 |
| Burned within 10 years: share of burned area | 5% | 40% | 26% | 22% |
| High severity on land burned within 10 years | 4% | 16% | 8% | 8% |
| High severity 11-20 / 21-39 years after a fire | 10 / 23% | 16 / 16% | 14 / 26% | 15 / 28% |
| High severity: forest / grassland / shrubland | 18 / 3 / 5% | 16 / 16 / 16% | 16 / 5 / 10% | 18 / 7 / 11% |
| High severity: pinyon-juniper / lodgepole / fir | 32 / 5 / 11% | 16 / 15 / 16% | 33 / 2 / 6% | 38 / 3 / 8% |
| High severity: Douglas-fir / mixed conifer / ponderosa | 25 / 20 / 20% | 16 / 16 / 16% | 22 / 17 / 16% | 23 / 19 / 18% |

The mix is on target (16.4% high) and the 1-5 year reburn rate is near the record's (0.26 against 0.23); burned area runs 2%
low (the build-up of recently burned land the 0.90 correction does not fully cover). The fire held back from 1-5 year land now
lands at 6-10 years (1.18 against 0.85): a single 0-10 year row at about 0.5 would spread it. Shrub and grass high severity
run 2x the record (11 / 7% against 5 / 3%), pinyon-juniper 6 points high; lodgepole and fir still low.

## The design for FSim runs (2026-11-30)

In ST-Sim a cell's burn probability is the sum over the severity types of probability x proportion x multipliers, so severity
multipliers also move fire. With FSim setting where fire burns, the design keeps only what FSim lacks: a static patch surface,
one multiplier type by time since fire, and the reburn rule.

Offline (`tune-fsim*.R`, `tune-joint.R`, on result 46's fires): vegetation frozen at 2023 in the static surface keeps the patches
and the cover and forest-type effects; a softer edge or a floor under the split brings reburn severity down but breaks the patches
(high same-severity neighbours 0.40); one combined multiplier type (class x age x time since fire) is neutral on burned area but too
weak (a weight can rise at most 1 / sbar_k, 1.6 for low). Cell-by-cell expected area (`area-sim.R`) explains part of the earlier
runs' shortfall (the build-up of recently burned land): observed / predicted 0.98 (59), 0.96 (64), 0.92 (67), 0.91 (70); the rest is
spread (fires stall at recent scars).

Inputs (`fsim-inputs.R`): static surface = terrain + 0.7 x (state class + age effects at 2023) + random field, soft edge 0.2, split
targets tuned so the mix holds (high 0.156, medium 0.303; weights P_k / sbar_k, so area holds whatever the targets); time since fire
x3 (12 rows); reburn 0.27 / 1.00 / 1.18 (the record's 0.23 / 0.85 / 1 x 1.18 from the cell-by-cell simulation). Library: setup 71
/ projection 72 / result 73 (32 min).

| | Record | Original (46) | Pass 2 (70) | FSim design (73) |
|---|---|---|---|---|
| High / medium: same-severity neighbours | 0.61 / 0.50 | 0.18 / 0.26 | 0.59 / 0.44 | 0.58 / 0.44 |
| Mix high / medium / low | 16 / 23 / 61% | 16 / 25 / 59% | 16 / 24 / 59% | 15 / 23 / 62% |
| Burned area, km2 a year | - | 402 | 394 | 369 |
| Burn rate 1-5 / 6-10 years after a fire, relative to the FSim pattern | 0.23 / 0.85 | 1.3 / 1.0 | 0.26 / 1.18 | 0.46 / 0.99 |
| High severity on land burned within 10 years | 4% | 16% | 8% | 4% |
| High severity 11-20 / 21-39 years after a fire | 10 / 23% | 16 / 16% | 15 / 28% | 11 / 32% |
| High severity: forest / grassland / shrubland | 18 / 3 / 5% | 16 / 16 / 16% | 18 / 7 / 11% | 17 / 4 / 9% |
| High severity: pinyon-juniper / lodgepole / fir | 32 / 5 / 11% | 16 / 15 / 16% | 38 / 3 / 8% | 35 / 2 / 6% |
| High severity: Douglas-fir / mixed conifer / ponderosa | 25 / 20 / 20% | 16 / 16 / 16% | 23 / 19 / 18% | 23 / 17 / 18% |

Reburn severity matches the record in ST-Sim (4%), unlike offline (14%): where the patch surface and the time-since-fire rows
disagree, ST-Sim burns the cell less rather than at another severity, so the recently burned cells that do burn are low. The cost is
burned area, 8% low (the cell-by-cell compensation again 0.92 of what spread delivers), and the reburn rule's 0-5 row acting at about
1.7 times its value (0.46 against 0.23). For stage 9: a spread factor of about 0.92 in the compensation, the 0-5 row near 0.13, the
high split target up about 10% (14.5% against 16%).

## Working files

`work/` holds the session's working copies (the scripts as run, run from that folder: they read `fit-dyn.rds`, `fuels-data.rds`,
`stats-base.rds`, `terrain-p27.tif`, `fsim-targets.rds`, `stsim-dyn/Fire-YearsSince_2023.tif`, and the multiplier / reburn row CSVs).
The static maps (about 322 MB a set) are not kept here: each setup's copies are in the library (Scenario-57, 62, 65, 68, 71 data).
Setup scripts write absolute paths to the old scratchpad; point them at `work/` before rerunning.

## Built into stage 9: first test (2026-11-30)

`src/fire-severity.R`, called by stage 9 (Fire page: Severity Patches, Reburn Rule; method 2 with the fire years from the Projection
Climate result). P27: setup input 74 (a copy of 11 with both on) / setup result 76 (stage 9 10.7 min, stage 10 42 min) / projection 77
/ result 78 (38 min). Log: ordered logit on 101,881 burned cells of 38 years (the historical run's yearly maps for class and age);
split targets high 0.137, medium 0.232 (tuned on the record's fires, high x 1.10); reburn 0.165 / 1.081 / 1.271.

| | Record | Original (46) | FSim design (73) | Stage 9 (78) |
|---|---|---|---|---|
| High / medium: same-severity neighbours | 0.61 / 0.50 | 0.18 / 0.26 | 0.58 / 0.44 | 0.55 / 0.37 |
| Mix high / medium / low | 16 / 23 / 61% | 16 / 25 / 59% | 15 / 23 / 62% | 13 / 18 / 69% |
| Burned area, km2 a year | - | 402 | 369 | 389 |
| Burn rate 1-5 / 6-10 years after a fire, relative to the FSim pattern | 0.23 / 0.85 | 1.3 / 1.0 | 0.46 / 0.99 | 0.31 / 0.90 |
| High severity on land burned within 10 years | 4% | 16% | 4% | 3% |
| High severity: forest / grassland / shrubland | 18 / 3 / 5% | 16 / 16 / 16% | 17 / 4 / 9% | 15 / 3 / 7% |
| High severity: pinyon-juniper / lodgepole / fir | 32 / 5 / 11% | 16 / 15 / 16% | 35 / 2 / 6% | 36 / 2 / 6% |

Burned area (-3%) and the reburn rates now near the record. The mix is too low on high and medium: the targets were tuned on the
record's fires, 84% of them on land not burned since 1986, while 58% of the projection's burned area burned within the record or the
run (the time-since-fire rows push those to low). Fix: tune the targets with the record's cells reweighted to the projection's
time-since-fire mix (from the cell-by-cell simulation), and drop the x 1.10.

### Second test: reweighting the record didn't work (result 81)

Setup result 79, projection 80, result 81. The record's cells were reweighted to the projection's expected time-since-fire mix from the
cell-by-cell simulation (13 / 18 / 16 / 53% for 0-10 / 11-20 / 21-39 / none). The targets fell to high 0.114, medium 0.246, and the
mix fell to 11 / 19 / 70%. Burned area 389 km2 a year; reburn 0.27 / 1.20; high same-severity neighbours 0.53.

Why, from an offline rebuild of the setup's inputs (record from run 38, pattern map from setup 79):
* The simulation underestimated recent reburning. The projection burned 23.7 / 19.8 / 12.6 / 43.8%. The pattern map sums to 240 km2 a
  year (the record), but the projection burns about 389, and spreading fires reburn more than independent cells. At 2x the pattern
  map the simulation gives 22 / 21 / 13 / 44%. Overweighting 21-39 (time-since-fire weight on high 2.25) pulled the high target down.
* The record's fires burned more forest (87.5%) than the projection does (76%). The 2023 landscape weighted by the pattern map is 69%
  forest, 18% shrub, 5% grass, so the cover shift comes from today's vegetation, which tuning on the record's fires can't see.

### Pass 3: targets tuned on the projection's own expected burned cells

`sev_targets` now solves the targets so that the expected mix on the projection's cells is the record's: severity j of cell c in
time-since-fire class k goes as B[c, k] x sbar_j x w_j(c) x m_kj. B is each cell's expected burned area by class from the cell-by-cell
simulation with the pattern map x `SEVP$area` = 2, over 4 patch surfaces and 3 passes. Offline, this predictor gives result 78's
targets 13.7 / 16.0% (realized 12.9 / 17.9) and 81's 11.7 / 17.1% (realized 11.1 / 19.3). Solved targets for P27: high 0.164,
medium 0.314. Setup 74 rerun, then the projection "... (stage 9, pass 3)".

Result (setup result 82, stage 9 + 10 49 min; projection 83, result 84 in 31 min; targets 0.164 / 0.314, reburn scale 1.287):

| | Record | Original (46) | Stage 9 (78) | Stage 9 (81) | Stage 9 pass 3 (84) |
|---|---|---|---|---|---|
| Mix high / medium / low | 16 / 23 / 61% | 16 / 25 / 59% | 13 / 18 / 69% | 11 / 19 / 70% | 15 / 24 / 60% |
| High / medium: same-severity neighbours | 0.61 / 0.50 | 0.18 / 0.26 | 0.55 / 0.37 | 0.53 / 0.40 | 0.58 / 0.44 |
| High-severity patch size (area-weighted mean, ha) | 1,740 | 36 | 635 | 518 | 747 |
| Burned area, km2 a year | - | 402 | 389 | 389 | 386 |
| Burn rate 1-5 / 6-10 years after a fire, relative to the pattern | 0.23 / 0.85 | 1.3 / 1.0 | 0.31 / 0.90 | 0.27 / 1.20 | 0.25 / 0.82 |
| High severity by years since fire: 0-10 / 11-20 / 21-39 / none | 4 / 10 / 23 / 17% | 16% each | 3 / 10 / 30 / 15% | 3 / 8 / 29 / 12% | 3 / 12 / 32 / 17% |
| High severity: forest / grassland / shrubland | 18 / 3 / 5% | 16 / 16 / 16% | 15 / 3 / 7% | 13 / 3 / 5% | 18 / 4 / 9% |
| High severity: pinyon-juniper / lodgepole / fir | 32 / 5 / 11% | 16 / 15 / 16% | 36 / 2 / 6% | 30 / 2 / 6% | 39 / 3 / 8% |

The mix, patches, burned area (-4% against the original run) and reburn rates are now near the record. Left over: land 21-39 years
since fire burns hotter than the record (32% high against 23%; the time-since-fire rows at 3x the fitted effect), pinyon-juniper a bit
high, lodgepole and fir low, and shrubland high severity 9% against 5%. Patches are smaller than the record's (747 against 1,740 ha).

## Method 1 (historical rates, slope selectivity) and the fast test path (2026-11-30)

Stage 9 now allows severity patches and the reburn rule under method 1 (fire years from the climate result). The pattern map is the
pyrome's burned fraction x slope selectivity. The reburn shape is measured from the record against that map (`sev_reburn_rates`):
1-5 / 6-10 / 11+ years 0.29 / 1.14 / 1.04 against a flat map, so the shape is 0.15 / 1 / 1 (the 1-5 row x `SEVP$reburn_adj` 0.565, as
for FSim). Without FSim, fire returns to the same fire-prone places, so land burned 6-10 years earlier burns above average.

Fast test path, `fast-fire-test.R`: stage 9 alone (10 min), its fire rows swapped into a copy of a full setup result (stage 10
recycled), and a 10-year projection with all iterations (14 min). A 10-year test must be judged against the first 10 years of a full
run, not the record's mix: the targets are tuned for 27 years, and early years have less recently burned land. Result 84 (method 2,
pass 3) over 2024-2033: 17.1 / 27.5 / 55.4%, 387 km2 a year.

Method 1 fast test: stage 9 result 91, setup copy 93, projection 94, result 96 (2024-2033, 5 iterations). Targets 0.141 / 0.281,
reburn rows 0.177 / 1.167 / 1.167.

| 2024-2033 | Record (1986-2023) | Original (46) | Method 2 (84) | Method 1 (96) |
|---|---|---|---|---|
| Mix high / medium / low | 16 / 23 / 61% | 16 / 25 / 59% | 17 / 28 / 55% | 19 / 31 / 51% |
| Burned area, km2 a year | - | 406 | 387 | 386 |
| High / medium same-severity neighbours (96: 10 years; others 27) | 0.61 / 0.50 | 0.18 / 0.26 | 0.58 / 0.44 | 0.60 / 0.50 |
| High-severity patch size, ha (same) | 1,740 | 36 | 747 | 1,228 |
| Burn rate 1-5 / 6-10 years after a fire, against method 1's map | 0.26 / 1.12 | | | 0.26 / 0.67 |

Patches are the closest to the record yet (method 1 sizes fires from the perimeter record). The mix runs about 1.5 points high and 3.5
points medium above method 2 in the same window, and land burned 6-10 years earlier burns well below the record's rate (0.67 against
1.12). Both point to the tuning's reburn assumptions, calibrated for FSim: `SEVP$area` (2) and the 6-10 row.

## Scaled back: patches by vegetation type and no high severity soon after high severity (2026-11-30)

User decision: no calibration runs. Dropped the years-since-fire severity weights, the target tuning, the general reburn rule and every
setting fitted to test runs (`area`, `tg_adj1`, `reburn_adj`, `spread`, the reburn shape). What is left:
* Severity patches: the patch surface (terrain + 0.7 x class and age at 2023 + random field) split within each vegetation type (the
  fit's types, 20 in P27) at that type's record mix, weighted by the pattern map, the split points solved so the soft edge keeps the
  mix (the soft edge alone put high 1.5 points up). Small types and classes the record lacks are split together at the overall mix.
* No high severity within N years of a high-severity fire (Fire page, default 5): the high member's types as their own
  time-since-transition group, a 0 multiplier at 0-N years. In the record no high severity burned within 5 years of high (0 of 68
  cells); at 6-10 years about two-thirds of the usual rate.

Fast tests (stage 9 alone + 10 years, all 5 iterations), 2024-2033. One split for the whole landscape: method 2 result 103, method 1
result 108. Split by type: method 2 result 113, method 1 result 118.

| 2024-2033 | Record | Original (46) | One split, m2 (103) | One split, m1 (108) | By type, m2 (113) | By type, m1 (118) |
|---|---|---|---|---|---|---|
| Mix high / medium / low | 16 / 23 / 61% | 16 / 25 / 59% | 15 / 27 / 58% | 20 / 30 / 50% | 14 / 27 / 58% | 16 / 27 / 57% |
| Burned area, km2 a year | - | 406 | 399 | 397 | 402 | 397 |
| High within 5 years of high (cells burned in the window) | 0 of 68 | 1,715 of 10,739 | 0 of 9,072 | 0 of 5,921 | 0 of 8,721 | 1 of 6,108 |
| High: same-severity neighbours / patch size (it 1) | 0.61 / 1,740 ha | 0.16 / 31 ha | 0.52 / 416 | 0.61 / 819 | 0.58 / 733 | 0.60 / 860 |
| High: forest / grassland / shrubland | 18 / 3 / 5% | 16 / 16 / 16% | | 22 / 6 / 10% | 18 / 3 / 6% | 19 / 3 / 6% |
| High: mixed conifer / Douglas-fir / pinyon-juniper | 20 / 25 / 32% | 16 / 16 / 16% | | 27 / 35 / 41% | 20 / 26 / 31% | 22 / 28 / 32% |
| High: fir-spruce / lodgepole / oak | 11 / 5 / 17% | 16 / 15 / 16% | | 11 / 3 / 26% | 13 / 6 / 16% | 13 / 8 / 16% |

Split by type puts both methods' high share and every main type's high share on the record's, without calibration. Medium runs about
2 points above the original run in both (27% against 25%; the climate draws already put the original 2 points above the record).
Maps: figures/simplified-method2 (103), figures/simplified-method1 (108).
