# =============================================================================
# build.R - the lucasCore blueprint: one schematic of the package's scenarios, stages and datasheets
# =============================================================================
# Writes three files from one drawing:
#   lucascore-blueprint.svg  print figure (light colours, fonts from Google Fonts with Arial/Consolas fallbacks)
#   lucascore-blueprint.png  the same at 2x, through headless Chrome or Edge when one is installed
#   index.html               the same drawing, light/dark aware; click a stage for every datasheet it reads and writes
# Stage names, scripts, datasheet inputs and outputs and the ST-Sim column come from package.xml; the layout, stage families, the
# national data groups and the one-line descriptions are set below. Rerun after changing package.xml; a stage or an ST-Sim sheet the
# layout does not place stops the build.
# Usage: Rscript docs/blueprint/build.R [out_dir]
# =============================================================================
suppressPackageStartupMessages({ library(xml2); library(jsonlite) })
here <- tryCatch(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE)))), error = function(e) "docs/blueprint")
pkg <- normalizePath(file.path(here, "..", ".."), winslash = "/")
args <- commandArgs(TRUE); out <- if (length(args)) args[1] else here
dir.create(out, showWarnings = FALSE, recursive = TRUE)
source(file.path(here, "style.R"))
# ---- package.xml ------------------------------------------------------------
x <- read_xml(file.path(pkg, "package.xml"))
version <- xml_attr(x, "version")
ds <- xml_find_all(x, "/package/dataSheet")
dn <- setNames(xml_attr(ds, "displayName"), xml_attr(ds, "name"))
pretty <- function(s) { if (s %in% names(dn)) return(unname(dn[[s]]))
  p <- gsub("([a-z])([A-Z])", "\\1 \\2", sub("^(stsim|core)_", "", s)); paste0(if (startsWith(s, "core_")) "SyncroSim: " else "ST-Sim: ", p) }
tr <- xml_find_all(x, "/package/transformer[@programArguments]")
st <- lapply(tr, function(t) { sh <- xml_find_all(t, "dataSheet")
  list(id = as.integer(sub(" .*", "", xml_attr(t, "displayName"))), name = sub("^[0-9]+ - ", "", xml_attr(t, "displayName")),
       script = xml_attr(t, "programArguments"), sheet = xml_attr(sh, "name"), type = xml_attr(sh, "type")) })
names(st) <- vapply(st, function(s) as.character(s$id), "")
writers <- function(sheets) sort(unique(as.integer(unlist(lapply(st, function(s) if (any(s$sheet %in% sheets & s$type %in% c("Output", "Both"))) s$id)))))
if (length(miss <- setdiff(names(st), names(fam)))) stop("stage(s) not in the blueprint layout: ", paste(miss, collapse = ", "))
where <- c(`0` = "Build, first in its pipeline: the definitions go into the Build result, where every run finds them",
  `1` = "Build", `2` = "Build; or once in a Growth Curves scenario shared by several Builds; left out of a Build that copies its curves from another library (a national growth library holds them by draw of the FIA plots)", `3` = "Build", `4` = "Build",
  `5` = "Build", `6` = "Build", `7` = "Build", `8` = "Build",
  `9` = "Projection Setup, on a Build result",
  `10` = "Projection Setup, after stage 9", `11` = "Projection Climate: one scenario per climate future, on a Build result and then a Projection Setup result", `12` = "Build Figures: a scenario on a Build result",
  `13` = "A scenario on an ST-Sim run result", `14` = "A scenario on several ST-Sim run results",
  `15` = "Data Download: its own scenario (Study Area and Data Download pages), run before the Build; no dependencies",
  `16` = "A scenario on a Build result; optional, since stage 17 writes the same record", `17` = "A scenario on a Build result and its runs", `18` = "A scenario on a Build result, naming an ST-Sim run; optional")
desc <- c(`0` = "Writes the fixed LUCAS stock-flow definitions from defaults/stockflow: flow pathway diagram, flow order, flow and stock type groups, output options and filters (the yearly tables, maps and carbon outputs of every run).",
  `1` = "Makes the model grid at the Build cell size, cuts it to the study area, and writes the primary (FIA ecodivision), secondary and tertiary strata rasters.",
  `2` = "Fits merchantable volume curves and the live-tree carbon curves (CBM pools) for every forest state class and FIA ecodivision, from the FIA DataMart by default. Can fit resampled draws of the FIA plots (a seed for one Build of an ensemble, or many draws for a national growth library), or copy the curves of another library.",
  `3` = "Sets the stock-flow parameters (net growth, growth split, turnover, dead organic matter decay) and the full flow configuration, with forest decay calibrated to the Carbon Method; grassland, shrubland, emergent wetland, cropland and pasture rates by ecodivision (RAP NPP, gNATSGO, literature, NASS yields), and the yearly Crop Yield multipliers.",
  `4` = "Spins up each ecodivision and forest state class and writes initial carbon stocks by age and last disturbance.",
  `5` = "Maps state class and stand age at the model resolution (for chaparral, non-sage shrub and the sage family, years since fire from the fire perimeter history), resamples annual NLCD to the model grid, and writes the per-cell spin-up return intervals and soil carbon targets.",
  `6` = "Derives the historical transition pathways and annual transition spatial multipliers from the same resampled maps as the state classes.",
  `7` = "Writes annual climate flow spatial multipliers for the historical years from PRISM, with the Climate Options growth and decomposition methods (non-forest growth by RAP fit, from water-year rain by season, by default).",
  `8` = "Maps the initial carbon stocks (ST-Sim Initial Stocks, spatial) from the stock curves, stand age and soil carbon, and writes the site productivity multipliers (forest from TreeMap; grass and shrub from RAP NPP; cropland, crop harvest and crop mix from the Cropland Data Layer and NASS; tidal marsh from the USGS NPP map) with a Non-Forest Productivity table. Also writes the carbon carrying capacity: what each cell would hold in live biomass, dead wood and litter under its potential natural vegetation and natural fire regime (maps and tables that Run Figures and Compare Runs measure a run against).",
  `9` = "Sets projection transitions by drawing a whole historical year for each projection year and iteration; transition groups in one sampling set share the draw. Fire burns a share of each pyrome (historical rates by default; burn probability, climate analog years or fire-season draws as options), with optional severity patches; urbanization can follow a land-use demand; management actions, fuel treatments and drought and insect mortality are set here. Hands the projection the final maps of its historical run.",
  `10` = "Makes the surfaces that place projected transitions: fitted suitability (logistic GAM on the annual NLCD record) or WUI/PAD rules, with adjacency and patch sizes.",
  `11` = "Writes the climate flow spatial multipliers of the projection years from one LOCA2 run, and the CO2 fertilization growth multipliers from its SSP (beta by vegetation type, ECM share and stand age). Options: fire years picked by climate analog, drought and insect mortality that follows the climate, and sea-level rise (marsh drowning and marsh moving inland).",
  `12` = "Draws the publication figures (PNG) of a Build result: strata, land cover and years since fire, carbon, forest and non-forest productivity and growth, land change, fire by land type, and the climate and crop multipliers.",
  `13` = "Draws report figures (PNG) of one ST-Sim run on a lucasCore Build: land cover, transitions against the record, carbon stocks and fluxes, carbon against the carrying capacity, the spread of carbon over the iterations, and wood products when stage 18 has run. A projection is joined to its historical run.",
  `14` = "Draws figures (PNG) and two summary tables (carbon, land change) that compare ST-Sim runs on one Build.",
  `15` = "Fetches the national datasets into Data Sources Home for the Study Area plus a buffer: the region's clips in regions/<name>, the shared national copies at the top, or every dataset whole (Home layout National). Write-once, with a manifest and files.csv checksums; a blank Data Sources path reads the home.",
  `16` = "Writes the FGDC CSDGM metadata record of a Build and checks it with the USGS metadata parser (mp).",
  `17` = "Writes a USGS data release folder from a Build and its runs: tables, maps, metadata records, a review packet and a backup of the library.",
  `18` = "Follows the carbon a run harvests through products in use, landfills and dumps with the USFS harvested wood products model, by year, iteration and parameter draw; not spatial.")
# ---- drawing helpers --------------------------------------------------------
wrap2 <- function(s) { if (nchar(s) <= 19) return(s); sp <- gregexpr(" ", s)[[1]]; k <- sp[which.min(abs(sp - nchar(s) / 2))]
  c(substr(s, 1, k - 1), substr(s, k + 1, nchar(s))) }
BW <- 172; BH <- 64
block <- function(id, x, y, ghost = FALSE) { s <- st[[as.character(id)]]; nm <- wrap2(s$name)
  ny <- if (length(nm) == 1) y + 25 else c(y + 19, y + 33)
  paste0(sprintf('<g class="stage f-%s%s" data-stage="%d" tabindex="0" role="button" aria-label="Stage %d, %s">', fam[[as.character(id)]],
                 if (ghost) " ghost" else "", id, id, esc(s$name)),
    sprintf('<rect class="sb" x="%d" y="%d" width="%d" height="%d" rx="5"/>', x, y, BW, BH),
    sprintf('<rect class="badge" x="%d" y="%d" width="24" height="20" rx="3"/>', x + 9, y + 10), TX(x + 21, y + 24, id, "badge-t", "middle"),
    paste(mapply(function(t, yy) TX(x + 41, yy, t, "sn"), nm, ny), collapse = ""), TX(x + 9, y + 54, sub("^src/", "", s$script), "ss"), "</g>") }
chip <- function(id, x, y) sprintf('<g class="chip f-%s" data-stage="%d"><rect x="%s" y="%s" width="18" height="14" rx="3"/>%s</g>',
  fam[[as.character(id)]], id, x, y, TX(x + 9, y + 10.5, id, "chip-t", "middle"))
chips <- function(ids, xr, y) paste(vapply(seq_along(ids), function(i) chip(ids[i], xr - (length(ids) - i + 1) * 21 + 3, y), ""), collapse = "")
engine <- function(xr, y) paste0(sprintf('<g class="engine"><rect x="%d" y="%d" width="54" height="18" rx="9"/>', xr - 54, y), TX(xr - 27, y + 12.5, "ST-Sim", "engine-t", "middle"), "</g>")
W <- 1600; B <- 1090; H <- B + 66   # B = the bottom of the boxes: 1000 until 2026-12-10 (report rows, strata and sea-level data, stage 12 in the results column); H was 1000 until 2026-11-18 (stage 18)
g <- character()
add <- function(...) g <<- c(g, ...)
# ---- header and legend ------------------------------------------------------
add(sprintf('<rect class="bg" width="%d" height="%d"/>', W, H),
    TX(24, 44, "lucasCore blueprint", "h1"),
    TX(24, 66, sprintf("SyncroSim 3 add-on to ST-Sim 4.5 · version %s · %d stages in src/ · the scenarios they run in and the datasheets they pass on", version, length(st)), "sub"))
leg <- function(items, y) { w <- vapply(items, function(it) 6.2 * nchar(it$label) + 30, 0); x0 <- 1576 - sum(w) + 12
  for (i in seq_along(items)) { xx <- x0 + sum(w[seq_len(i - 1)]); it <- items[[i]]
    add(if (!is.null(it$fam)) sprintf('<rect class="lg f-%s" x="%s" y="%s" width="14" height="12" rx="2"/>', it$fam, xx, y - 10)
        else if (it$kind == "bus") PATH(sprintf("M%s,%s h18", xx, y - 4), "bus", FALSE)
        else PATH(sprintf("M%s,%s h16", xx, y - 4), it$kind), TX(xx + 22, y, it$label, "lgt")) } }
leg(list(list(fam = "setup", label = "Setup"), list(fam = "land", label = "Land cover and change"), list(fam = "carbon", label = "Carbon"),
         list(fam = "climate", label = "Climate"), list(fam = "fig", label = "Figures")), 38)
leg(list(list(kind = "edge", label = "datasheet passed on"), list(kind = "dep", label = "scenario dependency"),
         list(kind = "bus", label = "shared map sheet")), 62)
# ---- national data ----------------------------------------------------------
data_groups <- list(
  list("FIA", c(1, 2, 3, 5, 6), c("FIADB DataMart (PLOT, COND, TREE)", "Condition carbon and volume (USGS)", "Disturbance and treatment codes", "FIA ecodivisions (primary strata)")),
  list("Strata polygons", c(1, 9, 10), c("States, counties, watersheds, ecoregions", "Pyromes, PAD-US, tribal lands")),
  list("Land cover", c(1, 5, 6, 10), c("Annual NLCD", "LANDFIRE EVT 2016", "RCMAP 1985, C-CAP 2001", "USFS forest types, TreeMap", "NASA CMS forest age 1990", "LANDFIRE BpS 2020", "USFS tree canopy cover, USGS DSWE")),
  list("Disturbance", c(5, 6, 8, 9, 10), c("LANDFIRE disturbance", "MTBS burn severity", "USFS LCMS annual change", "Interagency fire perimeters",
                                         "FPA-FOD fire occurrence", "FSim burn probability", "LANDFIRE fire return interval")),
  list("Climate", c(2, 3, 7, 11), c("PRISM annual, monthly and normals", "LOCA2 (scenario, model, replicate)", "Sea-level scenarios, marsh migration")),
  list("Non-forest", 8, c("RAP NPP v3, Cropland Data Layer", "USGS tidal marsh NPP 2015")),
  list("Soil", c(5, 8), "gNATSGO soil organic carbon, histosols"),
  list("Covariates", c(9, 10, 12), c("Roads and elevation (LANDFIRE)", "SILVIS WUI v4", "gNATSGO crop productivity", "USFS forest ownership")),
  list("Land-use demand", 9, c("RPA 2020 land use, forest products", "ICLUS v2.1.1, county population")),
  list("Package defaults", c(0, 3, 4, 5, 6, 8, 9, 10), c("stockflow (incl. non-forest, NASS crops)", "carbon-assumptions, cbm, spinup", "growth, initialstocks, climate",
                                                          "landcover crosswalks", "transitions, projection rules")))
add(box(24, 104, 216, B - 104, "Data Sources · strata presets", "National data"))
y <- 172
for (i in seq_along(data_groups)) { d <- data_groups[[i]]
  if (i > 1) { add(sprintf('<line class="rule" x1="40" y1="%d" x2="224" y2="%d"/>', y - 14, y - 14)) }
  add(TX(40, y, d[[1]], "gt"))
  if (length(d[[2]]) > 5) { y <- y + 8; add(chips(d[[2]], 224, y)); y <- y + 14 } else add(chips(d[[2]], 224, y - 11))
  for (it in d[[3]]) { y <- y + 14; add(TX(40, y, it, "item")) }   # 14 and 27 (were 15 and 31): room for the non-forest group, 2026-11-09
  y <- y + 27 }
add(TX(40, y - 12, "(used when a sheet is left empty)", "lbl"))
# stage 15 fills the national data into Data Sources Home, where a blank path reads it
add(sprintf('<line class="rule" x1="40" y1="%d" x2="224" y2="%d"/>', y + 6, y + 6), TX(40, y + 26, "Filled by its own scenario", "lbl"), block(15, 40, y + 34))
if (y + 34 + BH > B) stop("the Data Download block runs past the national data box (y = ", y + 34 + BH, ")")
# ---- definitions row --------------------------------------------------------
add(box(268, 104, 706, 136, "Pages of the Build · input sheets", "Carbon Assumptions"))
ca <- c("CarbonOptions", "CbmCrosswalk", "LiveTurnover", "DisturbanceFlow", "FireSnagShare", "DecayCalibrationSetting", "FixedDecayMultiplier", "Spinup", "DomParameter")
for (i in seq_along(ca)) { cx <- 284 + ((i - 1) %% 4) * 172; cy <- 158 + ((i - 1) %/% 4) * 26
  add(sprintf('<g class="sheet" data-sheet="%s"><rect x="%d" y="%d" width="160" height="20" rx="3"/>%s</g>', ca[i], cx, cy, TX(cx + 8, cy + 14, sub("Dead Organic Matter", "DOM", dn[[ca[i]]]), "sheet-t"))) }
add(box(998, 104, 230, 136, "Scenario or library · optional", "Growth Curves"), block(2, 1027, 160, ghost = TRUE))
add(
    PATH("M1113,240 V266", "dep"), TX(1119, 258, "or copied curves", "lbl"))
# ---- Build ------------------------------------------------------------------
add(box(268, 268, 960, 322, "Scenario · one per study area", "Build"))
add(TX(1212, 290, "PIPELINE", "eyebrow", "end"), TX(1212, 310, "0 › 1 › 5 › 2 › 3 › 4 › 6 › 7 › 8", "mono", "end"))
add(TX(284, 330, "LAND", "ghead"), TX(284, 574, "CARBON", "ghead"))
add(PATH("M300,446 H955", "bus", FALSE))                      # Initial Conditions Spatial
add('<line class="halo" x1="600" y1="440" x2="600" y2="452"/>')                                # 5 -> 3 crosses the bus
add(PATH("M600,398 V492"), TX(594, 482, "Return Intervals, Soil Targets", "lbl", "end"))       # 5 -> 3
add(PATH("M370,398 V442", "tap"), PATH("M520,398 V446", "tap", FALSE), PATH("M748,398 V446", "tap", FALSE),
    PATH("M920,446 V400", "tap"), PATH("M955,446 V492", "tap"))
for (cx in c(370, 520, 748, 920, 955)) add(sprintf('<circle class="dot" cx="%d" cy="446" r="3.2"/>', cx))
add(TX(612, 462, "Initial Conditions Spatial (ST-Sim maps)", "lbl"))
add(block(1, 284, 334), block(5, 473, 334), block(6, 662, 334), block(7, 851, 334), block(0, 1040, 414),
    block(2, 284, 494), block(3, 473, 494), block(4, 662, 494), block(8, 851, 494))
lane_edge <- function(x1, y, label, top) { cx <- x1 + 8.5
  add(PATH(sprintf("M%s,%s H%s", x1, y, x1 + 15)),
      if (top) PATH(sprintf("M%s,%s V330", cx, y - 8), "lead", FALSE) else PATH(sprintf("M%s,%s V566", cx, y + 8), "lead", FALSE),
      TX(cx, if (top) 326 else 577, label, "lbl", "middle")) }
lane_edge(645, 366, "Annual NLCD", TRUE)
lane_edge(456, 526, "Carbon Curves", FALSE)
lane_edge(645, 526, "Decay Calibration, Flow Multipliers", FALSE)
lane_edge(834, 526, "Initial Stock Curves", FALSE)
add(TX(1126, 404, "first in the pipeline", "lbl", "middle"), TX(1126, 494, "the definitions every run", "lbl", "middle"), TX(1126, 507, "reads from the Build result", "lbl", "middle"))
# ---- projection setup and climate ------------------------------------------
add(PATH("M494,590 V620", "dep"), TX(500, 610, "Build result", "lbl"), PATH("M859,590 V620", "dep"), TX(865, 610, "Build result", "lbl"))
add(box(268, 622, 452, 150, "Scenario · on the Build result", "Projection Setup"), block(9, 284, 690), block(10, 532, 690))
add(PATH("M456,722 H530"), TX(494, 714, "Projection", "lbl", "middle"), TX(494, 738, "Schedule", "lbl", "middle"))
add(box(744, 622, 230, 150, "Scenario · per climate future", "Projection Climate"), block(11, 773, 690), PATH("M720,660 H742", "dep"))
# ---- ST-Sim runs and analysis ----------------------------------------------
add(PATH("M268,560 H254 V869 H266", "dep"))
add(box(268, 804, 330, B - 804, "Scenario · pipeline ST-Sim", "Historical run"), engine(582, 812),
    TX(284, 870, "Depends on the Build result alone: it holds", "txt"), TX(284, 885, "the definitions, maps, transitions and flows.", "txt"),
    TX(284, 918, "tools/new-historical.R", "mono"))
add(PATH("M660,772 V802", "dep"), PATH("M859,772 V802", "dep"), PATH("M598,869 H620", "dep"))
add(box(622, 804, 352, B - 804, "Scenario · pipeline ST-Sim", "Projection run"), engine(958, 812),
    TX(638, 868, "Depends on the Build result, then Projection Setup,", "txt"), TX(638, 883, "then Projection Climate, added in that order (the", "txt"),
    TX(638, 898, "last on top). Starts from the historical run's final maps.", "txt"), TX(638, 920, "tools/new-projection.R", "mono"))
add(PATH("M974,869 H996", "dep"))
add(box(998, 602, 230, B - 602, "Scenarios · on results", "Figures, records, products"), block(12, 1027, 666), block(13, 1027, 732), block(14, 1027, 798), block(16, 1027, 864), block(17, 1027, 930), block(18, 1027, 996))
# ---- ST-Sim inputs and reports ---------------------------------------------
stsim <- list(
  Definitions = list("Flow Pathway Diagram" = "stsim_FlowPathwayDiagram", "Flow Order and Options" = c("stsim_FlowOrder", "stsim_FlowOrderOptions"),
    "Flow and Stock Type Groups" = c("stsim_FlowTypeGroupMembership", "stsim_StockTypeGroupMembership"),
    "Output Options and Filters" = c("stsim_OutputOptionsStockFlow", "stsim_OutputFilterFlows", "stsim_OutputFilterStocks", "stsim_OutputFilterTransitionGroups", "stsim_OutputOptionsSpatial", "stsim_OutputOptions")),
  "Initial conditions" = list("Initial Conditions Spatial" = c("stsim_InitialConditionsSpatial", "stsim_InitialConditionsSpatialProperties"), "Initial Stocks Spatial" = "stsim_InitialStockSpatial",
    "Initial Time Since Transition Spatial" = "stsim_InitialTSTSpatial", "Spatial Multiprocessing tiles" = "core_SpatialMultiprocessing"),
  Transitions = list("Transitions" = "stsim_Transition", "Deterministic Transitions" = "stsim_DeterministicTransition",
    "Transition Targets" = "stsim_TransitionTarget", "Transition Spatial Multipliers" = "stsim_TransitionSpatialMultiplier",
    "Spatial Initiation Multipliers" = "stsim_TransitionSpatialInitiationMultiplier",
    "Size Distribution and Prioritization" = c("stsim_TransitionSizeDistribution", "stsim_TransitionSizePrioritization"),
    "Adjacency Settings and Multipliers" = c("stsim_TransitionAdjacencySetting", "stsim_TransitionAdjacencyMultiplier"),
    "Transition Attribute Values (costs)" = "stsim_TransitionAttributeValue",
    "Distributions and External Variables" = c("stsim_DistributionValue", "core_ExternalVariableValue")),
  "Flows and state" = list("Flow Pathways" = "stsim_FlowPathway", "Flow Multipliers" = "stsim_FlowMultiplier",
    "Flow Spatial Multipliers" = "stsim_FlowSpatialMultiplier", "State Attribute Values" = "stsim_StateAttributeValue"))
written <- unique(unlist(lapply(st, function(s) s$sheet[grepl("^(stsim|core)_", s$sheet) & s$type %in% c("Output", "Both")])))
if (length(miss <- setdiff(written, unlist(stsim)))) stop("ST-Sim sheet(s) written but not placed in the blueprint: ", paste(miss, collapse = ", "))
reports <- list("Strata summary, study area boundary" = c("OutputStrataSummary", "OutputStudyBoundary"),
  "State class, stand age, forest cover" = c("OutputStateClassSummary", "OutputStandAge", "OutputStandAgeCut", "OutputStandAgeMap", "OutputStandAgeDistribution", "OutputStandAgeFia",
    "OutputForestCover", "OutputForestCoverMap", "OutputForestAreaCheck", "OutputNlcdAnnual", "OutputLandCoverLayers", "OutputSiteClassMap"),
  "Growth and carbon parameters, rates" = c("OutputGrowthParameter", "OutputCarbonParameter", "OutputGrowthReport", "OutputSiteProductivity", "OutputCarbonRate"),
  "Volume, carbon and stock curves; their draws" = c("MerchantableVolumeCurve", "CarbonCurve", "InitialStockCurve", "DrawVolumeCurve", "DrawCarbonCurve", "DrawGrowthParameter", "DrawCarbonParameter", "DrawInitialStockCurve"),
  "Decay Calibration" = "OutputDecayCalibration", "Return intervals, soil targets" = c("OutputReturnInterval", "OutputSoilTarget"),
  "Historical transitions, harvest ages" = c("OutputTransitionSummary", "OutputHarvestAge"), "Climate and CO2 summaries" = c("OutputClimateSummary", "OutputCo2Beta", "OutputCo2Series"),
  "Initial stocks, productivity, capacity, stocking" = c("OutputInitialStockSummary", "OutputNonForestProductivity", "OutputCarbonCapacity", "OutputCarbonCapacityType", "OutputCarbonCapacityMap", "OutputForestStocking", "OutputForestStockingMap"),
  "Projection schedule, rates, fires, demand" = c("OutputProjectionSchedule", "OutputProjectionRate", "OutputFireSize", "OutputFireSlope", "OutputFireSeverity", "OutputLandUseDemand"),
  "Management actions, fuel treatments" = c("OutputManagementAction", "OutputForestManagement", "OutputFuelTreatment"),
  "Suitability maps and curves" = c("OutputSuitability", "OutputSuitabilityCurve", "OutputSuitabilityMap", "OutputPatchSize"),
  "Fire years, mortality and sea level by year" = c("OutputFireClimate", "OutputMortalityClimate", "OutputSeaLevel"),
  "Figures (PNG)" = c("OutputBuildFigure", "OutputRunFigure", "OutputCompareFigure"),
  "Run and comparison summaries" = c("OutputRunCapacity", "OutputCompareCarbon", "OutputCompareCapacity", "OutputCompareLand", "OutputCompareCost"),
  "Wood products" = c("OutputWoodProducts", "OutputWoodProductsEndUse", "OutputWoodProductsScale", "OutputWoodProductsFigure"),
  "Model record, data release" = c("OutputModelRecord", "OutputDataRelease", "OutputReleaseContents"), "Download Results" = "OutputDataDownload")
# every sheet a stage writes is placed in the column, except the three the footnote names
wrote <- unique(unlist(lapply(st, function(s) s$sheet[!grepl("^(stsim|core)_", s$sheet) & s$type %in% c("Output", "Both")])))
if (length(miss <- setdiff(wrote, c(unlist(reports), "OutputValidation", "OutputDataSources", "OutputBuildStage")))) stop("sheet(s) a stage writes but the report rows do not place: ", paste(miss, collapse = ", "))
row <- function(label, sheets, y) { w <- writers(sheets); if (!length(w)) stop("no stage writes ", paste(sheets, collapse = ", "))
  add(sprintf('<g class="row" data-sheet="%s" data-stages="%s">', paste(sheets, collapse = " "), paste(w, collapse = " ")),
      sprintf('<rect class="rowbg" x="1264" y="%d" width="304" height="18" rx="3"/>', y - 13), TX(1272, y, label, "rowt"), chips(w, 1560, y - 11), "</g>") }
add(box(1256, 104, 320, B - 104, "Written into ST-Sim", "ST-Sim inputs"))
y <- 172
for (gname in names(stsim)) { add(TX(1272, y, toupper(gname), "ghead")); y <- y + 18
  for (lab in names(stsim[[gname]])) { row(lab, stsim[[gname]][[lab]], y); y <- y + 19 }
  y <- y + 12 }
add(sprintf('<line class="rule" x1="1272" y1="%d" x2="1560" y2="%d"/>', y - 6, y - 6))
add(TX(1272, y + 18, "LUCASCORE REPORT SHEETS", "ghead")); y <- y + 36
for (lab in names(reports)) { row(lab, reports[[lab]], y); y <- y + 19 }
if (y > B) stop("the ST-Sim column runs past its box (y = ", y, ")")
add(TX(24, B + 28, "Solid arrows: a datasheet one stage writes and a later stage reads. Dashed: a scenario dependency (the dependency supplies its sheets; the first one with rows wins). Chips: the stages that read a data group, or write a sheet.", "foot"),
    TX(24, B + 44, sprintf("Every stage also writes the Validation sheet, a stage that reads data the Data Sources Used sheet, and a Build stage the Build Stages sheet. Generated by docs/blueprint/build.R from package.xml (lucasCore %s), %s.", version, format(Sys.Date())), "foot"))
body <- paste(c(defs, g), collapse = "\n")
head <- svg_head(W, H, "lucasCore blueprint: scenarios, stages and datasheets")
writeLines(standalone_svg(head, body), file.path(out, "lucascore-blueprint.svg"), useBytes = TRUE)
# ---- interactive page -------------------------------------------------------
sheet_list <- function(s, types) { k <- s$type %in% types & s$sheet != "OutputValidation"
  lapply(s$sheet[k], function(sh) list(sheet = sh, label = pretty(sh), from = setdiff(writers(sh), s$id),
    to = setdiff(sort(unique(as.integer(unlist(lapply(st, function(o) if (any(o$sheet == sh & o$type %in% c("Input", "Both"))) o$id))))), s$id))) }
stages_json <- lapply(st, function(s) { id <- as.character(s$id)
  list(id = s$id, name = s$name, script = s$script, family = fam[[id]], where = where[[id]], desc = desc[[id]],
       reads = sheet_list(s, "Input"), writes = sheet_list(s, "Output"), both = sheet_list(s, "Both")) })
json <- gsub("</", "<\\/", toJSON(stages_json, auto_unbox = TRUE), fixed = TRUE)
tpl <- paste(readLines(file.path(here, "template.html"), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
writeLines(fill_page(tpl, paste0(head, "\n", body, "\n</svg>"), json, version, length(st), "package"), file.path(out, "index.html"), useBytes = TRUE)
render_png(file.path(out, "lucascore-blueprint.svg"), file.path(out, "lucascore-blueprint.png"), W, H)
cat("svg:", file.path(out, "lucascore-blueprint.svg"), "\nhtml:", file.path(out, "index.html"), "\n")
