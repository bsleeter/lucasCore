# Changelog

Changes to lucasCore by version. Version numbers follow [Semantic Versioning](https://semver.org/).

## Unreleased

## 2.7.2 - 2026-12-24

### Changed

- Data Download takes a national file that is already in its place at the top of the data home, for every dataset kept as one file, not only the Cropland Data Layer. It checks that the file reads and spans the conterminous United States, records it as a national copy supplied by hand, and fetches nothing. Before, a file copied into place was asked for again, and the download failed when the source refused the request, as the Forest Service Research Data Archive now does for FSim burn probability and forest ownership.

### Fixed

- A Build on a coarse grid reads its own region folder in the Data Sources Home. The grid is snapped outward to its cell size, so at 1,000 m it reached up to a cell past the box its Data Download recorded (471 m for El Dorado County); the choice among region folders allowed 1 m, turned the region down, and read another region's copy or stopped. The choice now takes one cell off the grid's box, as each stage's coverage check already did. Before the grid exists, in the first stage, the choice was made from the bare outline of the study area units, which could fit inside a smaller region that the grid does not; it is now widened by the fill distance the first stage adds (29 km for States and Counties).
- The USFS forest type group map is read with its fill value (65535) as no data. The tiles carry no no-data flag, so where a study area reached the edge of a tile the fill value stopped the Build at the crosswalk check in the initial conditions stage, and in the mosaic of two tiles it hid the pixels of the second. A Build that reads this map (as the forest type map, or to fill the gaps of LANDFIRE EVT) across a tile edge now takes forest types from both tiles, which can change the forest type of cells near that edge.

## 2.7.1 - 2026-12-22

### Changed

- The growth response called "Miami NPP" is now "NCEAS NPP" on the Climate Options and Ensemble pages, in the logs and in the User Guide, and is credited to Del Grosso and others (2008), whose tree and non-tree equations it has always used. It is not the Miami model of Lieth (1975), which the code comments named. No result changes. Libraries store the choice as a number, so they need no update; an ensemble member already named "Growth by Miami NPP" keeps its name, and a setting file that gives the choice by its old name still reads.

### Fixed

- The dead organic matter reporting groups hold the pools their names say. "DOM: Belowground" held the four aboveground pools (leaf litter, branch litter, down stems, humus) and "DOM: Aboveground" only the snags; the four are now in "DOM: Aboveground". Deep soil and peat, counted in "DOM: Soil" and "Total Ecosystem", were missing from "DOM: Total" and "DOM: Belowground" and are now in both, so above and below ground add up to "DOM: Total", and biomass and "DOM: Total" add up to "Total Ecosystem". No pool or flow changes: only the group totals of a run, from a library's next Build. "DOM: Total" rises where there is deep soil or peat carbon.
- Four flow groups that never had members are no longer listed: "Annual Net Emissions (CO2e)", "Annual Net Removals (CO2e)", "Annual Net CO2 Emissions (CO2e)" and "Annual Net CO2 Removals (CO2e)". Nothing read them. "Net Biome Productivity (CO2e)" reports the net of all gases. A library made before this keeps the empty names.

## 2.7.0 - 2026-12-22

### Added

- **A data release chooses how much of its runs it holds: the What to Include page.** A run of 11 iterations wrote 8 GB of tables, and the
  backup of a library with three such runs was 80 GB, more than ScienceBase takes in one file. The new page of a Data Release scenario
  chooses, with the smaller choice as the default:
  - **Tables** as a summary across the iterations (`stocks-summary.csv` and the like: mean, minimum, maximum and two percentiles, 10th and
    90th unless changed, an iteration with no row counting as zero), as every iteration, or both; and which strata they keep (a stratum
    left out holds `All` and its rows are added together, as does one the run itself was saved without).
  - **Maps**: the average carbon stock and flow maps or not; state class, age, transition and single-iteration stock maps for no iteration,
    the iterations listed (iteration 1 unless changed) or every iteration; and groups whose maps hold nothing but zeros are left out.
  - **Library backup**: the model ready to run (a copy of the library without the results of the runs, their figures and wood products:
    2 GB for Pyrome 26), the whole library, or none.
  Each run's record, the parent record and the README say what was chosen. New sheet `DataReleaseContent`, which SyncroSim adds to a
  library by itself (`ui/DataReleaseContentView.cs`, `src/release.R`, `src/17-data-release.R`, `defaults/metadata/data-dictionary.csv`;
  `tests/unit-release.R`).
- **A data release holds what the package has learned to write since the stage was made.** Stage 17 (and
  `tools/data-release.R`) now also write:
  - for a projection, the Projection Setup and Projection Climate results it ran on: each of their stages is a process step
    of the run's record, each dataset they read a cited source, and their checks and datasets are in the run's folder as
    `run-validation.csv` and `run-data-sources-used.csv`;
  - harvested wood products, where the Wood Products stage followed the run: `wood-products.csv`,
    `wood-products-end-use.csv` and `wood-products-spin-up.csv` in the run's tables, its figures with the run's, and the
    stage as a process step;
  - carbon against the carrying capacity: `carbon-against-capacity.csv` in the run's tables (from its Run Figures result),
    and in the model folder the Build's `carbon-capacity.csv`, `carbon-capacity-by-type.csv` and a zip of its five capacity
    maps;
  - the comparison's wood products columns in `compare-carbon.csv`, and `compare-capacity.csv` and `compare-cost.csv`
    where the comparison has them;
  - the stock maps of each iteration that a run keeps since 2.6.0, all the stock groups of a run in one zip (`stock-<run>.zip`),
    beside the mean maps.

  Each new table and map is in the data dictionary and is an entity of its record. A table or map the library does not
  hold is left out. Each folder of a release now counts as a ScienceBase item of its own for the 100-file rule, so a
  run's tables, maps and figures are three.
  No sheet changes (`src/release.R`, `defaults/metadata/data-dictionary.csv`; `tests/unit-release.R`).
- **Run Figures maps the spread of carbon over the iterations.** A run on a Build keeps the stock maps of every iteration
  (2.6.0), so the spread the charts draw around a total can now be mapped cell by cell. The new figure *Spread of carbon over
  the iterations*, after the carbon maps, shows for the run's last year (a) how much each cell's total ecosystem carbon
  differs over the iterations (the highest iteration less the lowest, or the 95th less the 5th percentile of 20 iterations
  or more, as in the charts), (b) the same as a share of the cell's mean, and (c, d) the same for live carbon. The spread
  comes from chance (where fire, harvest and the other transitions fall) and, in a run on a Build with draws, from each
  iteration's own growth and carbon values. The figure is left out for a run that kept no stock maps of each iteration
  (`src/run-figures.R`, `it_stock_files`; `tests/unit-run-figure-spread.R`).

- **A Quick Start guide.** `docs/guide/quick-start.md` (and `quick-start.html`, made from it by
  `docs/guide/build-quick-start.R`) builds a model with the defaults in nine steps led by pictures: install the package, make
  the library, download the data, Build, the historical run, Run Figures, Projection Setup, Projection Climate and a
  projection. Each step lists what to set and what the defaults cover, and links to its User Guide section for the rest. Two
  diagrams show the path and the order of dependencies. The README links to it, and so does the navigation bar of the User
  Guide and blueprint web pages (`nav` in `docs/blueprint/style.R`).
- **The data blueprint shows the strata polygons.** The eight datasets behind the Stratum Sources presets (states, counties,
  watersheds, ecoregions, pyromes, PAD-US owner and GAP status, PAD-US management units, tribal lands) are drawn as their own
  group, wired to the stages that read them: stage 1 for strata and the study area, stage 9 for pyromes and GAP status, stage
  10 for the outline of the study area and fitting region. `docs/blueprint/build-data.R` checks them against
  `defaults/library/data-sources.csv` and `defaults/strata/presets.csv`. The marsh migration entry now names marsh moving
  inland, and the page is rebuilt at 2.6.0.
- **The package blueprint is redrawn for 2.6.0.** It showed a Stock-Flow Definitions scenario and a Carbon Assumptions
  scenario as dependencies of the Build, Build Figures in the Build pipeline, and the old dependency order of a projection.
  Stage 0 is now in the Build, Carbon Assumptions are pages of the Build, Build Figures sits with the other scenarios on
  results, and the runs give their dependencies in the order of the User Guide. The report rows place every sheet a stage
  writes (the ensemble draws, management, sea level, mortality and fire years among them), and `docs/blueprint/build.R` now
  stops on one they miss. The national data list gains the strata polygons, sea level, tree canopy and DSWE, and the stage
  descriptions of the page cover the 2.2 to 2.6 options.
- **The User Guide text is brought up to 2.6.0.** Every chapter was checked against the package: versions and the install,
  page names and where pages sit (Land Use Change, Post-Disturbance Recovery, Projection Results, Figures and Analysis),
  the definition and row counts, the national data list, the outputs a run inherits from the Build, and the lists of Build,
  Run and Compare figures. New: a section on the Natural Change page (3.3.6), the cards of Land Use Change (6.3), the
  missing sheets of Appendix A, and a link to the Quick Start. The pictures are unchanged: most still show lucasCore 1.x
  pages and are to be retaken.

### Fixed
- **High-severity fire no longer burns the stems it kills.** In stands of 11 years and over the fire sent 35% of stem carbon and 70% of
  branch carbon to the atmosphere, and 50% to 67% of stems in the four Sierra Nevada forest types, where the burned share was whatever
  a fitted snag share left over. In the Sierra Nevada example the 22 largest fires of 2015 to 2023 emitted 2.4 times the state's estimate.
  Followed tree by tree in FIA plots burned between two visits (1,655 conditions in the 11 western states, `dev/fia/26-fire-budget.R`,
  `27-fire-flow-fit.R`), 97% of the live carbon is killed, 92% of the killed carbon is still standing at the fire and the standing dead
  hold 98% of their carbon in the fire year, as field studies of combustion found (1% to 3% of live wood). The default rows are now:
  stems 92% to snags, 6% to down logs, 2% burned; branches and bark 84% to snags, 10% to fine woody debris, 6% burned
  (`defaults/stockflow/event-pathways.csv` and the FIA measured dead wood preset of Disturbance Flows). The four per-type fire snag
  shares are withdrawn (Fire Snag Share ships empty); a share entered there now sends what is neither left standing nor burned to down
  wood, not to the atmosphere. Stands younger than 11 years, the live-pool rows of medium- and low-severity fire and the CBM defaults
  preset are unchanged.
  **Every Build's carbon flows, decay calibration and starting stocks change**: run a Build again from the carbon flows stage on. A
  library whose Carbon Assumptions were filled before this keeps its old rows until Disturbance Flows and Fire Snag Share are filled
  again from the Carbon Method page.
- **A fire no longer burns the dead wood and litter it has just made.** The rows that burn the dead pools in high-, medium- and
  low-severity fire carried the same flow type as the rows that kill the trees (`LULC: Emission Live`, order 11), and in a run they
  acted on each pool after the killed carbon had been added: a high-severity fire burned 68% of the branch snags and 12% of the stem
  snags it had made that year, and its fallen foliage with the litter. These rows now carry `LULC: Emission DOM` (order 10), which is
  applied first, so a fire burns each dead pool as it stood before the fire (483 rows of `defaults/stockflow/event-pathways.csv`;
  `src/dom.R` `sheet_to_events` writes the same for Disturbance Flows rows). The shares are unchanged. In run outputs fire's dead-pool
  emission moves from the LULC: Emission Live group to LULC: Emission DOM. The clearcut rows are left as they were.
- **Dead-pool burn shares in forest fire corrected against their source.** The shares are the combustion factors of Campbell and
  others (2007). Duff in medium- and low-severity fire held that paper's mineral soil values (8% and 4%) and now burns 50% (the
  paper's duff values are 51% and 54%; high severity stays at the 80% fitted to FIA). Fine woody debris used two different rows of
  the paper and burned more at low than at medium severity; it is now 79%, 73% and 67% at high, medium and low severity (was 79%,
  58%, 61%). Down logs were an assumption in the paper (24%, 8%, 4%) and are raised to 50%, 40% and 30%, the low end of what was
  measured in Sierra Nevada fires (56% to 84%). Litter and snags keep their shares. The CBM defaults preset keeps the LUCAS values.
- With the three fire changes above, the Sierra Nevada example's 22 largest fires of 2015 to 2023 emit 15.0 Tg C against the state's
  15.7 (they emitted 37.2), and fire and clearing emission for 1986 to 2023 falls from 87.9 to 43.9 Tg C; carbon in standing dead
  wood in 2023 rises from 52 to 67 Tg C (`dev/fia/35-sierra-fire-test.R`, `36-sierra-fire-compare.R`).
- **MTBS class 1 (unburned to low) is no longer burned.** The Build burned MTBS classes 1 and 2 as low-severity fire, which kills 20%
  of the trees. Two years after a fire the tree canopy of class 1 has changed as that of forest outside the fires has (8% of it lost
  against 6%), while class 2 has lost 28%, moderate 52% and high 67% (Sierra Nevada, fire years 2013, 2018, 2020 and 2021,
  `dev/fia/37-mtbs-class1-canopy.R`). Low severity is now class 2 alone (`defaults/transitions/sources.csv`). In the Sierra Nevada
  class 1 was 16% of the mapped burned area and 32% of the low-severity area. **Burned area, severity shares and everything a
  projection takes from the historical fire record change**: run a Build again from the historical transitions stage on. A surface
  fire under the canopy of class 1 is not counted. Fire method 3 still reads classes 1 and 2 of a lucasFireC2F run as low severity.
- **Salvage logging kills all of the roots, not half.** Its rows sent half of the coarse roots to fine woody debris and half of the
  fine roots to dead fine roots, and left the other halves alive, while it takes every stem, branch and leaf. The two missing rows
  of the CBM-CFS3 matrix its shares follow (salvage after insects) are added: coarse roots to dead coarse roots 0.5 and fine roots
  to litter 0.5, as in a clearcut (`defaults/stockflow/event-pathways.csv`). Salvage acts on disturbed classes, where live roots
  are small, so totals change little.
- **Sources corrected and recorded.** Three DOIs in the sage recovery source text (`defaults/stockflow/shrub-age.csv`: Nelson and
  others 2014 and Bates and others 2020 are in International Journal of Wildland Fire; Baker 2006 ends FAROSE). In
  `defaults/metadata/citations.csv` the Cropland Data Layer row gives the years the package reads (2014-2025) and the surface water row
  the first author's initials (Sarbanes, A.A.). A stale comment on the sage woody share in `tools/make_grass_shrub.R` now gives the
  curve the code uses. Recorded where they came from: the clearcut emission of 29% of litter and duff (`defaults/spinup/README.md`),
  the CO2 equivalents of methane and carbon monoxide (`src/wetland-params.R`) and the CBM-CFS3 tables (`defaults/cbm/README.md`).
- **The strata figure says when a unit is too small to draw.** The figure samples the model grid, so a unit of a few cells could be
  counted in the panel's subtitle and absent from its legend (Los Angeles County, 10 cells, in the Sierra Nevada example). The subtitle
  now reads, for example, "23 units; 1 too small to draw at this scale" (`src/figures.R`).
- Stage 16 (Model Record) and `tools/model-record.R` now write the record a release holds as `model/model.xml`: with the Build's carbon capacity
  tables and maps described, which only stage 17 added before (`src/release.R` `rl_model_capacity`, `src/metadata-record.R`). The two differ only in
  the metadata identifier, which a release keeps on its parent record.
- **A release of a large library no longer fails on its backup.** ScienceBase takes no file over 30 GB, and the backup of a library
  holding several runs is larger (80 GB for Pyrome 26), so the stage's own check failed after an hour's work. A backup over 25 GB is
  now cut into numbered parts (`.part01of04.ssimbak`), and `archive/how-to-rerun.txt` gives the command that joins them
  (`src/release.R`; `tests/unit-release.R`).
- **The Data Release and Compare Runs pages know a projection again.** They looked for a run's Projection Start on the run, and since
  2.6.0 it is in the Projection Setup result the run's scenario depends on, so every projection was labelled historical
  (`ui/StsimRuns.cs`).
- **The People page shows the address, city, state, postal code and phone columns.** SyncroSim hides a sheet's optional columns until
  they are asked for, so a point of contact was left without them; the People columns are no longer optional (`package.xml`).
- **A run with no maps in the years asked for no longer stops a release**, and the maps of one zip are written in a short working
  folder, so long transition group names stay inside Windows' path length (`src/release.R`).
- The Data Release result's page is named Data Release Summary, so the scenario's tree no longer has two pages called Data Release.

- **A data release compares simulated with recorded area only where there is a record.** The comparison in a historical
  run's record and in the reviewer's summary counted the Build's maps of where a cell may return to forest or shrubland,
  convert or reforest as recorded change, so it set, for one model, 987 km2 of simulated post-disturbance change against
  2,009,647 km2 "recorded". Those rows are now left out, and Wetland Change, which has no simulated group of its own name,
  is compared through the groups the record names (`src/release.R`, `rl_transition_compare`; `tests/unit-release.R`).
- **The model record's process steps leave out the stages' timing lines.** Each stage's lines on how long its sheet reads,
  saves and console calls took were written into the record as part of how the data were made (`src/metadata-record.R`,
  `md_parse_log`; `tests/unit-metadata-record.R`).
- **The Climate page gives the current dependency order.** Its note said projections depend on the Projection Setup, then the
  Projection Climate result, then the Build. It now gives the order every model uses: the Projection Climate scenario depends
  on the Build and, above it, the Projection Setup, and a projection lists the Projection Climate result on top. The CO2 note
  no longer cites a to-do number or a "No Climate" projection.
- **Run Figures captions no longer say a run writes no stock maps of each iteration.** The captions of *Carbon against the
  carrying capacity* and its map said the spread of the stock could not be mapped. They now point to the new figure, or say
  that this run kept no such maps when it was made on an earlier Build.

## 2.6.0 - 2026-12-09

### Added

- **A Build can list an ensemble of Builds for uncertainty in the starting conditions.** The new Build > Ensemble page (sheet
  `EnsembleMember`, `ui/EnsembleView.cs`) lists the ensemble's members: each member's name and the setting it changes from the
  Build, such as the stand age map, the forest type map, the tree canopy threshold or the carbon method. Each member is a card
  that lists every setting with what the Build has, so one setting can be changed with the rest in view. Add this set
  fills in the members of a named set, a group of members for one source of uncertainty (`defaults/ensemble/member-sets.csv`).
  The first set is Forest stand age and cover, twelve members on a Build with the package defaults: every pairing of the three
  forest type maps with the two stand age maps, with ages not matched to FIA plots (six, one of them the default with matching
  off); the NASA CMS age map with matching on; and one change at a time from the default to forest extent (Annual NLCD alone),
  the tree canopy threshold (20%), land cover resampling (Modal), site productivity (off) and stocking (off). The type by age
  members give the effect of each map and how the two act together; the single changes give each effect at the default only.
  The second set is Climate sensitivity, eight members. Seven show how large each climate effect is: growth responses off
  (forest, non-forest and emergent wetland), decomposition response off, both off, no climate effects (both off and no CO2
  fertilization), and CO2 off, low and high. An "off" member is not a credible alternative, so these are for attribution and
  not for pooling into one range with the others. The eighth, Growth by Miami NPP, has the Miami NPP model for forest,
  non-forest and emergent wetland growth together, in place of the tree-ring, RAP fit and temperature responses; forest and
  non-forest are read apart in the results, so they need no member each. The two sets together are 20 members, 21 Builds
  with the Build itself.
  More sets follow; the tool takes one with `--set="Forest stand age and cover"`. The settings a member may change are `defaults/ensemble/settings.csv` (twelve to start with), and
  each one's choices or range come from `package.xml`. `tools/new-ensemble.R` checks the whole list and then makes one Build
  scenario per member, a copy of the Build with only the member's settings changed, described on the scenario. It stops on a value
  outside a setting's range, a member that changes nothing, two members that are the same Build, and a setting that would not act
  (a canopy threshold while forest is Annual NLCD alone). `src/ensemble.R`, `tests/unit-ensemble.R`. To-do 1, first of six work
  packages; the member Builds are not yet pooled in any figure or table. Members run one after another (`--run`), not at the
  same time: on a Puget Lowlands copy SyncroSim could not make the job libraries for a multiprocessing run of Builds (a
  duplicate distribution type), and two console runs on one library lost each other's reads and writes. User Guide section
  3.11. The page and the tool were tried on a copy of the Puget Lowlands library.
- **Transitions can be switched off in a run, to see what land-use change, harvest, fire or mortality contribute.**
  `tools/new-historical.R` and `tools/new-projection.R` take `--off=<list>`: the shortcuts `landuse`, `harvest`, `management`,
  `fire`, `mortality` and `all` (`defaults/transitions/run-switches.csv`), or any transition group of the library by name, which
  takes the groups under it. The run gets a transition multiplier of 0, of the new type Switched Off, for those groups, beside
  the multipliers its dependencies supply; the Build, the Projection Setup, the pathways and the targets are not changed, so no
  Build is run again. Recovery after a disturbance stays on with every shortcut and with `all`. The run's name and description
  say what is off, and the tool reports a transition group the table gives no shortcut. With the Climate sensitivity members
  this gives the first-order drivers one at a time. Tried on a Kitsap test library: a three-year projection with
  `landuse,harvest,fire` off and a six-year historical run with `all` off had none of those transitions. No page: the switch is
  set when the tool makes the run. `src/run-switches.R`, `tests/unit-run-switches.R`. User Guide section 3.11.
- **Resampled FIA plots: one seeded draw for every fit of a Build.** Growth Curve Options has a new *FIA plot resampling
  seed* (1 to 1,000,000; blank = the plots as sampled, as before). With a seed, each FIA plot is counted zero, one or more
  times: a Poisson draw with mean 1 set by the seed and the plot's own number (state, unit, county, plot), so a plot gets the
  same count in every fit whatever other plots that fit reads. The growth curves, the carbon curves and shares, site
  productivity, the dead carbon calibration, measured dead wood and snag fall, and the stand ages matched to FIA plots all use
  the same counts (`src/resample.R`). The forest area check and the TreeMap plot lookups are not resampled. Curves are copied
  from another library only when its result was fitted with the same seed; otherwise the Build fits its own and the log says
  so, and `tools/reuse-curves.R` matches on the seed too. The seed is a setting an ensemble member can change (Ensemble page).
  A Build reruns Initial Conditions for a seed only when its stand ages are matched to FIA plots. User Guide sections 3.5 and
  3.11.
- **FIA draws in the run: each iteration of a run uses its own draw of the FIA plots.** Growth Curve Options has a new
  *FIA draws in the run* (1 to 100; blank = none), for a Build that copies its curves from a national growth library. With
  it, iteration k of a run uses draw k: that draw's growth curves from the source library, and decay rates, a spin-up and
  starting carbon maps made for it in the Build, so an iteration's starting carbon and its rates come from the same draw.
  The growth curve stage copies the draws' carbon curves (new sheet rows in *FIA Draws: Live-Tree Carbon Curves*), Carbon
  Flows calibrates decay once more for each draw and writes its net growth, growth split, turnover and decay as rows of
  that iteration, the spin-up writes *FIA Draws: Initial Stock Curves* (a new sheet), and Initial Stock Maps writes a
  full set of stock maps for each iteration. The Build's own curves, rates and maps stay the plots as sampled; an
  iteration past the last draw runs with them. The age map and the site productivity multipliers are the same in every
  iteration. It is also a member setting of an ensemble. User Guide section 3.5.
- **The Ensemble page shows the settings in groups, with the package default of each.** A member's settings are under
  eight headings: Forest Extent, Forest Type, Forest Stand Age, Site Productivity and Stocking, Carbon Assumptions, Growth
  Responses, Respiration Responses and Sampling Error (the FIA resample and the three draws in the run). Every field is
  filled in with the value the member will run with: the package default unless this Build or the member has another, and
  then it is in bold with the default named beside it; "as the Build" is gone. A number shows its range and default, and a
  blank that stands for a value (the 75th percentile, 100 percent, a Q10) now counts as that value, on the page and in
  `tools/new-ensemble.R`, so a member given the default changes nothing. A first card, This Build, holds the Build's own
  value of every setting, and a change there is written to the sheet of the page the setting belongs to, so one Build can
  be set up from this page alone; the other pages say more about each setting. The carbon method (FIA measured dead wood
  or CBM defaults) is the first of the Carbon Assumptions, and soil carbon left alone shows the source that goes with it.
  Three wetland settings join the Respiration Responses, so a member can change them: the Q10 of emergent wetland litter
  and soil (1.5), the Q10 of forested wetland soil (2.0) and the Q10 of wetland methane (2.57), all on the Wetland Methane
  page.
- **The CO2 response is a setting an ensemble member can change.** Climate Options has a new *CO2 fertilization* under
  Projection climate (None, Low, Central, High; left alone = each Projection Climate scenario chooses on its Climate page,
  as before), and the Ensemble page lists it among the Growth Responses. A Build that sets it is used by every Projection
  Climate scenario built on its result, in place of the choice on that scenario's page and with the chosen series'
  default betas (the page's CO2 betas table is left out when it is for another series); the Climate page says so in red
  and the stage 11 log names the series and where it came from. A member that changes only this runs no Build stage
  again: stage 7 now reads only the Climate Options columns it uses. New column `Co2Series` of Climate Options (update
  2.6).
- **The Ensemble page's This Build card follows a dependency.** A Build that takes a page from another scenario (the
  Carbon Method or Wetland Methane of a Carbon Assumptions scenario) showed the package defaults on the card, and a change
  there replaced the dependency's whole page with one value. The card now shows the values the Build runs with and names
  the scenario they come from; a change copies that scenario's page into the Build first, then makes the change, and says
  so. The other scenario is not changed.
- **Forested wetland soil has a Q10 setting of its own.** Wetland Methane has a new *Forested wetland soil Q10* (1 to 10;
  blank = 2.0, the value it has always had), and *Wetland Q10* is now *Emergent wetland Q10* and acts on emergent wetlands
  only. Before, a value in the wetland Q10 box also replaced the 2.0 of forested wetland soil, so one box meant two
  things; a scenario that set it now keeps 2.0 for forested wetland soil unless the new box is filled in. Each pool has
  one setting: upland and forested wetland litter and dead wood use the litter and dead wood Q10s of Climate Options,
  upland soil the soil Q10 there, forested wetland soil and emergent wetland litter and soil their own on Wetland Methane,
  and all wetland methane the methane Q10. New column `ForestedSoilQ10` of Wetland Options (update 2.6).
  The seed is now "FIA plots resampled for the whole Build (any number)", with a note
  saying the number only names the resample. `defaults/ensemble/settings.csv` has the new columns Group and Default.
- **Climate response draws in the run: each iteration of a run uses its own draw of the tree-ring coefficients.** Climate
  Options has a new *Climate response draws in the run* (1 to 100; blank = none), which acts when forest growth is Tree
  ring. An ecodivision's coefficients are the pooled mean of the fits at its tree-ring sites, so a draw takes those sites
  again with replacement, each site keeping its three coefficients together, and pools them the same way; the package
  holds 20 draws (`tools/make_tree_ring_coefficients.R --draws=N`, `defaults/climate/draws/tree-ring-coefficients.csv`).
  Their spread is the standard error of the coefficients: 5 to 15 percent of the precipitation response in most
  ecodivisions. Climate Multipliers and Projection Climate then write, beside each year's forest growth map, one map per
  draw as rows of that iteration, so iteration k of a projection keeps the coefficients its historical iteration had; the
  iteration after the last draw runs with the package's own. The maps take disk: one per forest growth flow group, year
  and draw. With FIA draws or non-forest draws in the run also set, the numbers must be the same. The Q10
  values have no draws, and an ecodivision with fewer than ten tree-ring sites takes the pooled national coefficients
  (Marine, with three sites, and Savanna, with none). The error of the national mean is not what is unknown there, so
  those draws take the spread found between the 17 ecodivisions that have coefficients of their own: each draw adds to
  the national value the departure of one of them, picked at random, from their mean (precipitation 0.32 +/- 0.16, not
  +/- 0.006). `src/climate.R` (`climate_draws_n`,
  `climate_draw_coefs`, `climate_draw_values`), `tests/unit-climate-draws.R`. User Guide section 3.4.
- **Climate response draws in the run cover the RAP fit too.** The same number makes iteration k use draw k of the RAP fit
  coefficients when non-forest growth is RAP fit, and the two stages write one non-forest growth map per draw and year as
  well. The years of one sample window are not independent, so a draw takes whole windows: the grass and shrub sample
  windows of each ecodivision drawn again with replacement, each with all its years, then fitted and scaled as the package
  fit is; the package holds 20 draws (`dev/nonforest/07-rap-climate-seasonal-fit.R --draws=N`,
  `tools/make_rap_climate_coefficients.R --draws=N`, `defaults/climate/draws/rap-climate-coefficients.csv`). The spread is
  narrow where an ecodivision has 100 or more windows and wide where it has few (Hot Continental 37, Subtropical 36, Warm
  Continental 61); an ecodivision on the national fit takes each draw's national fit, which is tight. A draw keeps the
  package's aridity range. The sample (`dev/nonforest/04-rap-climate-sample.csv`) was made again from the RAP window
  crops kept on disk and gives the package's fit exactly. `climate_draw_rap_values` in `src/climate.R`.
- **The Q10 base values are on the Climate Options page, and the soil can be given a temperature response.** A new group,
  Decomposition Q10, has three numbers (1 to 5; blank = the Dead Organic Matter Parameters table): litter and duff (the
  aboveground very fast and slow pools, 2.65 in the table), dead wood and roots (down wood, snags and root litter, 2.0)
  and soil (the belowground slow pool, 1: no response). Each replaces the Q10 of its pools in every ecodivision, in both
  places a Q10 acts: Carbon Flows sets a pool's decay rate at the ecodivision's temperature with it, and Climate
  Multipliers and Projection Climate its yearly response. The values are CBM-CFS3's and come without an error, so they are
  settings an ensemble member can change, and the Ensemble page has a third set, Decomposition response: Q10 1.4 for
  litter and dead wood, Q10 3.0 for both, and a soil Q10 of 2.0. With a soil Q10 above 1 the upland soil's CO2 release
  follows each year's temperature through a new flow group, *Q10 Soil Flows* (`Emission: BG Slow -> Atmosphere`); at 1,
  the default, no multiplier is written and nothing changes. A library gains the three columns, the group and its
  membership when it is updated; one without the group stops with a message when the soil Q10 is not 1. The soil's
  default stays 1: forested wetland soil already has 2.0 for its yearly response, and upland soil stays at CBM's value until
  2.0 has been tested in a hot or a cold region and under a warming projection. The grassland, shrubland and wetland rate tables are fitted in the package and do not change with these
  settings, though the yearly multipliers reach their flows as before. `src/shared.R` (`DOM_Q10_SETTINGS`,
  `dom_q10_override`, `read_dom_parameters`), `src/climate.R`, `tests/unit-q10.R`. User Guide section 3.4.
- **The climate response methods are settings an ensemble member can change, with a set for them.** Forest growth (Tree
  ring, Miami NPP, None), non-forest growth (RAP fit, Miami NPP, None), wetland growth and decomposition (Q10, None) join
  the settings of `defaults/ensemble/settings.csv`, with *Non-forest draws in the run*, and the Climate sensitivity set
  of the Ensemble page has a member with Miami NPP growth (above). The difference between methods is larger than the error within one: Miami NPP
  swings about twice as much as the tree-ring response. Growth Curves and Carbon Flows now read only the PRISM grid from
  Climate Options, so such a member copies those stages from the Build. User Guide section 3.11.
- **Non-forest draws in the run cover the emergent wetlands too.** The package holds 20 draws of the estuarine and palustrine
  emergent wetland tables, and the same *Non-forest draws in the run* number uses them. The regional targets those classes
  are fitted to (productivity, aboveground share, peak foliage, root to shoot, the two litter pools, soil carbon to 1 m and
  burial) are literature values without stated ranges, so a draw multiplies each by a factor with a 90% interval of plus or
  minus 20%, one factor per class, region and target, and fits every ecodivision again: rates and steady-state pools
  together. Where estuarine productivity comes from the USGS tidal marsh map, the map's value takes its region's factor.
  Methane is not drawn: a draw keeps the package's methane share of the soil's emission, so Wetland Methane's own
  uncertainty draws and the marsh salinity maps hold for every draw. Forested wetland burial and methane targets are not
  drawn. `tools/make_emergent_wetland.R --draws=N`; `defaults/stockflow/draws/emergent-wetland-drawn-values.csv` lists the
  drawn targets. User Guide section 3.7.
- **Non-forest draws in the run: each iteration of a run uses its own draw of the grassland and shrubland rates.** Carbon
  Method has a new *Non-forest draws in the run* (1 to 100; blank = none). The package now holds 20 draws of its grassland
  and shrubland tables beside the tables themselves. A draw changes the two kinds of input those tables are made from and
  solves the rates and the steady-state pools again, so a draw's starting pools are the ones its own rates hold and a run of
  it does not drift. The measured inputs (productivity and soil carbon of the sample windows) are drawn by resampling the
  windows within each ecodivision; an ecodivision with fewer than 10 effective windows keeps its own value and follows the
  drawn national mean of its class. The assumed inputs (the literature rates, shares and stock targets, and the chaparral
  growth parameters) are each multiplied by a factor with a 90% interval of plus or minus 20%, one factor per class and
  parameter. With the setting, iteration k of a run uses draw k (Carbon Flows writes the rates by iteration, Initial Stock
  Maps the starting maps by iteration) and an iteration past the last draw uses the package's own tables. Set together with
  *FIA draws in the run*, the two numbers must be equal; the two are drawn independently. Fire shares, wetland and
  agriculture rates are not drawn yet. `defaults/stockflow/draws/grass-shrub-drawn-values.csv` lists every drawn value
  beside its central one. Draws are made with `tools/make_grass_shrub.R --draws=N`. User Guide section 3.7.
- **The model record says where a Build's growth curves came from and which draw of the FIA plots they are.** A Build
  that copies its curves now logs the source library's file name, the result copied, the day that result ran, its
  lucasCore version, the draws it holds and whether the plots as sampled or a numbered draw was copied; the model record
  puts that in its supplemental information, with a sentence on which iteration uses which draw for a Build with FIA
  draws in the run, or the resampling seed for a Build that fitted its own draw. A Build run before this change has no
  such line and its record is unchanged.
- **Projection Start by iteration: each iteration of a projection starts from the same iteration of the historical run.**
  Until now every iteration of a projection started from the historical run's first-iteration state class and age maps
  and its stocks averaged over iterations. When the historical run kept the stock maps of every iteration for its last
  year, the Projection Setup (stage 9) now writes starting state class, age and stock maps for each iteration, so
  iteration k of the projection continues iteration k of the historical run; with FIA draws in the run that keeps each
  draw's stocks with its rates. Every run on a Build now keeps those maps without a setting to remember, every year: the
  package's Stock-Flow Output has the maps of every iteration on (`defaults/stockflow/stsim_OutputOptionsStockFlow.csv`)
  for the 16 stock types a run starts from (`stsim_OutputFilterStocks.csv`), so a run made by hand in Studio inherits
  them from its Build, whatever its length, and the spread between iterations can be mapped at any year. The five
  summary groups (Biomass: Total, DOM: Deadwood, DOM: Litter, DOM: Soil, Total Ecosystem) are sums of the types and are
  mapped as averages over iterations only, as before, with the types. A Build on a Stock-Flow Definitions scenario made
  before this gets the same from its last stage (8; `src/iteration-stock-maps.R`,
  `tests/unit-iteration-stock-maps.R`); a Stock-Flow Output that already has the maps on is left as set.
  `tools/new-historical.R` always sets them (with `--bookend-maps`, in the first and last year), and
  `tools/new-projection.R` in the first and last year, as its other maps. The cost is disk space: the stock maps of a
  run grow with its iterations. A historical run made before this, without those maps, gives the start as before, and
  the log says so. Stage 9's own steps (rates, fire severity's
  starting ages) still read the first iteration's maps. User Guide section 6.
- **A national growth library: the curves of many draws of the FIA plots, fitted in one run and copied by draw number.**
  Growth Curve Options has a new *Draws to fit* (1 to 100; blank = none), for a library whose job is to supply curves to
  other libraries. With it, the growth curve stage fits its own curves to the plots as sampled and then the curves of draws 1
  to N (draw k is resampling seed k), all draws side by side on the machine's cores (`src/growth-draws.R`). The stage also
  fits the plots as sampled through the draws' code and checks that it gives its own curves. The draws are kept in four new
  sheets of the result (FIA Draws: growth and carbon parameters, volume and carbon curves). A Build that copies curves from
  another library now picks the result by draw: with seed k it takes draw k of a national result, or a result fitted with
  seed k; with no seed, the newest result fitted to the plots as sampled. Its own FIA fits (site productivity, dead wood) use
  the same seed, so they agree with the copied draw. `tools/reuse-curves.R` follows the same rule. User Guide section 3.5.
- **Two more settings an ensemble member can change, on the Carbon Method page.** *Soil carbon target* is the gNATSGO soil
  carbon the soil decay is calibrated to, as a percentage of the mean of each ecodivision and forest type (25 to 200, blank =
  100): gNATSGO states no error for a mean, so a member with 80 or 120 is an assumed range. *Spin-up fire return interval* is
  LANDFIRE replacement fire alone (as before) or replacement and mixed-severity fire together (the yearly rates added, a
  shorter interval). Stage 5 writes the second interval beside the first (Spin-up Return Intervals, `ReturnIntervalMixed`) and
  stage 3 applies both settings, so a member that changes one reruns stages 3, 4 and 8 only. A Build made before needs stage 5
  again before it can use the second interval. Columns `SoilTargetPercent` and `SpinupFireInterval` of `CarbonOptions`;
  `Update_2_600` in `ui/LucasCoreUpdates.cs`; both are in `defaults/ensemble/settings.csv` (fourteen settings now).
- **A member Build's model record says what it is a member of.** The record of a member's result (stage 16, `tools/model-record.R`)
  adds to its supplemental information the member's name, the Build scenario it was copied from, the date, and each setting
  changed, from what, to what. The record of the Build an ensemble is defined on names its members. A Build outside any ensemble
  is unchanged. No seed is recorded yet: no Build stage draws anything until the FIA plots are resampled (work package 3).
  `md_ensemble_note` in `src/metadata-record.R`, `tests/unit-metadata-record.R`.
- **A report puts the Builds of an ensemble side by side.** `tools/ensemble-report.R` reads the newest finished result of a Build
  and of each member Build and prints one line for each: starting carbon in all and by pool, forest area, forest mean age (from
  the result's final age map) and the forest's mean carbon per hectare, then the lowest, the highest and the spread as a
  percentage of the Build's value. It only reads the library, and `--out` writes the table as a CSV. On the Puget Lowlands copy,
  three Builds spread 9% in starting carbon and 121% in dead organic matter. `ens_measures` and `ens_report` in `src/ensemble.R`,
  `tests/unit-ensemble.R`.

### Changed

- **Build stages spend far less time reading.** A read through SyncroSim starts its console, several seconds a sheet whatever
  its size, and reads were about half of a Build's time. A stage now reads a sheet once and keeps it for the rest of the stage,
  and its ordinary reads come straight from the library file, giving the rows SyncroSim's export gives (same names for lookups,
  same row order, same digits); any other read goes through SyncroSim as before. The nine stages of a Kitsap test Build, each run
  alone, went from 42 minutes to 25, and every stage wrote the same tables. The environment variable `LUCAS_DIRECT_READS=0` turns
  the direct reads off, and `=check` reads both ways and logs a sheet that differs. `src/sheet-read.R`,
  `tests/unit-sheet-read.R`, `tests/unit-stage-time.R`.
- **Each Build stage logs where its time went.** Lines starting "time:" at the end of a stage give the seconds in R, in opening
  the SyncroSim session, in looking for an earlier result to copy, in sheet reads and saves, to each progress step, and in closing
  the stage's record, with the sheets that took longest.
- **A stage's record signs only the PRISM files the stage read**, not every file of the PRISM folder. Listing a home's 27,000
  PRISM files with their sizes and dates could take a stage four minutes, at its start and again at its end. PRISM files a stage
  does not read (another year, the other grid) no longer run it again. Records written before this still hold; they are checked
  the old way. `tests/unit-resume.R`.
- **Stages 5, 7 and 8 do the same raster work in less time**, with the same maps and tables. Stage 5's parallel workers were
  slow to set up (each sent a settings object back, and was sent the empty model grid as 132 MB): 146 of the stage's 253 seconds
  in a Kitsap test Build. Stage 7 puts a climate field on the model grid once a year, not once for every flow group that uses it.
  Stage 8 reads the RAP years by bands of rows on parallel workers (`src/rap-herb.R`) and the Cropland Data Layer years a worker
  each. With the reads above, the nine stages run alone went from 42 minutes to about 17. `tests/unit-rap-herb.R`,
  `tests/unit-agriculture.R`.
- **Saves no longer start the SyncroSim console once a stage has run.** The column lists SyncroSim gives for a sheet are kept in
  a file beside R's temporary folder, for the package version and SyncroSim in use, and the next stage reads them from there.
- **A Projection Climate result is made in less time, with the same maps and tables.** Stage 11 asked SyncroSim for the
  scenario list, the dependencies and the installed packages again at every lookup among its dependencies (70 starts of the
  console, 83 seconds on a Kitsap test library); each is now asked once a stage (`main_lib`, `dep_scenario` and
  `run_dependencies` in `src/shared.R`, which every stage shares). The years' climate maps are made on parallel workers
  (`climate_emit_years` in `src/climate.R`), each worker with PROJ set as the stage has it. On that library the stage went from
  200 seconds in R to 43.
- **A Projection Setup is made in less time, with the same maps, tables and log.** Stage 10 fitted its surfaces one after
  another; nothing of one surface is used by another. It now samples every fitted surface in one pass over the years, a worker
  a year where memory allows, each reading the year's layers once for all the surfaces (it had ten workers and read them again
  for each surface). The surfaces are then fitted side by side, a process each: the fit on the years before the test years,
  that map's score, the fit on every year, the response curves and the map (`src/suitability-fit.R`). Each fit keeps the
  threads it had; the processes at once are held to twice the machine's cores in threads and to free memory, so a smaller
  machine runs fewer at a time. The medians of a surface's unchanged land are taken once for its response curves, not once
  for every pair of covariates. On a Kitsap test library (seven fitted surfaces, a 1930 by 2198 fitting grid) the stage went
  from 364 seconds in R to 97, and stage 9 from 95 to about 50 once its sheets' column lists were on disk.
  `tests/unit-suitability-fit.R`.
- **Stage 7 of a Build makes its climate maps on parallel workers, with the same maps and tables.** The 1991-2020 normals
  and each year's maps were read and made one year after another (572 of the stage's 600 seconds in a Puget Lowlands Build).
  A worker now takes a year and reads its own PRISM files (`prism_year_fields` and `prism_normal_year` in `src/climate.R`),
  so no year's fields are held or sent by the stage. The workers of stages 7 and 11 open the model grid from its file, so
  their maps are the same files byte for byte as the ones made in one process.
- **Stage 6 of a Build writes its yearly land-use and return maps side by side and sums its maps on parallel workers, with the
  same maps, tables and log.** Each year's class-pair codes are worked out once for all its groups; the 1 / 0 maps are
  listed as they are worked out and written by workers; the Transition Summary's areas are summed a year a worker, each
  reading the year before's NLCD once (it was read again for every land-use map). A cut on a cell with no pathway looks for
  its nearest receiving cells a block of distances at a time and stops when its area is placed (every such cell looked at
  every cell within 10 km; `src/recover-area.R`, `tests/unit-recover-area.R`). The mortality rule's 30 m bands are no taller
  than gives each worker one, and tree canopy cover has up to 40 workers. In a Puget Lowlands Build stage 6 went from 608
  seconds in R to 349 and stage 7 from 600 to 102.
- **More in the "time:" lines**: how long each parallel step took to start its workers, set them up and run; how many times
  the SyncroSim console was started and for what; and, in stages 6 to 11, the seconds in each part. The environment variable
  `LUCAS_PROFILE=<folder>` writes an R profile of each stage there.
- **Seven package defaults of a Build have changed.** Forest in the start year is Annual NLCD and tree canopy cover (was Annual
  NLCD alone); land cover resampling is area-matched (was the most common class); the forest type map is TreeMap (was LANDFIRE
  EVT); the stand age map is TreeMap (was NASA CMS 1990); stand age is matched to FIA plots (was not); site productivity is the
  TreeMap site class (was none); and a forest cell's carbon follows its tree canopy cover (was the same for every cell of a type
  and age). A new library starts with these. **A setting left blank in an existing library now means the new value**: such a
  Build gives a different result when it is run again, so set the old choice on its page to keep the old result (Build Options,
  Forest Cover, Stand Age). The defaults need TreeMap and tree canopy cover in the data home. The pages mark the new defaults.
  `package.xml`, `src/forest-cover.R` (`FOREST_DEFAULTS`), `src/stand-age.R`, `src/5-initial-conditions.R`; the User Guide's
  Build Options, Forest Cover, Stand Age and Ensemble sections.
- **A new option in the package no longer runs every Build stage again.** A stage's record held one checksum of the package's
  defaults for every option page and data source path, so a release that added one option, or changed one default, ran every
  stage of every Build once, whether the stage used that option or not. A record now keeps the defaults of what the stage
  read: of the named options for a read that names them, of the whole page for a stage that reads the page, and of the data
  source paths it asked for. A stage runs again only when one of those changed, and its log names the option; a new
  option that has no default changes no record at all. Records made before this change no longer
  match, so the next Build of a library runs every stage once. User Guide section 4.6. `src/resume.R` (`rs_note_defaults`,
  `rs_default_sig`), `src/shared.R`, `tests/unit-resume.R`.
- **A copy of a Build does not repeat the stages its changed setting does not reach.** A Build stage looked only at earlier
  results of its own scenario, so a copy of a Build with one setting changed ran every stage. A stage now looks at its scenario's
  own results first and then at the results of the project's other Build scenarios, and copies its tables from any of them whose
  record matches what it would read now. The check is the same as before, so which scenario ran the stage does not matter. A
  result that copied a stage holds the record of the result that ran it, and each record is checked once. This is the first part
  of the Build ensemble for uncertainty (to-do 1). `rs_candidates` and `rs_look` in `src/resume.R`, `tests/unit-resume.R`.
  Run on a copy of Puget Lowlands (150 m): a member with CBM-default dead wood copied six of nine stages from the Build's result
  and took 30 minutes against 95.
- **A Build stage depends only on the Build Options settings and starting maps it uses.** Six stages read the whole Build
  Options row, and stages 2, 3 and 7 the whole row of starting maps, so a member Build that changed the stand age percentile ran
  Growth Curves and Climate Multipliers again (41 minutes on Puget Lowlands) although neither uses the age map, and any change
  on Build Options ran all six stages. A read can now name its columns (`datasheet(..., cols =)`, `read_ds(name, cols =)`): the
  stage is given those columns only and its record counts by them alone. Growth Curves and the study area's box read the strata
  map; Climate Multipliers the strata and state class maps; Carbon Flows keeps the age map, which sets forested wetlands'
  methane share. Stage records made before this change no longer match, as after any package update, so the next Build of a
  library runs every stage once. `src/resume.R`, `src/shared.R`, `tests/unit-resume.R`, `tests/unit-stage-columns.R` (each stage
  names exactly the columns it uses).

### Fixed

- **Stage 4 can run on its own.** Its inputs did not list the flow pathways stage 3 writes, so a scenario that ran stage 4 alone on
  top of a Build result stopped with "no transition-triggered flow pathways".
- **Wetland Methane's uncertainty draws wrote no factors in a library with a Barren class.** In Carbon Flows the step that
  writes the barren cells' litter decay reused the name of the emergent wetland methane budgets, so the uncertainty draws
  that follow found no region for any class and wrote no methane or CO2 factors for the palustrine emergent and forested
  wetland classes: every iteration ran at the central targets. Estuarine marsh, whose factors Initial Stock Maps writes as
  maps, was not affected. `src/3-carbon-flows.R`.
- **Rerunning `tools/make_emergent_wetland.R` no longer puts 380 land-use event rows back** into the emergent wetland rates
  from the legacy copy; a rerun now gives the package table exactly.

## 2.5.4 - 2026-12-04

### Fixed

- **Coastal cells are no longer cut off by the ecodivision boundary.** The FIA ecodivision polygons follow a generalized coastline,
  and stage 1 left out every NLCD cell they did not cover: sounds, bays, barrier islands and coastal marsh. Alligator River, NC lost
  5,928 km² of its five counties' 12,905 km², 5,696 km² of it water. Those cells now take the nearest ecodivision
  (`fill_primary` in `src/strata.R`, `tests/unit-fill-primary.R`), so a study area holds every cell NLCD maps in its units. Build
  again to include them. User Guide section 3.2.4.
- **Sea-level Projection Climate scenarios run side by side.** Run under multiprocessing, a sea-level Climate result came back
  without its starting maps' grid row (Initial Conditions Spatial Properties), and a projection on it stopped with "Object reference
  not set to an instance of an object". SyncroSim brings a job's result back only through the sheets a stage lists in `package.xml`,
  and the stages that write the starting maps (1, 5, 6, 9 and 11) did not list that row's sheet. They do now, so the known issue
  of 2.5.0 is gone: several sea-level futures can run at once.

## 2.5.3 - 2026-12-04

### Added

- **Tertiary units are chosen on Build Options and reach Studio's list.** The page lists the units of the tertiary source (every source
  of a stack) in the study area's states, from a new table of each unit's states (`defaults/strata/unit-states.csv`,
  `tools/make_unit_states.R`). Untick units to leave them out: their cells take the next source of a stack, else the source's fill.
  **Update** saves the ticks in a new Tertiary Units sheet and adds the ticked units to the project's Tertiary Stratum list through
  Studio. Stage 1 no longer adds them itself and stops, naming them, when its map has units the list lacks or ticks of another source.

### Fixed

- **A historical run started from Studio after a Build records its tertiary strata.** Stage 1 added the tertiary units with a console
  import that Studio's own copy of the lists did not see, so such a run recorded every row as tertiary stratum 0 and a tertiary filter
  showed no historical data (Alligator River, NC; Dorchester, MD). Run Figures now says when a run recorded no tertiary units.

## 2.5.2 - 2026-12-03

### Fixed

- **A suitability surface that does no better than random no longer stops the Projection Setup.** When a fitted surface scores an
  AUC of 0.5 or below in stage 10's out-of-sample test (or has no change in the test years to score it on), its transitions are
  placed at random among the allowed cells, as with Method None: no covariates and no adjacency, while the excluded GAP status and
  the historical patch sizes still apply. The run log, the Suitability Summary ("Covariates dropped: no better than random out of
  sample") and the Validation sheet say so. Before, the setup stopped with "the out-of-sample map beats random placement" (Alligator
  River, NC: selection harvest, AUC 0.478).
- **Sea level runs on large study areas, and reads NOAA's maps at 30 m.** Over a large coastal area, Projection Climate's read of
  NOAA's 10 m marsh migration maps passed R's limit of 2^31 values, and R stopped without a message ("The external program failed",
  exit code -1073741819; Alligator River, NC: 572 million pixels a half-foot step). The maps now go onto the national NLCD 30 m grid
  once per state and region, as one 6-band file beside them (`<state>_MarshMigration_30m.tif`: each pixel's class at 0 ft and the
  first half-foot step at which it is water, not marsh, shore, salt marsh and fresh marsh), made the first time a run needs it. Each
  30 m pixel is the 10 m pixel at its centre (nearest neighbour), an unbiased sample of NOAA's classes, which matches the 30 m
  land-cover record that accretion and the migration lag are fitted to. Every scenario reads the same file, cut at its own highest
  step, and gets what reading those steps' maps gives. The files are read and written in blocks of rows. Results differ slightly
  from 2.5.1 (30 m pixels in place of 10 m).

## 2.5.1 - 2026-12-02

### Changed

- **One dependency order for every model.** A Projection Climate scenario now always depends on the Projection Setup result, added
  after the Build result so it shows above it, and every projection with a climate result lists, from the top, the Projection
  Climate result, the Projection Setup result, then the Build result (add the Build, then the setup, then the climate result). The
  climate result then carries the setup's starting maps, and with Sea Level on the setup's transition maps with the sea-level ones
  added, so one order serves every projection. Before, projections listed the setup above the climate result except with sea level,
  where the climate result had to go on top; a sea-level projection listed the usual way ran with no sea-level rise and no warning
  (Dorchester County, MD). Stage 11 stops when the setup result is missing or listed below the Build result.
  `tools/new-projection-climate.R` takes `--setup` (default: the newest Projection Setup result) and lists it above the Build;
  `tools/new-projection.R` puts the climate result on top and stops on a climate result whose Climate scenario did not list this
  setup above the Build (its starting maps would be the Build's). A climate result made before this change from a scenario with the
  Build on top (or without the setup) must be run again before it goes above a setup. User Guide sections 2, 3.9, 7.3, 7.3.2, 7.3.3.

### Fixed

- **Severity patches on a fire record nearly all low severity** (stage 9, `src/fire-severity.R`). The Projection Setup stopped with
  "attempt to find suitable starting values failed" when the fire record held almost no high or medium severity (Dorchester County,
  MD: 31 high and 99 medium of 11,340 burned cells). Patches now need at least 100 high and 100 medium severity cells; below that
  they stay off and the run log says why. A fit that fails with the year as a factor is tried again without it before patches are
  turned off. The high-severity rule is unaffected.
- **Sea level with every climate effect and CO2 off** (stage 11). A Projection Climate run with the Build's climate effects None, CO2
  fertilization None and no fire or mortality hand-over stopped with "nothing to write" before reaching sea level, so a sea-level-only
  result came out empty without an error. It now runs the sea-level step.
- **Sea level found no Projection Setup whose fire years come from the climate result** (stage 11). It took the setup to be the
  dependency with transition maps after the first projection year; a setup that draws its fire years from the Projection Climate
  result writes all its maps in that year, so the run failed with "add the Projection Setup result to this scenario's dependencies"
  although the setup was there. Stage 11 now finds the setup by its projection schedule and the Build's start maps by their own
  rows.
- User Guide: a page shows only when a stage in the scenario's pipeline reads it (section 1.6); severity patches need a record with
  enough high and medium severity (section 6.5).

## 2.5.0 - 2026-12-02

Marsh moves inland as the sea rises, as well as drowning at its seaward edge, and accretion is fitted to the marsh the record lost.
Opening a library with 2.5.0 runs a library update (below); migration needs a Build made with 2.5.0.

### Added

- **Marsh migration onto upland** (stage 11, `src/sea-level.R`; to-do 2). With sea-level rise on, marsh now moves inland where NOAA's
  marsh migration maps show it, as well as drowning at its seaward edge. Dry land the maps turn to salt or brackish marsh becomes
  Wetland Change: to Estuarine Emergent, and dry land they turn to fresh marsh becomes Wetland Change: to Palustrine Emergent.
  Cropland and pasture migrate too. Swamp forest and fresh marsh that turn to salt marsh (ghost forest) become Estuarine Emergent.
  Developed land never migrates. The change is placed as whole cells by rank, as the drowning is, and a cell that migrated can later
  drown. The Sea Level page has a tick box for it (on by default), and Sea Level by Year has the area the maps turn to salt and to
  fresh marsh and the area placed.
- **Migration lag fitted to the record**, as accretion is for drowning. NOAA's first half foot holds much dry land and swamp forest
  already at marsh height (Dorchester County, MD: 304 km2 at 0.5 ft against 30-50 km2 at each later step), so read at the full rise
  the maps put far more land into marsh than the annual NLCD shows (Dorchester 1992-2023: 320 km2 against 16 km2). Migration is read
  at the rise less its own lag: the slowest rate whose implied migration since 1992 is no more than the NLCD's (forest, shrub, grass,
  farmland and woody wetland that became emergent wetland). Sea Level by Year shows the lag.
- **The plants of land that becomes marsh die in place** (`src/wetland-change-carbon.R`): stems become standing dead wood, coarse
  roots belowground dead wood, and leaves and fine roots litter. Nothing is emitted at the change and the soil stays with the cell.
  The dead pools then decay at the marsh class's rates.
- New pathways from the upland forest, shrub, grass and disturbed classes, cropland, pasture, the forested wetland classes and
  Palustrine Emergent to the two emergent classes (`tools/make_wetland_change.R`). Stage 6 still makes new marsh in the record from
  Water and Barren only, so a Build's historical run is unchanged. Migration needs a Build made with this version; with an older
  Build the Projection Climate result stops and says so (or untick migration).

- `tools/reuse-curves.R`: points a Build's Growth Curve Options at growth curves another library already fitted, instead of fitting
  the same national set again in stage 2 (about 19 minutes). It takes the newest library whose result was fitted with the same growth
  options, PRISM grid and FIA DataMart folder; `--fit` fits new curves (a new FIA edition, a change to the growth method). The
  Dorchester and Sabine test-library script uses it by default.

### Fixed

- **Sea level: accretion is fitted to the marsh the record lost**, not to the net change in emergent wetland. Marsh gained inland
  (ghost forest and farmland turning to marsh) offset the loss and made the drowning too small: Dorchester County, MD, 1992-2023 lost
  7.6 km2 of marsh to water and shore and gained 16.5 km2, a net gain that read as no loss, so the fitted accretion cancelled the whole
  rise (6.35 mm a year). On the loss alone it is 5.7 mm a year.
- **Data Download: national data first** (`src/download.R`, `src/download-sources.R`). A dataset whose national copy is already in
  Data Sources Home is no longer fetched again for a region. A dataset that can grow (by year, model or file) is now held at the top
  of the home when the national copy covers the region and has every file the run asks for; before, only datasets that cannot grow
  were. Annual NLCD and USFS tree canopy, both held for all of CONUS, were fetched again for every new region (NLCD from MRLC tile by
  tile, tree canopy out of the gateway's zips). Where only some years are national, those years are clipped from it, with the same
  cells. RCMAP 1985 is clipped from the whole map at the top of the home instead of unzipping the 883 MB zip in supplied/ again. An
  annual NLCD tile MRLC answers with an error page is now fetched again; before, it stopped the dataset (Dorchester County, twice).

### Known issue

- **With sea level on, run Projection Climate with multiprocessing off.** Run under multiprocessing, the result's starting maps come
  back without their Initial Conditions Spatial Properties (the grid's size and corner), and a projection on it stops with "Object
  reference not set to an instance of an object". SyncroSim writes the Properties only when the maps are saved in the library itself,
  not in a multiprocessing job's copy. A run with multiprocessing off is not affected.

### Library update

- Update 2.5 adds the Sea Level page's Migration column and the five migration columns of Sea Level by Year (the lag and the areas). The pathways and carbon
  rows come with each library's next Build.

## 2.4.2 - 2026-12-02

- Scenarios run at the same time (SyncroSim multiprocessing) find their dependencies again. Each runs as scenario 1 of a copy of
  the library, and the stages looked that id up in the library itself, so a Projection Climate run found no Build result and stopped
  with "CO2 fertilization: no dependency has flow multipliers" (or, with sea level on, asked for the Projection Setup result). The
  same fix applies to the Build's reuse of earlier stages, the Build figures, the Model Record and the Data Release. No library update.
- When Projection Climate stops for a missing dependency (CO2 fertilization, Site Productivity or Sea Level), the message now lists
  the dependencies the run found, by id and name, and where it found them, or why it found none.

## 2.4.1 - 2026-12-01

- Projection > Sea Level has its own page instead of the plain grid: the scenarios in words, the one a blank follows for the
  scenario's SSP, a slider for the accretion percentage or a rate of your own, what the setting now does, and on a result what the run
  used. The sheet is unchanged, so no library update.

## 2.4.0 - 2026-12-01

Projections can drown coastal marsh as the sea rises, from NOAA's Sea Level Rise Viewer marsh migration maps and the Sweet et al.
2022 scenarios. Opening a library with 2.4.0 runs a library update (below). Sea-level rise stays off until a Projection Climate
scenario ticks it. lucasCore now needs SyncroSim 3.2.1 or later.

### Added

- **Sea-level rise in projections** (stage 11, `src/sea-level.R`; to-do 2). A new Sea Level page on Projection Climate. Each
  projection year, the relative sea-level rise since the historical end at the study area's nearest coastal point (Sweet et al.
  2022, NOAA Technical Report NOS 01: 0.3 to 2.0 m of global rise by 2100, low, median or high; land sinking or rising included),
  less the marsh's accretion, picks the NOAA marsh migration map to read: the class each 10 m pixel takes at each half foot of rise
  above mean higher high water. Marsh the maps turn to water becomes Wetland Change: to Water, and marsh they turn to unconsolidated
  shore becomes Wetland Change: to Barren, placed as whole cells ranked by the share of their pixels that changed, as stage 6
  places the historical water change. The start year's landscape is the 0 ft map, and a change is spread over its half-foot band.
  The scenario follows the climate future when blank (SSP1-2.6, SSP2-4.5 and SSP3-7.0 0.5 m, SSP5-8.5 1.0 m).
- **Accretion from the record.** The same rule run over the Build's history (1992 to its last year) against the annual NLCD's
  emergent wetland gives the slowest accretion at which the maps lose no more marsh than the record. Where the record shows little
  loss this is about the past rate of rise. A percentage (0-200, blank = 100) slows or speeds it, and a rate (0-30 mm a year)
  overrides it.
- **Sea Level by Year** output (stage 11): the rise, accretion, net rise and the area the maps change and the stage placed.
- **Data Download: NOAA SLR Viewer marsh migration** (`SeaLevelMarshFolder`): the 21 maps (0-10 ft) of each coastal state a region
  reaches, read where they sit. A region no map reaches (inland, the Great Lakes, Florida) is recorded with a note and no maps.
  **Sea-Level Rise Scenarios** (`SeaLevelScenarioFile`): the Sweet table, shipped with the package (`defaults/sea-level`, made by
  `tools/make_sea_level.R`).
- In Sabine National Wildlife Refuge (Louisiana, 150 m, SSP2-4.5) accretion from the record was 7.7 mm a year (24 cm of rise in
  1992-2023, the marsh held). Under 0.5 m, 12.3 km2 of marsh drowned by 2053 and 31.9 km2 by 2100; under 1.0 m, 20.6 km2 by 2053
  and about 110 km2 to water and 146 km2 to shore by 2100. Big Branch Marsh and Delta NWRs gave 7.1 and 7.7 mm a year. Tests and
  maps in `dev/sea-level/`.

### Changed

- **A projection lists a sea-level Projection Climate result above its Projection Setup.** The climate result carries the setup's
  transition spatial multipliers (with the sea-level ones) and its hand-over initial conditions; listed below the setup, the
  sea-level maps would be hidden. `tools/new-projection.R` does this by itself; the User Guide (7.3.3) says so for Studio.
- **SyncroSim 3.2.1 or later** (`package.xml` minSyncroSimVersion, was 3.1.29). Releases are built under SyncroSim 3.2.1, and
  the package records the version it was built for, so the minimum now matches it. A library opened under 3.2.1 also takes
  SyncroSim's own core update to 3.2.

### Fixed

- **A Projection Setup with no drought and insect mortality on record** stopped (stage 9: "the reference years hold no year of the
  mapped record"). With no event mapped, or none in the reference years, the projection now gets no events and the setup goes on
  (Sabine NWR).

### Library update

- Update 2.4 adds the Data Sources columns SeaLevelMarshFolder and SeaLevelScenarioFile. The Sea Level page and its output are new
  tables, which SyncroSim adds.

### Not yet done

- Marsh does not move onto upland (it needs pathways and carbon for flooded upland). Florida's maps are not read. NOAA's maps place
  pixels by elevation alone, so leveed and managed units drown as open marsh would (a mask from NOAA's ocean-connected depth maps
  was tested and changed nothing at Sabine). One sea-level point serves the whole study area.

## 2.3.0 - 2026-12-01

Projected fire can come in patches of high, medium and low severity, with no high severity soon after high severity. A
comparison with no run ticked Baseline no longer makes the first projection the reference. Opening a library with 2.3.0 runs a
library update (below). Both fire options stay off until a Projection Setup ticks them.

### Added

- **Severity patches** (stage 9, `src/fire-severity.R`; to-do 2). Methods 1 and 2 with the fire years from the Projection
  Climate result. A new tick box on the Fire page makes high, medium and low severity come in patches within the fires instead
  of cell by cell. The setup builds a fixed patch surface from the terrain, each cell's state class and age at the start, and
  a random field at two scales (9.6 and 1.8 km). It splits that surface within each vegetation type at the type's own mix of
  severity in the historical record. The weights leave each cell's chance of burning unchanged, so burned area holds, and
  nothing is calibrated by runs.
- **No high severity soon after high severity** (stage 9). A second tick box: a cell that burned at high severity cannot burn
  at high severity again within **Years without high severity** (blank = 5). It can still burn at low or medium severity. The
  count starts from the record's last high-severity fire in each cell, through the new transition multiplier type Fire: No High
  Severity After High Severity on the high-severity member group.
- **Fire Severity Patches** output (stage 9): the record's burned cells and mix, the rule's number of years and the cells
  inside its window at the start.
- In Southern Sierra Nevada (Pyrome 27, 2024-2033, five iterations), high severity was 14% of the burned area with the FSim
  burn probability and 16% with historical rates, against 16% in the record. Each main vegetation type stayed near its own
  record share (mixed conifer 20% and 22% against 20%; grass 3% against 3%). High-severity patches were more than 20 times
  larger than without the option, and burned area stayed within 2%. The rule held: 1 cell of 6,108 burned at high severity
  inside its window. `dev/fire-severity-patches/` holds the analysis and a fast fire test (stage 9 alone and 10 projection
  years, about 30 minutes).

### Changed

- **Compare Runs** (stage 14): with no run ticked Baseline there is no reference run. Each projection is compared with where
  it starts (its history's last year) and with the history's yearly rates. The figures show carbon change since the start, the
  carbon maps at the start and each projection's change, and the history's and each projection's average annual probability
  of change side by side. Until now the first projection listed became the baseline, which made one climate future the
  reference of another. The Compare Runs page and the output columns say "reference run".

### Fixed

- **Wood products** (stage 18): a forest type group of one wood type, such as western white pine, lost its harvested carbon.
  The absent wood type's blank gravity turned its share into NA, and stage 18's balance check then stopped the run. A share of
  0 or 1 is now taken as it is, and a blank that the removal does need stops the run with the region and group named.

### Library update

- Update 2.3 adds the Fire page's SeverityPatches, HighSeverityRule and HighSeverityGap columns and the transition multiplier
  type Fire: No High Severity After High Severity. The Fire Severity Patches output is a new table, which SyncroSim adds.

### Not yet done

- The severity options are tested in Pyrome 27 only, over 10 projection years.
- Method 3 (lucasFireC2F seasons) keeps its own severity.
- Disturbed classes burn at less high severity than in the record (11% to 15% against 22%); they are a small class in
  Pyrome 27.

## 2.2.0 - 2026-11-27

Projected fire can follow the climate of each projection year, and the Run Figures are reworked. Opening a library with 2.2.0
runs a library update (below). Projected fire keeps its random draw of historical years unless a Projection Setup asks for the
new climate draw.

### Added

- **Fire years from the projection's climate** (stages 9 and 11, `src/fire-climate.R`; to-do 9). The empirical fire projection
  draws a historical fire year for every projection year. A new choice on the Fire page, "Fire years", keeps the draw at random
  (the default) or takes it from the Projection Climate result: each projection year then draws at random among the historical
  years whose fire season was most like its own. The fire season is May to September; its index is the season's mean maximum
  temperature less its precipitation, as standard deviations of 1984-2014 (PRISM 800 m). The LOCA2 run is put on PRISM's scale
  by the delta method. Where fire goes (random ignitions with the slope effect, or the FSim burn probability) and how large the
  fires are stay as they were: the drawn year sets the study area's burned area and its mix of high, medium and low severity.
  Because the draw is among years on record, a future hotter than any of them draws among the hottest, and burned area does
  not run beyond the record.
- **Fire and Climate page** on Projection Climate: the analog draw (blank) or the setup's own draws, and the number of
  historical years each projection year draws among (blank = 10).
- **Fire and Climate by Year** output (stage 11): each projection year's fire-season heat and dryness, the years it could
  draw, and its expected burned area under the setup's draw and the climate draw, with the reference years beside them.
- In Southern Sierra Nevada (Pyrome 27, ACCESS-CM2, five iterations, 2024-2050) the climate draw burned 401 and 375 km2 a year
  under SSP2-4.5 and SSP5-8.5 against 280 for the random draw, with about 5 Tg C more fire emissions and net biome productivity
  about halved. `dev/fire-climate/` holds the signal check by pyrome and this comparison.

### Changed

- **Run Figures** (stage 13; to-do 10):
  - Land cover change: one legend for both state class maps, grouped as land cover (each forest type, wetland, shrubland,
    grassland and one class of disturbed land), land use (developed, agriculture, pasture) and water, barren and snow and ice.
    The change map splits the old "other change" into fire, drought and insect mortality, and other change.
  - Fire, harvest, after-disturbance and reforestation years in 5-year classes on a colour bar.
  - Chance of change is now Probability of change, on a colour bar.
  - After disturbance marks cells that had both fire and drought and insect mortality.
  - Forest stand age: the last year as the mean over the iterations, the change in age (younger or older) and, with several
    iterations, its spread.
  - A new live carbon figure, the twin of the total ecosystem carbon change maps.
  - The spread over the iterations on the carbon capacity chart, the carbon balance waterfall and carbon by secondary stratum;
    the carbon flux figure in three columns; the capacity map labelled as the mean of the iterations.
- Figure numbers after Forest stand age move up by one (the live carbon figure).

### Library update

- Update 2.2 adds the Fire page's FireYears column, the external variable Fire: Drawn Year, the transition multiplier type
  Fire: Climate and the distribution types Fire Rate: Study Area and Fire Severity: High, Medium and Low. Tested on copies of a
  2.1.1 and a 2.0.0 library under SyncroSim 3.1.29 (the 2.0.0 copy runs the 2.1 and 2.2 updates in turn) and a 2.1.1 library
  under 3.2.1: each records 2.2.0 and opens with every scenario.

### Not yet done

- The climate draw is checked in Pyrome 27 only; grass and shrub pyromes follow the previous year's rain more than the fire
  season's heat, which this index does not use.
- Method 3 (lucasFireC2F seasons) keeps its own years.

## 2.1.1 - 2026-11-26

Barren cells release the litter and dead wood they hold. No library update is needed: a library made with 2.1.0 opens as it
is, and a library made with an earlier version runs the 2.1 update as before. A library gets the change when stage 3 is next
run.

### Added

- **Litter and dead wood on Barren cells decay to the atmosphere** (stage 3, `defaults/stockflow/barren-litter-decay.csv`).
  In 2.1.0 a marsh that became barren kept its dead plants as litter for good, because Barren had no carbon flows. A Barren
  cell now releases each litter and dead wood pool every year: 80% and 89% of the above and belowground very fast litter, 26%
  of the fast pools, 13% of standing dead branches, 7% and 3% of the medium and slow aboveground pools and 3% of standing dead
  stems. The rates are those of the Barren class in lucasWet, emission and decay together, all sent to the atmosphere.
- Soil on a Barren cell has no flow: it stays as it was when the cell became barren.

### Library update

- None of its own. 2.1.1 has the same library schema as 2.1.0 and uses flow types every library already has. Tested: a copy
  of a 2.0.0 library (Southern Sierra Nevada) opened with 2.1.1 runs the 2.1 update, then stages 0, 3 and 6 and a historical
  run; a 2.1.0 library opens with no update.

### Not yet done

- Water, wetland and barren change is still historical only: a projection does not continue it.
- The decay rates are fixed defaults in the file, not a page in the library.

## 2.1.0 - 2026-11-26

A Build maps change among water, wetland and barren in the historical period, with the carbon that goes with it. Projections
do not carry it yet. Opening a library with 2.1.0 runs a library update (below); a library keeps running on its earlier Builds
and gets the change with its next Build.

### Added

- **Change among water, wetland and barren in the historical period** (stage 6, `src/water-change.R`; to-do 2). Marsh that
  becomes open water, water that becomes marsh or bare ground, reservoirs and lakes that draw down and refill, and wetland and
  barren trading places. It is on when the study area has USGS DSWE annual open water; without it the Build says so and maps
  none.
  - *The rule, at 30 m.* Beside wetland (a pixel the Annual NLCD calls wetland in any year), USGS DSWE open water decides
    whether the pixel is water, and a change counts only once it has held five clear years, dated to the first. Away from
    wetland the Annual NLCD decides alone: a pixel turns to water, or back to land, in the first of two years running the NLCD
    says so. DSWE alone read ice-covered alpine lakes as land and bare high ground as water in the Southern Sierra Nevada.
    Land that leaves water away from wetland becomes Barren, whatever the NLCD calls it.
  - *On the model grid.* Each year whole cells are taken by rank of their share of changed pixels until the year's 30 m area
    is met, as drought and insect mortality is placed, so every iteration of the historical run is the same. Area flagged on
    cropland, pasture and developed cells is dropped (the land-use sources handle them), as are shoreline strips in forest,
    shrub and grass cells.
  - *New reservoirs.* An upland forest, shrub or grass cell becomes water in a year at least half of its pixels did.
  - *New wetland* is emergent, estuarine or palustrine by the nearest wetland type of stage 5.
  - *Years.* Changes beside wetland end four years before the last year of data (they must hold five years).
- **USGS DSWE annual open water as a Data Source** (Data Download page; `DsweFolder` in Data Sources). Read by window from
  the USGS public bucket for the study area, one open-water file a year from 1984.
- **The carbon of these changes, on a new Build page, Carbon Assumptions > Wetland Change Carbon** (stage 3,
  `src/wetland-change-carbon.R`, `defaults/stockflow/wetland-change-carbon.csv`). When a cell becomes water each pool splits
  three ways in that year: emitted as CO2, carried to Aquatic, or left in the cell under water. Blank fields take the
  defaults: coastal (estuarine) top-metre soil 40% emitted, 10% to Aquatic, 50% stays; coastal plants and litter 75% and 25%;
  inland soil 10% emitted, 90% stays; inland plants and litter all emitted. Deep soil, peat and black carbon stay. Only the
  coastal soil emission has a published basis; the rest are judged values, with the ranges shown on the page.
  - *Flooded forest.* Tree stems and coarse roots are not emitted: they move to the snag stem and dead coarse root pools, and
    Water cells release those pools at 1% a year (a field on the page; range 0.5 to 5%). No measured rate for flooded or
    salt-killed trees was found, so this is a judged value.
  - Emission and mortality use the standard land-use change flow types; two new flow types, *Wetland Change: Export Live* and
    *Export DOM*, carry carbon to Aquatic and count in Lateral Flux and Net Biome Productivity.


- **Drought and insect mortality in the Run Figures** (stage 13, `src/run-figures.R`). The event was in the run's tables and
  maps but in none of its figures.
  - *Transitions per year* has a panel for it, with the Build's record as points.
  - *After disturbance, and reforestation* shows what put each cell in a disturbed class (a stand-replacing fire or drought
    and insect mortality, whichever came last) and the year of that event, in place of "Last stand-replacing fire". A year the
    run wrote no mortality map of (a historical run in a library whose transition output filter predates 2.0.2) is read from
    the Build's placed events, which are the same cells in every iteration under ranked selection.
  - *Disturbed land and reforestation over time* has a panel of the area entering the disturbed classes each year by cause:
    mortality is its transition's area, stand-replacing fire the rest of the area that entered.
  - *Carbon fluxes* has panel (g), live carbon killed by a transition and left on the land (`LULC: Mortality`), by cause.
    Mortality emits and removes nothing in its year, so it was absent from panels (b) to (d).

- **The spread over Monte Carlo iterations in the Run Figures** (stage 13; a run of more than one iteration). The tables were
  averaged and the maps were iteration 1's, so a projection's figures showed one line where its iterations differ widely
  (Pyrome 27, 5 iterations: 53 to 311 km2 of mortality, 5,845 to 10,300 km2 of fire).
  - Charts draw the mean with the spread: the lowest and highest iteration, or the 5th to 95th percentile from 20 iterations
    up. Whiskers on the bars of *Transitions per year* and of the yearly carbon balance; shading on area in the disturbed
    classes, change in land area by cover group, productivity and respiration, and net biome productivity; dotted lines
    on total carbon. In a projection joined to its historical run the spread is drawn in the projection years.
  - A new map figure, *Chance of change over N iterations*, after the harvest maps: for each cell, the share of iterations
    in which it burned, had drought and insect mortality, or was harvested at least once, counted from the yearly
    transition maps of every iteration, and the share in which it is developed in the last year. It is drawn when the run
    mapped every iteration, and renumbers the figures after it. For Pyrome 27 it reads about 680 maps and adds 30 s.
  - The carbon capacity figure has no spread yet, and stand age, land cover and after-disturbance maps stay iteration 1's.

- **Drought and insect mortality and the spread over iterations in the Compare Figures** (stage 14, `src/compare-figures.R`).
  - Mortality: *Transitions per year* titles its panel "Drought and insect mortality"; *Carbon fluxes per year* has panel (e),
    live carbon killed and left on the land; *Carbon fluxes by period* has panels of the live carbon killed by fire and by
    drought and insects; the *Land change summary* figure has a Mortality column. The Compare Land Change Summary datasheet
    is unchanged (a column there needs a library update).
  - Spread, for projections of more than one iteration (lowest to highest iteration; the 5th to 95th percentile from 20 up):
    shading on total carbon and on every line of *Carbon fluxes per year* and *Transitions per year*; shading on each run's
    difference from the baseline, iteration against the baseline's same iteration when both runs have the same ones, else
    against the baseline's mean; whiskers on the bars of *Carbon fluxes by period*, *Carbon by pool* and *Land area change*;
    the range in brackets in the two summary table figures (carbon at the end, the difference from the baseline, area
    burned, with mortality, harvested and urbanized). Wood products, wetland methane and carbon capacity have none.
  - New map figures, *Chance of burning / of drought and insect mortality / of harvest against the baseline*: the share of
    the baseline's iterations in which each cell changed at least once, and each other run's share minus it. Drawn when the
    baseline and another projection of the same years mapped every iteration; they renumber the figures after them.

### Changed

- The emergent wetland classes no longer set every land-use change flow to zero (380 rows removed from
  `defaults/stockflow/nonforest-multipliers-wetland.csv`). Those rows silenced the classes' own fire: a fire on emergent marsh
  now emits live and litter carbon beside peat. A library gets this when stage 3 is next run.
- The transition type *Wetland Change: to Palustine Forested* is spelled *Palustrine* (the library update renames it).

### Library update

- Opening a library made with an earlier version runs the 2.1 update: the Data Sources folder for DSWE open water, the six
  Wetland Change transition types in their Gain and Loss groups, the corrected type name, and the two Aquatic flow types with
  their groups, order and output filters. SyncroSim adds the Wetland Change Carbon page by itself. Tested on a copy of a 2.0.0
  library (Southern Sierra Nevada): the update, stages 0, 3 and 6 and a historical run.
- The update also adds the names drought and insect mortality uses in projections since 2.0.3 (the rate and climate
  distributions, two external variables, the Mortality: Climate multiplier type and the Recent Mortality state attribute). 2.0.3
  was a patch with no update of its own, so a library made before it needed `tools/add-definitions.R` run by hand; that step is
  no longer needed.

### Fixed

- Compare Figures: *Fire emissions* in *Carbon fluxes by period* also counted the live carbon fire killed (13.8 Tg C on top of
  13.4 in Pyrome 27's projection), since the mortality change to the run loader in this unreleased work; it is emissions
  only again. The note and the carbon map caption said "maps of iteration 1": the carbon maps are the mean of the iterations.
- *After disturbance*: a shrubland cell that burned at moderate severity and then converted was dated "no fire map for its
  year" (157 km2 in Pyrome 27's projection); it counts as shrub from its starting class now. The panel subtitles no longer
  overprint each other.

### Not yet done

- Water, wetland and barren change is historical only: a projection does not continue it (planned for 2.1.1).
- Tested on two study areas at 300 m: a Louisiana chenier plain refuge area and the Southern Sierra Nevada. The coastal result
  is not yet compared with C-CAP or with an independent land-loss record, and no national DSWE download has been run.
- Carbon carried into a Barren cell stays there: Barren has no carbon flows.
- The Wetland Change Carbon ranges are shown, not sampled. The User Guide has no screenshots of the new page.
- Drawn outside SyncroSim (`dev/figures/test_run_figures.R`) on Pyrome 27's historical run and projection and on Great Dismal
  Swamp; stage 13 itself has not been rerun in a library, and no run of 20 or more iterations was at hand to draw the
  percentile spread on. The User Guide's table and screenshots of these figures are not updated.
- Compare Figures: drawn outside SyncroSim on Pyrome 27's one projection, and on it against a made-up second projection
  (its tables altered) for the spread between runs and the chance maps. No library has two real projections of several
  iterations with mortality; stage 14 itself has not been rerun.

## 2.0.4 - 2026-11-25

A patch: drought and insect mortality leaves the Land Use Change page, and its Mortality page lists the covariates that place it. No library update is needed (the one new sheet SyncroSim adds by itself).

### Added

- **The covariates of the mortality surface, on the projection's Mortality page** (Where it falls; sheet `MortalityCovariate`,
  shown through the page's feed; stage 9). Six tick boxes, all on unless unticked: tree canopy cover, elevation, slope, and
  the PRISM temperature, precipitation and vapour pressure deficit normals. They are fixed in stage 9 and were on no page:
  the Spatial Allocation list is for the land-use and harvest surfaces of stage 10 and never applied to mortality. An
  unticked covariate is left out of the fit, and the log says so; with all unticked there is no surface, and patch sizes
  and spread still apply. The amount of the event does not change.

### Changed

- **The projection's Mortality page is the only control of drought and insect mortality in a projection.** 2.0.3 also gave
  the event a row of Projection Transitions, so it showed on the Land Use Change page under Other transitions and in its
  table, where its method did nothing except that None switched the event off: a second switch in the wrong place. The
  row is gone from `defaults/projection/transitions.csv`; the page shows no card for the group and removes a row that a
  2.0.3 page added when the scenario is opened for editing (`ui/TransitionWalk.cs`, `ui/ProjectionTransitionsView.cs`);
  stage 9 no longer reads such a row and says so in the log if it meets one. A setup whose row was set to None now has
  the event on unless its Mortality page says Off.

### Not yet done

- Released without a run in SyncroSim or a look in Studio: the page changes compile and the unit tests pass.

## 2.0.3 - 2026-11-25

Two settings for exploring a climate response of drought and insect mortality in projections. The two new sheets
SyncroSim adds by itself. The names the lookup needs ship with the package's definitions (`defaults/stsim`), so a new
library has them; a library made before 2.0.3 gets them from `tools/add-definitions.R`, run with the library closed in
SyncroSim (a library update that does this on opening is not written yet). Nothing changes unless a
Projection Setup's Mortality page is set to hand the timing and amount to the Projection Climate result: a setup left as
it is writes the same rows as 2.0.2, and a Projection Climate scenario with no such setup among its dependencies runs as
before.

### Added

- **Mortality and Climate** (a new page of a Projection Climate scenario, sheet `MortalityClimate`; stage 11,
  `src/mortality.R`). The record of 1991 to 2022 (35 western pyromes, `dev/mortality/24` to `29`) shows only a weak
  relation of the event to dryness: enough to see when the pyromes are pooled, too weak to calibrate a response for one
  region. So the empirical method stays, and two settings let a user explore a response against a climate run:
  - *Timing strength* (0 to 1). The blocks of historical years a Projection Setup drew are placed in time. A period's
    score is the strength times its dryness plus noise, and the most severe block goes to the highest score. 0 leaves the
    blocks where they were drawn; 1 puts the worst block in the driest period. Each iteration keeps exactly the years it
    drew, so the share of forest it takes does not change, only when. About 0.3 matches the record (the driest third of
    years with 1.3 to 1.6 times the area of the wettest third).
  - *Increase in dry periods* (percent, 0 to 200). The rate of a year is multiplied by 1 + the percentage x the depth of
    the dry period the year falls in. Depth is the year's dryness above zero as a share of the deepest dryness of the
    climate run's own historical years (1991 to the historical end), held at 2. Wet years are unchanged and nothing is
    lowered. This is an assumption to explore, not a fitted response.
  - *Dryness.* The yearly water deficit of the forest open to the event (a monthly water balance from the LOCA2 run:
    Hargreaves demand from maximum and minimum temperature, a 150 mm soil store, snow held and melted by temperature;
    the water year), as the mean of the 7 years ending in the year, less the mean of the 30 years around each year, over
    the spread of the run's 1991 to 2020. A dry period is dry against its surrounding years, not against the record: the
    forest is taken to adjust to the climate it has had, so a steady drying trend alone raises nothing. It comes from the
    climate run alone, so a model's bias drops out.
  - *Outputs.* The stage 11 log gives the water deficit, the share of dry years, the deepest dry periods, the rate of the
    driest third of years against the wettest before and after, and the change in the mean rate. A new table, Mortality
    and Climate by Year, lists dryness, depth, the multiplier and the mean rate as drawn and as placed.
  - *The page* (`ui/MortalityClimateView.cs`). Each setting is a slider in steps of 5 (0.05 of timing strength, 5 percent
    of increase) beside a box that takes any value in the range, with a sentence under it that says what the value now
    set does: for timing, how it compares with the record and the driest third of years against the wettest; for the
    increase, the multiplier at the deepest historical dry period, at half that depth and at the most, and the rough
    change in the total.
- **Timing and Amount** on the projection's Mortality page (sheet `MortalityProjection`, column `ClimateLink`): "As this
  setup draws them" (the default, as 2.0.2) or "From the Projection Climate result".
- `loca2_monthly_mean()` (`src/loca2.R`): monthly precipitation and maximum and minimum temperature of a LOCA2 run
  averaged over a set of points.
- `tools/new-projection-climate.R --setup=<id> [--timing=] [--amount=]`; `tools/new-projection.R` stops with the reason
  when a setup needs a Projection Climate result that has the drawn years and none is given.
- `tests/unit-mortality.R`: 27 more checks (the water deficit, dryness, depth, the placement of blocks, the lookup rows,
  the names shipped in `defaults/stsim`).

### How it reaches a projection

A Projection Setup holds no climate, so one setup still serves any number of climate futures. A scenario takes each sheet
whole from the first of its dependencies that has rows, and a projection lists the setup before the Projection Climate
result, so the climate result cannot change the setup's rows. With "From the Projection Climate result" the setup
therefore writes the rates differently: one Transition Multiplier Value row per unit whose value ST-Sim reads from the
Distributions sheet by an external variable, the drawn historical year, and a second multiplier read by a percentage;
it writes no values for the two variables. A Projection Climate scenario that depends on that setup (below its Build)
writes them to the External Variables sheet: the setup's blocks, placed and scaled by its two settings, or as drawn with
100 percent when both are blank.

- Every projection from such a setup needs such a Projection Climate result. Without the values ST-Sim stops with
  "Attempted to sample from a distribution that has no corresponding external variable values".
- A Projection Climate result with the settings serves that one setup. A setup serves any number of such results.
- The lookup uses names in the library's definitions, all starting "Mortality": two External Variable Types, a
  Distribution Type per softwood class with the pathway (a unit's rows carry its ecodivision as their stratum, so one
  name per class serves every study area), one for the study area and one for the percentage, and one Transition
  Multiplier Type. A stage cannot add a definition while it runs, so they ship in `defaults/stsim`; stage 9 stops with
  the instruction to run `tools/add-definitions.R` when the library lacks them.
- Tested in SyncroSim on a scratch library (one pyrome, SSP2-4.5, timing 0.3 and 50 percent; 10 years by 3 iterations):
  the area of the event each year follows the placed year's rate times its percentage (rank correlation 0.94).

### Not yet done

- No library update adds the names when a library is opened: `tools/add-definitions.R` does it (a patch release has no
  update method).
- Tested on one pyrome with a short projection (10 years, 3 iterations); a full-length projection with many iterations
  was not run.
- Dryness is one series for the study area's open forest, not one per ecodivision.
- (The User Guide describes both since 2026-11-25, section 3.9: after the release.)

## 2.0.2 - not released on its own (part of 2.0.3)

Drought and insect mortality in projections. No library update is needed: a library on 2.0.0 or 2.0.1 opens as it is (the
projection settings are a new sheet, which SyncroSim adds by itself; the one new definition, the state attribute Recent
Mortality, ships with the package and `tools/add-definitions.R` adds it to an earlier library; without it the event runs with no spread from recent die-off, and the log says so). Builds stay valid. A Projection Setup made on 2.0.2 has the event
on unless its Mortality page says Off, so a projection from a new setup differs from one made on 2.0.1, where the event
stopped at the historical end.

### Added

- **Drought and insect mortality continues after the historical end**, at the rates of the record (stage 9,
  `src/mortality.R`).
  - *How much.* Each iteration fills the projection years with blocks of consecutive historical years (5 by default), so
    an outbreak of several years stays together; a block starts at any reference year with the same chance and runs on
    from the last year to the first, so every year is drawn equally often. One drawn year applies to every unit. A unit is
    an ecodivision's softwood forest type group (pinyon/juniper its own); a unit with under 250 km2 of eligible forest
    takes the pooled rate of its ecodivision. The drawn year gives the unit the share of its open forest (an eligible
    class, no event yet, at or over the minimum age) that had the event that year, written as a Transition Multiplier Value
    by ecodivision, state class, iteration and year. It is a rate on what stands, so the area falls as forest is used up
    and returns as it regrows.
  - *Where.* Three things read from the Build's own yearly maps place it, and none changes the amount: a **surface**
    (a logistic GAM of where the events fell on tree canopy cover, the temperature, precipitation and vapour pressure
    deficit normals, elevation and slope; scaled to average 1 in every unit); the record's **patch sizes** as a
    Transition Size Distribution, as fire has; and **spread** from the die-off of the three years before, as an ST-Sim
    adjacency multiplier on the new state attribute Recent Mortality (1 on a disturbed softwood class for three years
    after the event), fitted as the ratio of what happened to what the rate and the surface alone give.
  - *Settings* (a new page, Projection > Mortality, `ui/MortalityProjectionView.cs`; the Build's Mortality page keeps the
    historical settings): Historical rates or Off; the years drawn together; the event's own reference years (blank = the
    Run Settings reference period); Clustered or Random cells. A Projection Transitions row for the group set to None
    also switches it off. The settings have a sheet of their own because a Projection Setup's row on the Build's sheet
    would hide the Build's.
  - *Outputs.* The stage 9 log gives the reference years' mean rate beside the whole record's, the surface's skill, the
    patch sizes and the spread curve; Projection Rates lists the units and Projection Schedule the drawn blocks (sampling
    set Mortality).
- `tests/unit-mortality.R`: 32 checks of the block draws, the rates, the patch sizes, the surface and the spread curve.

### Changed

- Stage 10 keeps the adjacency rows it does not make itself (it replaced the whole sheets), so the mortality group's
  survive a Projection Setup.
- **The mortality group gets maps.** It was never one of the mapped groups, so a run gave its area in the tables and no
  maps. It is now in `defaults/stockflow/main-transition-groups.csv` (a new library's transition output filter has its
  maps and average probability maps on), and stage 9 turns both on in the filter of a library made on 2.0.0 or 2.0.1
  when the event is projected. (Average probability maps are still not written for any group: ST-Sim's Spatial Average
  output option is off and the package does not set it.) A historical run of such a library still has no maps of the event unless the group is
  ticked on the ST-Sim transition output filter.

## 2.0.1 - 2026-11-24

A patch: pages only. No library update is needed; a library on 2.0.0 opens as it is.

### Changed

- **Scenario pages grouped by the scenario that reads them, each group with its settings and then its results.** Under LUCAS
  Core, in this order: **Data Download** (the page and Download Results); **Build** (Study Area, Build Options, Stand Age,
  Forest Cover, Climate Options, Growth Curve Options, Minimum Harvest Age, Natural Change, Mortality, then Carbon
  Assumptions, Crosswalks, Fitted Curves and Build Results inside it); **Projection** (Run Settings, Transitions, Spatial
  Allocation, Fire, Fuel Treatments, Forest Management, Management Actions, Projection Climate, then Projection Results);
  **Figures and Analysis** (Run Figures, Compare Runs, Wood Products, then **Figures** with the Build, Run, Compare and Wood
  Products figures together, and **Summary Tables**); **Data Release** (Release Information, Model Record, Data Release and
  its results). Data Sources Used and Validation, which every stage writes, close the list. Natural Change and Mortality,
  which the Build reads, moved out of Projection to sit after Minimum Harvest Age; Build Results now holds the Build's own
  tables only, where it held every stage's. SyncroSim shows the same tree on every scenario, so a group's name says which
  scenario its pages belong to.

- **Mortality has a page of its own** in place of the standard grid: what the event is and where it applies, the event on or
  off, the two ways of placing it on the grid with what each means for a run, the canopy-loss lines with a table of the line
  shipped for each ecodivision and the boxes that replace them, the minimum stand age, and the data the Build needs.
  `ui/MortalityView.cs`.

## 2.0.0 - 2026-11-24

A major version number for a reason of arithmetic, not of scale: SyncroSim records a library's schema as major.minor read as
a number, so the minor after 1.9 cannot be 1.10 (it reads as 1.1, below 1.9, and no update would run). The 2.0 library update
adds the transition type Mortality: Drought and Insects with its group Mortality, and the emergent wetland flow types with
their groups, orders and output filters. A library keeps running on its earlier Builds; both changes come with its next
Build. The Mortality sheet is a new table, which SyncroSim adds by itself.

### Added

- **Drought and insect mortality in the historical period.** A new transition type, **Mortality: Drought and Insects**, for a
  stand that loses most of its live trees to drought, insects or disease with no fire and no cutting. Stage 6 maps it at 30 m:
  a pixel of softwood forest (Annual NLCD forest with tree canopy cover of 20% or more five years before) where LCMS shows its
  Insect, Disease or Drought Stress class or Desiccation in the five years to the year, tree canopy cover has fallen by at
  least the line of its ecodivision, and neither MTBS nor LCMS shows fire, tree removal or another named cause from five
  years before to the year after; the first such year. `src/mortality.R`.

  The line is shipped per ecodivision in `defaults/transitions/mortality-lines.csv`, set so the share of softwood forest
  flagged matches FIA's share of stands that lost 70% or more of their live carbon between visits (the stands the FIA stem
  turnover fit left out): 0.31 for the Temperate Steppe Mountains, 0.25 for the Marine Mountains, 0.40 for the Mediterranean
  Mountains, a pooled 0.33 in the other eight western ecodivisions, and 0.47 for pinyon/juniper everywhere in the West. An
  ecodivision with no line has no event: east of the western ecodivisions the rule finds almost nothing, and FIA's heavy
  conifer mortality there is mostly weather, competition and unknown causes, not insects.

  Placement on the grid: each year the cells are ranked by their share of flagged pixels and taken from the top until their
  area equals the year's flagged area, then written as 1 and 0 in the transition spatial multiplier, so every iteration of
  the historical run has the same die-off. Area that does not fill a whole cell carries to the next year; area flagged on
  cells whose class has no pathway lands on the next-ranked cells; a cell with fire, harvest or land-use change that year is
  not chosen. The record runs from 1990 to 2023 (tree canopy cover starts in 1985 and the rule looks five years back); the
  first year also holds the die-off of the years before it, which is dealt by rank over 1986 to 1990. On the Southern Sierra
  Nevada pyrome at 300 m the Build placed 237.8 km2 of 257.9 km2 flagged (peaking at 32, 48 and 33 km2 in 2016 to 2018), and
  a historical run realized 99.4% of it.

  A Build needs USFS Tree Canopy Cover, LCMS, Annual NLCD and the USFS forest type groups for the study area; it stops and
  says so if a study area in the West lacks them. A library without the new type (one not yet opened with this version)
  builds as before and says so.

- **Mortality sheet** (scenario, beside Natural Change): the event on or off, placement (ranked selection, or the flagged
  share as a probability, as fire and harvest are), a canopy-loss line to use in place of the shipped ones, the same for
  pinyon/juniper, and the minimum stand age (20 years). It uses SyncroSim's standard grid; a page of its own is to follow.

- **Carbon of the event.** 83% of each live tree pool (the mean loss of FIA stands over the 70% line) moves to dead pools and
  nothing is emitted: stems and branches to snags, foliage to litter, roots to the dead root and litter pools. The cell goes
  to its forest type's Disturbed class with its age reset, as after high-severity fire, and returns to forest by the same
  rules. The shares are a third disturbance, **Drought and insect mortality**, on **Carbon Assumptions > Disturbance Flows**;
  a sheet filled before this version takes the preset's rows.

- **Data Download: tree canopy cover for all of CONUS** (Home layout National): the yearly zips of the USFS raster gateway,
  or the same zips saved by hand in `supplied` under the home, are unpacked into the national copy (about 230 GB).

- Build figures: the disturbance history gains the area of mortality by year. Run figures: the Insect category of carbon
  loss by cause is named Drought and insects.

### Changed

- **Emergent wetlands: structure brought onto lucasWet's (the Barataria model).** Aboveground litter feeds the soil in both
  emergent classes of every ecodivision (28% of the litter's loss in estuarine marsh, 36% in palustrine, out of the emission
  share). Soil CO2 and CH4 are released at flow order 6.6, after the year's litter arrives, on flow types of the emergent
  classes' own (Emission Emergent: ..., Decay Emergent: ...); forested wetlands keep the wetland flow types. Litter and soil
  losses share one temperature response, the new group Q10 Wetland Flows (1.5); the methane Q10 is 2.57 (was 3.83); Q10
  Wetland Soil stays for forested wetland soil CO2 (2.0). All 38 budgets are refitted (`tools/make_emergent_wetland.R`): NPP,
  pools, burial and methane are unchanged. Stage 3 falls back to the earlier flow types in a library without the new ones.

- The three unused Insect transition types, the Insect group and their distribution and external variable entries leave the
  package's lists. A library keeps its own.

### Known limits

- The mortality event is in the historical period only; projections of it are to follow. A projection keeps the group off.
- The event is not mapped in the eastern ecodivisions.
- In the Mediterranean Mountains the amount matches FIA but a check of where the events fall around FIA plots was
  inconclusive (19 stands over the line).
- `tools/make_carbon_presets.R` is out of date: rerunning it removes rows that later tools added to the presets.

## 1.9.0 - 2026-11-24

A minor version: the 1.9 library update adds the PRISM Grid choice to the Climate Options and Data Download sheets. It writes
no value, and no value means 800 m, so an existing library reads PRISM on the 800 m grid at its next Build. That Build stops
at stage 2, saying what to do, until the library's PRISM folder holds the 800 m grids: run a Data Download with PrismFolder
(about 36 GB for 1985 on), or set PRISM Grid to 4 km on the Climate Options page. Results already made are not changed.

### Changed

- **PRISM temperature and precipitation on the 800 m grid.** Stages 2, 3 and 7 read PRISM on its 800 m grid (file names
  `us_30s`) where they read the 4 km grid (`us_25m`). **Climate Options > PRISM grid** picks 800 m (the default) or 4 km, and
  the same choice on the **Data Download** page picks the grid to fetch. A PRISM folder holds either grid or both, each in its
  own subfolders (`annual-us30s`, `monthly-us30s`, `normals-us30s` beside `annual-us25m`, `monthly-us25m`, `normals`), so a
  home that already holds 4 km keeps it and earlier versions still read it. A Build whose folder lacks the grid chosen stops
  and names both ways out. The stage log, Data Sources Used and the Model Record name the grid read. Stage 11 reads no PRISM
  (each LOCA2 year is set against the same run's own 1991-2020 normal) and is unchanged. `src/prism.R`.

  What moves, from stages 2, 3 and 7 run at both grids on copies of the Yellowstone and Great Dismal Swamp libraries: growth
  curve parameters by 0.02% on average (largest 0.8%) and decay rates by at most 0.1%, because they use ecodivision means,
  which agree to 0.012 C and 0.22%; the forest growth multiplier by 0.3 to 0.4% per cell and year on average (1 to 2% at the
  99th percentile), the grass and shrub one by 0.5 to 0.8% (2 to 4%); a year's study-area mean by up to 2.6%. Stage 7 takes
  the same time (3.6 against 3.2 minutes, 9.4 against 8.8).

- **Tree-ring and RAP fit coefficients refitted on the 800 m grid.** The same 1,288 tree-ring sites (1896-2023) and 2,703
  grass and shrub window fits (1986-2023), with PRISM read at 800 m. Tree ring: no coefficient moves by more than 0.007, and
  the leave-one-site-out error is 0.2595 where it was 0.2600. RAP fit: refitted at 4 km the table comes out as it was, and at
  800 m the coefficients move by 1 to 4% of their size, R2 0.232 where it was 0.233. In stage 7 the two tables change forest
  growth by under 0.1% per cell and year and grass and shrub growth by about 0.35%. A Build set to 4 km uses the same tables.
  `defaults/climate/tree-ring-coefficients.csv`, `rap-climate-coefficients.csv`; the fits take `PRISM_GRID`.

- **Data Download: PRISM.** At 800 m a region asks for annual tmean and ppt, their normals and monthly ppt (about 36 GB for
  1985 on, where 4 km was about 2 GB), kept whole at the top of the home. All of CONUS (Home layout National) takes ppt,
  tmean, tmax, tmin and vpdmax, annual and monthly, with the monthly normals (140 GB for 1978-2025). A zip already under the
  home in `climate/prism-800m-source` or `supplied/prism-800m` is unpacked from there and not fetched, whatever its year. The
  800 m grids are added beside a home's 4 km ones, not as a new edition.

- **Data Download: a dataset that grows keeps its checksums.** Adding files to a dataset recorded before (PRISM years, LOCA2
  runs) no longer checksums every file again: a file at its recorded size and time keeps its recorded checksum. Adding 83
  years to the 156 GB PRISM copy took 2 minutes to record where the first recording took 41.

- **Coastal cells take their climate from the same distance at either grid.** Stage 7 and stage 11 fill land the climate grid
  leaves empty at the coast from neighbouring cells. The reach was two cells of the source grid, 9 km for PRISM 4 km but under
  2 km for 800 m; it is now about 9 km whatever the grid (LOCA2: two cells, as before). `to_grid` in `src/climate.R`.

## 1.8.1 - 2026-11-22

A patch: no library update. An existing library keeps its own number of merge threads (library properties, System >
Multiprocessing > Spatial); set it to 8 by hand to merge tiles as a new library does.

### Changed

- **A new library merges tiles on 8 threads.** SyncroSim starts a library with 2 threads for merging the tiles of a spatial
  multiprocessing run (library properties, System > Multiprocessing > Spatial). Timed on Olympic, 17 grid tiles over 10 years,
  every map on: 2:29, 1:49, 1:21, 0:57, 0:50 and 0:51 on 1, 2, 4, 8, 16 and 32 threads, so 8 halves the merge and more adds
  little. A library made in Studio or by `tools/new-library.R` now starts with 8; a value someone has set is left, and an
  existing library keeps its own (set it by hand). Of what is left of the merge at 8 threads, maps are about 40% (0:57 with
  every map, 0:36 with state class and age maps only, 0:35 with none) and the rest is the tables. `MergeThreads` in
  `ui/LibrarySetup.cs`.

- **Grid tiles: the gain stage 1 states, timed again on version 1.8.** With the Tertiary Stratum list short, a job's fixed cost
  fell from about a minute a simulated year to about 17 seconds. The first 5 years of the Olympic historical run (150 m,
  275,745 cells, 112 cores), 1, 2, 4, 8, 16, 32, 60 and 100 grid tiles: 15:32, 8:32, 5:46, 3:52, 3:01, 3:27, 5:36 and 8:39.
  The best number of tiles did not move (it depends on the cost of a tile's cells and of merging it, not on the fixed cost),
  so automatic is still the square root of the land cells in thousands; the gain at 16 tiles went from 2.6 times to 5.1, and
  stage 1's log line now says so. Past 60 tiles the merge takes longer than the jobs (3:56 against 3:34 at 100). The full 39
  years on 17 tiles: 21:30 (jobs 13:52, merge 7:24), where it was 57:49. `GRID_JOB_S` in `src/shared.R`; User Guide Table 5.2.

## 1.8.0 - 2026-11-22

A minor version: the 1.8 library update shortens a library's Tertiary Stratum list to the strata its Builds use when the
library is opened with this version. Runs are faster from the next one on; no Build needs to be run again.

### Changed

- **The Tertiary Stratum list holds only the strata Builds use, which makes every run faster.** A library listed every unit of
  every Stratum Source as both a secondary and a tertiary stratum, 10,235 of each. ST-Sim's state class and transition
  summaries do work at every timestep for every secondary and tertiary pair the project defines, present in the run or not:
  about 43 seconds a job a timestep here, whatever the job's cells, which also capped what tiles could gain. Either list
  short is enough, since the cost is the two multiplied (timed with 10,235 and 10, 14 and 10,235, and 1,000 each: all as
  fast as 14 and 10). So the secondary list stays whole, as the unit list of the Study Area page and the other unit pickers,
  and the tertiary list, which only names tertiary strata, starts empty: stage 1 adds the units on each Build's tertiary
  strata map and logs them. The library update of this release removes the unused tertiary strata of an existing library,
  keeping every one that a table names or a Build result lists in its Strata Summary. Timed on the Olympic park and forest
  (150 m, 275,745 cells, the first 5 years of the historical run, every summary on): one job 18:47 before and 15:32 after;
  16 grid tiles 7:09 and 3:12, which is 5.9 times faster than one job where it was 2.6. Found by elimination: not map
  writing, the stock and flow tables, the multiplier lists, the flow multiplier table or job start-up, and ST-Sim's option
  to omit the secondary and tertiary strata from the summaries does not avoid it. Reported to the SyncroSim developers.
  `strata_to_define` in `src/strata.R`, `define_tertiary_strata` in `src/shared.R`, `Update_1_800`, `tests/unit-strata-define.R`.

### Added

- **Grid tiles for spatial multiprocessing.** Tiles were whole units of one strata level, so a run could not finish before its
  largest unit: with Land Manager as the secondary strata Olympic National Park holds 59% of the land, and two tiles were the
  most that helped. Build Options, **Spatial multiprocessing**, now offers **Grid: blocks of equal land cells** beside the
  three strata levels: the land is cut into rectangles of the model grid that each hold about the same number of land cells,
  whatever the strata. The size follows cells, not km, so the same number of tiles suits a 30 m and a 150 m model. Automatic
  takes the square root of the land cells in thousands (17 tiles for Olympic's 275,745 cells, 32 for a million), capped by
  the cores. Grid tiles split strata units, so they are for runs with no targets: the historical run, whose change comes from
  maps. A projection on a Build with grid tiles uses whole Secondary units, or the tiles of its Run Settings (stage 9 says so).
  Timed on the first 5 years of the Olympic historical run (112 cores): one job 18:47; 2, 4, 8, 16, 32 and 60 grid tiles
  12:02, 9:25, 7:24, 7:09, 8:03 and 10:35. A job costs about a minute a simulated year whatever its cells, which caps the
  gain at 2.6 times here; merging the tiles costs more with every tile (0:49 at 16, 2:28 at 60) and is quicker on more merge
  threads (32 tiles: 2:34 on 1 thread, 0:51 on 8). Square tiles of a fixed size were tried and were slower: 8:59 for 16
  squares against 7:09, and 18:56 for 48 small squares on 16 jobs. A list value of an existing setting, so a library needs no
  update. `grid_tiles` and `auto_grid` in `src/shared.R`, `tests/unit-grid-tiles.R`.

## 1.7.0 - 2026-11-21

### Added

- **Land Manager and Land Designation as strata, and a study area of units of several kinds.** A study area such as Olympic
  National Park, Olympic National Forest and the wilderness areas in them could be named only one kind of unit at a time, and
  no one strata source told park from forest or wilderness from the rest. Two new Stratum Sources are stacks of the others: a
  cell takes the unit of the first source in the stack whose polygons cover it. **Land Manager** (National Parks, FWS Refuges,
  National Forests, DoD Installations, Tribal Lands, then the Federal Lands owner classes) is meant for the secondary strata,
  and **Land Designation** (Wilderness, BLM National Conservation Lands, then Not designated wilderness) for the tertiary, so
  a cell keeps both its manager and its designation. A stack has no polygons or units of its own (`Stack` and `StackRest` in
  `defaults/strata/presets.csv`); stage 1 logs how many cells each source gave. On the **Study Area** page the units may now be
  of several kinds: choosing another kind keeps the units already chosen. Olympic park and forest at 150 m: park 162,724
  cells, forest 112,966, six wilderness areas and 104,623 cells not wilderness. A library made before this needs the two
  rows in Stratum Sources: the library update of this release adds them to every library that lists the sources they are made of. A library from
  before the public-lands sources (9 Stratum Sources) is left as it is: `tools/new-library.R <library> --rebuild-strata`
  adds those sources, then `tools/add-strata-stacks.R` the two stacks.
  `src/strata.R` (`strata_stack`, `strata_cover`, `strata_units`), `tests/unit-strata-stack.R`.
- **A study area from your own boundary file.** The study area was named units only (parks, forests, states, watersheds).
  The **Study Area** page now also takes a file of polygons: a shapefile, GeoPackage, GeoJSON, KML or zipped shapefile, in
  any projection. Its polygons, taken together, are the study area in place of named units (choosing a file removes the
  units chosen), and a cell is in when its centre is. A **Study area name** on the same page is used in logs and figures
  and, with a short code of the outline, for the Data Download's region folder (blank = the file's name; the Data Download
  page's Region name still overrides it). The primary strata stay the FIA ecodivisions and the secondary and tertiary strata
  are whatever Build Options names; no unit is removed as not named, since none is named. The file is read where it is (a
  path, as the other files a user names are), and a Build stage's record counts its content, so an edited boundary runs the
  Build again. Stage 1 keeps the outline with the Build result (**Build Results > Study Area Boundary**: its name, the
  file it came from with its SHA-256, its area, and the outline as GeoJSON), so later stages and figures read that copy,
  the model record names the boundary, and a data release carries it as `model/study-area-boundary.geojson`. Stops with what is wrong: no projection, no polygons, outside the lower 48 states. A sheet of its own
  (`StudyAreaBoundary`), so a library needs no update. `boundary_polygon` in `src/strata.R`, `study_boundary` in
  `src/shared.R`, `tests/unit-study-boundary.R`.
- **A Build takes its study area from the Data Download it depends on.** The units were typed twice, once for the download
  and once for the Build. A Build scenario whose Study Area page is empty and that lists the Data Download scenario as a
  dependency now runs with the download's units (SyncroSim's own dependencies hand them over; no download is run). Stage 1
  logs which scenario the study area came from, and the Build's Study Area page lists the units and names that scenario in
  place of "all of CONUS". Units chosen on the Build's own page replace them.
- **Units the study area does not name leave it.** Where boundaries disagree, a study area of named units picked up slivers
  in a slot: 2 cells of a wilderness nobody named, 1 cell of another owner class, 54 cells no manager polygon covers. In a
  slot the study area names units of, stage 1 now removes the cells of a unit that is not named, and of the slot's uncovered
  class when that holds under 0.1% of the land (Not designated wilderness, most of a forest, stays). A unit not named that
  holds 1% of the land or more is kept and logged: it is the land of a named unit of another kind (a named wilderness inside
  a forest that was not named). A slot the study area names no unit of (states or watersheds under a park) is left alone.
  The log names each unit removed with its cells. Always on. `strata_unnamed` in `src/strata.R`.
- **A Build run again does not repeat the stages that would give the same result.** SyncroSim has no resume: a Build that
  failed at stage 6 ran stages 0 to 5 again (40 minutes on Olympic). Each Build stage now keeps a record of its run: the
  tables it read (by checksum; a file by its content), the Data Sources files it read (size and date), the package files it
  used (by content), the tables it wrote and the lines it logged. The next run of the same scenario looks at its newest
  earlier results, failed ones included, and a stage whose record matches copies its tables into the new result, repeats its
  log lines, and ends; anything else and the stage runs, and the log says what changed. A stage after one that ran again is
  still reused when that one wrote what it wrote before. **Build Results > Build Stages** lists each stage as Ran or Reused
  from result N; **Build Options > Rebuild every stage**, a tick box at the top of the page, turns the reuse off. Both are sheets of their own, so a library
  needs no update. Of the Data Sources page a stage counts only the datasets it reads, so a path put right for stage 6 runs
  stage 6 and copies the rest. A stage checks its inputs in the library file (SQLite), not through a SyncroSim process a
  table, so a copied stage takes well under a minute: stages 0, 1 and 5 of a Great Dismal Swamp Build at 150 m took 16
  minutes, then 2 run again unchanged. A change to the project's definitions runs every stage again.
  Not seen by a record: a change to R or its packages. User Guide section 4.6. `src/resume.R`, `tests/unit-resume.R`,
  `tests/phaseZ33-build-resume.R`.
- **Stand age matched to the study area's FIA plots.** The age maps can misread a landscape's age structure: Olympic National
  Park starts with 40% of its forest under 80 years in TreeMap and in NASA CMS, where the park's 104 FIA plots have 18%, and
  it started at 74% of its carbon capacity. Stand Age page, **Match the age map to the FIA plots** (off by default): within
  each forest type the cells keep the map's order from youngest to oldest and take the plots' ages at the same rank (the
  newest visit of each plot inside the study area, its stand age moved to the start year). A forest type with fewer than 30
  plots (a setting) is matched with the other such types to all the plots; too few plots in all and nothing is matched.
  Olympic: the median forest age goes from 152 to 233 years, and live carbon from the growth curves alone from 63 to 80 Tg C.
  The setting is a sheet of its own, so a library needs no update. Build Results > Stand Age Matched to FIA Plots.
- **Build Figures: Forest stand age.** The share of the forest in each stand age class in the age map, on the study area's
  FIA plots and in the Build, and the median age by forest type; drawn whether or not the matching is on (stage 5 writes
  Build Results > Stand Age by Age Class).
- **Run Figures: Forest stand age (maps) and Forest by stand age (chart).** Stand age of the forest cells in the first and
  last year of a run, the share of the forest in each age class in those years and the median age by forest type.

### Changed

- **Carbon capacity: a forest cell's capacity follows its stocking.** With stocking on (Forest Cover page), the capacity of a
  forest cell is scaled by the same combined multiplier as its growth and its starting stock (site productivity times
  stocking), not by site productivity alone. The model grows a cell to its type's curve times the multiplier, so against the
  unscaled capacity an open cell never closed its deficit and a dense one overshot. Olympic National Park: forest over 200
  years stood at 0.90 to 1.27 of its capacity by cell, now 0.94 to 1.02; the total moves little (101.5 to 103.3 Tg C).
  It assumes today's canopy is the density the site can hold. Takes effect when stage 8 is rerun.

### Fixed

- **Initial Conditions: a forest type with no replacement-fire interval on the map stopped the Build.** Stage 5 required a
  LANDFIRE return interval for every ecodivision and forest type; one cell of Western Oak in the Marine Mountains of the
  Olympic park and forest Build had none, and the Build stopped after 18 minutes. Such a pair now takes the median of its
  forest type in the other ecodivisions, or of every type (the rule stage 3 already used), and the log names it.
- **Data Download: MTBS in a region its yearly mosaic does not reach.** A year's burn severity mosaic is only as large as
  that year's fires (1993 ends south of the Olympic Peninsula). Such a year is now an empty file for the region, not a
  failed dataset.
- **Stage 6: a 30 m file that does not reach the model area** reads as no data there (no fire), where it stopped the Build
  with "extents do not overlap" (Olympic: seven MTBS years are a strip along the region's edge).

## 1.6.0 - 2026-11-19

A minor version: Data Sources gains the USFS Tree Canopy Cover folder, which a library gets from the 1.6 update when it is
opened with this version. The other new settings and outputs are sheets of their own. Nothing changes in a library until a
Build is rerun, and the new options are off by default: forest by tree canopy cover, recovery by canopy and stocking are
chosen on the Forest Cover page. A Build made before this version has no carbon capacity until the Build (or its stage 8)
is rerun; runs already made on that Build can then be drawn against it.

### Added
- Forest by tree canopy cover (stage 5, `src/forest-cover.R`; new page **Forest Cover**, `ui/ForestCoverView.cs`): an option for
  what starts as forest. Annual NLCD maps much open western forest as shrub or grass: in 2016 it has 44% of Yellowstone's
  land and 66% of the Northern Sierra Nevada pyrome's as forest or woody wetland, where FIA has 83% and 85%.
  - **The rule.** With *Annual NLCD and tree canopy cover*, a natural cell NLCD maps as barren, shrub or grass in the start
    year starts as forest, of the forest type map's type and the age map's age, when at least half of its 30 m pixels have
    tree canopy cover at or over the threshold (blank = 10%) in the start year and, by default, forest as their LANDFIRE
    BpS. At 10% on BpS forest the 30 m rule gave 85.8% forest in Yellowstone and in P26 and 57.5% in Great Dismal Swamp in
    2016, against FIA's 83.3%, 85.3% and 52.1%. Without the BpS gate 10% takes in most western shrubland (about 90%).
  - **Cells that become forest:** a share of the cell's pixels (default 0.5), or **Area-matched**: per secondary stratum
    unit, only as many cells as bring the Build's forest area up to the 30 m rule's, the cells with the most canopy first.
  - **What it leaves alone.** Annual NLCD stays the default. Forest NLCD maps is never removed, and every other class still
    comes from NLCD.
    A canopy cell is forest from the start, so the regrowth, disturbed-start and reforestation rules do not touch it.
  - **Recovery (stage 6).** With the canopy rule on, a disturbed forest cell is also on in the Forest Return map of the year
    its share of pixels at the recovery threshold has been at or over the cell share for two years running, both after any high-severity fire or clearcut of the cell, beside NLCD's
    forest two years running and the LANDFIRE 2016 witness. The recovery threshold is its own (blank = 40%): the canopy
    product reads about 20% on forest that has just burned at high severity (Yellowstone 1988: 97% of the pixels still at or
    over 10% in 1989), so the start-year 10% would return it the next year. At 30% shrub regrowth passed as forest in P26 (median return 4 years after high-severity fire); at 40% the return matches the projection curve. It reads the canopy of every year of the Build.
    *NLCD forest only* on the page turns it off. Not changed: the projection's return chance by age, still fitted to NLCD
    and LANDFIRE (`tools/fit_post_disturbance.R`).
  - **Stocking (stage 8; off by default).** *By the cell's tree canopy cover* on the Forest Cover page multiplies a forest
    cell's starting live and dead carbon and its growth by its mean canopy over the mean of the mature forest (30 years or
    more) of its type and ecodivision, within 0.3 to 2.5 and with a mean of 1 in each group. The curves are FIA's average
    over all forest land, so the total is about right and its place is wrong: against TreeMap 2016, undisturbed P26 cells
    under 20% canopy started with four times TreeMap's carbon and cells over 70% with two thirds of it. It multiplies with
    the site productivity multiplier (correlation with canopy 0.09 in Yellowstone) in the Site Productivity flow multiplier.
    Young forest and other land take the mature forest's near them; a cell keeps its multiplier through a fire or a cut; the
    carbon capacity is not scaled. Works with either forest definition. Build Results > Forest Stocking and its maps.
    Where the Build has TreeMap 2016 and the canopy of 2016, carbon follows canopy along a saturating curve fitted to
    TreeMap per forest type (on mature forest with no fire perimeter or canopy loss since the start year); otherwise in
    proportion to canopy.
  - **Data.** USFS Science Tree Canopy Cover v2025-6 (30 m, 1985 to 2023) is a new dataset on the Data Download page (USFS
    Tree Canopy Cover), the region read out of each year's zip, and a new folder on the Data Sources page
    (`TreeCanopyFolder`). The new Data Sources column needs a library update, so this is a minor version.
  - **Outputs:** Forest by Tree Canopy Cover (cells made forest, by forest type and NLCD class) and its map (the share of
    each cell's pixels that pass the rule); the start-rule map of Build Figures gains the class Forest by tree canopy cover.
  - **Forest Area Check (FIA):** every Build now compares its forest share of the land in the start year with FIA's forest
    land share for the study area (the newest visit of each plot, with a standard error), in the log and as a Build result,
    so the threshold and cell share can be tuned. On a coarse grid the majority rule adds forest: P26 at 500 m has 6.5 points
    more than the same rule gives at 30 m.
- Carbon carrying capacity (stage 8, `src/capacity.R`): what each cell would hold in live biomass, dead wood and litter
  under its potential natural vegetation and natural fire regime, as a yardstick for historical runs and projections.
  - **Definition.** The natural-regime mean: for each ecodivision and forest type, the type's stock curve after a
    high-severity fire (stage 4) averaged over the stand ages of a landscape burning at its replacement-fire return
    interval (the one the spin-up used), a stand burning with the same chance every year. The old-growth end of the curve
    is kept as an upper bound. Soil is not counted (the model's soil starts from gNATSGO, which carries the land's use).
  - **Potential vegetation.** A cell that is forest today keeps its type. LANDFIRE Biophysical Settings decide where land
    is off its potential: developed and farmed land takes the BpS mix of forest (the type stage 5 says the cell would
    reach), grassland, shrubland and bare ground. Natural grassland, shrubland and barren land keeps its own class (the annual
    NLCD maps these groups from satellite observations, BpS is a modeled product); the new page Carbon Capacity
    Options (Carbon Assumptions; two choices, each explained; `ui/CarbonCapacityView.cs`) can count it as forest on its BpS
    forest share instead.
    `defaults/landcover/bps-groups.csv` gained a `NonForestCover` column for this. Without a BpS file the
    capacity of developed and farmed land is its starting stock, and the log says so.
  - **Build outputs:** Carbon Capacity Summary (by ecodivision, secondary stratum and land cover at the start), Carbon
    Capacity by Type, and Carbon Capacity Maps (capacity, upper bound, its live biomass part, starting stock, forest share).
  - **Run Figures (stage 13):** a figure of the run's stock against the capacity, its share of the capacity, and the
    deficit by cause in the first and last year (land use; natural non-forest cover on land counted as forest; disturbed land
    waiting to return; and, on land in its potential cover, live biomass apart from dead wood and litter), a map figure, and
    the sheet Run Carbon Against Capacity (one row per year).
  - **Compare Runs (stage 14):** a figure of each run's share of the capacity and last-year deficit by cause, and the sheet
    Compare Carbon Against Capacity.
  - **Limits:** stand-replacing fire only; today's forest type taken as natural; fixed at the Build's historical climate.
    A full BpS to forest type group crosswalk, as a user choice, is to-do 69 in `docs/ui-improvements.md`.
  - `dev/capacity/check-library.R` computes the capacity of an existing Build result outside SyncroSim (read-only) and
    draws a run against it.

- Stand age (stage 5, `src/stand-age.R`; the new page LUCAS Core > Stand Age, which holds the options and, under Manual settings, the ages by forest type and the stand age raster).
  - **A cell's stand age** is now the age of the 30 m pixel at its centre (a cell whose centre pixel has none takes the mean
    of its pixels that do). It was the mean of the cell's pixels, which leaves a landscape short of young and old stands;
    Stand Age can set the mean again.
  - **Forest burned between the start year and the age map's year** (NASA CMS 1990, TreeMap 2016) showed in the age map as
    what grew back or as its unburned remnants. A forest cell inside an interagency fire perimeter of those years now takes,
    in order: the user's stand age raster; the user's age for its forest type (Manual settings); NASA CMS 1990 where it saw
    the stand before its fire (a TreeMap Build); else the percentile (default the 75th) of the ages of unburned forest of
    its type in its ecodivision. Stand Age can keep the age map's value instead.
  - **Forest clearcut in those years** gets the same rules in stage 6, which has the harvest maps (a cell counts once its
    chance of a clearcut reaches one half; the percentile is of forest that neither burned nor was cut). Until now such a
    stand was only raised to its minimum harvest age at its cut, which still applies after. Its table is Stand Age Summary:
    Cut Stands; stage 5 saves the maps stage 6 needs as Stand Age Maps.
  - **A stand age raster** (optional, with the year of its ages) sets the age of every forest cell it covers.
  - **Stand Age Summary** (Build Results) lists, by forest type and rule, the cells, their mean age and the age map's.
  - **This changes a Build's starting ages and carbon** wherever fires fall between the start year and the age map's year,
    and, through the centre pixel, everywhere a little. Yellowstone at 300 m (TreeMap ages): 49% of forest cells are inside
    a 1986-2016 perimeter and go from a mean of about 100 years to 140; the land starts at 90% of its carbon capacity
    instead of 86%. To reproduce an earlier Build, set Stand Age to the mean of the cell's pixels and to keep the age map's
    value.

### Tests
- `tests/unit-capacity.R`: the regime weights and mean against hand values and their limits, the table by type, the BpS
  cover lookup, the cell rules under both settings of the option, and the run side (series, deficit by cause).
- `tests/unit-stand-age.R`: the options, the manual ages by forest type, the percentiles of the unburned forest, and the order of the
  rules.

## 1.5.5 - 2026-11-19

No library update.

### Fixed
- Projection Climate (stage 11): a climate scenario made before 1.4.0 could not be run again. Its CO2 betas table holds the
  defaults of `Shrubland: Post Fire Shrub`, a class retired in 1.4.0 that existing libraries keep in their lists, and the stage
  failed the check "every CO2 Betas row names a class that grows". A row for a class with no CO2 response (a retired class, or
  one that is not forest, shrubland, grassland, wetland or agriculture) is now left out and named in the run log. No cell is in
  such a class, so results do not change (`src/11-projection-climate.R`).

## 1.5.4 - 2026-11-19

No library update.

### Fixed
- Projection Climate page: **Rescan LOCA2 folder** stopped Studio with "Object cannot be cast from DBNull to other types" when
  the folder held runs that the project's lists did not have yet (for example after a Data Download of more models). The rows
  a rescan adds to the scenario, model and member lists had no id until the library was saved, and the page read the ids at
  once. Each new row now takes the library's next id, and the page skips a row without one (`Merge` in `ui/Loca2Lists.cs`,
  `Read` in `ui/ProjectionClimateView.cs`).

## 1.5.3 - 2026-11-19

No library update. There is no 1.5.2 release.

### Fixed
- Data Download: LOCA2 for a study area in the west. UCSD's server now refuses every folder of its regional files
  (`CONUS_regions_split`, HTTP 403, seen 2026-11-19), so a study area inside the "west" cut found no listing and the log said
  "no ... files" for every model, variable and run. A run whose regional folder lists nothing is now taken from the CONUS
  files (`NAmer`), which the stages already crop to the study window. They are larger: about 9 GB a model and scenario
  (the historical run about 3.9 GB, each SSP about 5.3 GB). The log says once that the CONUS files are taken, and a run that
  still finds nothing reports the server's answer and the address tried. If UCSD reopens the regional files they are used
  again (`H$Loca2Folder` in `src/download-sources.R`).

## 1.5.1 - 2026-11-18

No library update: the new Wood Products parameters are in a sheet of their own (Wood Products Future), which a 1.5 library
gains when it is opened with this version. Existing Wood Products scenarios and their results are unchanged.

### Added
- Wood products futures (stage 18). The Wood Products page has a group "A different wood products future": a few parameters
  that move harvested carbon from one path to another from a start year on, to explore, for example, a move to longer-lived
  products or to more bioenergy. Left blank they reproduce the earlier results exactly (the model is not touched when none
  is set). They act on top of the parameter draws, so the interval stays and the band moves, and none adds or loses carbon.
  - **Apply from year** (blank: the projection's first year; a historical run: its first year) and **Fully reached by year**
    (blank: at once; otherwise a straight-line ramp).
  - **Shift to long-lived products** (0 to 1, default 0): that share of the carbon bound for paper and for end uses with a
    half-life of 12 years or less goes to building end uses (67 years or more) instead, in the building mix of the year, and
    is solid wood from there on.
  - **Product lifetime multiplier** (default 1): multiplies every half-life in use, on everything in use from the start year.
  - **Extra share burned for energy** (0 to 1, default 0): that share of the industrial roundwood is burned with energy
    capture in the year harvested instead of made into products. The model does not credit the fossil fuel displaced.
  - **Discarded wood recovered**, **Discarded paper recovered** (defaults: the table's last year, 0.09 and 0.50) and
    **Discards burned for energy** (default 0): the set fates take the values given and the other fates keep their
    proportions in what is left.
  - The run log names each parameter that differs from its default, with the years it applies; the figures' note line says
    when a result used them. A value out of range, or a start year after the run, stops the stage with a message.
  - Code: `wp_levers`, `wp_lever_w` and `wp_lever_fates` in `src/wood-products.R`; the new single-row sheet `WoodProductsFuture`
    (`LeverFromYear`, `LeverFullYear`, `LongLivedShift`, `LifetimeMultiplier`, `ExtraEnergyShare`, `RecoveredWood`,
    `RecoveredPaper`, `DiscardEnergyShare`), shown with `WoodProductsOptions` on the one Wood Products page (data feed
    `WoodProductsPage`).
- Wood Products page: a diagram of where the carbon of one harvest goes. It follows 100 units of harvested carbon of a
  region, wood type and log size for a chosen number of years, with the page's parameters in full effect beside the
  defaults: products in use by class, what has been discarded, recovered products, landfills and dumps, and what has been
  emitted with and without energy capture. It redraws as the parameters change (`ui/WoodProductsFate.cs`,
  `ui/WoodProductsDiagram.cs`).

### Tests
- `tests/unit-wood-products.R`: the levers (no lever set gives identical results; carbon conserved with each; the years
  before the start year untouched; a shift to long-lived products and longer lifetimes raise the stored carbon, more
  bioenergy and burned discards lower it; by-hand cases of the shift, the fates, the ramp and the lifetime multiplier).
- `tests/unit-wood-products-fate.R` (with `tests/wood-products-fate.ps1`): the diagram's C# model against the R model, six
  cases, equal to 1e-9.
- `tests/phaseZ30-wood-products.R`: the stage with blank levers (identical sheets), with a shift, with phased-in bioenergy,
  with every lever and draws, and with bad values.

## 1.5.0 - 2026-11-18

Library update 1.5: opening a library adds the wetland methane flow types, groups, flow order and output filters, the Marsh
Salinity and Methane Uncertainty flow multiplier types and the Climate Options wetland growth choice. A Build made with 1.4
keeps working; wetlands release methane after its next Build (stages 0, 3, 7 and 8; a Projection Climate after stage 11).

### Added
- Wetland methane (to-do 54). Emergent and forested wetlands release part of the carbon their soil and litter already emit as
  CH4 instead of CO2, so no carbon is added or lost: in a normal climate year every pool loses what it lost before, and the
  starting stocks a Build writes are unchanged. This is minor version 1.5: a library gains the definitions when it is opened
  (update 1.5) and the methane with its next Build (stages 0, 3, 7 and 8; a Projection Climate with stage 11).
  - Source pools: soil (BG Slow) and root litter (BG Very Fast) in emergent wetland; in the forested wetland classes also the
    three forest-floor pools (AG Very Fast, AG Fast, AG Slow), because most decay in a forest is on the forest floor (Great
    Dismal Swamp test: 3.6 to 4.1 Mg C/ha/yr from the five pools, about 3.0 to 3.5 of it from the forest floor). Each source pool
    has a CO2 flow of its own (`Emission: <pool> -> Atmosphere (Wetland)`) and a CH4 flow (`Emission: <pool> -> Atmosphere CH4`).
    Estuarine forested wetland has no methane yet.
  - The split: a class's methane fraction is its target (Mg C/ha/yr as CH4) over what its source pools emit, held at 30% of that
    emission (`src/nonforest-solve.R`, `src/flows.R`). Targets by class and region are literature values (SOCCR2 chapters 13 and
    15, the IPCC 2013 Wetlands Supplement, Krauss et al. 2016, Knox et al. 2019, Delwiche et al. 2021, Bansal et al. 2023,
    Arias-Ortiz et al. 2024): `defaults/stockflow/emergent-wetland-regions.csv` (column `CH4`) and
    `defaults/spinup/wetland-ch4.csv`. Where the cap binds a class releases less than its target and stage 3 says so; no package
    target reaches it.
  - Temperature: methane has a Q10 of 3.83 (Yvon-Durocher et al. 2014) and wetland soil CO2 a Q10 of 2.0, in new flow groups
    `Q10 Wetland CH4` and `Q10 Wetland Soil` (`defaults/climate/flow-multipliers.csv`, new column `Q10`); wetland litter CO2 keeps
    the Q10 of its pool. In a warm year the pools lose more and a larger share of it is methane. Soil of every other class still
    has no temperature response.
  - Marsh salinity: an estuarine emergent cell takes the methane target of the salinity zones LANDFIRE EVT 2016 maps in it
    (`defaults/stockflow/marsh-salinity-evt.csv`, `marsh-salinity-ch4.csv`; Arias-Ortiz et al. 2024 Table 3), written by stage 8 as
    a pair of flow spatial multipliers (type Marsh Salinity): one on the methane and one on the matching CO2, so the cell's
    carbon loss is unchanged. A cell with no zone keeps its class target. Marsh elevation is not modelled (to-do 66). Gulf
    fresh and oligohaline marsh takes the Coastal Plains palustrine target (0.40), not the synthesis mean for warm sites (1.286):
    that mean is chamber-dominated, three times the tower-based fresh marsh value, and more than the cap allows. Gulf brackish
    marsh, and the Gulf class target used where no zone is mapped, are the Krauss et al. 2016 Louisiana brackish tower (0.111)
    for the same reason, in place of the synthesis mean (0.161).
  - Carbon Assumptions > Wetland Methane (new page; sheets Wetland Options, Wetland Methane Targets, Marsh Salinity Targets):
    the two Q10s, the cap, the CO2 equivalent of methane carbon (33.5 by default; stage 0 writes it into the CO2e group weights),
    a target for any class and region or salinity zone, and a low and a high beside any target. Left empty, the package values
    apply. The package targets carry draft literature ranges (`defaults/stockflow/wetland-methane-targets.csv`,
    `marsh-salinity-ch4.csv`, each with its basis). Uncertainty Draws = n makes each of a run's first n Monte Carlo iterations
    draw every target from its range (triangular, one quantile for all targets) as a methane factor and the CO2 factor that
    offsets it (flow multiplier type Methane Uncertainty; per-iteration salinity maps), so each iteration conserves carbon;
    later iterations run at the targets. With 0 draws, the default, the ranges do nothing.
  - Climate Options > Wetland Growth (new): how emergent marsh growth follows the year's climate: None, Miami NPP, Temperature
    (the default: the temperature term of Miami NPP) or Temperature and Miami NPP (temperature for tidal marsh, Miami NPP
    inland). Before, marsh growth had no climate response.
  - Outputs: flow groups `Emission: Wetland CH4`, `Emission: Wetland CH4 (CO2e)` and `Emission: Wetland Methane Source CO2`;
    methane is inside `Emission: Total Rh`, so NEP and NBP in carbon are unchanged and their CO2e versions count methane at its
    CO2 equivalent.
  - Run Figures (stage 13) and Compare Runs (stage 14): a Wetland methane figure when a run's wetlands released any: methane per year (by the kind of
    wetland in Run Figures, a line per run in Compare Runs), and net biome productivity as CO2 with that methane at its CO2 equivalent.
  - Tested at 300 m on Sabine and Lacassine NWRs (Louisiana) and the Great Dismal Swamp: the yearly change in ecosystem carbon
    matches NBP to within 1 Mg C in every iteration. Method summary: `dev/wetland-ch4/wetland-methane-method.html`; literature:
    `dev/wetland-ch4/literature-ch4.md`. Methane follows the yearly mean temperature, not the warm season (to-do 67), and water
    level is not modelled.

### Fixed
- Stage 3 stopped with a missing soil multiplier where no cell of an emergent wetland budget reached its gNATSGO soil target
  (Sabine and Lacassine NWRs at 300 m): the soil multiplier now falls back to 1 there, the package rate.
- Forested wetland methane overshot its target where the fire return interval is short and the stands are old (Sabine and
  Lacassine NWRs: swamp at 0.99 Mg C/ha/yr against 0.27). Stage 3 set the methane share on a stand averaged over one disturbance
  cycle, 11 years there, which emits far less than the stands the library has. The share is now set on the stand ages present
  (stage 5's maps), and on a disturbance cycle only where the library has no cell of the class.
- A Build whose Stock-Flow Definitions dependency was made with an earlier lucasCore ran with the new flow types missing from the
  flow order, group memberships and output filters, so those flows moved carbon that net biome productivity never counted (Sabine
  and Lacassine at 300 m: about 1,200 Mg C a year from 424 ha of forested wetland litter). Stage 0 now stops and names the missing
  flow types; `tools/sync-library.R` adds them to the library.

## 1.4.1 - 2026-11-16

No library update: a 1.4.0 library opens as it is. A Build made with 1.4.0 keeps working; rerun it (or stages 0 and 6) to get the
tabular output options and the new forest return.

### Changed
- Forest return after a stand-replacing fire has a second witness, LANDFIRE's 2016 vegetation type (user 2026-11-15). The
  Yellowstone historical run converted 76,000 ha of the 1988 burn to shrubland and annual grassland in 2018: NLCD shows 2% of
  that burn as forest in 2016, where LANDFIRE maps half of it as a tree type (and TreeMap 2016 agrees), so NLCD was missing
  slow-growing lodgepole regeneration. Three changes, all in the package defaults, so a Build made before them needs stage 6
  rerun (and a Projection Setup made from it, stage 9):
  - Stage 6: a disturbed forest cell also returns where most of its LANDFIRE 2016 pixels are a tree type
    (`defaults/transitions/evt2016-tree-classes.csv`) and its forest loss (the last year NLCD shows forest, or a later
    high-severity fire on most of the cell) came at least 15 years before 2016. It returns 15 years after the loss. The guard is
    there because the label is not reliable on young burns: at Yellowstone 31-39% of high-severity burns of 3-4 years earlier are
    "tree", against 6-17% at 5-9 years (`src/post-disturbance.R`, `PD_WITNESS`). No new data: every Build already reads this layer.
  - Settings (`tools/fit_post_disturbance.R`, refitted): the share back at the window counts the witness, so the yearly return
    chance of projections rises (Temperate Steppe Mountains 0.015 to 0.031: 50% back by year 30, NLCD alone 29%). Where NLCD's
    own curve is still rising by a point a year when the record ends, the window is left open to 40 years: 12 of the 20 rows,
    Temperate Steppe Mountains among them (30 to 40; it was the one ecodivision where return was faster after the window than
    before it). Return age and the fitted windows themselves are unchanged.
  - Regions (`post-disturbance-regions.csv`, new column `ForestGrassClass`): disturbed forest that does not come back converts
    to natural perennial grassland, not annual, in Temperate Steppe Mountains, Temperate Desert Mountains and
    Tropical/Subtropical Steppe Mountains. Shrubland there still converts to annual grass; Mediterranean Mountains is unchanged.
- Land Use Demand's five sources ship with the package instead of being downloaded (`defaults/land-use-demand`, 7 MB): the RPA
  county urbanization and timber harvest, the ICLUS county table, Hauer's county populations and the Census county populations,
  each reduced to what stage 9 reads by `tools/make_land_use_demand_tables.R` (sources, licences and what was reduced:
  `defaults/land-use-demand/README.md`; the files they were made from and their checksums: `made-from.csv`). In 1.4.0 they were
  Data Download datasets: 7.5 GB fetched, mostly ICLUS maps, for a few megabytes read. The multipliers are still computed in the
  stage, and `tests/unit-land-use-demand.R` checks that each table gives the same ratios as its published file. The Data
  Download handlers are removed and the Data Download page lists the five as shipped; a path set on the Data Sources page still
  wins (the published file, or another edition). No change to results; no library update.

### Fixed
- A Historical or Projection scenario made in Studio on a Build result had no tabular state class or transition output: the Build
  wrote the stock and flow output options, the spatial output options and the three output filters, and not ST-Sim's Output
  Options (only `tools/new-historical.R` and `tools/new-projection.R` set them). Stage 0 now writes them whenever the scenario
  has none (`defaults/stockflow/stsim_OutputOptions.csv`: state class, transition and transition attribute summaries every year; the
  attributes are where management costs are reported). A scenario that sets
  its own Output Options replaces them whole. A Build made before this needs stage 0 rerun, or the two boxes ticked by hand.
- Data Download page: RCMAP Cover Time Series was listed but could not be ticked (its row in `defaults/download/endpoints.csv`
  had no Fetched value), yet a download with every dataset ticked fetched it anyway: 188 GB that no stage reads (only
  `tools/fit_shrub_post_disturbance.R`, whose fitted settings ship in `defaults/transitions/post-disturbance-settings.csv`). It is
  now a developer dataset (Fetched = optional): not listed on the page, and not fetched by a blank dataset list. To refit, run a
  Data Download scenario whose Datasets is `RcmapCoverFolder`, set by script.
- A Build could fail at the end of stage 8 on its own crop harvest check ("no agriculture cell harvests more than its foliage";
  Dallas-Fort Worth metro, 154 pasture cells of 262,096 agriculture cells). An agriculture cell with no surveyed crop pixels takes
  the crop harvest multiplier of its neighbours, and a pasture cell filled from cropland could end above all of its foliage,
  because cropland's lower harvest rate allows a higher multiplier. A filled cell is now held to its own class's limit, as the
  cells with their own crops already were, and the log says how many were held. No change to a Build that passed.

## 1.4.0 - 2026-11-15

What happens after a disturbance, and what people do about it: burned and harvested land now sits in disturbed classes that return
or convert, land reforests, and projections can carry post-disturbance recovery, forest management, fuel treatments and rangeland
restoration with their costs. Also new: harvested wood products, and alternative amounts of land use change in projections.

**Upgrading:** install `lucasCore-1.4.0.ssimpkg` in place of 1.3.2, and back up each library's .ssim before opening it: library update 1.4 runs when a 1.3 library is opened. It adds the Disturbed state classes with their return and conversion transitions, the management transitions and their costs, the Reforestation group and types, the simulation group, and the new columns (BpsFile,
the Land Cover Layers maps). A library needs a Data Download of BpsFile and a new Build for reforestation; with BpS missing and
Reforestation on, stage 5 stops with a message. Turn it off on Reforestation Options to build as before.

### Added
- Land Use Demand: alternative amounts of urbanization in a projection, to see a wide range of what could happen with development
  under different scenario assumptions. Every method is a ratio per unit and year that multiplies the Urbanization target's drawn
  area, as it is (a ratio of 1 keeps the reference period's rate). Set on the Projection > Land Use Change page: one page with a
  card per kind of change (urbanization, intensification, agricultural expansion and contraction, cropland and pasture exchange,
  forest harvest). Cropland and pasture exchange takes the same choices for both directions plus a balance (pasture to cropland times it, cropland to
  pasture over it: above 1 is more cropland, the more intensive agriculture). Each card asks how much (the choice shows only its own settings, custom multipliers are entered in the card,
  with a sentence and a chart of the multiplier through time) and folds the units, shared draw, protected land and placement
  behind "Where and how". It replaces the Land Use page and the Land Use Demand sheets as separate pages. New output sheet Land
  Use Multipliers Applied (every unit and year). Urbanization is one of:
  - **Historical years as drawn** (the default: no ratio).
  - **Historical high years / low years**: each target unit's mean area in its highest (lowest) third of reference years over its
    mean in all of them.
  - **RPA 2020 Assessment ratio**: RPA's urbanization relative to its own 2012-2020 step, for one of its four RCP-SSP pairs (the
    mean of its five climate models), pooled by metropolitan area (other counties by state) or by state.
  - **ICLUS v2.1.1 (EPA) ratio**: new suburban and denser land (ICLUS classes 12-16) relative to ICLUS's first modelled decade,
    2010-2020, for SSP2-RCP4.5 or SSP5-RCP8.5 (the mean of its two climate models), to 2100; pooled as RPA.
  - **Population (SSP) x land per new resident**: two levers. How many people: Hauer's (2019) county populations for SSP1 to SSP5,
    2020-2100, on the Census 2020 population. How much land each new resident takes, relative to 2010-2020 (0.5 compact, 1.5
    sprawl). By county (default), metropolitan area or state. New developed land a year = c0 x population + c1 x population gain,
    fitted on Annual NLCD and Census estimates of 3,053 counties, 2000-2020 (c1 / c0 = 176 years, editable); as a ratio a county's
    own land per person cancels, and a county that loses people keeps the development that goes on without growth.
  - **Custom ratio table**: the user's own ratio by year for any Stratum Source unit, or everywhere; linear between its years.
  Ratios are interpolated between the midpoints of each source's steps and keep the last value afterwards; every method but the
  custom table is capped (Highest Ratio Allowed, 3). **Intensification Follows** applies the method to Intensification too (with
  Population: the people's ratio over the land factor, so compact growth intensifies more). **Ag Expansion Demand** and **Ag
  Contraction Demand** are settings of their own, with the methods that need no outside source: historical high or low years,
  or the custom table (its rows say what they apply to: Urbanization, Ag Expansion or Ag Contraction). No published source is
  offered for agriculture: RPA's does not match Annual NLCD and barely changes, and ICLUS models none. **Forest Harvest Demand**
  (clearcut and selection) has the same three, and **RPA 2020 Assessment (forest products) ratio**: the timber harvest of the
  study area's RPA region, for one of the four RCP-SSP pairs, relative to 2020 (Johnston, Guo and Prestemon 2023, FOROM; every
  five years to 2070, then kept). It is a narrow, demand-driven outlook: harvest rises in every scenario (2070: 1.04 to 1.45
  times 2020) and the six regions move together; a ratio of volume, so volume per hectare is taken as unchanged. Forest Management
  rows act on the targets it leaves.
  The ratios are computed in the stage from published data, five new Data Sources that Data Download fetches (group Land use
  demand; nothing pre-computed ships): **RpaLandUseFile** (Mihiar, Lewis and Coulston 2023, https://doi.org/10.2737/RDS-2023-0026),
  **IclusCountyFile** (U.S. EPA 2020; the four 90 m map sets, 6.3 GB, are tabulated by county and only the table is kept),
  **PopulationProjectionFile** (Hauer 2019, https://doi.org/10.17605/OSF.IO/9YNFC; summed to county totals) and
  **CensusPopulationFile** (county estimates 2010-2020), and **RpaForestProductsFolder** (https://doi.org/10.2737/RDS-2022-0073-2). The Target Strata need not be counties: every cell takes its county's
  ratio (the Counties stratum source) and a target unit the mean of its cells, weighted by where its historical urbanization was.
  The log says when target units span several ratio units (a state or ecoregion gets one blended ratio), when a unit takes its
  state's ratio (too little urbanization in the source's base step, or a county its tables lack) and which units no source covers
  (ratio 1); the stage stops when a table is missing, when there is no Counties source, or when no county of the study area is in
  the source. The analysis behind the choices is in `dev/land-use-demand`: RPA against Annual NLCD 2012-2020 for 3,021 counties
  (urbanization agrees in total, 0.96, not by county; agriculture does not agree); the population model explains where
  development is (R2 0.67) but not how a county's rate changes between decades, so its county ratios are scenarios, not
  predictions. Tests: `tests/unit-land-use-demand.R`, and `tests/phaseZ32-land-use-demand.R` (stage 9 alone on a Build result, once
  per method: Puget Lowland at 990 m; every check passed and the kinds without a setting kept the baseline's targets). Known
  limit: the five download handlers have not yet fetched their sources through a Data Download run.

- Stage 18 - Wood Products (to-do 59): what becomes of the carbon a run harvests. ST-Sim moves harvest and land-clearing wood to
  Forestry Sector and nothing flows out of it; this stage follows it through products in use, landfills and dumps, by year, with
  the USFS harvested wood products model (`src/wood-products.R`: Smith et al. 2006, Skog 2008, the HWP-C calculator; parameter
  tables and sources in `defaults/wood-products`). Run it in its own scenario on the run's Build result, like Run Figures; a
  projection is joined to its historical run. Before the run it starts from each region's harvest history from 1906, scaled to the
  run. Parameter draws (default 100 per iteration) give a 90% interval. New page Wood Products; new output sheets Wood Products,
  Wood Products by End Use, Wood Products Spin-up and Wood Products Figures (Export > LUCAS Core > Wood Products Figures). On a
  national harvest series the model's stock is within 7% of the US Inventory's and its stock change within 3% (1990-2016).
  Tests: `tests/unit-wood-products.R`, `tests/unit-wood-products-national.R`, `tests/phaseZ30-wood-products.R` (the stage on a
  library's runs, read-only).
- Run Figures and Compare Runs show the wood products of a run that stage 18 has followed (its newest Wood Products result): a
  Harvested wood products figure (carbon stored in use and in landfills and dumps; net biome productivity with the change in that
  store added, the production approach), and in Compare Runs' carbon summary the columns HWP and NBP + HWP (Compare Carbon Summary:
  HwpStored, HwpStockChange, NbpWithProducts). A historical run takes its projection's result when it has none of its own. Runs
  without a result are drawn as before. Test: `tests/phaseZ31-wood-products-figures.R`.
- Management Actions (Projection > Management Actions; to-do 58): replanting after a disturbance, with or without site preparation
  (pile and burn, or mechanical), and salvage logging, as an area a year in chosen years and strata units, within a window of
  years since the disturbance. Replanting returns disturbed forest to its own type at age 0; a survival share fails and stays
  disturbed; it can go first where natural return is least likely (far from live forest). Six new transition types, three groups,
  site preparation carbon flows, mapped and summarized. With spatial tiles every action names a unit of the tile level. An empty
  page is the baseline. Changes Build results (new pathways); projection results only when actions are set.
- Forest Management (Projection > Forest Management): improved forest management as changes to the harvest a projection draws
  from the historical record, by years and place (a unit at any of the three strata levels): a share of clearcut moved to
  selection (by area, or by volume: the same wood removed), a share of selection moved to light selection, a harvest scale, and
  minimum and maximum stand ages per harvest type (a maximum protects older forest). A row by a strata level the harvest targets
  are not keyed on splits them by each place's historical harvest. Stage 9 writes the reshaped targets and age multipliers;
  Projection Results > Forest Management (as set up) lists each row's drawn and managed harvest. An empty page is the drawn harvest.
- Rangeland restoration after fire (Projection > Management Actions): aerial seeding, drill seeding and sagebrush planting on
  burned sage and sage steppe, and herbicide then seeding on burned invaded steppe and on annual grass in the Great Basin and steppe
  ecodivisions. Each is an area a year (or a budget) in chosen years and places, with a window in years since the fire and a
  success share: what establishes goes to Native Sage Steppe at age 0, the rest stays as it was and can still return or convert.
  Defaults from a literature review (success 0.15 aerial, 0.25 drill, 0.35 planting, 0.3 herbicide and seeding; costs per
  hectare by region with ranges, `defaults/management/costs.csv`; provisional). Eight new transition types and a group: a new
  Build is needed for restoration. Library update: the types, group and cost attribute type, and the output filter rows.- Fuel Treatments (Projection > Fuel Treatments): mechanical thinning, prescribed burn, and thin and burn on upland forest, as an
  area a year (or a budget) in chosen years and places, with a stand-age window, a retreatment interval and a priority (random,
  or where wildfire burned more often). A treatment keeps the forest type and stand age; its carbon moves when it happens
  (thinning: a quarter of live biomass cut, most merchantable wood to the forestry sector, slash piled and burned; prescribed burn:
  most litter and fine woody debris burned, some coarse wood and snags, 2% of foliage scorched, 5% of live trees killed). For a wildfire in a treated cell, the severity shift: less
  high and medium severity and more low, by years since the treatment (thin and burn: high severity x0.28 the first five years,
  fading by 20), keeping the expected burned area (fire methods 1 and 2). Each type tracks its own time since treatment (ST-Sim
  time since transition). Costs per hectare by region (`defaults/fuel-treatments/`, 2024 USD, provisional, ranges per iteration);
  thinning's wood earns the harvest timber revenue. New types and pathways: a new Build is needed for treatments. Projection
  Results > Fuel Treatments (as set up) lists each row. Library update: the treatment groups join existing output filters.
- Timber revenue on every projection: transition attribute Management Revenue: Harvest Timber on clearcut, selection and light
  selection, per ecodivision, forest type and 10-year age band = merchantable volume (the Build's curves) x removal share (0.97,
  0.5, 0.2) x regional stumpage price (`defaults/forest-management/stumpage.csv`, 2024 USD/m3, softwood or hardwood by
  `forest-type-wood.csv`, provisional, with ranges sampled per iteration). Harvesting less shows as revenue given up in the Compare
  Cost Summary.
- Light selection: `Forest Harvest: Forest Selection 20%` (20% of live biomass removed) takes Forest Selection's minimum ages
  (stage 6; projections on older Builds get them as multipliers). `Forest Harvest: Forest Selection 85%`, unused and with flows
  that sent its merchantable wood to dead wood, is gone from new libraries (existing libraries keep it in their lists, unused).
- Management costs: Management Actions rows carry costs and revenue per unit area, as ST-Sim transition attributes (group
  Management Cost: Planting, Site Preparation, Salvage Logging, and Management Revenue: Salvage Timber; USD), so a projection with
  Transition attributes output reports them a year by type and strata. New projections (`tools/new-projection.R`) turn that
  output on.
  - Defaults by region (`defaults/management/costs.csv`, 2024 USD per hectare, provisional, with low-high ranges and sources;
    each ecodivision's region in `cost-regions.csv`): California, Pacific Northwest, Interior West, South, Northeast, and national
    values where a region has none. A study area spanning several regions gets each ecodivision's own. A row's own values win.
  - Ranges: each value is a Beta distribution over its range (SD a sixth of it), drawn once per iteration, so several iterations
    give the cost spread. Cost Range "Fixed values" turns that off for a row.
  - Salvage: logging cost and timber revenue apart (net = revenue - cost); the revenue falls 25% a year with years since the fire.
  - Budget mode: a row can give a budget (USD a year) instead of an area; stage 9 plants or salvages the area it pays for at the
    central cost per area.
  - Compare Runs: a Compare Cost Summary per projection, with costs, revenue and net cost over the run (mean and the
    iterations' range), the extra net cost over the baseline, and the carbon gained with USD per Mg C and per Mg CO2e on two
    bases: total ecosystem carbon at the end, and that plus the carbon stored in harvested wood products (stage 18 on both runs).
- Seven study area and strata sources (Stratum Sources presets 11-17): FWS Refuges, DoD Installations, National Forests,
  Wilderness, Tribal Lands, BLM National Conservation Lands and Metropolitan Areas. The first five and BLM come from PAD-US 4.0 (a
  new edition of the PAD-US units download), Tribal Lands from Census TIGER/Line 2022 (a new Data Download dataset), Metropolitan
  Areas from the Counties polygons grouped by the OMB 2023 metro delineation. Custom sources now take Numbers 18-20. Existing
  libraries get them with `tools/new-library.R <library> --rebuild-strata`, and a Data Download with Fetch new editions.
- The Reforestation transition: group Reforestation, one type per forest class ("Reforestation: <type>"), pathways from every
  natural non-forest class to every forest class, age reset; no carbon flows, so the grass or shrub carbon carries over and the
  forest grows from age 0 (`tools/make_reforestation.R`). Historical runs (stage 6): a cell reforests in the year NLCD shows it as
  forest (41-43) for the second year running, as the forest type stage 5 gives it (new Land Cover Layers map: the forest type of
  every cell). Projections: a Target group in its own sampling set, drawing from the last 10 years of the record (stage 9), placed
  by a fitted Reforestation surface (stage 10) whose events follow the stage 5 rule, with new covariates Forest potential (BpS),
  Distance to forest and Forest share within 1 km.
- Reforestation Options (scenario, LUCAS Core group): the transition on or off, the cutoff (blank = fitted by ecodivision), how
  LANDFIRE's riparian and savanna types read (forest potential by default), and the number of recent years projections draw from.
- Data Source LANDFIRE Biophysical Settings 2020 (BpsFile), fetched by the Data Download; its attribute table and the potential of
  each vegetation group ship in `defaults/landcover`.
- Stratum Source National Parks (Number 10): every National Park Service unit in CONUS (384) by name, from PAD-US 4.0 NPS fee land,
  for a study area of one park. New Data Download dataset PAD-US 4.0 management units (`study-area/padus-units/padus4-units.gpkg`);
  `tools/make_nps_units.R` writes the unit list with stable ids. Existing libraries: `tools/new-library.R <library> --rebuild-strata`
  (custom sources now take Numbers 11-20).
- `tools/new-projection.R --base=<id> --also=<ids>`: a projection on a Projection Setup made on a quick-test result.

### Changed
- Projection pages reorganized by what drives the change. Transitions is now **Land Use Change** (its layout: see Added; urbanization, intensification,
  agriculture, forest harvest), laid out as the management pages: each group with its choices and a short note beside them (how
  much and by which strata or rate units, the shared draw, protected land as GAP check boxes, and where each of its types goes:
  method, surface, adjacency for land use, patch sizes), written straight into its row, and an "In words" sentence per group.
  Fire's row (rate units, shared draw, protected land) moved to the top of the **Fire** page. New **Natural Change** page:
  Reforestation Options (moved from its own item) and the Reforestation row; insects and drought go here later. The two tables
  stay on Land Use behind **Show tables** (source and event classes are edited there); Forest Management, Fuel Treatments and
  Management Actions hide their tables behind **Show table** too. Management Actions is renamed **Post-Disturbance Recovery**
  (its outputs: Post-Disturbance Recovery (as set up)). Projection menu: Run Settings, Land Use Change, Spatial Allocation, Fire, Natural
  Change, Fuel Treatments, Forest Management, Post-Disturbance Recovery, Climate. Display only: no change to the sheets or results.
- Build stage 5: reforestation (to-do 57). A natural cell that is barren, shrub, grass or emergent wetland at the start and that
  NLCD later shows as forest no longer always starts as forest. It starts as its start-year class when its potential vegetation
  (LANDFIRE BpS 2020) is not forest, or when it is forest potential but NLCD first shows forest only at or after its ecodivision's
  cutoff: 11-12 years in the Southeast, 18-20 in the East and Marine lowlands, 23-24 in the Marine and Mediterranean mountains,
  26-29 in the dry West (`defaults/landcover/reforestation-cutoff.csv`, fitted by `tools/fit_reforestation_cutoff.R` as the 90th
  percentile of the years forest takes to come back after a dated clearcut or high-severity fire). Cells that come back before
  the cutoff stay forest with the regrowth age, as do cells that flicker between forest and shrub or grass. On Lassen Volcanic
  National Park (150 m) 117 of 6,591 such cells reforest, and the start has 0.8% less live carbon. Changes Build results.
- Post-disturbance settings fitted (`defaults/transitions/post-disturbance-settings.csv`, to-do 57 step 7). Forest by ecodivision
  from MTBS high-severity loss followed in NLCD (`tools/fit_post_disturbance.R`). Shrub classes from RCMAP sagebrush and shrub
  cover after moderate and high severity fire on NLCD shrub pixels (`tools/fit_shrub_post_disturbance.R`): Sage and Native Sage
  Steppe window 27 years, 43% back; Invaded Sage Steppe kept slower (0.6 times the return probability, reburns convert); Non-sage
  20 years, 79% back; Chaparral 8 years, 87% back, reburn conversion 0.10. Changes Build and Run results.
- Moderate-severity fire is now stand-replacing in the shrub classes (Sage, Native and Invaded Sage Steppe, Non-sage, Chaparral):
  like high severity it moves the cell into its disturbed class (age reset), and a moderate or high reburn there can convert it.
  RCMAP shows moderate-severity shrub fire losing and regaining cover as high-severity fire does. Its carbon follows: moderate fire
  in these classes burns and kills what high-severity fire does (`defaults/stockflow/nonforest-fire.csv`). Forest is unchanged
  (high only). Changes Run results.
- `Forest Harvest: Salvage Logging` now acts on the 31 disturbed forest classes (28 upland, 3 wetland twins) instead of the live
  forest classes: within 5 years of the disturbance (the class's age), staying in the class with its age, so return and conversion
  keep their clock. Its carbon flows are unchanged and on a disturbed class take mostly snags to the forestry sector. Salvage has
  no mapped source or default target, so results do not change; it is there for management scenarios (to-do 58).
- Build stage 5: a check that every forest cell has an age failed when a fire perimeter started cells in a disturbed class; it now
  allows the disturbed classes an age, and names any failing cells by class.

### Removed
- `Shrubland: Post Fire Shrub` (class 59) and the two transition types that led to it (`Ag Contraction Cropland: Shrubland Post
  Fire Shrub`, `Ag Contraction Pasture: Shrubland Post Fire Shrub`). Nothing reached the class: no cell starts in it, agriculture
  contracts to the nearest natural class, and fire now moves land into the disturbed classes. New libraries no longer have it;
  existing libraries keep it in their lists, unused. No change to results.
- The 28 `Succession Post Fire: <type>` transition types and their groups (`Succession: Post Fire Recovery` and the empty
  `Succession`). No pathway used them: burned forest now returns from its disturbed class by `Post-disturbance: Forest Return`.
  Same as above for new and existing libraries. No change to results.

### Fixed
- Data Download fetched the Cropland Data Layer again when its files had been unzipped into `land-cover/cdl` by hand over a failed
  earlier download, and failed again. The Data Sources page then showed "home failed", and a Build could stop on the failed
  manifest row. A year whose file is in place and is the national 30 m layer is now recorded as it is, with its checksum, by hand.
  Only the missing years are fetched.
- Run Figures and Compare Runs stopped with "Object reference not set to an instance of an object" when the Build result they
  depend on had lost its maps from the library's data folder (Puget Lowlands). They now take the model grid from the run's own
  initial conditions map when the Build's cannot be read, and say so in the log.
- Compare Runs' summary tables: a long run name or many columns made the headers and values overlap. Columns are now sized by the
  width of their text as drawn, and the table scaled to fit.
- Ag Change targets were ignored in spatial projections (ST-Sim warned "At least one Transition Target has been defined with a
  non-primary Transition Group"; seen in 1.3.2 too). Ag Change was a transition simulation group, so it was the primary group of
  both its types, while their targets (one area per unit each) are on the types' own `[Type]` groups; ST-Sim's spatial allocation
  uses only the primary group's target, so cropland to pasture and pasture to cropland ran at their pathway probability and stage
  10's multipliers. Ag Change is no longer a simulation group, so each type's `[Type]` group is primary and takes its target; the
  Ag Change group still sums both, and the two `[Type]` groups are mapped. The 1.4 library update removes the row; on 1.3.x,
  delete Ag Change from the project's Transition Simulation Groups. Changes projection results where cropland or pasture change
  (not Lassen). New `tests/unit-primary-groups.R`: every default and management target is on a primary group.

## 1.3.2 - 2026-11-11

A fix for projections started from a 1.3 historical run, and better starting ages for regrowing forest.

**Upgrading:** install `lucasCore-1.3.2.ssimpkg` in place of 1.3.1. There is no library update: switch a library's lucasCore
package to 1.3.2 (`SyncroSim.Console.exe --add --package --pkg=lucasCore --ver=1.3.2 --lib=<library.ssim>`). Both changes take
effect at the next Build; rerun the Build and then the historical run before a Projection Setup that starts from it.

### Fixed
- A Projection Setup that starts from a historical run stopped with "historical run ... has no <year> map for DOM: Peat". The
  stock output filter still had peat maps off from before 1.3.0 filled that stock, so a historical run wrote no final peat map.
  Peat maps are now on (`defaults/stockflow/stsim_OutputFilterStocks.csv`).

### Changed
- Build stage 5: a cell that starts as forest only because NLCD shows it as forest in a later year, and whose record shows it
  regrowing (not forest at the start, then forest within 20 years and staying forest), takes its starting stand age from that
  record instead of from NASA CMS or TreeMap. Those sources gave 1980s clearcuts and burns ages of about 45 years, so they started
  with mature forest carbon and their regrowth was missed. Settings in `defaults/landcover/regrowth-age.csv`. On existing maps this
  resets 45 kha in the Northern Sierra Nevada (P26) and 58 kha in the Puget Lowlands. Changes Build results.

## 1.3.1 - 2026-11-11

A fix for library update 1.3.

**Upgrading:** install `lucasCore-1.3.1.ssimpkg` in place of 1.3.0. Opening a 1.2 library runs library update 1.3, as in 1.3.0
it was meant to. A library already at 1.3 needs no update; switch its lucasCore package to 1.3.1
(`SyncroSim.Console.exe --add --package --pkg=lucasCore --ver=1.3.1 --lib=<library.ssim>`). Builds and results are as in 1.3.0.

### Fixed
- Projection Setup (stage 10) no longer stops when a study area has too few historical events of a kind to fit its suitability
  surface (fewer than 30 in the fitting region: a park with almost no urbanization, a county with no agriculture). The surface
  drops its covariates; developed and agriculture change is placed by adjacency alone (the curve read from the study area's annual
  maps), other change at random within its strata. The run log and the suitability summary say which surfaces fell back and why.
  Stage 9 with the burn probability fire option no longer stops when the study area has no burnable land.
- Strata polygons read from Data Sources Home ignored newer editions of a dataset, so a preset whose layer exists only in a newer
  edition (the PAD-US units file) could not be read. A preset now reads the newest edition that has its layer.
- Build stage 6: pathway rows written by ecodivision (`fire.csv` and `post-disturbance.csv`: reburn proportions, return window and
  conversion age) lost their ecodivision, so every ecodivision's rows applied everywhere. Each disturbed forest class had about 19
  return pathways, so its yearly return chance was drawn 19 times: on Lassen 90% of a burn came back in its first eligible year
  instead of 7% a year. Conversion started at the earliest window of any ecodivision (12 years instead of 25 there), and reburn
  proportions stacked. Only the study area's ecodivisions' rows are kept now, and a Build check stops on any pathway written twice.
  Changes Build and Run results; libraries built before this need a new Build.
- Historical runs no longer return disturbed land to forest in the year it burned (return pathways from age 2), and Projection
  Setup (stage 10) fits a suitability surface whose covariate has fewer distinct values than its smooth term allows.
- Library update 1.3 stopped with "SQL logic error, near "s": syntax error", and the library stayed at 1.2. The update's
  description had an apostrophe in it, and SyncroSim writes that text into the library without quoting it.

## 1.3.0 - 2026-11-11

Forested wetlands as classes of their own, peat as its own soil stock, and a carbon fluxes figure that breaks the balance down by
driver. Tested on the Great Dismal Swamp (Chesapeake and Suffolk, Virginia). Includes every fix from 1.2.1 to 1.2.3.

**Upgrading:** install `lucasCore-1.3.0.ssimpkg`. Opening a 1.2 library with it runs library update 1.3, which adds the new state
classes, transition types, stock, flows and groups. Close Studio before you update. A library needs a new Build to give its forested
wetlands their own classes and peat. Until then its results stay as they were in 1.2.

### Added
- Forested wetland classes Wetland: Spruce/Fir Group (121), Wetland: Oak/Gum/Cypress Group (601) and Wetland: Elm/Ash/Cottonwood
  Group (701). Each one twins its upland group. FIA conditions on hydric sites (physiographic class 31-39) are split off to the twin,
  so the twins get their own growth curves, dead wood fits, stem turnover, CO2 ECM share and minimum harvest ages. A regions table
  picks the twin for each ecodivision. The twins have their own Ag Contraction transition types and carbon burial into Deep Soil
  (0.25 / 0.1 / 0 Mg C/ha/yr).
- Palustrine forested cells now start as their region's twin class. Estuarine forested cells start as Wetland: Estuarine Forested
  (91), and Wetland: Palustrine Forested (90) starts empty.
- DOM: Peat stock. In Build stage 8, each cell with a gNATSGO Histosol share starts with the organic soil carbon above its class's
  soil, capped by that share. Peat does not decay. It is lost to fire in any class (0.03 / 0.07 / 0.15 of the stock by severity),
  to drainage under cropland and pasture, and to urbanization. Peat counts in DOM: Soil and Total Ecosystem, and has a cell in the
  flow diagram.
- Data Sources and Data Download: the Histosol share (`soils-terrain/histosol/*.tif`). The Download page can now tick the Cropland
  Data Layer, tidal marsh NPP and the Histosol share.
- Run Figures, Carbon fluxes is now six panels: NPP, Rh and NEP; losses by cause (fire, insect, forest harvest, land use change,
  crop harvest, drained peat) with NBP; emissions by driver (fire on vegetation and on peat, insect, harvest, urbanization, other
  land change, drained peat); removals (harvested wood, wood from land use change, crop harvest, lateral export); a waterfall from
  NPP to NBP; and NBP by land cover. Compare Figures uses the same causes.

### Changed
- Dead wood decay: a wetland class with enough FIA plots gets its own fit, with duff held at its upland type's value (FIA hydric
  duff is muck or peat). A wetland class with too few plots takes its ecodivision's upland values.
- The Organic Soil Share flow multiplier and the Organic Soil flow group are retired. Peat flows now draw on DOM: Peat.

### Fixed
- Build stage 4: the soil spin-up leaves peat fire out, as stage 3 calibrates. Before this, wetland soil started at a quarter of its
  target.
- Stages 5 and 6: if a parallel step runs out of memory, it runs again on half the workers. An error names its NLCD year.
- Stage 7 and later: PROJ no longer fetches datum grids from the internet, and the climate window is in NAD83 (EPSG:4269). Behind
  some firewalls, the climate step stopped with "invalid extent".
- Run Figures: the carbon by secondary stratum chart is at least one chart row tall per unit. A run with many units failed with
  "figure margins too large".

## 1.2.3 - 2026-11-10

A Build fix for machines with less memory than cores.

**Upgrading:** install `lucasCore-1.2.3.ssimpkg`. There are no schema changes from 1.2.0, so a 1.2 library needs no update; switch
its lucasCore package to 1.2.3 (`SyncroSim.Console.exe --add --package --pkg=lucasCore --ver=1.2.3 --lib=<library.ssim>`).
Results are as in 1.2.2; only how many parallel workers stages 5 and 6 start changes.

### Fixed
- Build stage 5 (and stage 6): the parallel NLCD steps start no more workers than the free memory allows (2 GB each), and each
  worker's terra memory share is divided among them. Left at terra's own share, every worker planned on most of the free memory,
  and on a machine with less memory than cores stage 5 failed with `std::bad_alloc`. tests/unit-par-workers.R checks it.

## 1.2.2 - 2026-11-10

USFS forest type tiles kept whole in the data home, and a Data Download fix for networks that block remote reads of Box.

**Upgrading:** install `lucasCore-1.2.2.ssimpkg`. There are no schema changes from 1.2.0, so a 1.2 library needs no update; switch
its lucasCore package to 1.2.2 (`SyncroSim.Console.exe --add --package --pkg=lucasCore --ver=1.2.2 --lib=<library.ssim>`).
Only the Data Download changes; Builds and their results are as in 1.2.1.

### Changed
- Data Download, USFS forest type groups: each FIA region's tile is kept whole at the top of the data home, like TreeMap, and only
  the tiles a study area touches are fetched; a second study area in the same region reads the tile already there. A region
  downloaded earlier keeps reading its clipped copy. A tile's zip (any name) or its `<REGION>_ForestType.tif` saved by hand in
  `<home>/supplied` is used instead of fetching.

### Fixed
- Data Download, USFS forest type groups: on a network where GDAL cannot read the Box zips remotely, the stage stopped with "file
  does not exist". It now fetches every tile whose extent touches the study area instead.

## 1.2.1 - 2026-11-10

Grass and shrub live carbon fitted to field biomass, and California's crop mix filled where a county's report leaves a crop out.

**Upgrading:** install `lucasCore-1.2.1.ssimpkg`. There are no schema changes from 1.2.0, so a 1.2 library needs no update; switch
its lucasCore package to 1.2.1 (`SyncroSim.Console.exe --add --package --pkg=lucasCore --ver=1.2.1 --lib=<library.ssim>`).
The changes are in the package defaults, so rerun the Build to use them; results made with 1.2.0 keep their values.

### Changed
- Grassland and shrubland (to-do 55): growth stays on RAP NPP for every class, and each class's turnover is now fitted so its live
  stocks match field biomass (aboveground and roots, from a literature review). Chaparral's wood turnover is 0.08 a year (was
  0.03), which puts mature Mediterranean chaparral growth at about 2.5 Mg C/ha/yr with its stocks unchanged. Non-sage shrub and
  Native Sage Steppe split their growth between a grass layer and a shrub layer by RAP's herbaceous share, bringing their live
  carbon down to about 1.5 / 2.0 and 1.4 / 2.4 Mg C/ha (aboveground / roots) at the class's mean NPP, from 3 to 5 times that.
  Annual grass roots die back each year. In the Calaveras test, annual grass live carbon fell from 4.8 to 3.7 Mg C/ha and non-sage
  from 18.4 to 7.4.
- Crop Mix (California): a crop missing from a year of a county's commissioners' report (counted under "unspecified" so growers
  stay private) takes its area interpolated between the years it was reported, or its 2019 area when 2020 is missing. 3,404
  crop-years filled; Calaveras's 2020 crop mix goes from 0.37 to 0.85 of its 2014-2020 level (its walnuts had been left out).

## 1.2.0 - 2026-11-09

Grassland, shrubland, wetland and agriculture carbon rebuilt from data, CO2 fertilization in projections, and library updates.

**Upgrading:** install `lucasCore-1.2.0.ssimpkg` (File > Packages > Install from file in SyncroSim Studio), then update each
library made with 1.0 or 1.1: switch its lucasCore package to 1.2.0 and let SyncroSim update it, or from a command prompt

    SyncroSim.Console.exe --add --package --pkg=lucasCore --ver=1.2.0 --lib=<library.ssim>
    SyncroSim.Console.exe --update --lib=<library.ssim> --backup

(--backup keeps a .ssimbak copy in the library's .backup folder). The update adds the new columns, the agriculture stock, flows and
flow groups, the new Flow Multiplier Types, and the stock-flow rows of a Stock-Flow Definitions scenario; tools/sync-library.R is
no longer needed for that. Results made with 1.1 keep their values; rerun the Build to use the new non-forest carbon. Needs
SyncroSim 3.1.29 or later with ST-Sim 4.5.4.

### Added
- Library updates (ui/LucasCoreUpdates.cs, SyncroSim's .NET update provider): each version's schema and definition changes are applied
  when a library made with an earlier version is opened. Every step checks first, so a library that already has a change is left as
  it is. The 1.1 update (the Study Area options table) moved here from updates/update-1.1000.xml.
- Grassland and shrubland carbon by ecodivision (to-do 39): growth and soil from RAP NPP and gNATSGO, pools and litter from the
  literature; chaparral, non-sage shrub and the sage family grow by years since fire (woody recovery from the literature, the early
  dip from RAP within MTBS fire perimeters).
- Emergent wetlands by ecodivision, fitted in ST-Sim's flow order; estuarine growth recalibrated to the USGS tidal marsh NPP map.
- Cropland and pasture grow, are harvested and decay (to-do 39 step 6): a new Agriculture Sector stock, Net Growth Agriculture and
  Harvest flows, and Crop Yield multipliers from NASS county yields by year.
- Build Options > Site Productivity, three choices (each None by default): Grass and Shrub Productivity (RAP NPP 2014-2023),
  Cropland Productivity (each cell's Cropland Data Layer crops at their county's NASS growth, with a Crop Harvest map, and in
  California the County Agricultural Commissioners' rates and yearly crop mix, Crop Mix) and Tidal Marsh Productivity (the USGS
  tidal marsh NPP map). Data Sources: RAP NPP, Cropland Data Layer and tidal marsh NPP folders, filled by the Data Download.
- Climate Options > Non-Forest Growth: RAP fit (the default), grass and shrub growth from the water year's rain by season, last
  year's rain and temperature, fitted to RAP NPP; PRISM monthly precipitation is downloaded for it.
- CO2 fertilization of growth in projections (stage 11, to-do 46): the Climate page of a Projection Climate scenario chooses a series
  (None / Low / Central / High, Central by default), an optional CO2 ceiling and reference CO2, and a table of its betas. Growth
  is multiplied by 1 + beta ln(CO2 / the CO2 of the historical end year), with CO2 from the SSP (Meinshausen et al. 2020) and beta by
  vegetation type from a literature review; forest betas mix ECM and AM values by each forest type's ECM share of FIA basal area and
  taper with stand age. New CO2 Flow Multiplier Type; a CO2 Betas table on the page, loaded with the chosen series' defaults for the study area's strata and editable; CO2 Fertilization Betas and CO2 Series results.
  The No Climate projection has no CO2 effect.
- tools/make_co2_ecm_share.R (the ECM shares from the FIA DataMart tree tables) and tools/make_co2_default_betas.R (the table the page loads).
- Build result: a Non-Forest Productivity table (each non-forest multiplier by ecodivision and class: cells, share with map data,
  mean, 10th, median and 90th percentile, share at the cap).
- Build Figures: the non-forest productivity maps beside forest site productivity (Figure 4), shrubland years since fire (Figure 2),
  shrubland net growth by years since fire and the other non-forest classes' net growth (Figure 6), burned area by land type
  (Figure 9) and an agriculture panel of Crop Yield and Crop Mix (Figure 10).
- The data home keeps each dataset's download records in records/, so a home copied or restored whole is not downloaded again (to-do 52).

### Changed
- FIA Data in Growth Curve Options defaults to the FIA DataMart. A library set to the USGS condition tables whose files are not set
  reads the DataMart instead and says so in the log (a new library's Build stopped in stage 2).
- TreeMap is kept whole at the top of the data home, like FIA and PRISM, so each new region reads it instead of fetching the 5.4 GB
  zip again.
- Data Download: a dataset that only a browser can fetch (RCMAP 1985 on ScienceBase, which now asks for a captcha) is a step for the
  user, listed at the end of the log, not a failure that stops the run. A stage that stops on a failed check names what failed.
- Stage 11 runs when every climate effect is None, for CO2 alone, and copies the Build's flow multipliers into its result when it
  writes CO2 rows.
- Minimum SyncroSim version raised from 3.1.9 to 3.1.29, the version lucasCore is tested on (3.1.9 was never tested). The README
  names the rsyncrosim version tested with (2.1.13).

### Fixed
- The data home no longer counts a Build's FIA caches or a GIS overview (.ovr) beside a raster as part of a dataset, which made
  the FIA DataMart and the Cropland Data Layer look out of date and download again.
- tools/new-library.R: the LOCA2 lookup no longer breaks when Data Sources Home is set.
- Build Figures: Figure 8's transition types each have a colour and key; a legend too wide for the space beside its panel title
  wraps (Figures 7, 8, 10); the decay and checks charts no longer fail with few rows.
- Stage 8 run alone keeps the Initial Conditions Spatial feed and the dependency's flow spatial multipliers; stage 7 run alone keeps
  the Build's productivity multipliers.

## 1.1.1 - 2026-11-09

Released from v1.1.0 (branch release/1.1.1); main has the same fix.

### Fixed
- Every stage failed with "more columns than column names" on a machine with only a few SyncroSim packages installed. rsyncrosim
  reads the installed-package list by turning runs of spaces into commas, so the commas in the package description added columns.
  The description no longer has commas; tests/unit-package-description.R checks it. Libraries made with 1.1.0 open unchanged.

## 1.1.0 - 2026-11-05

### Added
- Ag Change, a new land-use transition group: Pasture to Cropland and Cropland to Pasture, from the NLCD class changes, historical and projected.
- Projection Run Settings, "Target areas from": each Target group's projected area is what a historical run realized (gains counted as first-time gains only), instead of the area on the historical maps.
- Projection Allocation method 4, Adjacency: places a group by the share of one class around the cell, from a curve read off the annual maps; Ag Change uses it in both directions, with new Pasture and Cropland state attributes.
- Fire pathways for Developed Open Space and Developed Low Intensity.
- Stage 16, Model Record: a Build's FGDC CSDGM record in its own stage.
- Stage 17, Data Release: writes a USGS data release folder from a Build and its runs, with content checks and a review packet.
- Release Information and People pages for data releases.
- A path to mp (the USGS metadata parser) on the Data Sources page.
- RCMAP can be supplied by hand when ScienceBase refuses a script.
- User Guide Appendix B: the USGS data release workflow, worked on Puget Lowlands.
- Repository files for a USGS software release: code.json, LICENSE.md, DISCLAIMER.md, CHANGELOG.md, CONTRIBUTING.md.
- Stages 16 and 17 in the package blueprint; links between the guide and blueprints are relative.

### Changed
- Historical land-use maps follow the transition pathways: a cell is in a group's map only when the pair (class the model holds, mapped class) is one of that group's pathway pairs, and a change the map reverses within 3 years does not count. On Puget Lowlands every land-use group now lands within 3% of its maps (agriculture contraction had been 6.6 times too large).
- Harvest mapped on cells with no harvest pathway is placed on the nearest eligible forest cells in the same unit; minimum harvest ages are kept. Historical harvest on Puget Lowlands rose from 80% to 87% of mapped.
- The soil organic carbon source is named gNATSGO throughout (it was called gSSURGO in places).
- LOCA2: one file is read per period, the one covering the study window.
- tools/sync-library.R adds new transition types and groups, and makes a Carbon Assumptions scenario only with --carbon-assumptions.
- Stage 16 names whoever runs it, from the scenario's Release Information page.
- Model records cite the copy of each dataset the Build read, and say when it came by hand.
- Stratum Sources page redrawn in the style of the Data Sources page.
- Tests and tools take their locations from the script's folder and environment variables instead of paths on the build machine.

### Fixed
- Carbon Method page: the Fill prompt named the grassland tables by their old sheet names.
- Data Release page: "What to write" was cut off.
- Data Release and Release Information pages: Add a run crashed SyncroSim Studio.

## 1.0.1 - 2026-11-02

### Added
- Metadata definitions, data dictionary and input citations.

### Changed
- Stratum Sources polygons come from Data Download; Federal Lands come from PAD-US 4.0.

### Fixed
- Data Sources defaults no longer name folders on the build machine.
- Metadata citations match what Data Download fetches; ecodivisions cite Bailey.

## 1.0.0 - 2026-11-02

First packaged version: stages 0-15, from study area and strata through growth curves, carbon flows, initial conditions,
historical transitions, climate multipliers, projections, figures and Data Download.
