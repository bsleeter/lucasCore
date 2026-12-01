# lucasCore to-do

The to-do list itself is the Claude Doc "lucasCore to-do list" (https://claude.ai/artifact/7i4dmkUsbi7fmc3rhgxwSa): its numbers,
status and short notes. This file holds the longer design notes of some of its items, under the same numbers. (It was started
on 2026-11-27 in the belief that the doc was lost; its sections were renumbered to the doc's on 2026-12-01.)

## 13. Dependencies of ST-Sim runs: a check, then perhaps a picker (2026-11-27)

**The problem.** A historical run or projection runs ST-Sim alone, and its inputs come only from its dependencies, dragged onto the
scenario in Studio in a set order (Studio puts each new one at the top, so they go in reverse). Nothing checks the order or the set,
and one mistake fails silently: a Projection Climate scenario on a setup whose Fire page hands the fire years to it, but without that
setup as a dependency, writes no fire years and does not stop (found in Pyrome 27, 2026-11-27; the guide now says so, 59ab6ee).

**Step 1: a check stage before ST-Sim (do first).** An optional lucasCore stage in the run's pipeline ahead of ST-Sim. It reads the
scenario's dependencies, identifies each (Build result, Projection Setup result, Projection Climate result; one result may be both a
setup and a climate result), and stops with a plain message naming the fix when the set or order is wrong, then logs what ST-Sim
will get from where:
- Historical run: one Build result.
- Projection: Projection Setup result, then the Projection Climate result if there is a climate future, then the Build result.
- Projection Climate (stage 11) and the projection: when the setup hands mortality or fire to the climate result, the climate result
  must hold those External Variables rows.
- The results must belong together: the setup and the climate result made on that Build, the setup from a historical run of it.
Drag and drop stays as it is; a pipeline of ST-Sim alone runs as today.

**Step 2: a dependency picker (later, maybe).** A page with one drop-down per required input (for a projection: Build result,
Projection Setup result, Projection Climate result), listing the library's results of each kind. A stage cannot change the
dependencies of the run it is part of (SyncroSim reads them at the start), and copying the inputs into the run instead would duplicate
the Build's sheets and maps in every run. So the picker would be in the C# UI (lucasCoreUI.dll), setting the dependencies in order
before the run. Not yet checked: whether SyncroSim's UI API lets a package set a scenario's dependencies.

## 14. Severity patches within fire events (2026-11-30; released in 2.3.0, a simpler design than the one below)

**The problem.** A projected fire's severity is drawn cell by cell from the year's mix, so high, medium and low are speckled across
the event (high-severity same-severity neighbours 0.18 against the record's 0.61), and the same 16% high falls on every cover type.
Prototype and tests in Pyrome 27: `dev/fire-severity-patches/README.md` (results 56, 59, 64, 67, 70; the FSim design 73).

**How ST-Sim constrains it.** A cell's burn probability is the sum over the severity types of probability x proportion x
multipliers, so any weight on a severity type also moves fire. Weights that sum to 1 at the long-run mix (w_k = P_k / sbar_k) leave
burned area unchanged; a weight strong enough to override the patch surface does not.

**Design for FSim runs (burn probability, decided 2026-11-30).** FSim already sets where fire burns, so only:
- A static patch surface per severity type, iteration and year: terrain predictor + 0.7 x vegetation effects at the setup's last
  year (state class, age) + random field (broad 9.6 km, fine 1.8 km, noise), split at quantiles weighted by the FSim pattern with a
  soft edge (0.2 sd); split targets tuned so the mix holds (no per-type correction, so burned area holds).
- One multiplier type on the severity types by time since fire (Fire time-since-transition group, initial map from the record).
- A reburn rule: a Fire-group multiplier by time since fire, 0.23 at 0-5 years, 0.85 at 6-10 (the record against FSim), times a
  compensation from a cell-by-cell simulation of expected burned area.
Accepted: reburned land keeps too much high severity (about 14% against 4%; partly how severity is mapped), vegetation is frozen
at the setup year.

**Design for the historical method (later).** The full dynamic model (state class, age, time since fire as multipliers), with its
burned-area compensation.

**To build into stage 9.**
- Fit in stage 9 per study area: ordinal severity model from the record's maps, terrain from the DEM, state class, age, time since
  fire; a fallback (pooled coefficients or terrain only) when the record is thin.
- Fire Options settings: severity patches on/off (advanced: patch scale, edge, strengths); the reburn rule on/off.
- Definitions: multiplier types "Fire Severity: Time Since Fire", "Fire: Reburn" (and the others for the historical design) via
  `fire_definitions` / `tools/add-definitions.R`.
- Reruns: stage 9's cleanup (`keep9`) keeps the Fire TST group, its initial map, and the severity and reburn rows, or rewrites them.
- Fire years drawn by the setup (share maps per unit and year): the patches need their own approach there.
- Fuel treatments stack with the severity rows (untyped slot vs typed); check the area compensation with treatments.
- Size: 405 maps, about 322 MB per setup; try one set shared across iterations (about 65 MB).
- Tests, a second pyrome (shrub or grass dominated), the User Guide.

## 2. Water, wetland and barren change in projections (2026-11-30)

**The problem.** Stage 6 maps change among water, emergent wetland and barren from DSWE and the annual NLCD (src/water-change.R),
but a projection does not continue it: stage 6 writes an Off map after the historical end, and Projection Transitions has no rows for
the Wetland Change groups (to Water, to Estuarine / Palustrine Emergent, to Barren). Cells keep the class they had at the start; only
the carbon of cells that already changed goes on (flooded stems at 1% a year, barren litter). Resampling the historical years as other
Probability groups would replay one year's flooding and use the ranked whole-cell picks, not the 30 m area, so it needs its own design.

**Coastal: a framework from Osland et al. 2024** (Rising seas could cross thresholds for initiating coastal wetland drowning within
decades across much of the United States, Commun. Earth Environ. 5:372, https://doi.org/10.1038/s43247-024-01537-x; data release
https://doi.org/10.5066/P1C8TW3D):
- Relative sea-level rise by decade from Sweet et al. 2022 (NOAA Tech. Rep. NOS 01), 1-degree grid, Intermediate-Low / Intermediate /
  Intermediate-High (0.5 / 1.0 / 1.5 m global mean by 2100 over 2000; includes vertical land motion such as subsidence). The paper
  notes IPCC AR6 gives 0.56 m (SSP2-4.5) and 0.77 m (SSP5-8.5) by 2100, which ties a scenario to our climate futures.
- Drowning starts when the decadal rate reaches a threshold (4, 7 or 10 mm/yr, bracketing published values) and the next decade's
  rate does too; the onset is the end of the first such decade.
- Applies to estuarine vegetated wetland (C-CAP estuarine emergent, scrub-shrub, forested); tidal freshwater wetland is just as
  exposed but no national map identifies it.
- Onset is not loss: wetlands drown over decades after the threshold, at a pace set by elevation capital, tidal range, sediment and
  the rate itself. The paper gives no loss rate; Louisiana lost 4833 km2 1932-2016 (Couvillion et al. 2017), and 87% of 253
  Louisiana elevation stations fell behind over 13 years above 10 mm/yr.
For lucasCore: a sea-level scenario on the Projection Climate page; each estuarine unit's onset decade from the grid and a threshold
setting; before onset, the unit's historical rates (the 30 m record); after onset, a loss rate of estuarine emergent wetland to water
(from the literature or the record where drowning is under way), placed on estuarine cells by elevation and next to water (stage 5's
wetland type already gates estuarine against palustrine). Later: wetland migration inland onto low upland.

**Inland: lakes, reservoirs, palustrine marsh.** No sea level; the 30 m record gives each unit's rates of to water, water to barren and
back. Options: the historical rates by unit, or rates that follow the climate future (dry years draw reservoirs down to barren, wet
years refill them), from the record's change against PRISM in the historical years and LOCA2 after; placement on the cells that
changed in the record (shorelines, reservoir beds), not across whole forest cells.

**To build.** Projection Transitions rows (or a page of their own) for the Wetland Change groups; stage 9 rates and maps; the
Projection Climate inputs (sea-level scenario); the carbon is already handled (Wetland Change Carbon). Test on a coastal study area
(Gulf or mid-Atlantic) and on P27 (inland only).
