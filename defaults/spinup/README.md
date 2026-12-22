# Spin-up defaults

`return-interval.csv`: historical disturbance return interval (years) per ecodivision x forest state class, from the LANDFIRE mean
fire return interval (LC16_FRI_200, most common value over the class's area) computed by the earlier FIA-update workflow
(`Data/LUCAS Carbon Budget Model/Spinup FIA Update.csv`, 67 cells). Cells not listed take the median of their state
class, then the median of all cells. Provisional: stage 5 recomputes every cell from the LANDFIRE map and the stage 5 forest type map.
Spin-up disturbances: historical = Fire: High Severity; most recent = a fitted mix of high-severity fire and clearcut (stage 3b).
Carbon Assumptions: Spin-up (2026-10-28) overrides the interval per forest type (optionally per ecodivision) and can end a share of
the historical cycles by clearcut; this file stays the fallback when stage 5 has not run.

`soil-targets.csv`: mean gNATSGO soil organic carbon (Mg C/ha; `gssurgo_soc_0_999.tif` x 0.01, zeros = unmapped) per ecodivision x
forest state class, over the 1 km cells of the CONUS 1km model's forest type map (`ForestTypeGroupFilled.tif`); 173 cells, median 82,
up to 1,099 on organic soils. Stage 3b fits each cell's soil decay so the belowground pools, averaged over the disturbance cycle, match
it; cells not listed take their forest type's median soil multiplier. FIA soil carbon is not used (user 2026-10-20: not reliable).
Provisional: stage 5 recomputes the targets from its own forest type map at the model's resolution.

`fire-snag-share.csv`: empty since 2.7.0. It held, per forest type, the share of live aboveground wood high-severity fire leaves as
snags, fitted to FIA standing dead carbon 0-20 years after fire, with the rest burned; that burned 50% to 67% of the stems. Followed tree
by tree (dev/fia/26-fire-budget.R, 27-fire-flow-fit.R) fire leaves 92% of stem carbon standing and burns about 2%, which the event
table's rows now hold for every type. A share entered in Carbon Assumptions: Fire Snag Share still writes state-class rows
(src/dom.R fire_snag_rows): what is neither standing nor burned goes to down wood.
With the measured decay calibration the spin-up's last disturbance is high-severity fire (no fitted clearcut share).

Clearcut rows of the event table (`defaults/stockflow/event-pathways.csv`, and the FIA measured dead wood preset of Disturbance Flows):
the 29% of litter and of the aboveground slow pool (duff) emitted, and the 13% of branches and foliage left as slash, were fitted on
2026-10-27 to FIA plots measured before and after a stand-replacing cut (California, Mediterranean Mountains, 11 pairs;
dev/fia/08-event-shares.R, 09-fit-events.R): the forest floor after the cut was 71% of the forest floor before, and slash was 4% of
the live aboveground wood. The 29% is assigned to site preparation (piling and burning); FIA does not record what became of it.
