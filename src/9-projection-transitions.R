# =============================================================================
# 9-projection-transitions.R - stage 9: projection transitions that resample whole historical years
# =============================================================================
# For the projection years (Build Options: historical end + 1 to the projection end), each transition group follows its row of
# Projection Transitions (an empty sheet uses defaults/projection/transitions.csv). User decisions 2026-10-22:
#   * each projection year and iteration draws one historical year from the reference period (Projection Options; blank = all
#     historical transition years); groups in the same Sampling Set draw the same year, so land-use change keeps the mix of one real
#     year, while fire draws its own (OutputProjectionSchedule lists every draw; the seed makes it repeatable)
#   * Target: the area the group had in the drawn year, in each unit of the chosen strata level (from stage 6's annual multiplier
#     maps), as Transition Targets; the group's spatial multiplier becomes 1 where it may happen (0 on excluded GAP status). Every unit
#     gets a row for every iteration and year, zeros included, because without a target the multiplier alone would let every eligible
#     cell transition
#   * Land Use Demand (2026-11-14, src/land-use-demand.R): the Urbanization target's drawn area may be multiplied by a ratio per unit and
#     year - the record's own high or low years, the 2020 RPA Assessment, EPA ICLUS, county population by SSP times land per new
#     resident, or the user's table (Land Use Multipliers Applied lists every unit and year). Default: the drawn area as it is
#   * named groups (the default rules, 2026-10-22): a Target named group (Urbanization) gets one area per unit and year, its members'
#     areas summed, and the spatial allocation decides which member type each cell gets; Historical Type Shares (Projection Options)
#     weights the members by their historical shares instead. A Probability named group (Fire) is split into its members
#   * fire (Fire Options; user decisions 2026-10-23): the fire group stays one group. Method 1: each drawn year gives every pyrome its
#     burned fraction of the burnable land (the group's map, times a slope selectivity fitted as the burned share by slope in the
#     historical fire maps, rescaled within the pyrome so its total holds); each severity type gets the drawn year's own share of
#     that pyrome's burned area; fires are sized from the interagency perimeters (wildfire, one per incident and year) as an ST-Sim
#     size distribution from the historical end + 1. Method 2 spreads the drawn year's burned share by the FSim burn
#     probability (also the ignition surface); method 3 draws whole lucasFireC2F seasons (both below)
#   * Probability: the group's burned (or changed) fraction of the eligible area of each unit of any Stratum Source in the drawn year,
#     as a per-cell multiplier map; it does not depend on the strata, so fire can use pyromes while land use uses counties
#   * None: the group stays off after the historical end (stage 6's Off rows)
#   * Spatial multiprocessing (Run Settings' Spatial Tiles, blank = the Build's from Build Options): targets only add up if no target
#     unit is split between tiles, so every Target group must use one strata level and the tiles are made of whole units of it;
#     Probability groups are exempt
# Needs stage 6 (same pipeline, or a dependency on its result). Projects to Run Settings' end year (blank = 2100).
# =============================================================================
source(file.path(rsyncrosim::ssimEnvironment()$PackageDirectory, "src", "shared.R"))
source(pkg_file("src", "strata.R"))
suppressPackageStartupMessages({ library(terra); library(sf) })
STAGE <- "9 Projection Transitions"
progressBar(type = "begin", totalSteps = 6)

opt <- read_ds("BuildOptions"); y0 <- opt$StartYear[1]; y1 <- opt$EndYear[1]
pend <- projection_end()   # Run Settings (blank = 2100); legacy libraries: Build Options
if (pend <= y1) fail("Run Settings: the projection end year (%d) must be after the historical end (%d)", pend, y1)
pyrs <- (y1 + 1):pend
po <- read_ds("ProjectionOptions")
nz <- function(v, d) if (is.null(v) || !length(v) || is.na(v[1])) d else v[1]
rs <- nz(po$ReferenceStartYear, y0 + 1); re <- nz(po$ReferenceEndYear, y1)
if (rs < y0 + 1 || re > y1 || rs > re) fail("Projection Options: reference period %d-%d must lie within the historical transition years %d-%d", rs, re, y0 + 1, y1)
ref <- rs:re; nit <- nz(po$Iterations, 10L); seed <- nz(po$RandomSeed, 1L)
# spatial tiles: Run Settings' own, else the Build's (Build Options; stage 1 wrote its mask into the Build result). 1 = one job, even
# when the Build has tiles: the setup then writes a one-tile mask, which the projection takes before the Build's
build_tiles <- if ("SpatialTiles" %in% names(opt)) nz(opt$SpatialTiles, 1L) else 1L
own_tiles <- "SpatialTiles" %in% names(po) && !is.na(nz(po$SpatialTiles, NA))
tiles <- if (own_tiles) nz(po$SpatialTiles, 1L) else build_tiles
# the Build's tiles are a grid (Build Options, Spatial Tiles Strata = Grid): they split strata units, and a target must not be split
# between tiles, so a projection that sets no tiles of its own takes the automatic number of whole Secondary units (tile_level reads Grid so)
build_grid <- "SpatialTilesStrata" %in% names(opt) && is_grid_level(opt$SpatialTilesStrata[1])
if (build_grid && !own_tiles && build_tiles != 1L) { tiles <- 0L
  say("Spatial tiles: the Build's tiles are a grid, which is for runs with no targets; this projection uses whole Secondary units (Run Settings sets its own)") }
say("Projection %d-%d, %d iterations; each year draws a historical year from %d-%d (seed %d)", min(pyrs), pend, nit, rs, re, seed)

tm_part("the rules")
# ---- the rules ----------------------------------------------------------------------------------------------------------
pt <- read_ds("ProjectionTransition")
if (!nrow(pt)) { pt <- read_default("projection", "transitions.csv"); src_rules <- "defaults/projection/transitions.csv"
} else { setnames(pt, "UnitSourceId", "UnitSource", skip_absent = TRUE); src_rules <- "the Projection Transitions sheet" }
pt[, Method := sub(" .*", "", Method)]; pt[, StrataLevel := sub(" .*", "", StrataLevel)]
source(pkg_file("src", "reforestation.R")); ro9 <- reforest_options(read_ds("ReforestationOptions"))   # (to-do 57: off = no Reforestation in the projection)
if (!ro9$enabled && any(pt$TransitionGroupId == "Reforestation")) { pt[TransitionGroupId == "Reforestation", Method := "None"]; say("Reforestation: off (Reforestation Options)") }
for (k in c("UnitSource", "ExcludeGap", "SamplingSet", "StrataLevel")) if (!k %in% names(pt)) pt[, (k) := NA_character_]
# drought and insect mortality (to-do 3 phase 2; src/mortality.R) has its own block below: its units are ecodivision by forest type
# group, not a Stratum Source, and its years are drawn in blocks. Its row here only switches it (None = off); a sheet filled before
# lucasCore 2.0.2 has no row, and the projection's Mortality page then decides
source(pkg_file("src", "mortality.R")); source(pkg_file("src", "forest-cover.R"))   # (forest-cover.R: the tree canopy cover file names and years)
# (2.0.4) drought and insect mortality has no row of this sheet: the projection's Mortality page is its only control. A row a 2.0.3 page left is set aside.
mort_pt <- pt[TransitionGroupId %in% c(MORT_GROUP, "Mortality")]; pt <- pt[!TransitionGroupId %in% c(MORT_GROUP, "Mortality")]
if (nrow(mort_pt)) say("Projection Transitions: the row of %s is not read (from lucasCore 2.0.4 the projection's Mortality page alone sets the event%s)", MORT_GROUP, if (any(mort_pt$Method == "None")) "; its None does not switch it off: choose Off on that page" else "")
pt[is.na(SamplingSet) | !nzchar(SamplingSet), SamplingSet := TransitionGroupId]
bad <- pt[!Method %in% c("Target", "Probability", "None")]; if (nrow(bad)) fail("Projection Transitions: unknown method for %s", paste(bad$TransitionGroupId, collapse = "; "))
bad <- pt[Method == "Target" & !StrataLevel %in% c("Primary", "Secondary", "Tertiary")]; if (nrow(bad)) fail("Projection Transitions: a Target group needs Target Strata: %s", paste(bad$TransitionGroupId, collapse = "; "))
bad <- pt[Method == "Probability" & (is.na(UnitSource) | !nzchar(UnitSource))]; if (nrow(bad)) fail("Projection Transitions: a Probability group needs Rate Units: %s", paste(bad$TransitionGroupId, collapse = "; "))
say("Rules from %s: %s", src_rules, paste(pt[, sprintf("%d %s", .N, Method[1]), by = Method]$V1, collapse = ", "))

tm_part("stage 6's maps, the grid, the strata")
# ---- stage 6's maps, the grid, the strata ---------------------------------------------------------------------------------
ic <- as.data.table(datasheet(scn, "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE))
if (!nrow(ic) || is.na(ic$StateClassFileName[1])) fail("no state class map: run stages 1, 5 and 6 first")
P <- rast(ic$StratumFileName[1]); S2 <- rast(ic$SecondaryStratumFileName[1]); S3 <- rast(ic$TertiaryStratumFileName[1]); S <- rast(ic$StateClassFileName[1])
home_coverage(P)   # Data Sources read from the home folder must hold the study area (shared.R)
land <- !is.na(values(P, mat = FALSE)); vS <- values(S, mat = FALSE); vS0 <- vS   # vS0: the Build's start-year classes, kept when a hand-over replaces S (Reforestation's history needs them)

tm_part("mode 2")
# ---- mode 2: a stand-alone projection starts from a historical run's final maps (Projection Start) ----------------------------
# The historical run (a result scenario in this library, made with tools/new-historical.R --historical-only --bookend-maps) gives the
# state class and age of its first iteration in the historical end year, and one map per stock type ("<type> [Type]" stock groups);
# they replace the build's initial conditions and initial stocks, so ST-Sim continues from that state.
pst <- read_ds("ProjectionStart"); hid <- if (nrow(pst) && "HistoricalScenarioId" %in% names(pst)) pst$HistoricalScenarioId[1] else NA
if (!is.na(hid)) {
  ys <- if ("StartYear" %in% names(pst) && !is.na(pst$StartYear[1])) pst$StartYear[1] else y1
  if (ys != y1) fail("Projection Start: the start year must be the historical end (%d); the projection draws start in %d", y1, y1 + 1)
  hd <- file.path(paste0(main_library(), ".data"), sprintf("Scenario-%d", hid))
  scf <- file.path(hd, "stsim_OutputSpatialState", sprintf("sc.it1.ts%d.tif", ys)); agf <- file.path(hd, "stsim_OutputSpatialAge", sprintf("age.it1.ts%d.tif", ys))
  if (!file.exists(scf) || !file.exists(agf)) fail("Projection Start: historical run %d has no state class and age maps for %d (make it with tools/new-historical.R --historical-only --bookend-maps)", hid, ys)
  sg <- as.data.table(datasheet(prj, "stsim_StockGroup", includeKey = TRUE))
  ist <- as.data.table(datasheet(scn, "stsim_InitialStockSpatial", optional = TRUE, lookupsAsFactors = FALSE))
  ist0 <- ist; if ("Iteration" %in% names(ist)) ist <- ist[is.na(Iteration)][, Iteration := NULL]   # (a Build with FIA draws in the run also holds each iteration's maps: the stock types are in the rows with no iteration)
  if (!nrow(ist)) fail("Projection Start: the build has no initial stocks (stage 8) to know the stock types")
  # plus every stock type the run mapped in the start year that the build started at zero (stage 8 maps only the pools with initial
  # carbon): Deep Soil fills during the run from BG Slow, and was reset to zero at the start of every projection before 29 October 2026
  typ <- sg[grepl(" \\[Type\\]$", Name)]
  typ <- typ[file.exists(file.path(hd, "stsim_OutputAverageSpatialStockGroup", sprintf("avgstkg_%d.it0.ts%d.tif", StockGroupId, ys)))]
  more <- setdiff(sub(" \\[Type\\]$", "", typ$Name), ist$StockTypeId)
  if (length(more)) { ist <- rbind(ist, data.table(StockTypeId = more), fill = TRUE); say("Projection Start: also carries %s from historical run %d (no initial stock map in the build)", paste(more, collapse = ", "), hid) }
  stf <- vapply(ist$StockTypeId, function(t) { id <- sg[Name == paste0(t, " [Type]"), StockGroupId]
    f <- if (length(id)) file.path(hd, "stsim_OutputAverageSpatialStockGroup", sprintf("avgstkg_%d.it0.ts%d.tif", id[1], ys)) else NA_character_
    if (is.na(f) || !file.exists(f)) NA_character_ else f }, "")
  if (anyNA(stf)) fail("Projection Start: historical run %d has no %d map for %s (its Stock-Flow output must map every stock type)", hid, ys, paste(ist$StockTypeId[is.na(stf)], collapse = ", "))
  S <- mask(rast(scf), P); A <- mask(rast(agf), P); age_start9 <- values(A, mat = FALSE)   # (the fire block reuses A: fire severity's start ages)
  check(STAGE, "the historical run's maps are on the build's grid", compareGeom(S, P, stopOnError = FALSE), sprintf("run %d", hid))
  row <- ic[1]; row$StateClassFileName <- write_raster(S, sprintf("Start-StateClass_%d.tif", ys)); row$AgeFileName <- write_raster(A, sprintf("Start-Age_%d.tif", ys))
  tag9 <- gsub("[^A-Za-z0-9]+", "-", ist$StockTypeId)
  sfiles <- vapply(seq_along(stf), function(j) write_raster(mask(rast(stf[j]), P), sprintf("Start-%s_%d.tif", tag9[j], ys), "FLT4S"), "")
  vS <- values(S, mat = FALSE)
  tot <- sum(vapply(stf, function(f) global(mask(rast(f), P), "sum", na.rm = TRUE)[[1]], 0)) * prod(res(P)) / 1e4 / 1e6
  say("Projection Start: state class, age and %d stock maps of historical run %d in %d (%.2f Tg C in the stock types)", length(stf), hid, ys, tot)
  # By iteration: when the historical run kept the state class, age and stock type maps of every iteration in the start year
  # (tools/new-historical.R --iteration-maps), iteration k of the projection starts from iteration k of that run, so a run whose
  # iterations differ (FIA draws in the run: each on its own rates and starting stocks) carries each one through. The rows above with
  # no iteration stay: this stage's own steps below (rates, fire severity's start ages) read the first iteration's classes and ages.
  itf9 <- function(dir, pre, k) file.path(hd, dir, sprintf("%s.it%d.ts%d.tif", pre, k, ys))
  sid9 <- vapply(ist$StockTypeId, function(t) { id <- sg[Name == paste0(t, " [Type]"), StockGroupId]; if (length(id)) as.integer(id[1]) else NA_integer_ }, 1L)
  has_it9 <- function(k) file.exists(itf9("stsim_OutputSpatialState", "sc", k)) && file.exists(itf9("stsim_OutputSpatialAge", "age", k)) && all(file.exists(itf9("stsim_OutputSpatialStockGroup", sprintf("stkg_%d", sid9), k)))
  per_it9 <- nit > 1 && all(vapply(seq_len(nit), has_it9, TRUE))
  ic_rows <- row; st_rows <- data.table(StockTypeId = ist$StockTypeId, RasterFileName = sfiles)
  if (per_it9) {
    tk <- numeric(nit)
    for (k in seq_len(nit)) { rk <- copy(row); rk$Iteration <- k
      rk$StateClassFileName <- write_raster(mask(rast(itf9("stsim_OutputSpatialState", "sc", k)), P), sprintf("Start-StateClass_%d_it%03d.tif", ys, k))
      rk$AgeFileName <- write_raster(mask(rast(itf9("stsim_OutputSpatialAge", "age", k)), P), sprintf("Start-Age_%d_it%03d.tif", ys, k))
      ic_rows <- rbind(ic_rows, rk, fill = TRUE)
      fk <- vapply(seq_along(sid9), function(j) { r <- mask(rast(itf9("stsim_OutputSpatialStockGroup", sprintf("stkg_%d", sid9[j]), k)), P); tk[k] <<- tk[k] + global(r, "sum", na.rm = TRUE)[[1]]
        write_raster(r, sprintf("Start-%s_%d_it%03d.tif", tag9[j], ys, k), "FLT4S") }, "")
      st_rows <- rbind(st_rows, data.table(Iteration = k, StockTypeId = ist$StockTypeId, RasterFileName = fk), fill = TRUE) }
    tk <- tk * prod(res(P)) / 1e4 / 1e6
    check(STAGE, "every iteration of the projection has starting maps of its own", ic_rows[!is.na(Iteration), .N] == nit && st_rows[!is.na(Iteration), .N] == nit * nrow(ist), sprintf("%d iterations x (state class, age, %d stock types)", nit, nrow(ist)))
    say("Projection Start by iteration: each of the %d iterations starts from the same iteration of historical run %d (%.2f to %.2f Tg C in the stock types; their mean is the %.2f above)", nit, hid, min(tk), max(tk), tot)
  } else if (nit > 1) say("Projection Start: every iteration starts from the same maps (the first iteration's classes and ages, the mean stocks of all iterations): historical run %d did not keep the maps of %s. To start each iteration from its own, make the historical run with tools/new-historical.R --iteration-maps and at least %d iterations%s",
                          hid, if (has_it9(1L)) sprintf("all %d iterations", nit) else "each iteration", nit,
                          if ("Iteration" %in% names(ist0) && any(!is.na(ist0$Iteration))) ". THE BUILD HAS FIA DRAWS IN THE RUN: without it, the draws' rates meet starting stocks that are not their own" else "")
  saveDatasheet(scn, as.data.frame(ic_rows), "stsim_InitialConditionsSpatial")
  write_stsim(st_rows, "InitialStockSpatial")
}
sm <- as.data.table(datasheet(scn, "stsim_TransitionSpatialMultiplier", optional = TRUE, lookupsAsFactors = FALSE))
if (!nrow(sm)) fail("no transition spatial multipliers: run stage 6 first")
if (!"Iteration" %in% names(sm)) sm[, Iteration := NA_integer_]
tt <- as.data.table(datasheet(scn, "stsim_TransitionTarget", optional = TRUE, lookupsAsFactors = FALSE))
term <- as.data.table(datasheet(prj, "stsim_Terminology", optional = TRUE, lookupsAsFactors = FALSE))
units_per_ha <- c(acres = 2.4710538, hectares = 1, `square kilometers` = 0.01, `square meters` = 1e4, `square miles` = 0.003861022)
au <- if (nrow(term) && !is.na(term$AmountUnits[1])) tolower(term$AmountUnits[1]) else "hectares"
if (!au %in% names(units_per_ha)) fail("stsim Terminology amount units '%s' are not known", au)
cell_amt <- prod(res(P)) / 1e4 * units_per_ha[[au]]; cell_km2 <- prod(res(P)) / 1e6
say("Grid: %d land cells of %g m; target amounts in %s (%.4g per cell)", sum(land), res(P)[1], au, cell_amt)
# eligibility: the start-year classes a group's pathways can leave (as stage 6)
scl <- stsim_list("StateClass"); ttg <- stsim_list("TransitionTypeGroup")
pf <- list.files(pkg_file("defaults", "transitions", "pathways"), "[.]csv$", full.names = TRUE)
pw <- rbindlist(lapply(pf, function(f) fread(f, colClasses = "character", na.strings = "")), fill = TRUE)
TYPE_SUFFIX <- " [Type]"
grp_types <- function(g) if (endsWith(g, TYPE_SUFFIX)) substr(g, 1, nchar(g) - nchar(TYPE_SUFFIX)) else ttg[TransitionGroupId == g, TransitionTypeId]
elig <- function(g) land & vS %in% as.integer(scl$Id[match(unique(pw[TransitionTypeId %in% grp_types(g), StateClassIdSource]), scl$Name)])

# named groups (user decision 2026-10-22): stage 6 maps the history per type group ("Urbanization: Low [Type]") or per sub-group
# ("Ag Contraction: Cropland"); a named group (Urbanization) without maps of its own works through its members - the groups with
# annual maps whose types all belong to it. A Target named group gets one area per unit and year, the sum of its members' areas, and the
# spatial allocation decides which member type each cell gets (Projection Options: Historical Type Shares weights them by their
# historical shares instead); a Probability named group is split into its members, each with its own rate map (fire per severity), all
# drawing the same year. Stage 6's static gate rows (Ag Contraction's nearest natural class) are not annual, so they stay as they are.
ann <- unique(sm[Timestep > y0 & Timestep <= y1, TransitionGroupId])
members <- function(g) { if (g %in% ann) return(g); ty <- grp_types(g); ann[vapply(ann, function(m) length(grp_types(m)) > 0 && all(grp_types(m) %in% ty), TRUE)] }
mem <- setNames(lapply(pt$TransitionGroupId, members), pt$TransitionGroupId)
miss <- pt[Method != "None" & lengths(mem[TransitionGroupId]) == 0, TransitionGroupId]
if (length(miss)) { say("No historical multiplier maps for %s: off in the projection", paste(miss, collapse = "; ")); pt[TransitionGroupId %in% miss, Method := "None"] }
tm <- unlist(mem[pt[Method == "Target", TransitionGroupId]], use.names = FALSE)
if (anyDuplicated(tm)) fail("Projection Transitions: %s would be targeted twice (a group and its own members, or two groups sharing members, are both Target)", paste(unique(tm[duplicated(tm)]), collapse = "; "))
# the fire group (Fire Options) is not split: its severity members get the drawn year's shares (below)
fo <- read_ds("FireOptions"); fire_g <- nz(fo$TransitionGroupId, "Fire")
fire_m <- c(Historical = 1L, Burn = 2L, lucasFireC2F = 3L)[sub(" .*", "", as.character(nz(fo$FireMethod, "Historical")))]; if (is.na(fire_m)) fire_m <- 1L
source(pkg_file("src", "fire-climate.R")); fire_clim <- fire_years_from_climate(fo); fire_lk <- NULL   # (to-do 9: the fire years from the Projection Climate result)
if (fire_clim && fire_m == 3) { say("Fire: the fire years from the Projection Climate result apply to methods 1 and 2; lucasFireC2F seasons (method 3) are drawn as before"); fire_clim <- FALSE }
# severity patches within fires and no high severity soon after high severity (to-do 2, src/fire-severity.R): methods 1 and 2 with the fire years from the climate result
source(pkg_file("src", "fire-severity.R")); sev_p <- sev_on(fo, "SeverityPatches"); sev_r <- sev_on(fo, "HighSeverityRule"); sev_gp <- sev_gap(fo); sev_b <- NULL
if ((sev_p || sev_r) && !(fire_m %in% 1:2 && fire_clim)) { say("Fire: severity patches and the high-severity rule apply to methods 1 and 2 (historical, burn probability) with the fire years from the Projection Climate result: off here"); sev_p <- sev_r <- FALSE }
if (sev_r && (is.na(sev_gp) || sev_gp < 1L)) fail("Fire Options: the years without high severity after a high-severity fire must be 1 or more (%s)", sev_gp)
if (sev_p || sev_r) { sdef <- sev_definitions(prj); if (length(sdef)) fail("Fire: the library's definitions lack the names severity patches and the high-severity rule need (%s). Close the library in SyncroSim and run tools/add-definitions.R on it, or turn them off on the Fire page", paste(sdef, collapse = "; ")) }
slope_on <- { v <- nz(fo$SlopeSelectivity, TRUE); isTRUE(as.logical(v)) || identical(v, -1L) || identical(v, 1L) }
ign_src <- c(Burn = 1L, `FPA-FOD` = 2L)[sub(" .*", "", as.character(nz(fo$IgnitionSource, "Burn")))]; if (is.na(ign_src)) ign_src <- 1L
pr <- pt[Method == "Probability" & !TransitionGroupId %in% ann & TransitionGroupId != fire_g]
if (nrow(pr)) { say("Probability named groups split into their members: %s", paste(vapply(pr$TransitionGroupId, function(g) sprintf("%s (%s)", g, paste(mem[[g]], collapse = ", ")), ""), collapse = "; "))
  pt <- rbind(pt[!TransitionGroupId %in% pr$TransitionGroupId], pr[, .(TransitionGroupId = mem[[TransitionGroupId]]), by = setdiff(names(pr), "TransitionGroupId")], use.names = TRUE)
  for (g in pt$TransitionGroupId) if (is.null(mem[[g]])) mem[[g]] <- g }
# default on (user decision 2026-10-22): a blank setting weights the types by their historical shares
type_shares <- { v <- nz(po$HistoricalTypeShares, TRUE); isTRUE(as.logical(v)) || identical(v, -1L) || identical(v, 1L) }
# a group's historical map for year y (stage 6 writes one row per group and year; Off.tif = nothing happened)
# (a build that already ran stage 9 holds Probability groups' historical rows per iteration instead: take iteration 1's, which are
# copies of the shared row)
hist_file <- function(g, y) { f <- sm[TransitionGroupId == g & Timestep == y & is.na(Iteration), MultiplierFileName]
  if (!length(f)) f <- sm[TransitionGroupId == g & Timestep == y & Iteration %in% 1L, MultiplierFileName]
  if (length(f)) f[1] else NA_character_ }
hist_vals <- function(g, y) { f <- hist_file(g, y); if (is.na(f)) return(numeric(length(land))); v <- values(rast(f), mat = FALSE); v[is.na(v)] <- 0; v }
# several groups share one NLCD gain map (gain to Medium: Urbanization: Medium, Intensification: Open to Medium and Low to Medium), and the
# pathways split its cells by their class the year before; a group's own area counts only the cells whose prior-year modal NLCD class
# fits its source classes: one of the group's developed (21-24) or agriculture (81, 82) source classes, or - when the group also starts
# from natural classes - neither developed nor agriculture (found 2026-10-22: without this every sharing group got the whole map, and projected urbanization was 2-3x)
LU <- c(21:24, 81L, 82L)
nl <- read_ds("OutputNlcdAnnual"); if (!nrow(nl)) fail("no annual NLCD table: run stage 5 first")
nlcd_prev <- function(y) { f <- nl$FileName[nl$Year == y - 1]; if (!length(f)) fail("annual NLCD for %d is missing", y - 1); values(rast(f), mat = FALSE) }
src_ids <- function(g) as.integer(scl$Id[match(unique(pw[TransitionTypeId %in% grp_types(g), StateClassIdSource]), scl$Name)])
fits_prev <- function(g, y) { s <- src_ids(g); lu <- intersect(s, LU); n <- nlcd_prev(y)
  (n %in% lu) | (any(!s %in% LU) & !(n %in% LU)) }
# first-time gains only (user decision 2026-10-24): the modal NLCD flickers (a developed or agricultural cell reverts to forest, shrub or
# grass and comes back), and the model has no pathway for the reversion, so counting the return as new change inflates the targets (P26:
# 22% of urbanization 1986-2023, 32% after 2010). A gain in year y does not count when the cell already had it in an earlier year:
# developed land returning (any developed level before, onto a non-developed cell), a developed level the cell already reached
# (intensification), or agriculture returning. Applies to stage 6's NLCD gain maps only (NlcdGain-*.tif).
DEV <- 21:24
nlcd_year <- function(y) { f <- nl$FileName[nl$Year == y]; if (!length(f)) fail("annual NLCD for %d is missing", y); values(rast(f), mat = FALSE) }
before <- new.env()
had_before <- function(y) { k <- as.character(y); if (!is.null(before[[k]])) return(before[[k]])
  yrs_b <- sort(nl$Year[nl$Year < y]); dev_ever <- rep(FALSE, length(land)); lev_max <- integer(length(land)); ag_ever <- rep(FALSE, length(land))
  for (yy in yrs_b) { n <- nlcd_year(yy); dv <- match(n, DEV); dev_ever <- dev_ever | !is.na(dv); lev_max <- pmax(lev_max, ifelse(is.na(dv), 0L, dv)); ag_ever <- ag_ever | n %in% c(81L, 82L) }
  before[[k]] <- list(dev = dev_ever, lev = lev_max, ag = ag_ever); before[[k]] }
first_time <- function(g, y) { f <- hist_file(g, y); if (is.na(f) || !grepl("^NlcdGain", basename(f))) return(rep(TRUE, length(land)))
  n <- nlcd_year(y); p <- nlcd_prev(y); h <- had_before(y); lv <- match(n, DEV)
  again <- (!is.na(lv) & !(p %in% DEV) & h$dev) | (!is.na(lv) & p %in% DEV & h$lev >= lv) | (n %in% c(81L, 82L) & h$ag)
  !again }
# Reforestation (to-do 57 step 8): stage 6's map is NLCD forest two years running everywhere, and only cells in a natural non-forest
# class have a pathway, so its historical area in year y is the cells whose start-year class can reforest and that NLCD first shows as
# forest two years running in y - what the historical run realizes (fire-converted cells aside)
refo_first <- NULL; refo_el <- NULL
refo_ok <- function(g, y) { if (!identical(g, "Reforestation")) return(rep(TRUE, length(land)))
  if (is.null(refo_first)) { fy <- rep(NA_integer_, length(land)); yy <- sort(nl$Year); prev <- nlcd_year(yy[1]) %in% 41:43
    for (k in yy[-1]) { cur <- nlcd_year(k) %in% 41:43; hit <- is.na(fy) & prev & cur; fy[hit] <- k; prev <- cur }
    refo_first <<- fy; refo_el <<- land & vS0 %in% src_ids("Reforestation") }   # (the start-year classes, not a hand-over's end state: found 2026-11-12, 0 or inflated targets)
  refo_el & refo_first %in% y }
# Projection Options > Targets From Historical Run (user decision 2026-11-05): every Target group's area per unit and reference year is what
# that run realized there, so the projection continues at the rate the historical period could reproduce; blank = the historical maps
tgt_run <- if ("TargetsScenarioId" %in% names(po)) nz(po$TargetsScenarioId, NA) else NA
TR <- NULL
if (!is.na(tgt_run)) { source(pkg_file("src", "targets-from-run.R"))
  RL <- ssimLibrary(main_library()); RS <- tryCatch(rsyncrosim::scenario(RL, as.integer(tgt_run)), error = function(e) NULL)
  if (is.null(RS)) fail("Projection Options: Targets From Historical Run %s is not a scenario of this library", tgt_run)
  TR <- as.data.table(datasheet(RS, "stsim_OutputStratumTransition", lookupsAsFactors = FALSE, optional = TRUE))
  if (!nrow(TR)) fail("Projection Options: historical run %s has no transition output (run it first; its Transitions output must be on)", tgt_run)
  miss_y <- setdiff(ref, unique(TR$Timestep))
  check(STAGE, "the historical run for the targets covers the reference period", !length(miss_y), if (length(miss_y)) sprintf("no output for %s", paste(range(miss_y), collapse = "-")) else sprintf("run %s, %d iterations", tgt_run, uniqueN(TR$Iteration)))
  say("Targets from historical run [%s] %s: what it realized in %d-%d, the mean of %d iteration(s)", tgt_run, rsyncrosim::name(RS), rs, re, uniqueN(TR$Iteration)) }
progressBar()

# strata for targets, units for rates, GAP status
lev <- list(Primary = values(P, mat = FALSE), Secondary = values(S2, mat = FALSE), Tertiary = values(S3, mat = FALSE))
lev_list <- list(Primary = stsim_list("Stratum"), Secondary = stsim_list("SecondaryStratum"), Tertiary = stsim_list("TertiaryStratum"))
lev_col <- c(Primary = "StratumId", Secondary = "SecondaryStratumId", Tertiary = "TertiaryStratumId")
rows <- sources_from_sheet(as.data.table(datasheet(prj, ds("StratumSource"), optional = TRUE, lookupsAsFactors = FALSE)))
unit_maps <- list()
unit_map <- function(name) { if (is.null(unit_maps[[name]])) { s <- rows[[name]]; if (is.null(s)) fail("Projection Transitions: no Stratum Source '%s'", name)
    unit_maps[[name]] <<- values(strata_raster(s, env$PackageDirectory, rast(P), P), mat = FALSE) }
  unit_maps[[name]] }
gap <- if (any(!is.na(pt$ExcludeGap) & nzchar(pt$ExcludeGap))) unit_map("GAP Status") else NULL
progressBar()

tm_part("the draws")
# ---- the draws -----------------------------------------------------------------------------------------------------------
# Reforestation (to-do 57 step 8; user 2026-11-12: the recent years' rate): its own sampling set draws from the last Recent Years
# (Reforestation Options, default 10) of the reference period, since the CONUS rate falls by decade (about 610 to 170 kha a year)
ref_of <- function(s) if (identical(s, "Reforestation")) tail(ref, ro9$recent_years) else ref
sets <- sort(unique(pt[Method != "None", SamplingSet]))
sched <- rbindlist(lapply(seq_along(sets), function(i) { set.seed(seed * 1000L + i)

  d <- CJ(Iteration = seq_len(nit), Timestep = pyrs); d[, `:=`(SamplingSet = sets[i], HistoricalYear = sample(ref_of(sets[i]), .N, replace = TRUE))]; d }))
check(STAGE, "every draw is a reference year", all(sched$HistoricalYear %in% ref))
say("Sampling sets: %s", paste(sprintf("%s (%s)", sets, vapply(sets, function(s) paste(pt[SamplingSet == s, .N], "groups"), "")), collapse = "; "))

tm_part("targets")
# ---- targets ------------------------------------------------------------------------------------------------------------
# spatial multiprocessing (user decision 2026-10-23): tiles are whole units of one of the build's three strata levels (Projection
# Options, Spatial Tiles Strata; the layer itself is chosen in Build Options), and a target must not be split between tiles, so every
# Target group uses that level - the Run Settings page sets it on the Transitions rows, and this enforces it for inherited rows too
tile_lvl <- tile_level(if (own_tiles) nz(po$SpatialTilesStrata, NA) else if ("SpatialTilesStrata" %in% names(opt)) nz(opt$SpatialTilesStrata, NA) else NA)
if (tiles == 0L) { tiles <- auto_tiles(lev[[tile_lvl]], land)$n   # automatic (Spatial Tiles = 0): the same rule as stage 1
  say("Spatial tiles: automatic (%s) -> %d", if (own_tiles) "Run Settings" else "Build Options", tiles) }
if (tiles > 1) say("Spatial tiles: %d of whole %s units, from %s", tiles, tile_lvl, if (own_tiles) "Run Settings" else "the Build (Build Options)")
if (tiles > 1) { chg <- pt[Method == "Target" & StrataLevel != tile_lvl, TransitionGroupId]
  if (length(chg)) say("Spatial tiles of %s units: Target Strata set to %s for %s", tile_lvl, tile_lvl, paste(chg, collapse = "; "))
  pt[Method == "Target", StrataLevel := tile_lvl] }
tg <- pt[Method == "Target"]; new_tt <- list(); new_sm <- list(); rates <- list(); allow_files <- list()
# Land Use Demand (user decisions 2026-11-14, src/land-use-demand.R): alternative amounts of urbanization. Every method is a ratio per
# unit and year on the Urbanization target group's drawn area, as it is: the record's own high or low years, the 2020 RPA Assessment,
# county population by SSP times land per new resident, or the user's own table. Intensification may follow it (Land Use Change page)
source(pkg_file("src", "land-use-demand.R")); dm <- demand_options(read_ds("LandUseDemand")); dm_out <- list(); wcell <- numeric(length(land))
dm_Y <- NULL; dm_Yi <- NULL; dm_pool <- NULL; dm_cover <- FALSE
dm_follow <- { v <- read_ds("LandUseDemand"); nrow(v) > 0 && "IntensificationFollows" %in% names(v) && toupper(as.character(v$IntensificationFollows[1])) %in% c("YES", "TRUE", "-1", "1") }
if (dm$method != "Historical" && !any(grepl("^Urbanization", tg$TransitionGroupId))) fail("Land Use Demand: %s needs an Urbanization group with Method Target in Projection Transitions (the ratio multiplies its target)", dm$method)
# each cell's county, whatever the Target Strata are: the Counties stratum source (its polygons come with every Data Download)
dm_county <- function() { if (is.null(rows[["Counties"]])) fail("Land Use Demand: %s needs the Counties stratum source (Stratum Sources page): it is a county table, and each cell takes its county's ratio", dm$method)
  tryCatch(unit_map("Counties"), error = function(e) fail("Land Use Demand: the county polygons could not be read (%s)", conditionMessage(e))) }
dm_pool_name <- c(County = "county", Metro = "metropolitan area (other counties by state)", State = "state")
# the user's table for one kind of change (the custom multipliers of the Land Use Change page; Applies To blank = Urbanization): a ratio by year for any Stratum Source
# unit, or everywhere (blank unit); where units overlap the smaller one decides. Returns the ratios by key and year and each cell's key
dm_custom <- function(kind) { cr <- read_ds("LandUseDemandRatio")
  if (nrow(cr)) { ap <- if ("AppliesTo" %in% names(cr)) as.character(cr$AppliesTo) else rep(NA_character_, nrow(cr)); ap[is.na(ap) | !nzchar(ap)] <- "Urbanization"; cr <- cr[ap == kind] }
  if (!nrow(cr)) fail("Land Use Demand: Custom ratio table is chosen for %s, and the Land Use Change page has no custom multipliers for it", kind)
  Y <- tryCatch(demand_custom(data.table(Key = if ("UnitId" %in% names(cr)) as.character(cr$UnitId) else NA_character_, Year = as.integer(cr$Year), Ratio = as.numeric(cr$Ratio)), pyrs, y1),
                error = function(e) fail("Land Use Demand, %s: %s", kind, conditionMessage(e)))
  pool <- rep(if (DEMAND_EVERYWHERE %in% rownames(Y)) DEMAND_EVERYWHERE else NA_character_, length(land)); keys <- setdiff(rownames(Y), DEMAND_EVERYWHERE)
  ul9 <- stsim_list("SecondaryStratum"); by_num <- setNames(rows, vapply(rows, function(s) as.character(s$Number), ""))
  cells <- lapply(keys, function(k) { id <- as.numeric(ul9$Id[match(k, ul9$Name)]); if (is.na(id)) fail("Land Use custom multipliers: unit '%s' is not in the unit list", k)
    s <- by_num[[as.character(unit_source(id))]]; if (is.null(s)) fail("Land Use custom multipliers: no Stratum Source for unit '%s'", k)
    which(land & unit_map(s$Preset) == unit_native(id)) })
  for (j in order(-lengths(cells))) pool[cells[[j]]] <- keys[j]
  if (any(lengths(cells) == 0)) say("Land Use custom multipliers, %s: not in the study area, so unused: %s", kind, paste(keys[lengths(cells) == 0], collapse = "; "))
  say("Land Use Demand: %s follows the custom multipliers of the Land Use Change page: %d units%s; %.0f%% of the land has a ratio (1 elsewhere); ratios %.2f-%.2f, not capped", kind,
      length(keys), if (DEMAND_EVERYWHERE %in% rownames(Y)) " and a row for everywhere" else "", 100 * mean(!is.na(pool[land])), min(Y), max(Y))
  list(method = "Custom", Y = Y, pool = pool, cover = FALSE, cap = Inf) }
if (dm$method == "RPA") { if (is.na(dm$pair)) fail("Land Use Demand: RPA scenario '%s' is not one of the four RPA pairs", dm$scenario)
  if (dm$pooling == "County") { say("Land Use Demand: RPA is not used county by county (its single counties are unreliable): pooled by metropolitan area"); dm$pooling <- "Metro" }
  # the county table the package ships (defaults/land-use-demand, reduced from the published file by tools/make_land_use_demand_tables.R),
  # or the published .rds a Data Sources path names; the ratios are computed here
  rpa_f <- read_data_sources("RpaLandUseFile")$RpaLandUseFile
  rpa_x <- tryCatch(if (grepl("[.]rds$", rpa_f, ignore.case = TRUE)) readRDS(rpa_f) else fread(rpa_f, colClasses = list(character = "Fips")), error = function(e) fail("Land Use Demand: %s could not be read (%s)", rpa_f, conditionMessage(e)))
  dm_cw <- read_default("strata", "msa-crosswalk.csv")
  dm_a <- tryCatch(demand_rpa_areas(rpa_x, dm$pair), error = function(e) fail("Land Use Demand: %s could not be read as the RPA county projections (%s)", rpa_f, conditionMessage(e)))
  dm_R <- demand_ratios(dm_a, dm_cw, dm$pooling, dm$cap)
  dm_pool <- demand_unit(dm_county(), dm_cw, dm$pooling); here <- sort(unique(dm_pool[land]))
  say("Land Use Demand: urbanization follows the 2020 RPA Assessment (%s), %s, the mean of %d climate models; pooled by %s; ratio capped at %g",
      basename(rpa_f), dm$pair, attr(dm_a, "models"), dm_pool_name[[dm$pooling]], dm$cap)
  inr <- intersect(here, rownames(dm_R)); if (!length(inr)) fail("Land Use Demand: no county of the study area is in the RPA projections (they cover the conterminous United States): set Urbanization Demand to Historical")
  say("Land Use Demand: %d pooled units in the study area; their 2060-2070 ratios %s", length(here),
      paste(sprintf("%s %.2f", head(inr, 12), dm_R[head(inr, 12), 5]), collapse = ", "))
  fb <- intersect(attr(dm_R, "fallback"), here)
  if (length(fb)) say("Land Use Demand: %s had under %g km2 a year of urbanization in RPA's 2012-2020 step: their state's ratio is used", paste(fb, collapse = ", "), DEMAND_MIN_CAL)
  if (max(pyrs) <= DEMAND_MID[1]) say("Land Use Demand: the projection ends by %d, before RPA's first decade: every ratio is 1", DEMAND_MID[1])
  else if (min(pyrs) > 2030) say("Land Use Demand: the projection starts in %d, so its first year already carries RPA's change since 2012-2020", min(pyrs))
  if (rs > 2020 || re < 2012) say("Land Use Demand: the reference period %d-%d does not overlap RPA's 2012-2020 step; the ratio still multiplies the drawn years as they are", rs, re)
  dm_Y <- demand_years(dm_R, DEMAND_MID, pyrs); dm_cover <- TRUE
} else if (dm$method == "ICLUS") { if (is.na(dm$iclus)) fail("Land Use Demand: the ICLUS scenario is SSP2 (RCP4.5) or SSP5 (RCP8.5)")
  # EPA ICLUS v2.1.1: the county table made from its 90 m maps (shipped in defaults/land-use-demand; Data Source IclusCountyFile; src/iclus.R): new land
  # in classes 12-16 by decade, against its first modelled decade 2010-2020
  icf <- read_data_sources("IclusCountyFile")$IclusCountyFile; dm_cw <- read_default("strata", "msa-crosswalk.csv")
  dm_a <- tryCatch(demand_iclus_areas(fread(icf, colClasses = list(character = "Fips")), dm$iclus), error = function(e) fail("Land Use Demand: %s could not be read as the ICLUS county table (%s)", icf, conditionMessage(e)))
  rat <- function(pl) demand_ratios(dm_a, dm_cw, pl, dm$cap, DEMAND_ICLUS_MIN_CAL, DEMAND_ICLUS_CAL, attr(dm_a, "steps"))
  dm_pool <- demand_unit(dm_county(), dm_cw, dm$pooling); here <- sort(unique(dm_pool[land]))
  dm_R <- rat(dm$pooling); if (dm$pooling != "State") dm_R <- demand_fill(dm_R, here, rat("State"))
  say("Land Use Demand: urbanization follows EPA ICLUS v2.1.1 (%s), %s, the mean of %d climate models, new suburban and denser land against 2010-2020; pooled by %s; ratio capped at %g",
      basename(icf), dm$iclus, attr(dm_a, "models"), dm_pool_name[[dm$pooling]], dm$cap)
  inr <- intersect(here, rownames(dm_R)); if (!length(inr)) fail("Land Use Demand: no county of the study area is in the ICLUS table (it covers the conterminous United States): set Urbanization Demand to Historical")
  dm_Y <- demand_years(dm_R, attr(dm_a, "mid"), pyrs); dm_cover <- TRUE
  yy <- intersect(c(min(pyrs), 2035L, 2050L, 2070L, max(pyrs)), pyrs)
  say("Land Use Demand: %d pooled units in the study area; ratio to 2010-2020, median (lowest-highest): %s", length(inr),
      paste(vapply(yy, function(y) { v <- dm_Y[inr, as.character(y)]; sprintf("%d %.2f (%.2f-%.2f)", y, median(v), min(v), max(v)) }, ""), collapse = ", "))
  fb <- intersect(c(attr(dm_R, "fallback"), attr(dm_R, "filled")), here)
  if (length(fb)) say("Land Use Demand: %d units had under %g km2 a year of new developed land in ICLUS's 2010-2020 decade, or are not in its table (%s%s): their state's ratio is used", length(fb), DEMAND_ICLUS_MIN_CAL,
                      paste(head(fb, 8), collapse = ", "), if (length(fb) > 8) ", ..." else "")
} else if (dm$method == "Population") { if (is.na(dm$ssp)) fail("Land Use Demand: choose the population scenario (SSP1 to SSP5)")
  # how many people: Hauer's county populations by SSP on the Census 2020 population; how much land each new one takes: the factor
  hf <- read_data_sources("PopulationProjectionFile")$PopulationProjectionFile; cf <- read_data_sources("CensusPopulationFile")$CensusPopulationFile
  dm_cw <- read_default("strata", "msa-crosswalk.csv")
  pop <- tryCatch(demand_population(fread(hf), fread(cf, encoding = "Latin-1"), dm$ssp), error = function(e) fail("Land Use Demand: the population tables could not be read (%s; %s): %s", basename(hf), basename(cf), conditionMessage(e)))
  dm_pool <- demand_unit(dm_county(), dm_cw, dm$pooling); here <- sort(unique(dm_pool[land]))
  mk <- function(f) { R <- demand_population_ratios(pop, dm_cw, dm$pooling, f, dm$weight, dm$cap)
    if (dm$pooling != "State") R <- demand_fill(R, here, demand_population_ratios(pop, dm_cw, "State", f, dm$weight, dm$cap)); R }
  R <- mk(dm$land); inr <- intersect(here, rownames(R))
  if (!length(inr)) fail("Land Use Demand: no county of the study area is in the population projections: set Urbanization Demand to Historical")
  dm_Y <- demand_years(R, attr(R, "mid"), pyrs); dm_cover <- TRUE
  # Intensification, when it follows: the people's ratio (land factor 1) over the land factor - compact growth takes less new land and
  # rebuilds more of the developed land, sprawl the reverse
  if (dm_follow) { R1 <- mk(1); dm_Yi <- pmin(demand_years(R1, attr(R1, "mid"), pyrs) / max(dm$land, 0.05), dm$cap) }
  say("Land Use Demand: urbanization follows county population, %s (%s on the Census 2020 population), land per new resident x %g (1 = as 2010-2020), new resident weight %g years; by %s; ratio capped at %g",
      dm$ssp, basename(hf), dm$land, dm$weight, dm_pool_name[[dm$pooling]], dm$cap)
  yy <- intersect(c(min(pyrs), 2035L, 2050L, 2070L, max(pyrs)), pyrs)
  say("Land Use Demand: %d %s units in the study area; ratio to 2010-2020, median (lowest-highest): %s", length(inr), dm$pooling,
      paste(vapply(yy, function(y) { v <- dm_Y[inr, as.character(y)]; sprintf("%d %.2f (%.2f-%.2f)", y, median(v), min(v), max(v)) }, ""), collapse = ", "))
  fl <- attr(R, "filled"); if (length(fl)) say("Land Use Demand: %d units are not in the population tables (%s%s): their state's ratio is used", length(fl), paste(head(fl, 8), collapse = ", "), if (length(fl) > 8) ", ..." else "")
  if (rs > 2020 || re < 2010) say("Land Use Demand: the reference period %d-%d does not overlap the population base 2010-2020; the ratio still multiplies the drawn years as they are", rs, re)
} else if (dm$method == "Custom") { cs <- dm_custom("Urbanization"); dm_Y <- cs$Y; dm_pool <- cs$pool
} else if (dm$method %in% c("High", "Low")) {
  say("Land Use Demand: urbanization at each target unit's %s third of reference years (its mean area in them over its mean in all), capped at %g", if (dm$method == "High") "highest" else "lowest", dm$cap)
} else say("Land Use Demand: urbanization as the drawn historical years (no ratio)")
if (dm$method != "Historical" && dm_follow) say("Land Use Demand: Intensification follows%s", if (dm$method == "Population") sprintf(" the people's ratio over the land factor (x %.2f)", 1 / max(dm$land, 0.05)) else " the same method")
# one specification per kind of target group: Urbanization by its method; Intensification when it follows; Ag Expansion and Ag Contraction by
# their own settings (the record's high or low years, or the custom table - no published source models them usefully: RPA's agriculture does
# not match Annual NLCD and ICLUS has none). A group is matched by the start of its name
dm_spec <- list()
if (dm$method != "Historical") { dm_spec$Urbanization <- list(method = dm$method, Y = dm_Y, pool = dm_pool, cover = dm_cover, cap = if (dm$method == "Custom") Inf else dm$cap)
  if (dm_follow) dm_spec$Intensification <- modifyList(dm_spec$Urbanization, list(Y = if (!is.null(dm_Yi)) dm_Yi else dm_Y)) }
# Forest Harvest (clearcut and selection, each with its own target) has the same settings, and the 2020 RPA Assessment's timber harvest by
# region as a published path. Forest Management rows (below) then act on the targets this leaves
dm_harvest_rpa <- function() { if (is.na(dm$harvest_pair)) fail("Land Use Demand: the harvest scenario is one of the four RPA pairs")
  # the package's table (one file, a Scenario column), or a folder of the published tables a Data Sources path names
  hd <- read_data_sources("RpaForestProductsFolder")$RpaForestProductsFolder; hf <- if (dir.exists(hd)) file.path(hd, DEMAND_HARVEST_FILE[[dm$harvest_pair]]) else hd
  if (!file.exists(hf)) fail("Land Use Demand: %s is not in %s (the published tables of RDS-2022-0073-2; a blank Data Sources path uses the package's table)", basename(hf), hd)
  R <- tryCatch({ ht <- fread(hf, header = TRUE); if ("Scenario" %in% names(ht)) ht <- ht[Scenario == dm$harvest_pair]; demand_harvest_ratios(ht, dm$cap) }, error = function(e) fail("Land Use Demand: %s could not be read as the RPA forest products table (%s)", hf, conditionMessage(e)))
  pool <- demand_harvest_region(dm_county()); here <- sort(unique(pool[land])); if (!length(here)) fail("Land Use Demand: no county of the study area is in an RPA region (the conterminous United States): set Forest Harvest Demand to Historical")
  Y <- demand_years(R, attr(R, "mid"), pyrs); yy <- intersect(c(2030L, 2050L, 2070L), pyrs)
  say("Land Use Demand: Forest Harvest follows the 2020 RPA Assessment's timber harvest (%s), %s, relative to 2020; RPA region%s %s%s; the 2070 value is kept afterwards; a ratio of volume, so volume per hectare is taken as unchanged",
      basename(hf), dm$harvest_pair, if (length(here) > 1) "s" else "", paste(here, collapse = ", "),
      if (length(yy)) paste0(": ", paste(vapply(yy, function(y) sprintf("%d %s", y, paste(sprintf("%.2f", Y[here, as.character(y)]), collapse = "/")), ""), collapse = ", ")) else "")
  list(method = "RPA", Y = Y, pool = pool, cover = TRUE, cap = dm$cap) }
for (k in c("Ag Expansion", "Ag Contraction", "Forest Harvest")) { mk <- dm$ag[[k]]; if (mk == "Historical") next
  if (!any(startsWith(tg$TransitionGroupId, k))) { say("Land Use Demand: %s has no Target group in Projection Transitions: its setting (%s) is not used", k, mk); next }
  dm_spec[[k]] <- if (mk == "Custom") dm_custom(k) else if (mk == "RPA") dm_harvest_rpa() else { say("Land Use Demand: %s at each target unit's %s third of reference years, capped at %g", k, if (mk == "High") "highest" else "lowest", dm$cap)
    list(method = mk, cover = FALSE, cap = dm$cap) } }
# Ag Change (user 2026-11-15: "apply the base set of options to Ag Change ... More intensive and less intensive slider", kept to cropland
# and pasture): one method for both directions (the record's high or low years, or as drawn), and a balance that moves them apart -
# pasture to cropland times the balance, cropland to pasture over it, within the cap. A custom table sets each direction itself (Applies
# To: Cropland to Pasture, Pasture to Cropland; a direction without rows stays as drawn), so the balance is not used with it
dm_dirs <- c("Cropland to Pasture", "Pasture to Cropland")
if (dm$change$method != "Historical" || dm$change$balance != 1) {
  if (!any(startsWith(tg$TransitionGroupId, "Ag Change"))) say("Land Use Demand: Ag Change has no Target group in Projection Transitions: its setting is not used")
  else if (dm$change$method == "Custom") { cr <- read_ds("LandUseDemandRatio"); ap <- if (nrow(cr) && "AppliesTo" %in% names(cr)) as.character(cr$AppliesTo) else character(0)
    if (!any(ap %in% dm_dirs)) fail("Land Use Demand: Custom ratio table is chosen for cropland and pasture exchange, and the Land Use Change page has no custom multipliers for either direction")
    for (k in intersect(dm_dirs, ap)) dm_spec[[paste("Ag Change:", k)]] <- dm_custom(k)
  } else { b <- dm$change$balance
    say("Land Use Demand: Ag Change %s; balance %.2f: pasture to cropland x %.2f, cropland to pasture x %.2f, capped at %g", c(Historical = "as the drawn historical years", High = "at each target unit's highest third of reference years",
        Low = "at each target unit's lowest third of reference years")[[dm$change$method]], b, b, 1 / b, dm$cap)
    for (j in 1:2) dm_spec[[paste("Ag Change:", dm_dirs[j])]] <- list(method = dm$change$method, cover = FALSE, cap = dm$cap, factor = if (j == 2) b else 1 / b) } }
dm_kind <- function(g) { k <- names(dm_spec)[vapply(names(dm_spec), function(n) startsWith(g, n), TRUE)]; if (length(k)) dm_spec[[k[1]]] else NULL }
for (i in seq_len(nrow(tg))) { g <- tg$TransitionGroupId[i]; L <- tg$StrataLevel[i]; u <- lev[[L]]; units <- sort(unique(u[land])); ms <- mem[[g]]
  sp <- dm_kind(g); dm_w <- !is.null(sp); wcell[] <- 0
  # area per unit and historical year, in the target's amount units: the sum of the members' areas
  am <- lapply(ms, function(m) {
    if (!is.null(TR)) { un <- lev_list[[L]]$Name[match(units, as.integer(lev_list[[L]]$Id))]; M <- realized_area(TR, m, lev_col[[L]], un, units, ref)
      if (isTRUE(attr(M, "unmatched") > 0)) say("%s: %.2f km2 realized outside this projection's %s units, left out", m, attr(M, "unmatched") / cell_amt * cell_km2, L)
      # first-time gains only, as for the maps (user, 2026-11-05): the run realizes a gain each time the flickering map shows it, so a gain
      # group's realized area keeps the share of the unit and year's mapped gains that were the cell's first (first_time below)
      gain <- vapply(ref, function(y) { f <- hist_file(m, y); !is.na(f) && grepl("^NlcdGain", basename(f)) }, TRUE)
      if (any(gain)) { M0 <- M
        for (j in which(gain)) { y <- ref[j]; v <- hist_vals(m, y) * fits_prev(m, y); v1 <- v * first_time(m, y)
          all_k <- vapply(units, function(k) sum(v[land & u == k]), 0); first_k <- vapply(units, function(k) sum(v1[land & u == k]), 0)
          M[, j] <- M[, j] * ifelse(all_k > 0, first_k / all_k, 1) }
        if (sum(M0) > 0) say("%s: first-time gains are %.0f%% of what the run realized", m, 100 * sum(M) / sum(M0)) }
      return(M) }
    a <- vapply(ref, function(y) { v <- hist_vals(m, y) * fits_prev(m, y) * first_time(m, y) * refo_ok(m, y); if (dm_w) wcell <<- wcell + v   # (the cells' historical area: Land Use Demand's weights)
      vapply(units, function(k) sum(v[land & u == k]), 0) }, numeric(length(units)))
    matrix(a, nrow = length(units), dimnames = list(units, ref)) * cell_amt })
  a <- Reduce(`+`, am)
  dr <- sched[SamplingSet == tg$SamplingSet[i]]
  nm <- lev_list[[L]]$Name[match(units, as.integer(lev_list[[L]]$Id))]
  if (anyNA(nm)) fail("%s: %d %s units are not in the stsim list", g, sum(is.na(nm)), L)
  d <- dr[, .(Unit = units), by = .(Iteration, Timestep, HistoricalYear)]
  d[, Amount := a[cbind(match(Unit, units), match(HistoricalYear, ref))]]
  if (dm_w) {   # Land Use Demand: each target unit's ratio by year
    if (sp$method == "Historical") RU <- matrix(1, nrow = length(units), ncol = length(pyrs), dimnames = list(units, pyrs))   # (as drawn: only a factor, below)
    else if (sp$method %in% c("High", "Low")) {   # the record's own range: the unit's highest or lowest third of the years its draws come from
      hr <- demand_history_ratio(a[, as.character(ref_of(tg$SamplingSet[i])), drop = FALSE], sp$method, cap = sp$cap)
      RU <- matrix(rep(hr, length(pyrs)), nrow = length(units), dimnames = list(units, pyrs))
    } else {   # its cells' ratios (their county's pooled unit, or custom unit), weighted by their historical area
      if (!sum(wcell[land])) wcell <- as.numeric(elig(g))   # (targets from a run, or no history: the eligible cells)
      RU <- demand_unit_ratio(ifelse(land, u, NA), sp$pool, wcell, sp$Y)
      if (length(attr(RU, "missing"))) say("%s: no ratio for %s (ratio 1 there); %.0f%% of its historical area is in units with one", g, paste(head(attr(RU, "missing"), 12), collapse = ", "), 100 * attr(RU, "covered"))
      if (sp$cover) check(STAGE, sprintf("%s: the %s table covers most of the study area's historical area", g, sp$method), attr(RU, "covered") >= 0.5, sprintf("%.0f%%", 100 * attr(RU, "covered")))
      # Target Strata coarser than the ratio units (a state, an ecoregion): one blended ratio per target unit
      spn <- attr(RU, "span"); if (max(spn) > 1) say("%s: %d of %d %s target units span several ratio units (up to %d): each gets one ratio, the mean weighted by where its historical area was, so the differences inside a unit are not carried (use Counties as the Target Strata to keep them)",
                                                   g, sum(spn > 1), length(spn), L, max(spn)) }
    if (!is.null(sp$factor) && sp$factor != 1) RU[] <- pmin(RU * sp$factor, sp$cap)   # (Ag Change's balance: this direction's share of it)
    d[, Ratio := RU[cbind(match(Unit, as.numeric(rownames(RU))), match(Timestep, pyrs))]]; d[is.na(Ratio), Ratio := 1]
    a0 <- d[, sum(Amount)]; d[, Amount := Amount * Ratio]
    dm_out[[g]] <- d[, .(Ratio = Ratio[1], MeanArea = mean(Amount) / cell_amt * cell_km2), by = .(Unit, Timestep)][, .(TransitionGroup = g, Unit = nm[match(Unit, units)], Timestep, Ratio, MeanArea)]
    yy <- intersect(c(min(pyrs), 2035L, 2050L, 2065L, max(pyrs)), pyrs)
    say("%s: %s ratio by %s unit, area-weighted mean %s; the projection's area is %.2f x the drawn years' (%.2f km2/yr against %.2f)", g, sp$method, L,
        paste(vapply(yy, function(y) { x <- d[Timestep == y & Ratio > 0]; sprintf("%d %.2f", y, if (nrow(x) && sum(x$Amount) > 0) sum(x$Amount) / sum(x$Amount / x$Ratio) else mean(d[Timestep == y, Ratio])) }, ""), collapse = ", "),
        d[, sum(Amount)] / max(a0, 1e-12), d[, sum(Amount)] / nit / length(pyrs) / cell_amt * cell_km2, a0 / nit / length(pyrs) / cell_amt * cell_km2)
    check(STAGE, sprintf("%s: every Land Use Demand ratio is a number, not below 0%s", g, if (!is.finite(sp$cap)) "" else " and within the cap"),
          all(is.finite(d$Ratio)) && all(d$Ratio >= 0) && (!is.finite(sp$cap) || all(d$Ratio <= sp$cap + 1e-9)), sprintf("%.2f-%.2f", min(d$Ratio), max(d$Ratio)))
    d[, Ratio := NULL] }
  d[, (lev_col[[L]]) := nm[match(Unit, units)]]; d[, TransitionGroupId := g]
  new_tt[[g]] <- d[, c("Iteration", "Timestep", lev_col[[L]], "TransitionGroupId", "Amount"), with = FALSE]
  # where it may happen in the projection: everywhere but the excluded GAP statuses
  ex <- if (is.na(tg$ExcludeGap[i]) || !nzchar(tg$ExcludeGap[i])) integer() else as.integer(strsplit(tg$ExcludeGap[i], "[|,; ]+")[[1]])
  key <- if (length(ex)) paste(ex, collapse = "-") else "all"
  if (is.null(allow_files[[key]])) { ok <- land & !(if (length(ex)) gap %in% ex else FALSE)
    allow_files[[key]] <- write_raster(setValues(rast(P), ifelse(land, as.integer(ok), NA)), sprintf("Projection-Allowed-%s.tif", if (length(ex)) paste0("NotGap", key) else "All"), "INT1U") }
  new_sm[[g]] <- data.table(Iteration = NA_integer_, Timestep = y1 + 1L, TransitionGroupId = g, MultiplierFileName = allow_files[[key]])
  # the members of a named group: on everywhere (the group's map carries the GAP exclusion) or, with Historical Type Shares, each at its
  # share of the group's reference-period area in its unit relative to the largest member's (a unit without history: all at 1)
  if (is.null(allow_files[["all"]])) allow_files[["all"]] <- write_raster(setValues(rast(P), ifelse(land, 1L, NA)), "Projection-Allowed-All.tif", "INT1U")
  tot <- rowSums(a); shr <- vapply(am, function(x) ifelse(tot > 0, rowSums(x) / pmax(tot, 1e-12), 1), numeric(length(units)))
  shr <- matrix(shr, nrow = length(units)); rel <- shr / pmax(apply(shr, 1, max), 1e-12); rel[tot <= 0, ] <- 1
  for (j in seq_along(ms)) { m <- ms[j]; if (m == g) next
    f <- allow_files[["all"]]
    if (type_shares) { v <- rep(NA_real_, length(land)); v[land] <- rel[match(u[land], units), j]
      f <- write_raster(setValues(rast(P), v), sprintf("Projection-Share-%s.tif", gsub("[^A-Za-z0-9]+", "-", sub(TYPE_SUFFIX, "", m, fixed = TRUE))), "FLT4S") }
    new_sm[[m]] <- data.table(Iteration = NA_integer_, Timestep = y1 + 1L, TransitionGroupId = m, MultiplierFileName = f) }
  # a Projection Setup result already holds stage 10's surfaces for the group or its members (projections rerun stage 9 for the hand-over): keep them
  for (m in unique(c(g, ms))) { sf10 <- sm[TransitionGroupId == m & Timestep == y1 + 1 & is.na(Iteration) & grepl("^Suitability-", basename(MultiplierFileName)), MultiplierFileName]
    if (length(sf10) && !is.null(new_sm[[m]])) new_sm[[m]][, MultiplierFileName := sf10[1]] }
  if (length(ms) > 1 || ms[1] != g) say("%s: members %s; their historical shares %s (%s)", g, paste(ms, collapse = ", "),
      paste(sprintf("%.0f%%", 100 * colSums(matrix(vapply(am, rowSums, numeric(length(units))), nrow = length(units))) / max(sum(a), 1e-12)), collapse = " / "),
      if (type_shares) "used: Historical Type Shares" else "not used: the spatial allocation decides the type")
  el <- elig(g); share <- if (length(ex)) sum(el & !(gap %in% ex)) / max(1, sum(el)) else 1
  rates[[g]] <- data.table(TransitionGroup = g, Method = "Target", Unit = nm, MeanArea = rowMeans(a) / cell_amt * cell_km2,
                           MinArea = apply(a, 1, min) / cell_amt * cell_km2, MaxArea = apply(a, 1, max) / cell_amt * cell_km2, AllowedShare = share)
  ry <- ref_of(tg$SamplingSet[i]); say("%s: target by %s (%d units), mean %.2f km2/yr over %d-%d (%s)%s", g, L, length(units), sum(rowMeans(a[, match(ry, ref), drop = FALSE])) / cell_amt * cell_km2, min(ry), max(ry), if (is.null(TR)) "the historical maps" else sprintf("realized in run %s", tgt_run),
      if (length(ex)) sprintf("; %.0f%% of eligible land allowed (not GAP %s)", 100 * share, paste(ex, collapse = ", ")) else "") }
progressBar()

tm_part("fire")
# ---- fire (method 1): the pyrome's burned fraction x slope selectivity, the drawn year's severity mix, perimeter fire sizes -----------
fire_rows <- pt[Method == "Probability" & TransitionGroupId == fire_g]; fire_sd <- data.table(); fire_out <- list(ign = NA_character_)
tm_part("fire method 3")
# ---- fire method 3: whole lucasFireC2F seasons, one-way (user decision 2026-10-23). Each projection year and iteration draws a
# season of a C2F run (its per-burn effects table: season, 1-based cell of the C2F grid, MTBS-style class 1-4); each severity type
# gets the season's burned fraction of every model cell (classes 1-2 low, 3 medium, 4 high; a cell burned twice in a season keeps
# its worst class), the fire group itself 1. C2F gives the fires' shape, so no size distribution, slope or ignition surface.
if (nrow(fire_rows) && fire_m == 3) { g <- fire_g; ms <- mem[[g]]
  lib <- nz(fo$C2FLibrary, NA_character_); rid <- nz(fo$C2FScenarioId, NA_integer_)
  if (is.na(lib) || is.na(rid)) fail("Fire Options: method 3 needs the lucasFireC2F library and result scenario id")
  D <- file.path(paste0(lib, ".data"), sprintf("Scenario-%d", rid))
  bef <- file.path(D, "lucasFireC2F_OutputBurnEffects", "burn_effects.parquet"); gf <- file.path(D, "lucasFireC2F_LandscapeRasters", "fire_zone.tif")
  if (!file.exists(bef) || !file.exists(gf)) fail("Fire Options: C2F result %d of %s has no per-burn effects table or landscape grid (run its stage 8 with the burn effects table on)", rid, basename(lib))
  g2 <- rast(gf); box <- project(as.polygons(ext(P), crs = crs(P)), crs(g2)); cidx <- cells(g2, ext(box))
  zv <- values(g2, mat = FALSE)[cidx]; cidx <- cidx[!is.na(zv)]
  mc <- cellFromXY(P, project(vect(xyFromCell(g2, cidx), crs = crs(g2)), crs(P)) |> crds()); keep <- !is.na(mc) & land[mc]; cidx <- cidx[keep]; mc <- mc[keep]
  covered <- mean(which(land) %in% mc)
  if (covered < 0.95) say("%s: the C2F grid covers %.0f%% of the land cells: the rest gets no fire from C2F seasons", g, 100 * covered)
  ev <- as.data.table(arrow::read_parquet(bef, col_select = c("Season", "Cell", "SeverityClass")))[Cell %in% cidx][, .(Sev = max(SeverityClass)), by = .(Season, Cell)]
  NS <- max(as.data.table(arrow::read_parquet(bef, col_select = "Season"))$Season)
  dr <- sched[SamplingSet == fire_rows$SamplingSet[1]]; set.seed(seed * 1000L + 99L); dr[, HistoricalYear := sample.int(NS, .N, replace = TRUE)]
  sched[SamplingSet == fire_rows$SamplingSet[1], HistoricalYear := dr$HistoricalYear]
  frac <- prod(res(g2)) / prod(res(P)); sev_of <- function(m) if (grepl("High", m)) 4L else if (grepl("Medium|Moderate", m)) 3L else 1:2
  ones <- write_raster(setValues(rast(P), ifelse(land, 1L, NA)), "Projection-Allowed-All.tif", "INT1U"); sfile <- list(); burned <- c()
  for (s in sort(unique(dr$HistoricalYear))) { e <- ev[Season == s]; burned[as.character(s)] <- nrow(e) * prod(res(g2)) / 1e6
    for (m in ms) { v <- rep(NA_real_, length(land)); v[land] <- 0; x <- e[Sev %in% sev_of(m)]
      if (nrow(x)) { cnt <- tabulate(mc[match(x$Cell, cidx)], nbins = length(land)); v[land] <- pmin(1, cnt[land] * frac) }
      sfile[[paste(m, s)]] <- write_raster(setValues(rast(P), v), sprintf("Projection-%s-C2F_%d.tif", gsub("[^A-Za-z0-9]+", "-", sub(TYPE_SUFFIX, "", m, fixed = TRUE)), s), "FLT4S") } }
  new_sm[[g]] <- dr[, .(Iteration, Timestep, TransitionGroupId = g, MultiplierFileName = ones)]
  for (m in ms) { h <- sm[TransitionGroupId == m & is.na(Iteration) & Timestep <= y1]; if (!nrow(h)) h <- sm[TransitionGroupId == m & Iteration %in% 1L & Timestep <= y1]
    new_sm[[m]] <- rbind(h[, .(Iteration = rep(seq_len(nit), each = .N), Timestep = rep(Timestep, nit), TransitionGroupId = m, MultiplierFileName = rep(MultiplierFileName, nit))],
                         dr[, .(Iteration, Timestep, TransitionGroupId = m, MultiplierFileName = unlist(sfile[paste(m, HistoricalYear)]))]) }
  hb <- Reduce(`+`, lapply(ms, function(m) vapply(ref, function(y) sum(hist_vals(m, y)[land]), 0))) * cell_km2
  rates[[g]] <- data.table(TransitionGroup = g, Method = "lucasFireC2F seasons", Unit = sprintf("C2F result %d (%d seasons)", rid, NS), MeanArea = mean(burned[as.character(dr$HistoricalYear)]),
                           MinArea = min(burned), MaxArea = max(burned), AllowedShare = covered)
  say("%s: %d lucasFireC2F seasons of result %d (%s); drawn seasons burn %.2f km2/yr on the study area's C2F cells (mean), the fire record %.2f km2/yr (%d-%d)",
      g, NS, rid, basename(lib), mean(burned[as.character(dr$HistoricalYear)]), mean(hb), rs, re) }
if (nrow(fire_rows) && fire_m < 3) { g <- fire_g; ms <- mem[[g]]; u <- unit_map(fire_rows$UnitSource[1]); el <- elig(g); units <- sort(unique(u[el]))
  den <- vapply(units, function(k) sum(el & u == k), 0); dr <- sched[SamplingSet == fire_rows$SamplingSet[1]]
  # burned cells by severity member, unit and year
  A <- lapply(ms, function(m) { a <- vapply(ref, function(y) { v <- hist_vals(m, y); vapply(units, function(k) sum(v[el & u == k]), 0) }, numeric(length(units)))
    matrix(a, nrow = length(units), dimnames = list(units, ref)) })
  tot <- Reduce(`+`, A); fr <- tot / pmax(den, 1)
  # slope selectivity: burned fraction per year by 30 m slope (averaged to the model grid) relative to the average, shrunk to 1 where few cells
  w <- rep(1, length(land)); ign_file <- NA_character_
  # method 2: an FSim-type burn probability guides where fire goes (it already holds terrain and fuels, so it replaces slope
  # selectivity), and the ignitions follow it or the FPA-FOD ignition density (Fire Options, user decision 2026-10-23)
  if (fire_m == 2) { bpf <- nz(fo$BurnProbabilityFile, NA_character_); if (is.na(bpf) || !nzchar(bpf)) bpf <- read_data_sources("BurnProbabilityFile")$BurnProbabilityFile
    if (!file.exists(bpf)) fail("Fire Options: burn probability raster not found (%s)", bpf)
    bp_r <- rast(bpf); bpm <- values(project(crop(bp_r, project(as.polygons(ext(P), crs = crs(P)), crs(bp_r)), snap = "out"), P, method = "average"), mat = FALSE)
    bpm[is.na(bpm) | bpm < 0] <- 0
    if (any(el) && !any(bpm[el] > 0)) fail("Fire Options: the burn probability raster (%s) is 0 or missing over the burnable land", bpf)   # (no burnable land: nothing to place, to-do 60)
    w <- bpm; slope_on <- FALSE
    say("%s: burn probability %s; mean %.4f/yr on burnable cells (slope selectivity off: the burn probability holds terrain)", g, basename(bpf), mean(bpm[el]))
    ig <- if (ign_src == 1) bpm else {
      ff <- read_data_sources("FpaFodFile")$FpaFodFile; bw <- nz(fo$IgnitionBandwidth, 5000)
      box <- st_as_sfc(st_bbox(st_buffer(st_as_sfc(st_bbox(ext(P) , crs = st_crs(crs(P)))), 3 * bw)))
      home_coverage(box, "FpaFodFile", "the ignition kernel's reach (3 x the bandwidth around the study area)", warn_only = TRUE)
      pts <- st_read(ff, layer = "Fires", wkt_filter = st_as_text(st_transform(box, st_crs(st_read(ff, layer = "Fires", query = "SELECT * FROM Fires LIMIT 0", quiet = TRUE)))), quiet = TRUE)
      pts <- st_transform(pts, crs(P)); n <- rasterize(vect(pts), rast(P), fun = "count", background = 0)
      sg <- bw / res(P)[1]; k <- max(1, ceiling(3 * sg)); gw <- outer(-k:k, -k:k, function(a, b) exp(-(a^2 + b^2) / (2 * sg^2))); gw <- gw / sum(gw)
      dv <- values(focal(n, w = gw, fun = "sum", na.rm = TRUE), mat = FALSE); dv[is.na(dv)] <- 0
      say("%s ignitions: FPA-FOD density from %d fire origins %s, smoothed over %g m", g, nrow(pts), basename(ff), bw); dv }
    iv <- rep(NA_real_, length(land)); iv[land] <- 0; for (k in units) { i <- el & u == k; iv[i] <- if (any(ig[i] > 0)) ig[i] / mean(ig[i]) else 1 }
    ign_file <- write_raster(setValues(rast(P), iv), sprintf("Projection-%s-Ignition.tif", gsub("[^A-Za-z0-9]+", "-", g)), "FLT4S")
    say("%s ignitions: %s (Spatial Initiation Multiplier, mean 1 within each %s unit)", g, if (ign_src == 1) "the burn probability" else "FPA-FOD ignition density", fire_rows$UnitSource[1]) }
  if (slope_on) { dem <- rast(read_data_sources("ElevationFile")$ElevationFile)
    d <- crop(dem, project(as.polygons(ext(P), crs = crs(P)), crs(dem)), snap = "out"); sl <- values(project(terrain(d, "slope", unit = "degrees"), P, method = "average"), mat = FALSE)
    b <- Reduce(`+`, lapply(ms, function(m) Reduce(`+`, lapply(ref, function(y) hist_vals(m, y))))) / length(ref)
    ok <- el & !is.na(sl); brk <- c(0, 5, 10, 15, 20, 25, 30, 35, 90); bin <- findInterval(sl[ok], brk, rightmost.closed = TRUE); mb <- mean(b[ok]); K <- 30
    st <- data.table(bin = bin, b = b[ok])[, .(Cells = .N, B = sum(b)), by = bin][order(bin)]
    st[, `:=`(SlopeFrom = brk[bin], SlopeTo = brk[bin + 1], BurnedPerYear = B / Cells, Ratio = ((B + K * mb) / (Cells + K)) / max(mb, 1e-12))]
    mid <- (st$SlopeFrom + pmin(st$SlopeTo, 45)) / 2
    w[ok] <- if (nrow(st) > 1) approx(mid, st$Ratio, sl[ok], rule = 2)$y else 1
    fire_out$slope <- st[, .(SlopeFrom, SlopeTo, Cells, BurnedPerYear, Ratio)]
    say("%s slope selectivity (burned share by slope, %d-%d): %s", g, rs, re, paste(sprintf("%g-%g deg %.2f", st$SlopeFrom, st$SlopeTo, st$Ratio), collapse = "; ")) }
  wn <- rep(0, length(land)); for (k in units) { i <- el & u == k; wn[i] <- if (any(w[i] > 0)) w[i] / mean(w[i]) else 1 }
  fire_out$ign <- ign_file
  # severity shares: the drawn year's mix in the unit; a unit and year without fire takes its long-term mix (no fire burns then anyway)
  lt <- matrix(vapply(A, rowSums, numeric(length(units))), nrow = length(units)); all_sh <- colSums(lt) / max(sum(lt), 1e-12)
  lt <- lt / pmax(rowSums(lt), 1e-12); z0 <- rowSums(lt) == 0; if (any(z0)) lt[z0, ] <- matrix(all_sh, sum(z0), length(ms), byrow = TRUE)
  ffile <- list(); sfile <- list(); lost <- 0; tot_p <- 0; nm_g <- gsub("[^A-Za-z0-9]+", "-", sub(TYPE_SUFFIX, "", g, fixed = TRUE))
  if (fire_clim) {
    # (to-do 9, src/fire-climate.R) the fire years come from the Projection Climate result: one pattern map, and the drawn year's burned
    # fraction and severity mix as a lookup by the drawn year
    fdef <- fire_definitions(prj, ms); if (length(fdef)) fail("Fire: the library's definitions lack the names the climate lookup needs (%s). Close the library in SyncroSim and run tools/add-definitions.R on it, or choose 'As this setup draws them' on the projection's Fire page", paste(fdef, collapse = "; "))
    yc <- as.character(ref); frm <- rowMeans(fr[, yc, drop = FALSE]); p <- frm[match(u[el], units)] * wn[el]
    m <- rep(NA_real_, length(land)); m[land] <- 0; m[el] <- pmin(1, p)
    pfile <- write_raster(setValues(rast(P), m), sprintf("Projection-%s-Pattern.tif", nm_g), "FLT4S")
    v1 <- rep(NA_real_, length(land)); v1[land] <- 0; v1[el] <- 1; ofile <- write_raster(setValues(rast(P), v1), sprintf("Projection-%s-Severity.tif", nm_g), "INT1U")
    Rr <- colSums(tot[, yc, drop = FALSE]) / max(sum(den), 1); ratio <- if (mean(Rr) > 0) Rr / mean(Rr) else Rr * 0
    shr <- vapply(seq_along(ms), function(j) { a <- colSums(A[[j]][, yc, drop = FALSE]); t <- colSums(tot[, yc, drop = FALSE]); ifelse(t > 0, a / pmax(t, 1e-12), all_sh[j]) }, numeric(length(yc)))
    shr <- matrix(shr, nrow = length(yc)); fire_lk <- fire_lookup(ratio, t(shr), ms, g, min(pyrs))
    for (k in seq_along(yc)) { q <- p * ratio[k]; lost <- lost + sum(pmax(q - 1, 0)); tot_p <- tot_p + sum(q) }
    new_sm[[g]] <- data.table(Iteration = seq_len(nit), Timestep = y1 + 1L, TransitionGroupId = g, MultiplierFileName = pfile)
    for (mm in ms) { h <- sm[TransitionGroupId == mm & is.na(Iteration) & Timestep <= y1]; if (!nrow(h)) h <- sm[TransitionGroupId == mm & Iteration %in% 1L & Timestep <= y1]
      new_sm[[mm]] <- rbind(h[, .(Iteration = rep(seq_len(nit), each = .N), Timestep = rep(Timestep, nit), TransitionGroupId = mm, MultiplierFileName = rep(MultiplierFileName, nit))],
                            data.table(Iteration = seq_len(nit), Timestep = y1 + 1L, TransitionGroupId = mm, MultiplierFileName = ofile)) }
    # severity patches and the reburn rule (src/fire-severity.R, to-do 2): the record's fires with the state class and age the year
    # before (the Projection Start run's yearly maps where it has them, else the Build's start maps aged), the start's vegetation
    if (sev_p || sev_r) {
      sk <- sev_key(ms); sv_of <- function(k) names(sk)[which(sk == k)[1]]
      hyrs <- Filter(function(y) any(vapply(ms, function(mm) !is.na(hist_file(mm, y)), TRUE)), (y0 + 1L):y1)
      hd9 <- if (!is.na(hid)) file.path(paste0(main_library(), ".data"), sprintf("Scenario-%d", hid)) else NA_character_
      age_b <- values(rast(ic$AgeFileName[1]), mat = FALSE); cls_nm <- function(v) scl$Name[match(v, as.integer(scl$Id))]
      yr_map <- function(folder, pfx, y) if (is.na(hd9)) "" else file.path(hd9, folder, sprintf("%s.it1.ts%d.tif", pfx, y))
      run_maps <- !is.na(hd9) && file.exists(yr_map("stsim_OutputSpatialState", "sc", y0 + 1L))
      sev_b <- sev_build(list(P = P, land = land, el = el, pb = m, members = ms, high_types = unique(grp_types(sv_of("H"))), yrs = hyrs,
        sev = function(y) list(H = hist_vals(sv_of("H"), y), M = hist_vals(sv_of("M"), y), L = hist_vals(sv_of("L"), y)),
        cls_at = function(y) { f <- yr_map("stsim_OutputSpatialState", "sc", y); if (nzchar(f) && file.exists(f)) cls_nm(values(rast(f), mat = FALSE)) else cls_nm(vS0) },
        age_at = function(y) { f <- yr_map("stsim_OutputSpatialAge", "age", y); if (nzchar(f) && file.exists(f)) values(rast(f), mat = FALSE) else age_b + (y - y0) },
        cls0 = cls_nm(vS), age0 = if (!is.na(hid)) age_start9 else age_b, dem = rast(read_data_sources("ElevationFile")$ElevationFile),
        nit = nit, pyrs = pyrs, seed = seed, ys = if (!is.na(hid)) y1 else y0, patches = sev_p, high = sev_r, gap = sev_gp, write_raster = write_raster, say = say))
      if (!is.null(sev_b)) say("Fire severity: the record's state class and age %s", if (run_maps) sprintf("from historical run %d's yearly maps", hid) else "from the Build's start maps (aged a year a year)")
      if (!is.null(sev_b) && !is.null(sev_b$sm)) for (mm in unique(sev_b$sm$TransitionGroupId)) new_sm[[mm]] <- rbind(new_sm[[mm]][Timestep <= y1], sev_b$sm[TransitionGroupId == mm]) }
    sched <-rbind(sched[SamplingSet != FIRE_SET], dr[, .(Iteration, Timestep, SamplingSet = FIRE_SET, HistoricalYear)])
    say("%s: fire years from the Projection Climate result (the Fire page): one pattern map (each unit's mean burned fraction over %d-%d x %s) and the drawn year's burned area (%.2f to %.2f times the reference mean) and severity mix as a lookup by the drawn year%s. Every projection from this setup needs a Projection Climate result that depends on this setup",
        g, rs, re, if (fire_m == 2) "the burn probability" else if (slope_on) "slope selectivity" else "1", min(ratio), max(ratio),
        if (length(units) > 1) sprintf("; %d units: the drawn year sets the study area's total, each unit keeps its long-run share", length(units)) else "")
  } else
  for (y in sort(unique(dr$HistoricalYear))) { yc <- as.character(y); m <- rep(NA_real_, length(land)); m[land] <- 0
    p <- fr[match(u[el], units), yc] * wn[el]; lost <- lost + sum(pmax(p - 1, 0)); tot_p <- tot_p + sum(p); m[el] <- pmin(1, p)
    ffile[[yc]] <- write_raster(setValues(rast(P), m), sprintf("Projection-%s_%d.tif", nm_g, y), "FLT4S")
    for (j in seq_along(ms)) { s <- ifelse(tot[, yc] > 0, A[[j]][, yc] / pmax(tot[, yc], 1e-12), lt[, j]); v <- rep(NA_real_, length(land)); v[land] <- 0
      v[el] <- s[match(u[el], units)]
      sfile[[paste(ms[j], yc)]] <- write_raster(setValues(rast(P), v), sprintf("Projection-%s-Share_%d.tif", gsub("[^A-Za-z0-9]+", "-", sub(TYPE_SUFFIX, "", ms[j], fixed = TRUE)), y), "FLT4S") } }
  if (!fire_clim) { new_sm[[g]] <- dr[, .(Iteration, Timestep, TransitionGroupId = g, MultiplierFileName = unlist(ffile[as.character(HistoricalYear)]))]
  for (m in ms) { h <- sm[TransitionGroupId == m & is.na(Iteration) & Timestep <= y1]; if (!nrow(h)) h <- sm[TransitionGroupId == m & Iteration %in% 1L & Timestep <= y1]
    new_sm[[m]] <- rbind(h[, .(Iteration = rep(seq_len(nit), each = .N), Timestep = rep(Timestep, nit), TransitionGroupId = m, MultiplierFileName = rep(MultiplierFileName, nit))],
                         dr[, .(Iteration, Timestep, TransitionGroupId = m, MultiplierFileName = unlist(sfile[paste(m, HistoricalYear)]))]) } }
  ua <- fr * den * cell_km2
  rates[[g]] <- data.table(TransitionGroup = g, Method = "Probability (fire)", Unit = sprintf("%s %s", fire_rows$UnitSource[1], units), MeanArea = rowMeans(ua),
                           MinArea = apply(ua, 1, min), MaxArea = apply(ua, 1, max), AllowedShare = 1)
  say("%s: rate by %s (%d units), mean %.2f km2/yr over %d-%d; severity %s; %d distinct years drawn%s", g, fire_rows$UnitSource[1], length(units), sum(rowMeans(ua)), rs, re,
      paste(sprintf("%s %.0f%%", sub(".*: | \\[Type\\]", "", ms), 100 * all_sh), collapse = " / "), uniqueN(dr$HistoricalYear),
      if (lost > 0) sprintf("; %.2f%% of the drawn area above probability 1 after slope selectivity (cut)", 100 * lost / max(tot_p, 1e-12)) else "")
  # fire sizes: interagency perimeters (wildfire; daily perimeters and prescribed fire left out; one per incident and year, its
  # largest record) touching the units, in model cells, as the fire group's size distribution
  fp <- read_fire_perimeters(read_data_sources("FirePerimeterHistoryFile")$FirePerimeterHistoryFile, rs, re, c("INCIDENT", "FEATURE_CA", "GIS_ACRES"))
  fp <- fp[fp$FEATURE_CA %in% c("Wildfire", "Wildfire Final Fire Perimeter", "Wildfire for Resource Benefit") & !is.na(fp$GIS_ACRES) & fp$GIS_ACRES > 0, ]
  upoly <- strata_polygons(rows[[fire_rows$UnitSource[1]]], env$PackageDirectory); upoly <- st_union(upoly[upoly$StratumId %in% units, ])
  fp <- st_transform(st_make_valid(fp), st_crs(upoly)); fp <- fp[lengths(st_intersects(fp, upoly)) > 0, ]
  fd <- as.data.table(st_drop_geometry(fp))[, .(Acres = max(as.numeric(GIS_ACRES))), by = .(yr, Incident = toupper(trimws(INCIDENT)))]
  cell_ha <- prod(res(P)) / 1e4; n <- pmax(1, round(fd$Acres * 0.40468564224 / cell_ha))
  brk <- c(1, 2, 3, 5, 10, 20, 50, 100, 200, 500, 1e3, 2e3, 5e3, 1e4, 2e4, 5e4, 1e5, 2e5, 5e5, 1e6); br <- brk[brk <= brk[min(which(brk >= max(n)))]]
  cnt <- as.numeric(table(factor(findInterval(n, c(0, br), left.open = TRUE), levels = seq_along(br))))
  fire_out$size <- data.table(MaximumCells = as.integer(br), MaximumArea = br * cell_amt, Fires = as.integer(cnt), Share = cnt / sum(cnt))
  fire_sd <- data.table(TransitionGroupId = g, MaximumArea = br * cell_amt, RelativeAmount = cnt)[RelativeAmount > 0]
  say("%s sizes: %d wildfires %d-%d touching the %s units; median %.0f ha, largest %.0f ha (%d model cells); %.0f%% one model cell",
      g, nrow(fd), rs, re, fire_rows$UnitSource[1], median(fd$Acres) * 0.40468564224, max(fd$Acres) * 0.40468564224, max(n), 100 * mean(n == 1)) }
progressBar()

tm_part("probabilities")
# ---- probabilities --------------------------------------------------------------------------------------------------------
pg <- pt[Method == "Probability" & TransitionGroupId != fire_g]; prob_files <- list()
for (i in seq_len(nrow(pg))) { g <- pg$TransitionGroupId[i]; u <- unit_map(pg$UnitSource[i]); el <- elig(g); units <- sort(unique(u[el]))
  den <- vapply(units, function(k) sum(el & u == k), 0)
  dr <- sched[SamplingSet == pg$SamplingSet[i]]
  fr <- matrix(0, length(units), length(ref), dimnames = list(units, ref))
  for (y in ref) { v <- hist_vals(g, y); fr[, as.character(y)] <- vapply(units, function(k) sum(v[el & u == k]), 0) / pmax(den, 1) }
  # one map per drawn year: each eligible cell gets its unit's fraction
  for (y in sort(unique(dr$HistoricalYear))) { m <- rep(NA_real_, length(land)); m[land] <- 0
    m[el] <- fr[match(u[el], units), as.character(y)]
    prob_files[[paste(g, y)]] <- if (max(m, na.rm = TRUE) > 0) write_raster(setValues(rast(P), m), sprintf("Projection-%s_%d.tif", gsub("[^A-Za-z0-9]+", "-", sub(TYPE_SUFFIX, "", g, fixed = TRUE)), y), "FLT4S")
                                 else hist_file(g, y) }
  # the group's historical rows copied to every iteration, so ST-Sim never has to fall back from iteration rows to shared ones
  h <- sm[TransitionGroupId == g & is.na(Iteration) & Timestep <= y1]
  # (a build or setup that already ran stage 9 holds them per iteration: take iteration 1's, copies of the shared rows - without this a
  # Projection Setup on such a build lost fire's historical maps and projections from it had no fire, found 2026-10-22)
  if (!nrow(h)) h <- sm[TransitionGroupId == g & Iteration %in% 1L & Timestep <= y1]
  new_sm[[g]] <- rbind(h[, .(Iteration = rep(seq_len(nit), each = .N), Timestep = rep(Timestep, nit), TransitionGroupId = g, MultiplierFileName = rep(MultiplierFileName, nit))],
                       dr[, .(Iteration, Timestep, TransitionGroupId = g, MultiplierFileName = unlist(prob_files[paste(g, HistoricalYear)]))])
  ua <- fr * den * cell_km2
  rates[[g]] <- data.table(TransitionGroup = g, Method = "Probability", Unit = sprintf("%s %s", pg$UnitSource[i], units), MeanArea = rowMeans(ua),
                           MinArea = apply(ua, 1, min), MaxArea = apply(ua, 1, max), AllowedShare = 1)
  say("%s: rate by %s (%d units), mean %.2f km2/yr over %d-%d; %d distinct years drawn", g, pg$UnitSource[i], length(units), sum(rowMeans(ua)), rs, re, uniqueN(dr$HistoricalYear)) }

tm_part("drought and insect mortality")
# ---- drought and insect mortality (to-do 3 phase 2; src/mortality.R) --------------------------------------------------------
# How much: blocks of consecutive reference years (the projection's Mortality page: block length, its own reference years), one drawn year for every
# unit; a unit is an ecodivision's softwood class, and the drawn year gives it the share of its open forest that had the event, as a
# Transition Multiplier Value on the pathways' probability of 1. Where: a fitted surface (mean 1 in every unit), the patch sizes of
# the record, and spread from recent die-off (ST-Sim adjacency), all read from stage 6's yearly maps of the group.
mo9 <- tryCatch(mortality_projection_options(tryCatch(read_ds("MortalityProjection"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
mo9$enabled <- tryCatch(mortality_options(tryCatch(read_ds("MortalityOptions"), error = function(e) data.table()))$enabled, error = function(e) TRUE)
mort <- NULL
if (MORT_GROUP %in% unique(sm$TransitionGroupId)) {
  why_off <- if (!mo9$enabled) "the Build's Mortality page: the event is off" else if (mo9$projection == "off") "the projection's Mortality page: Off" else
    if (!MORT_GROUP %in% ann) "the Build mapped no event" else NA_character_
  if (!is.na(why_off)) say("Drought and insect mortality: off in the projection (%s)", why_off) else {
    scm <- stsim_list("StateClass"); stm <- stsim_list("Stratum"); pwm <- pw[TransitionTypeId == MORT_TYPE]
    src_id <- as.integer(scm$Id[match(pwm$StateClassIdSource, scm$Name)]); vP9 <- lev$Primary
    elm <- land & vS0 %in% src_id; age0 <- values(rast(ic$AgeFileName[1]), mat = FALSE)
    mage <- { v <- suppressWarnings(as.numeric(tryCatch(mortality_options(read_ds("MortalityOptions"))$min_age, error = function(e) NA))); if (is.na(v)) suppressWarnings(min(as.numeric(pwm$AgeMin), na.rm = TRUE)) else v }
    if (!is.finite(mage)) mage <- 0
    # each cell's event year from the yearly maps (ranked selection writes 1 and 0; fraction as probability writes shares)
    rec <- sort(as.integer(sm[TransitionGroupId == MORT_GROUP & Timestep > y0 & Timestep <= y1 & !is.na(MultiplierFileName) & !grepl("^Off", basename(MultiplierFileName)), unique(Timestep)]))
    evm <- rep(NA_integer_, length(land)); fr_y <- list(); whole <- TRUE
    for (y in rec) { v <- hist_vals(MORT_GROUP, y); v[!land] <- 0; if (any(v > 0 & v < 1 - 1e-6)) whole <- FALSE; fr_y[[as.character(y)]] <- v; evm[v >= 1 - 1e-6] <- y }
    # the record runs from its first mapped year to its last; a year inside it with no map had no event
    rec_y <- if (length(rec)) min(rec):max(rec) else integer()
    mref <- intersect(seq(nz(mo9$ref_start, rs), nz(mo9$ref_end, re)), rec_y)
    # no event in the record, or none in the reference years: a rate of zero, so none in the projection (user 2026-12-01: a transition
    # with nothing on record projects nothing and the run goes on; it had stopped the setup, Sabine NWR)
    none_why <- if (!length(rec_y)) "the Build mapped no event in the study area" else if (!length(mref))
      sprintf("the reference years %d-%d hold no year of the mapped record (%d-%d)", nz(mo9$ref_start, rs), nz(mo9$ref_end, re), min(rec_y), max(rec_y)) else NA_character_
    if (!is.na(none_why)) elm[] <- FALSE
    unit <- ifelse(elm, vP9 * 1e5 + vS0, NA_real_); us <- sort(unique(unit[elm])); ui <- match(unit, us); nu <- length(us)
    if (!nu) say("Drought and insect mortality: no events in the projection (%s)", if (!is.na(none_why)) none_why else "no cell of the study area is in a softwood class with the pathway") else {
      openm <- function(y) mortality_open(if (whole) evm else rep(NA_integer_, length(land)), elm, age0, mage, y0, y)
      fv <- function(y) { v <- fr_y[[as.character(y)]]; if (is.null(v)) numeric(length(land)) else v }
      wsum <- function(v, k) { s <- as.numeric(tapply(v[k], factor(ui[k], levels = seq_len(nu)), sum)); s[is.na(s)] <- 0; s }
      Em <- vapply(rec_y, function(y) wsum(fv(y), elm), numeric(nu)); Nm <- vapply(rec_y, function(y) as.numeric(tabulate(ui[openm(y)], nu)), numeric(nu))
      Em <- matrix(Em, nu, dimnames = list(us, rec_y)); Nm <- matrix(Nm, nu, dimnames = list(us, rec_y)); cells0 <- tabulate(ui[elm], nu)
      rt <- mortality_rate_table(Em, Nm, us %/% 1e5, cells0, MORTP$small_km2 / cell_km2)
      u_eco <- stm$Name[match(us %/% 1e5, as.integer(stm$Id))]; u_cls <- scm$Name[match(us %% 1e5, as.integer(scm$Id))]
      if (anyNA(u_eco) || anyNA(u_cls)) fail("Mortality: %d rate units are not in the stsim strata or state class lists", sum(is.na(u_eco) | is.na(u_cls)))
      # the draws: blocks of the reference years, its own sampling set
      drm <- mortality_blocks(mref, pyrs, nit, mo9$block, seed * 1000L + 77L); drm[, SamplingSet := MORT_SET]
      sched <- rbind(sched[SamplingSet != MORT_SET], drm[, .(Iteration, Timestep, SamplingSet, HistoricalYear)])
      jr <- match(drm$HistoricalYear, rec_y)
      # (2.0.3) the Mortality page's Timing and Amount. "As this setup draws them": the rate of every unit, iteration and year as a plain row,
      # as in 2.0.2. "From the Projection Climate result": the rates as a lookup by the drawn year (a multiplier row per unit whose value is
      # read from the Distributions sheet by the external variable "the drawn historical year", and a second multiplier read by a percentage),
      # with no values for the two variables: a Projection Climate result that depends on this setup supplies them (this setup's blocks, placed
      # in its run's dry periods and scaled, or as drawn when its two settings are blank). The setup holds no climate, so it still serves any
      # number of climate futures; every projection from it then needs such a result (ST-Sim stops without the values) (user 2026-11-25).
      mort_dv <- NULL
      if (mo9$climate) { mdef <- mortality_definitions(prj, u_cls); if (length(mdef)) fail("Mortality: the library's definitions lack the names the lookup needs (%s). Close the library in SyncroSim and run tools/add-definitions.R on it, or choose 'As this setup draws them' on the projection's Mortality page", paste(mdef, collapse = "; "))
        lk <- mortality_lookup(rt, rec_y, mref, u_eco, u_cls, min(pyrs)); mort_tmv <- lk$tmv; mort_dv <- lk$dv
        say("Drought and insect mortality: timing and amount from the Projection Climate result (the Mortality page): rates written as a lookup by the drawn year (%d units, %d reference years). Every projection from this setup needs a Projection Climate result that depends on this setup", nu, length(mref))
      } else
      mort_tmv <- rbindlist(c(lapply(seq_len(nu), function(k) data.table(Iteration = drm$Iteration, Timestep = drm$Timestep, StratumId = u_eco[k], StateClassId = u_cls[k], TransitionGroupId = MORT_GROUP, Amount = signif(rt$rate[k, jr], 6))),
                              list(data.table(Iteration = drm$Iteration, Timestep = drm$Timestep, StratumId = NA_character_, StateClassId = NA_character_, TransitionGroupId = MORT_GROUP, Amount = signif(rt$all[jr], 6)))))   # (a class with no unit of its own: the study area's rate)
      jm <- match(mref, rec_y); all_rec <- sum(Em) / max(sum(Nm), 1); all_ref <- sum(Em[, jm]) / max(sum(Nm[, jm]), 1)
      say("Drought and insect mortality: %d units (ecodivision by softwood class; %d under %g km2 take their ecodivision's pooled rate); reference years %d-%d (%s), %d with an event: mean %.3f%% of the open forest a year (%.2f km2/yr), against %.3f%% over the whole record %d-%d; blocks of %d years, %d iterations",
          nu, sum(rt$pooled), MORTP$small_km2, min(mref), max(mref), if (is.na(mo9$ref_start) && is.na(mo9$ref_end)) "Projection Options" else "the Mortality page", sum(colSums(Em[, jm, drop = FALSE]) > 0),
          100 * all_ref, sum(Em[, jm]) / length(jm) * cell_km2, 100 * all_rec, min(rec_y), max(rec_y), mo9$block, nit)
      say("  drawn: mean %.3f%% a year over all iterations and years (iterations from %.3f%% to %.3f%%); highest unit and year %.2f%%", 100 * mean(rt$all[jr]),
          100 * min(drm[, mean(rt$all[match(HistoricalYear, rec_y)]), by = Iteration]$V1), 100 * max(drm[, mean(rt$all[match(HistoricalYear, rec_y)]), by = Iteration]$V1), 100 * max(rt$rate[, jm]))
      ua <- rt$rate[, jm, drop = FALSE] * Nm[, jm, drop = FALSE] * cell_km2
      rates[[MORT_GROUP]] <- data.table(TransitionGroup = MORT_GROUP, Method = "Mortality rate (blocks)", Unit = sprintf("%s | %s%s", u_eco, sub("^Forest: ", "", u_cls), ifelse(rt$pooled, " (pooled rate)", "")),
                                        MeanArea = rowMeans(ua), MinArea = apply(ua, 1, min), MaxArea = apply(ua, 1, max), AllowedShare = 1)
      check(STAGE, "mortality: every unit has a rate between 0 and 1 in every iteration and projection year", all(is.finite(rt$rate[, jm]) & rt$rate[, jm] >= 0 & rt$rate[, jm] <= 1) && all(is.finite(rt$all[jm]) & rt$all[jm] >= 0 & rt$all[jm] <= 1) &&
              (if (is.null(mort_dv)) nrow(mort_tmv) == (nu + 1L) * nit * length(pyrs) else nrow(mort_dv) == (nu + 1L) * length(mref) + length(MORT_PCTS) && nrow(mort_tmv) == nu + 2L))
      check(STAGE, "mortality: the drawn years are whole blocks of the reference years", all(drm$HistoricalYear %in% mref) &&
              all(drm[, { p <- match(HistoricalYear, mref); d <- (diff(p) - 1L) %% length(mref); all(d[(seq_along(d)) %% mo9$block != 0] == 0) }, by = Iteration]$V1))
      # ---- where: the surface, the patch sizes, the spread -------------------------------------------------------------------
      wsurf <- rep(1, length(land)); sfm <- NULL; szm <- NULL; spm <- NULL; evr <- ifelse(!is.na(evm) & evm %in% mref, evm, NA_integer_)
      if (!mo9$clustered) say("Drought and insect mortality: placed at random among the eligible cells (the Mortality page)") else
      if (!whole) say("Drought and insect mortality: the Build placed the event as fractions (Mortality page, Fraction as probability), which name no cells: no surface, patch sizes or spread; placed at random among the eligible cells") else {
        box9 <- function(r) project(as.polygons(ext(P), crs = crs(P)), crs(r))
        onto9 <- function(f, m = "average", fn = NULL) tryCatch({ r <- crop(rast(f), box9(rast(f)), snap = "out"); if (!is.null(fn)) r <- fn(r); values(project(r, P, method = m), mat = FALSE) }, error = function(e) NULL)
        opt_src <- function(k) tryCatch(read_data_sources(k, optional = TRUE)[[k]], error = function(e) NA_character_)
        X <- list(); Xn <- list(); my <- as.integer(stats::median(evr, na.rm = TRUE))
        tcd <- opt_src("TreeCanopyFolder"); tcf <- function(y) file.path(tcd, sprintf(TCC_FILE, y))
        if (!is.na(tcd) && is.finite(my)) { yf <- max(my - MORT$span, min(TCC_YEARS)); yn <- suppressWarnings(max(TCC_YEARS[TCC_YEARS <= y1 & file.exists(tcf(TCC_YEARS))]))
          if (file.exists(tcf(yf)) && is.finite(yn)) {
            a <- onto9(tcf(yf), fn = function(r) ifel(r > 100, NA, r)); b <- onto9(tcf(yn), fn = function(r) ifel(r > 100, NA, r))
            if (!is.null(a) && !is.null(b)) { X$Canopy <- a; Xn$Canopy <- b; say("  surface: tree canopy cover of %d (five years before the middle event year, %d) to fit, of %d to place", yf, my, yn) } } }
        ef <- opt_src("ElevationFile")
        if (!is.na(ef) && file.exists(ef)) { a <- onto9(ef); b <- onto9(ef, fn = function(r) terrain(r, "slope", unit = "degrees")); if (!is.null(a)) X$Elevation <- Xn$Elevation <- a; if (!is.null(b)) X$Slope <- Xn$Slope <- b }
        pf <- opt_src("PrismFolder")
        pv <- c(Temperature = "tmean", Precipitation = "ppt", Vpd = "vpdmax")   # the 1991-2020 normals, 800 m where the folder has them
        if (!is.na(pf)) { source(pkg_file("src", "prism.R")); for (nm in names(pv)) { f <- tryCatch(prism_normal(pf, pv[[nm]], "800 m"), error = function(e) NA_character_)
          if (!length(f) || is.na(f[1])) f <- tryCatch(prism_normal(pf, pv[[nm]], "4 km"), error = function(e) NA_character_)
          if (length(f) && !is.na(f[1]) && file.exists(f[1])) { a <- onto9(f[1], "bilinear"); if (!is.null(a)) X[[nm]] <- a } } }
        cov_off <- intersect(mortality_covariates_off(tryCatch(read_ds("MortalityCovariate"), error = function(e) data.table())), names(X)); n_read <- length(X)
        if (length(cov_off)) { X[cov_off] <- NULL; Xn[cov_off] <- NULL; say("  surface: left out on the Mortality page: %s", paste(MORT_COVS[cov_off], collapse = ", ")) }
        for (k in setdiff(names(X), names(Xn))) Xn[[k]] <- X[[k]]
        if (length(X)) { X <- as.data.table(X); Xn <- as.data.table(Xn)[, names(X), with = FALSE]
          sf0 <- tryCatch(mortality_surface(!is.na(evr), elm, unit, X, X, seed), error = function(e) { say("  surface: not fitted (%s)", conditionMessage(e)); NULL })
          sfm <- if (is.null(sf0)) NULL else tryCatch(mortality_surface(!is.na(evr), elm, unit, X, Xn, seed), error = function(e) NULL) }
        if (is.null(sfm)) say("Drought and insect mortality: no surface (%s): every eligible cell of a unit weighs the same", if (!length(X)) (if (n_read) "every covariate that could be read is switched off on the Mortality page" else "no covariate could be read: tree canopy cover, elevation, PRISM normals") else sprintf("fewer than %d event cells in the reference years, or the fit failed", MORTP$min_events)) else {
          wsurf <- sfm$w; wsurf[!land] <- NA
          say("Drought and insect mortality surface: %d event cells against %d others on %s; in sample the top tenth of cells holds %.0f%% of the events (score %.2f; 0.5 = no skill); weights from %.2f to %.2f (1st and 99th percentile), mean 1 in every unit",
              sfm$events, sfm$controls, paste(sprintf("%s (%.0f)", sfm$terms$Covariate, sfm$terms$ChiSq), collapse = ", "), 100 * sfm$top10, sfm$auc, stats::quantile(wsurf[elm], 0.01, na.rm = TRUE), stats::quantile(wsurf[elm], 0.99, na.rm = TRUE))
          check(STAGE, "mortality: the surface averages 1 over the eligible cells of every unit", all(abs(tapply(wsurf[elm], unit[elm], mean) - 1) < 1e-6)) }
        szm <- mortality_sizes(evr, rast(P), mref)
        if (!is.null(szm)) say("Drought and insect mortality patch sizes: %d yearly patches in %d-%d, mean %.1f cells, largest %d (%.1f km2); single cells hold %.0f%% of the area: %s", szm$n, min(mref), max(mref), szm$mean, szm$max, szm$max * cell_km2, 100 * szm$single,
                               paste(szm$table[Patches > 0, sprintf("to %d cells %d", MaximumCells, Patches)], collapse = ", "))
        # spread: the ratio to what the rate and the surface give (the surface as it was fitted, on the events' own canopy cover)
        w_fit <- if (is.null(sfm)) rep(1, length(land)) else sf0$w
        rate_cell <- function(y) { r <- numeric(length(land)); r[elm] <- rt$rate[cbind(ui[elm], match(y, rec_y))]; r * w_fit }
        has_attr <- MORT_ATTR %in% stsim_list("StateAttributeType")$Name
        # a library made before lucasCore 2.0.2 has no such state attribute: it is added to the library here (a definition; 2.0.2 has no update step)
        if (!has_attr) has_attr <- tryCatch({ sag <- stsim_list("AttributeGroup")
          saveDatasheet(prj, data.frame(Name = MORT_ATTR, AttributeGroupId = if ("State Class" %in% sag$Name) "State Class" else NA_character_,
                                        Description = "1 on a disturbed softwood class in the three years after a drought and insect mortality event, written by stage 9: the share of recent die-off around a cell drives the adjacency multiplier of the event in projections (to-do 3)"),
                        "stsim_StateAttributeType", append = TRUE)
          ok <- MORT_ATTR %in% stsim_list("StateAttributeType")$Name; if (ok) say("Drought and insect mortality: the state attribute %s was added to the library's definitions", MORT_ATTR); ok },
          error = function(e) { say("  the state attribute %s could not be added (%s)", MORT_ATTR, conditionMessage(e)); FALSE })
        if (!has_attr) say("Drought and insect mortality: this library has no %s state attribute and it could not be added (tools/add-definitions.R adds it): no spread from recent die-off", MORT_ATTR) else {
          spm <- tryCatch(mortality_spread(evm, land, rast(P), mref, openm, rate_cell), error = function(e) { say("  spread: not fitted (%s)", conditionMessage(e)); NULL })
          if (is.null(spm)) say("Drought and insect mortality: no spread from recent die-off (fewer than %d events near earlier ones in the reference years)", MORTP$adj_min_events) else {
            say("Drought and insect mortality spread: the chance by the share of cells within %g m that had the event in the %d years before, as a ratio to the rate and the surface alone: %s; %.0f%% of the record's events were near earlier ones",
                MORTP$radius * res(P)[1], MORTP$window, paste(spm$classes[, sprintf("%s x%.2f (%d events)", Share, Multiplier, as.integer(Events))], collapse = ", "), 100 * spm$near)
            check(STAGE, "mortality: the rate, the surface and the spread curve together return the record's events", abs(sum(spm$classes$Expected * spm$classes$Multiplier) - sum(spm$classes$Events)) < 1e-6 * max(1, sum(spm$classes$Events))) } }
      }
      sf_file <- if (is.null(sfm)) { if (is.null(allow_files[["all"]])) allow_files[["all"]] <- write_raster(setValues(rast(P), ifelse(land, 1L, NA)), "Projection-Allowed-All.tif", "INT1U"); allow_files[["all"]] } else
        write_raster(setValues(rast(P), wsurf), "Projection-Mortality-Surface.tif", "FLT4S")
      mort <- list(tmv = mort_tmv, dv = mort_dv, sm = data.table(Iteration = NA_integer_, Timestep = y1 + 1L, TransitionGroupId = MORT_GROUP, MultiplierFileName = sf_file), sizes = szm, spread = spm, ev = evm, dest = unique(pwm$StateClassIdDest))
    }
  }
}
progressBar()

tm_part("spatial multiprocessing tiles")
# ---- spatial multiprocessing tiles: whole units of the tile strata level (every Target group uses it, enforced above) -----------
if (tiles > 1) {
  lvls <- unique(c(tile_lvl, tg$StrataLevel))
  check(STAGE, "with spatial tiles, every Target group uses the tile strata level", length(lvls) == 1, paste(lvls, collapse = ", "))
  if (length(lvls) == 1) { tl <- pack_tiles(lev[[lvls]], land, tiles)
    if (tl$units < tiles) say("Spatial tiles: only %d %s units for %d tiles - some tiles stay empty", tl$units, lvls, tiles)
    tf <- write_raster(setValues(rast(P), tl$values), "Projection-Tiles.tif", "INT2U")
    saveDatasheet(scn, data.frame(MaskFileName = tf), "core_SpatialMultiprocessing")
    say("Spatial tiles: %s", tile_summary(tl, tiles, lvls))
    ta <- auto_tiles(lev[[lvls]], land); for (m in tile_notes(ta, tl, tiles, lvls, tile_unit_name(lvls, ta$unit))) say("%s", m) }
} else if (build_tiles != 1L) {   # one job (Run Settings, or automatic chose 1) while the Build is tiled: a one-tile mask, so the Build's tiles are not inherited
  tf <- write_raster(setValues(rast(P), ifelse(land, 1L, NA_integer_)), "Projection-Tiles.tif", "INT2U")
  saveDatasheet(scn, data.frame(MaskFileName = tf), "core_SpatialMultiprocessing")
  say("Spatial tiles: one job, replacing the Build's %s tiles", if (build_tiles == 0L) "automatic" else build_tiles)
}

tm_part("outputs")
# ---- outputs ----------------------------------------------------------------------------------------------------------
fire_all <- if (nrow(fire_rows)) c(fire_g, mem[[fire_g]]) else character()   # fire group and members: all rows rewritten (per iteration)
handled <- unique(c(pt[Method != "None", TransitionGroupId], unlist(mem[tg$TransitionGroupId], use.names = FALSE), fire_all))
sm_out <- rbind(sm[!(TransitionGroupId %in% handled & (Timestep > y1 | TransitionGroupId %in% c(pg$TransitionGroupId, fire_all))),
                   .(Iteration, Timestep, TransitionGroupId, MultiplierFileName)], rbindlist(new_sm), fill = TRUE)
if (!is.null(mort)) sm_out <- rbind(sm_out[!(TransitionGroupId == MORT_GROUP & Timestep > y1)], mort$sm, fill = TRUE)   # (stage 6's Off row at the historical end + 1 gives way to the surface)
# earlier projection targets (stage 9 run again on a build that already has them) are replaced
if (nrow(tt) && "Timestep" %in% names(tt)) tt <- tt[!(TransitionGroupId %in% handled & !is.na(Timestep) & Timestep > y1)]
tt_out <- rbind(tt, rbindlist(new_tt, fill = TRUE), fill = TRUE)
nexp <- nit * length(pyrs)
cov <- if (length(new_tt)) rbindlist(new_tt, fill = TRUE)[, .(n = uniqueN(paste(Iteration, Timestep))), by = TransitionGroupId] else data.table(TransitionGroupId = character(), n = integer())
check(STAGE, "every Target group has a target in every iteration and projection year", all(cov$n == nexp), paste(cov[n != nexp, TransitionGroupId], collapse = "; "))
check(STAGE, "every Probability group has a map in every iteration and projection year",
      all(vapply(c(pg$TransitionGroupId, fire_all), function(g) nrow(sm_out[TransitionGroupId == g & Timestep > y1 & !is.na(MultiplierFileName)]) == if (fire_clim && g %in% fire_all && !(!is.null(sev_b$sm) && g %in% sev_b$sm$TransitionGroupId)) nit else nexp, TRUE)))
tm_part("forest management")
# ---- forest management (user 2026-11-13: "changes/improved forest management ... change the target areas for clearcut and
# selection ..., increase the minimum harvest age"; old forest by a maximum age) ------------------------------------------------
# src/forest-management.R: each Forest Management row moves a share of clearcut to selection and of selection to light selection,
# scales the harvest, and narrows the harvest ages, in its years and place; the drawn targets elsewhere stay as they are
source(pkg_file("src", "forest-management.R"))
fm_rows <- forest_management_rows(read_ds("ForestManagement"), y1, pend, say, fail)
fm_tmv <- NULL
if (!is.null(fm_rows)) {
  fm_cells <- data.table(w_forest = as.numeric(elig(FM_GROUPS[["CC"]])[land]))
  for (L in c("Primary", "Secondary", "Tertiary")) set(fm_cells, j = L, value = lev_list[[L]]$Name[match(lev[[L]][land], as.integer(lev_list[[L]]$Id))])
  # each harvest group's historical harvest per cell over the reference years (where a row needs its targets split by place)
  for (k in c("CC", "SEL")) { g <- FM_GROUPS[[k]]; ms <- if (!is.null(mem[[g]])) mem[[g]] else g
    hv <- Reduce(`+`, lapply(ms, function(m) Reduce(`+`, lapply(ref, function(y) hist_vals(m, y))))); set(fm_cells, j = g, value = hv[land]) }
  fm <- forest_management_targets(tt_out, fm_rows, y1, fm_cells, lev_col, if (tiles > 1) tile_lvl else NA_character_, say, fail)
  tt_out <- rbind(tt_out[!(TransitionGroupId %in% FM_GROUPS & !is.na(Timestep) & Timestep > y1)], fm$targets, fill = TRUE)
  # Forest Selection's minimum ages, as the Build settled them (stage 6's Minimum Harvest Ages output), for light selection. (Not the
  # Build's stsim_Transition: declared as an input, SyncroSim copies it into the setup result, and the projection then finds no
  # initial conditions - Lassen 2026-11-13)
  oha <- read_ds("OutputHarvestAge")
  sel_min <- if (nrow(oha)) unique(oha[TransitionTypeId == FM_TYPES[["SEL"]] & !is.na(AgeMin), .(StratumId = as.character(StratumId), StateClassId, AgeMin)]) else NULL
  if (is.null(sel_min) || !nrow(sel_min)) say("Forest Management: no minimum harvest ages in the Build (Minimum Harvest Ages): light selection's ages are the rows' own")
  fm_tmv <- forest_management_ages(fm_rows, y1, pend, sel_min, lev_col)
  # light selection where selection may happen: the selection group's allowed-cells map (GAP exclusion), its projection rows copied
  if (any(fm_rows$Light > 0)) { sa <- sm_out[TransitionGroupId == FM_GROUPS[["SEL"]] & !is.na(Timestep) & Timestep > y1]
    sm_out <- rbind(sm_out[!(TransitionGroupId == FM_GROUPS[["LIGHT"]] & !is.na(Timestep) & Timestep > y1)], copy(sa)[, TransitionGroupId := FM_GROUPS[["LIGHT"]]], fill = TRUE)
    say("Forest Management: light selection where selection may happen (%d spatial multiplier rows of %s)", nrow(sa), FM_GROUPS[["SEL"]]) }
  write_ds(fm$summary, "OutputForestManagement")
  for (i in seq_len(nrow(fm$summary))) with(fm$summary[i], say("Forest Management: row %d, %s %d-%d: clearcut %.1f -> %.1f, selection %.1f -> %.1f, light selection %.1f a year (iteration mean); ages clearcut %s, selection %s; %s",
    Row, Where, StartYear, EndYear, ClearcutBefore, ClearcutAfter, SelectionBefore, SelectionAfter, LightSelectionAfter, ClearcutAges, SelectionAges, Note))
  check(STAGE, "forest management: every harvest type has a target in every projection year", all(fm$targets[Timestep > y1, uniqueN(Timestep), by = TransitionGroupId]$V1 == length(pyrs)))
}
tm_part("fuel treatments")
# ---- fuel treatments (user 2026-11-13: "Next is Fuel Treatments"; "Lets go with the severity shift") ----------------------------
# src/fuel-treatments.R: each Fuel Treatments row is an area a year (or a budget) of a treatment in its years and place, on upland
# forest; for a wildfire in a treated cell, the severity shift by years since the treatment (multipliers on the severity types keyed
# on each treatment type's own time since transition); per treatment a stand-age window, a retreatment interval and a priority
source(pkg_file("src", "management.R")); source(pkg_file("src", "fuel-treatments.R"))   # (management.R: the cost machinery the treatments share)
ftd <- pkg_file("defaults", "fuel-treatments")
ft_set <- if (file.exists(file.path(ftd, "settings.csv"))) { s <- fread(file.path(ftd, "settings.csv"), na.strings = ""); s[, Key := ft_key(Treatment)]
  list(MinAge = setNames(s$MinAge, s$Key), Retreat = setNames(s$RetreatmentYears, s$Key)) } else NULL
ft_rows <- fuel_treatment_rows(read_ds("FuelTreatment"), y1, pend, say, fail, ft_set)
ft_tmv <- NULL; ft_av <- NULL; tst_ft <- NULL
if (!is.null(ft_rows)) {
  if (!nrow(fire_rows)) say("Fuel Treatments: the projection has no fire (Projection Transitions): the treatments change nothing but their own carbon")
  if (nrow(fire_rows) && fire_m == 3) say("Fuel Treatments: lucasFireC2F seasons (fire method 3) burn their own maps: the severity shift does not apply")
  ft_eff <- fread(file.path(ftd, "effects.csv"), na.strings = ""); ft_eff[, TreatmentKey := ft_key(Treatment)]
  ft_cells <- data.table(w = as.numeric(elig(FT_GROUPS[["Thin"]])[land]))
  for (L in c("Primary", "Secondary", "Tertiary")) set(ft_cells, j = L, value = lev_list[[L]]$Name[match(lev[[L]][land], as.integer(lev_list[[L]]$Id))])
  # the study area's historical burned area by severity (the reference years' fire maps)
  sev_area <- vapply(FT_SEV, function(g) sum(vapply(ref, function(y) sum(hist_vals(g, y)[land]), 0)), 0); names(sev_area) <- names(FT_SEV)
  if (!(sum(sev_area) > 0)) { sev_area <- c(High = 1, Medium = 1, Low = 1); say("Fuel Treatments: no historical fire in the study area: severity shares taken as equal") }
  say("Fuel Treatments: historical burned shares high %.0f%%, medium %.0f%%, low %.0f%%", 100 * sev_area[["High"]] / sum(sev_area), 100 * sev_area[["Medium"]] / sum(sev_area), 100 * sev_area[["Low"]] / sum(sev_area))
  ft_cost <- tryCatch(fuel_treatment_costs(ft_rows, { x <- fread(file.path(ftd, "costs.csv"), na.strings = ""); x[, Treatment := ft_key(Treatment)]
      x[!(Unit %in% "share"), `:=`(Central = Central / units_per_ha[[au]], Low = Low / units_per_ha[[au]], High = High / units_per_ha[[au]])][] },
    management_cost_defaults(pkg_file("defaults", "management", "costs.csv"), units_per_ha[[au]]), unique(stats::na.omit(ft_cells$Primary)), fail),
    error = function(e) { say("Fuel Treatments: no costs (%s)", conditionMessage(e)); NULL })
  ft <- fuel_treatment_targets(ft_rows, y0, y1, pend, ft_cells, lev_col, if (tiles > 1) tile_lvl else NA_character_, ft_eff, sev_area, say, fail, ft_cost)
  tt_out <- rbind(tt_out[!TransitionGroupId %in% ft$groups], ft$targets, fill = TRUE)
  ft_tmv <- ft$multipliers; ft_av <- if (!is.null(ft_cost)) ft_cost$values else NULL
  # time since each treatment: its own [Type] group (rows of earlier runs of these types replaced)
  tsg <- as.data.table(datasheet(scn, "stsim_TimeSinceTransitionGroup", optional = TRUE, lookupsAsFactors = FALSE))
  if (nrow(tsg)) tsg <- tsg[!TransitionTypeId %in% FT_TYPES, setdiff(names(tsg), c("TimeSinceTransitionGroupId", "ScenarioId")), with = FALSE]
  tst_ft <- rbind(tsg, ft$tst, fill = TRUE)   # (written once at the end, with the mortality group's: a sheet read back within the stage does not show what the stage wrote)
  # priority: where wildfire has burned more often (each treatment type with that priority)
  if (ft$fire_priority) { fq <- Reduce(`+`, lapply(ref, function(y) Reduce(`+`, lapply(FT_SEV, function(g) hist_vals(g, y))))) / length(ref)
    el <- elig(FT_GROUPS[["Thin"]]); v <- ifelse(el, 0.1 + fq, 0); if (sum(el)) v <- v / mean(v[el]); v[!land] <- NA
    pf <- write_raster(setValues(rast(P), v), "FuelTreatment-Priority.tif", "FLT4S")
    pk <- unique(ft_rows[Priority == "Fire likelihood", Key])
    sm_out <- rbind(sm_out[!TransitionGroupId %in% FT_GROUPS[pk]], data.table(Iteration = NA_integer_, Timestep = y1 + 1L, TransitionGroupId = FT_GROUPS[pk], MultiplierFileName = pf), fill = TRUE)
    say("Fuel Treatments: %s placed where wildfire burned more often (mean historical burned share %.3f a year)", paste(FT_TYPES[pk], collapse = ", "), mean(fq[el])) }
  write_ds(ft$summary, "OutputFuelTreatment")
  say("Fuel Treatments: severity multipliers by years since treatment: %s", paste(ft$effects[, sprintf("%s %s %s x%.2f", sub("^Fuel Treatment: ", "", Treatment), Severity, Years, Multiplier)], collapse = "; "))
  check(STAGE, "fuel treatments: every treatment type has a target in every projection year", all(ft$targets[Timestep > y1, uniqueN(Timestep), by = TransitionGroupId]$V1 == length(pyrs)))
}
tm_part("management actions")
# ---- management actions (to-do 58; user 2026-11-13: "Start with replanting, salvage and site prep on a dedicated page") -------------
# Each Management Actions row is an area a year on the disturbed forest classes (src/management.R), in its years and strata. Its types
# keep stage 6's zero target elsewhere: every management type's targets are written on one set of strata keys (the tile level, and
# any level a row names), a row for every unit combination of the study area, so no blank-strata row overlaps a unit's. The age
# window (years since the disturbance) is a multiplier, 0 outside it
source(pkg_file("src", "management.R"))
mg <- management_targets(read_ds("ManagementAction"), y0 = y0, y1 = y1, pend = pend, land = land, lev = lev, lev_list = lev_list, lev_col = lev_col,
                         tile_lvl = if (tiles > 1) tile_lvl else NA_character_, sc_vals = values(S, mat = FALSE), say = say, fail = fail,
                         cost_defaults = management_cost_defaults(pkg_file("defaults", "management", "costs.csv"), units_per_ha[[au]]))
mg_tmv <- NULL
if (!is.null(mg)) {
  tt_out <- rbind(tt_out[!TransitionGroupId %in% mg$groups], mg$targets, fill = TRUE)
  mg_tmv <- mg$multipliers
  check(STAGE, "management: every management type has a target in every projection year", all(mg$targets[Timestep > y1, uniqueN(Timestep), by = TransitionGroupId]$V1 == length(pyrs)))
  write_ds(mg$summary, "OutputManagementAction")
}
tm_part("transition attributes")
# ---- transition attributes: management costs and harvest timber revenue (ST-Sim sums them over what a run does; Output Options >
# Tabular: Transition attributes). Timber revenue goes on every projection, baselines included, so a run that harvests less shows the
# revenue it gives up (Compare Runs, Compare Cost Summary). Earlier rows of these types (a rerun) are replaced
av <- as.data.table(datasheet(scn, "stsim_TransitionAttributeValue", optional = TRUE, lookupsAsFactors = FALSE))
if (nrow(av)) av <- av[!TransitionAttributeTypeId %in% c(MG_COST_TYPES, FM_REVENUE, FT_COST), setdiff(names(av), c("TransitionAttributeValueId", "ScenarioId")), with = FALSE]
fm_rev <- tryCatch({
  vc <- as.data.table(datasheet(scn, "lucasCore_MerchantableVolumeCurve", optional = TRUE, lookupsAsFactors = FALSE))
  if (!nrow(vc)) { say("Timber revenue: no merchantable volume curves in the Build: none"); NULL } else
    forest_management_revenue(vc, forest_management_revenue_defaults(pkg_file("defaults", "forest-management"), units_per_ha[[au]]),
                              management_cost_defaults(pkg_file("defaults", "management", "costs.csv"), units_per_ha[[au]]),
                              stsim_list("Stratum")$Name[as.numeric(stsim_list("Stratum")$Id) %in% unique(values(P, mat = FALSE))], y1,
                              types = c(FM_TYPES, FT_TYPES[c("Thin", "ThinBurn")]), removal = c(FM_REMOVAL, ft_removal())) },
  error = function(e) { say("Timber revenue: not written (%s)", conditionMessage(e)); NULL })
if (!is.null(fm_rev) && nrow(fm_rev)) say("Timber revenue: %d values (USD per %s harvested, central; a range sampled per iteration): clearcut %.0f-%.0f, selection %.0f-%.0f",
  nrow(fm_rev), sub("s$", "", au), min(fm_rev[TransitionGroupId == FM_GROUPS[["CC"]], Value]), max(fm_rev[TransitionGroupId == FM_GROUPS[["CC"]], Value]),
  min(fm_rev[TransitionGroupId == FM_GROUPS[["SEL"]], Value]), max(fm_rev[TransitionGroupId == FM_GROUPS[["SEL"]], Value]))
mg_av <- if (!is.null(mg) && !is.null(mg$costs) && nrow(mg$costs)) mg$costs else NULL
if (!is.null(mg_av)) { rng <- "DistributionType" %in% names(mg_av) && any(!is.na(mg_av$DistributionType))
  say("Management Actions: costs and revenue (USD per %s, central%s): %s", sub("s$", "", au), if (rng) "; a range sampled per iteration" else "",
      paste(mg_av[, .(v = if (min(Value) == max(Value)) sprintf("%.0f", Value[1]) else sprintf("%.0f-%.0f", min(Value), max(Value))), by = .(a = sub("^Management (Cost|Revenue): ", "", TransitionAttributeTypeId))][, paste(a, v)], collapse = "; ")) }
if (nrow(av) || !is.null(mg_av) || !is.null(fm_rev) || !is.null(ft_av)) write_stsim(rbind(av, mg_av, fm_rev, ft_av, fill = TRUE), "TransitionAttributeValue")
tm_part("post-disturbance return and conversion")
# ---- post-disturbance return and conversion (to-do 57): on everywhere from the historical end + 1; a disturbed class's return chance
# by its age (years since the disturbance): 0 below ReturnAgeMin, then ReturnProbability a year to the window's end (post-disturbance-
# settings.csv), divided by the mean of the live forest adjacency multiplier where stage 10 applies it (post-disturbance-adjacency.csv),
# so the average return stays the fitted one. Conversion needs no chance: the pathways convert at the window's end
PD_GROUPS <- c("Post-disturbance: Forest Return [Type]", "Post-disturbance: Shrub Return [Type]", "Post-disturbance: Conversion [Type]")
pd_have <- intersect(PD_GROUPS, unique(sm$TransitionGroupId))
if (length(pd_have)) {
  sm_out <- rbind(sm_out[!(TransitionGroupId %in% pd_have & Timestep > y1)],
                  data.table(Iteration = NA_integer_, Timestep = y1 + 1L, TransitionGroupId = pd_have, MultiplierFileName = write_raster(mask(init(P, 1), P), "PostDisturbance-On.tif", "INT1U")), fill = TRUE)
  scl9 <- stsim_list("StateClass"); idc <- suppressWarnings(as.integer(scl9$Id))
  dis <- scl9[!is.na(idc) & idc >= 2000L & idc < 3000L]; parent <- scl9$Name[match(as.integer(dis$Id) - 2000L, idc)]
  pst <- read_default("transitions", "post-disturbance-settings.csv"); pad <- read_default("projection", "post-disturbance-adjacency.csv")
  adj_mean <- if (nrow(pad)) pad[, sum(as.numeric(Amount) * as.numeric(Weight)) / sum(as.numeric(Weight)), by = TransitionGroupId] else data.table(TransitionGroupId = character(), V1 = numeric())
  # settings by class and ecodivision (src/post-disturbance.R): rows by ecodivision only for a class whose settings differ between
  # the study area's ecodivisions, else one row for all of them
  source(pkg_file("src", "post-disturbance.R")); is_f <- as.integer(dis$Id) - 2000L >= 100L
  stl9 <- stsim_list("Stratum"); eco9 <- stl9$Name[match(sort(unique(stats::na.omit(values(P, mat = FALSE)))), as.integer(stl9$Id))]   # the study area's ecodivisions
  res9 <- pd_resolve(pst, parent, is_f, stats::na.omit(eco9)); vary9 <- pd_varies(res9, c("Window", "ReturnAgeMin", "ReturnProbability"))
  tmv <- rbindlist(lapply(seq_len(nrow(dis)), function(i) { r <- res9[Parent %in% parent[i]]; if (!nrow(r)) return(NULL)
    g <- if (is_f[i]) PD_GROUPS[1] else PD_GROUPS[2]; if (!g %in% pd_have) return(NULL)
    m <- adj_mean[TransitionGroupId == g, V1]; if (!isTRUE(vary9[parent[i]])) r <- r[1][, Ecodivision := NA_character_]
    rbindlist(lapply(seq_len(nrow(r)), function(j) { s <- r[j]; p <- min(1, s$ReturnProbability / (if (length(m)) m else 1))
      a0 <- as.integer(s$ReturnAgeMin); w <- as.integer(s$Window)
      data.table(Timestep = y1 + 1L, StratumId = s$Ecodivision, StateClassId = dis$Name[i], AgeMin = c(0L, a0), AgeMax = c(a0 - 1L, w - 1L),
                 TransitionGroupId = g, Amount = c(0, round(p, 6)))[AgeMax >= AgeMin] })) }))
  fr9 <- tmv[TransitionGroupId == PD_GROUPS[1] & Amount > 0, .(Amount = Amount[1], AgeMin = AgeMin[1]), by = StratumId]
  say("Post-disturbance: %s on everywhere from %d; return chance by age for %d disturbed classes (forest: %s a year%s)", paste(pd_have, collapse = ", "), y1 + 1L, uniqueN(tmv$StateClassId),
      if (nrow(fr9)) paste(fr9[, sprintf("%s from age %d%s", format(Amount), AgeMin, ifelse(is.na(StratumId), "", paste(" in", StratumId)))], collapse = "; ") else "-",
      if (nrow(adj_mean)) sprintf(", raised for the live forest adjacency multiplier, mean %.2f", adj_mean[TransitionGroupId == PD_GROUPS[1], V1]) else "") } else tmv <- NULL
# fire by state class (to-do 57, user 2026-11-11: raise burned area): disturbed land and annual grass in the dry ecodivisions burn more
# often than the drawn year's rate alone gives (defaults/projection/fire-class-multipliers.csv; "Disturbed: forest" / "Disturbed: shrub"
# = every disturbed class of that kind). On top of the drawn year: burned area grows with conversion
fcm <- read_default("projection", "fire-class-multipliers.csv"); fire_tmv <- NULL
if (nrow(fire_rows) && nrow(fcm)) { scl9 <- stsim_list("StateClass"); idc <- suppressWarnings(as.integer(scl9$Id))
  kind_cls <- list(`Disturbed: forest` = scl9$Name[!is.na(idc) & idc >= 2100L & idc < 3000L], `Disturbed: shrub` = scl9$Name[!is.na(idc) & idc >= 2000L & idc < 2100L])
  fire_tmv <- rbindlist(lapply(seq_len(nrow(fcm)), function(i) { k <- fcm$StateClassId[i]; cls <- if (k %in% names(kind_cls)) kind_cls[[k]] else intersect(k, scl9$Name)
    if (!length(cls) || abs(as.numeric(fcm$Multiplier[i]) - 1) < 1e-9) return(NULL)
    data.table(Timestep = y1 + 1L, StratumId = if (is.na(fcm$StratumId[i]) || !nzchar(fcm$StratumId[i])) NA_character_ else fcm$StratumId[i], StateClassId = cls,
               TransitionGroupId = fire_g, Amount = as.numeric(fcm$Multiplier[i])) }))
  if (nrow(fire_tmv)) fire_tmv <- fire_tmv[is.na(StratumId) | StratumId %in% stsim_list("Stratum")$Name]
  say("Fire by state class: %s", if (nrow(fire_tmv)) paste(fire_tmv[, sprintf("%s%s x%.2f", if (.N > 1) sprintf("%d classes", .N) else StateClassId[1], ifelse(is.na(StratumId[1]), "", paste0(" in ", StratumId[1])), Amount[1]), by = .(StratumId, Amount)]$V1, collapse = "; ") else "none (every multiplier 1)") }
mort_tmv9 <- if (is.null(mort)) NULL else mort$tmv; fire_tmv9 <- if (is.null(fire_lk)) NULL else fire_lk$tmv
sev_tmv9 <- if (is.null(sev_b) || is.null(sev_b$tmv) || !nrow(sev_b$tmv)) NULL else sev_b$tmv
if (!is.null(tmv) || !is.null(fire_tmv) || !is.null(mg_tmv) || !is.null(fm_tmv) || !is.null(ft_tmv) || !is.null(mort_tmv9) || !is.null(fire_tmv9) || length(fire_all)) {
  old_tmv <- as.data.table(datasheet(scn, "stsim_TransitionMultiplierValue", optional = TRUE, lookupsAsFactors = FALSE))
  # earlier rows of a rerun are replaced: the post-disturbance groups', the fire group's by state class (no other fire multiplier), the management types'
  if (nrow(old_tmv)) old_tmv <- old_tmv[!(!is.na(Timestep) & Timestep > y1 & (TransitionGroupId %in% c(PD_GROUPS, MG_GROUPS, FM_GROUPS, FT_GROUPS, MORT_GROUP) | (TransitionGroupId == fire_g & !is.na(StateClassId)))),
                                        setdiff(names(old_tmv), c("TransitionMultiplierValueId", "ScenarioId")), with = FALSE]
  if (nrow(old_tmv) && "TransitionMultiplierTypeId" %in% names(old_tmv)) old_tmv <- old_tmv[!(TransitionGroupId %in% fire_all & !is.na(TransitionMultiplierTypeId) & TransitionMultiplierTypeId == FIRE_CLIMATE)]   # (a rerun: the fire lookup is rewritten, or removed with it off)
  if (nrow(old_tmv) && "TSTGroupId" %in% names(old_tmv)) old_tmv <- old_tmv[!(TransitionGroupId %in% FT_SEV & !is.na(TSTGroupId) & TSTGroupId %in% FT_GROUPS)]
  if (nrow(old_tmv) && "TransitionMultiplierTypeId" %in% names(old_tmv) && length(fire_all)) old_tmv <- old_tmv[!(!is.na(TransitionMultiplierTypeId) & TransitionMultiplierTypeId %in% SEV_TYPES)]   # (severity patches' and the reburn rule's rows: rewritten, or removed with them off)
  write_stsim(rbind(old_tmv, tmv, fire_tmv, mg_tmv, fm_tmv, ft_tmv, mort_tmv9, fire_tmv9, sev_tmv9, fill = TRUE), "TransitionMultiplierValue") }
write_stsim(sm_out, "TransitionSpatialMultiplier")
tm_part("drought and insect mortality")
# ---- drought and insect mortality: patch sizes, and spread from recent die-off (the rows of other groups are kept) ---------------
keep9 <- function(name, drop) { x <- as.data.table(datasheet(scn, paste0("stsim_", name), optional = TRUE, lookupsAsFactors = FALSE)); had <- nrow(x) > 0
  if (had) x <- x[!drop(x)]; list(x = x[, setdiff(names(x), c(paste0(name, "Id"), "ScenarioId")), with = FALSE], had = had) }
put9 <- function(name, old, new) if (nrow(new) || old$had) write_stsim(rbind(old$x, new, fill = TRUE), name)
# (a sheet read back within the stage does not show what the stage has written, so each sheet is written once: the size distribution
# with fire's below, the time since transition with the fuel treatments')
# the lookup of the mortality rates by drawn year (the rows of other distributions are kept; a rerun with the lookup off removes its rows)
# with the fire lookup's rows (to-do 9; a sheet is written once)
if (!is.null(mort) || length(fire_all)) { o_dv <- keep9("DistributionValue", function(x) !is.na(x$DistributionTypeId) & ((!is.null(mort) & startsWith(as.character(x$DistributionTypeId), MORT_PREFIX)) | (length(fire_all) > 0 & (x$DistributionTypeId == FIRE_RATE_ALL | startsWith(as.character(x$DistributionTypeId), FIRE_SEV)))))
  put9("DistributionValue", o_dv, rbind(if (is.null(mort) || is.null(mort$dv)) data.table() else mort$dv, if (is.null(fire_lk)) data.table() else fire_lk$dv, fill = TRUE)) }
sd9 <- data.table(); mort_tst <- NULL
if (!is.null(mort)) {
  sz <- mort$sizes; if (!is.null(sz)) sd9 <- data.table(TransitionGroupId = MORT_GROUP, MaximumArea = sz$table$MaximumCells * cell_amt, RelativeAmount = sz$table$Patches)[RelativeAmount > 0]
  if (nrow(sd9) < 2 && !any(sd9$MaximumArea > cell_amt * 1.5)) sd9 <- data.table()   # (every patch one cell: no distribution)
  sp <- mort$spread
  # the state attribute: 1 on a disturbed softwood class in the window of years after the event (time since the event), 0 on every
  # other class and after it; the time since the event starts from the Build's maps (never = MORT_NEVER years), at the historical end
  # for a projection that starts there (Projection Start) and at the start year otherwise
  o_sav <- keep9("StateAttributeValue", function(x) x$StateAttributeTypeId %in% MORT_ATTR)
  o_set <- keep9("TransitionAdjacencySetting", function(x) x$TransitionGroupId %in% MORT_GROUP); o_mul <- keep9("TransitionAdjacencyMultiplier", function(x) x$TransitionGroupId %in% MORT_GROUP)
  mort_its <- data.table()   # (the initial time since transition is written once, below, with the fire group's)
  if (is.null(sp)) { put9("StateAttributeValue", o_sav, data.table()); put9("TransitionAdjacencySetting", o_set, data.table())
    put9("TransitionAdjacencyMultiplier", o_mul, data.table()) } else {
    scl9m <- stsim_list("StateClass")$Name; dst <- intersect(mort$dest, scl9m)
    sav <- rbind(data.table(StateClassId = setdiff(scl9m, dst), StateAttributeTypeId = MORT_ATTR, Value = 0),
                 data.table(StateClassId = dst, StateAttributeTypeId = MORT_ATTR, TSTGroupId = MORT_GROUP, TSTMin = 0L, TSTMax = MORTP$window, Value = 1),
                 data.table(StateClassId = dst, StateAttributeTypeId = MORT_ATTR, TSTGroupId = MORT_GROUP, TSTMin = MORTP$window + 1L, TSTMax = NA_integer_, Value = 0), fill = TRUE)
    ys9 <- if (!is.na(hid)) y1 else y0; t0 <- ifelse(!is.na(mort$ev) & mort$ev <= ys9, pmin(ys9 - mort$ev, MORT_NEVER), MORT_NEVER); t0[!land] <- NA
    tf9 <- write_raster(setValues(rast(P), as.integer(t0)), sprintf("Mortality-YearsSince_%d.tif", ys9), "INT2S")
    mort_tst <- data.table(TransitionTypeId = MORT_TYPE, TransitionGroupId = MORT_GROUP)
    put9("StateAttributeValue", o_sav, sav)
    put9("TransitionAdjacencySetting", o_set, data.table(TransitionGroupId = MORT_GROUP, StateAttributeTypeId = MORT_ATTR, NeighborhoodRadius = MORTP$radius * res(P)[1], UpdateFrequency = 1L))
    put9("TransitionAdjacencyMultiplier", o_mul, data.table(Timestep = y1 + 1L, TransitionGroupId = MORT_GROUP, AttributeValue = sp$curve$AttributeValue, Amount = sp$curve$Amount))
    mort_its <- data.table(TransitionGroupId = MORT_GROUP, TSTFileName = tf9)
    say("Drought and insect mortality spread: %s on %d disturbed softwood classes for %d years after the event; adjacency within %g m, updated every year, from %d; years since the event at the run's start (%d) from the Build's maps",
        MORT_ATTR, length(dst), MORTP$window, MORTP$radius * res(P)[1], y1 + 1L, ys9) }
  # maps of the event: a library whose transition output filter was written before the group was a main group (2.0.0, 2.0.1) has its
  # maps off; they are turned on here (no filter at all = ST-Sim maps every group, nothing to do)
  of9 <- as.data.frame(datasheet(scn, "stsim_OutputFilterTransitionGroups", optional = TRUE, lookupsAsFactors = FALSE))
  of9 <- of9[, setdiff(names(of9), c("OutputFilterTransitionGroupsId", "ScenarioId")), drop = FALSE]
  if (nrow(of9)) { on9 <- function(v) !is.na(v) & v %in% c(TRUE, -1, 1, "Yes"); yes9 <- if (is.logical(of9$Spatial)) TRUE else "Yes"; no9 <- if (is.logical(of9$Spatial)) FALSE else "No"
    i9 <- match(MORT_GROUP, of9$TransitionGroupId)
    if (is.na(i9)) { r9 <- of9[1, , drop = FALSE]; r9[1, setdiff(names(r9), "TransitionGroupId")] <- no9; r9$TransitionGroupId <- MORT_GROUP; r9$Summary <- yes9; of9 <- rbind(of9, r9); i9 <- nrow(of9) }
    if (!on9(of9$Spatial[i9]) || !on9(of9$SpatialProbability[i9])) { of9$Spatial[i9] <- yes9; of9$SpatialProbability[i9] <- yes9
      saveDatasheet(scn, of9, "stsim_OutputFilterTransitionGroups")
      say("Drought and insect mortality: maps and average probability maps of the event turned on in the transition output filter (this library's filter had them off)") } } }
# the initial time since transition: the mortality group's and the fire high member's (the high-severity rule), others kept
fire_its <- if (is.null(sev_b)) NULL else sev_b$its
if (!is.null(mort) || length(fire_all)) { o_its <- keep9("InitialTSTSpatial", function(x) (!is.null(mort) & x$TransitionGroupId %in% MORT_GROUP) | (length(fire_all) > 0 & x$TransitionGroupId %in% fire_all))
  put9("InitialTSTSpatial", o_its, rbindlist(list(if (!is.null(mort)) mort_its, fire_its), fill = TRUE)) }
# time since transition: the fuel treatments' types, the mortality group and the fire group, the rows of others kept
fire_tst <- if (is.null(sev_b)) NULL else sev_b$tst
if (!is.null(tst_ft) || !is.null(mort) || length(fire_all)) {
  o_tst <- keep9("TimeSinceTransitionGroup", function(x) ((!is.null(mort) | !is.null(tst_ft)) & x$TransitionGroupId %in% MORT_GROUP) | (!is.null(tst_ft) & x$TransitionTypeId %in% FT_TYPES) | (length(fire_all) > 0 & x$TransitionGroupId %in% fire_all))
  put9("TimeSinceTransitionGroup", if (is.null(tst_ft)) o_tst else list(x = o_tst$x[0], had = TRUE),
       rbindlist(list(if (!is.null(tst_ft) && nrow(tst_ft)) tst_ft[!TransitionGroupId %in% c(MORT_GROUP, fire_all)], mort_tst, fire_tst), fill = TRUE)) }
if (!is.null(sev_b)) write_ds(sev_b$summary, "OutputFireSeverity")
# transition sizes: fire's (method 3: none - an earlier one for the fire group is removed) and the mortality group's, in one write
if (nrow(fire_rows) || !is.null(mort)) { szg <- c(if (nrow(fire_rows)) fire_g, if (!is.null(mort)) MORT_GROUP); sd_all <- rbind(fire_sd, sd9, fill = TRUE)
  write_size_dist(sd_all, if (nrow(sd_all)) data.table(TransitionGroupId = unique(sd_all$TransitionGroupId), Priority = "Largest", MaximizeFidelityToDistribution = TRUE, MaximizeFidelityToTotalArea = TRUE) else data.table(), szg, y1 + 1L) }
if (nrow(fire_rows)) {
  if (!is.null(fire_out$size)) write_ds(fire_out$size, "OutputFireSize"); if (!is.null(fire_out$slope)) write_ds(fire_out$slope, "OutputFireSlope")
  # ignitions (method 2): the fire group's initiation multiplier from the historical end + 1, other groups' rows kept
  im <- as.data.table(datasheet(scn, "stsim_TransitionSpatialInitiationMultiplier", optional = TRUE, lookupsAsFactors = FALSE))
  if (nrow(im)) im <- im[TransitionGroupId != fire_g, setdiff(names(im), c("TransitionSpatialInitiationMultiplierId", "ScenarioId")), with = FALSE]
  if (!is.na(fire_out$ign)) im <- rbind(im, data.table(Timestep = y1 + 1L, TransitionGroupId = fire_g, MultiplierFileName = fire_out$ign), fill = TRUE)
  if (nrow(im)) write_stsim(im, "TransitionSpatialInitiationMultiplier") }
if (nrow(tt_out)) write_stsim(tt_out[, setdiff(names(tt_out), c("TransitionTargetId", "ScenarioId")), with = FALSE], "TransitionTarget")
write_ds(sched[order(SamplingSet, Iteration, Timestep), .(Iteration, Timestep, SamplingSet, HistoricalYear)], "OutputProjectionSchedule")
if (length(rates)) write_ds(rbindlist(rates), "OutputProjectionRate")
if (length(dm_out)) write_ds(rbindlist(dm_out), "OutputLandUseDemand")
say("Projection inputs: %d target rows, %d multiplier rows", nrow(tt_out), nrow(sm_out))
progressBar()
finish_checks()
tm_report()
