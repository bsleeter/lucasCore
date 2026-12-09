# =============================================================================
# 8-initial-stocks-spatial.R - stage 8: initial carbon stock rasters (ST-Sim Initial Stocks, spatial)
# =============================================================================
# Replaces the initialStocks chunk of "Build LUCAS Model CONUS Annual NLCD FIA Update.Rmd" (L2434-2890). Every land cell gets the 14
# carbon pools (Mg C/ha) of its start-year state:
#   forest classes          stage 4's Initial Stock Curves: ecodivision x forest class x last disturbance x stand age (age capped at the
#                           curves' maximum)
#   forested wetland        defaults/initialstocks/wetland-forested-{fire,harvest}.csv, by class x age (the CONUS 1km build's tables)
#   grass/shrub             defaults/initialstocks/grassland-shrubland.csv, by ecodivision and class: the steady state of stage 3's
#                           rates (tools/make_grass_shrub.R); chaparral from initialstocks/chaparral.csv by ecodivision and age since fire
#   emergent wetland        defaults/initialstocks/emergent-wetland.csv, by ecodivision and class: the steady state of stage 3's
#                           regional rates, and Deep Soil = the soil 30-100 cm (tools/make_emergent_wetland.R; to-do 39 step 1)
#   cropland, pasture       defaults/initialstocks/agriculture.csv, by ecodivision and class: the steady state of stage 3's rates
#                           (tools/make_agriculture.R; to-do 39 step 6), soil the class's gNATSGO mean
#   everything else         0 (developed, barren, water, ice)
#   last disturbance        high-severity fire where an interagency fire perimeter of 1900 to the start year covers the cell, otherwise
#                           clearcut (the build's rule; with few early perimeters in the East, eastern forest is mostly post-harvest), or
#                           high-severity fire for the forest types Carbon Assumptions: Spin-up sets so
#   soil (BG slow)          gNATSGO wherever the class's value is 0 (the build's rule). Forest keeps its spin-up value: stage 3
#                           calibrated soil decay to each ecodivision x class's mean gNATSGO, so forest cells start at the class's
#                           gNATSGO mean and in balance with their decay rates
# Also writes the carbon carrying capacity (src/capacity.R): each cell's live biomass, dead wood and litter under its potential natural
# vegetation and natural fire regime, as maps and tables (Carbon Capacity Maps, by Type, Summary) that Run Figures and Compare Runs
# measure a run against.
# Stand age is the stage 6 map when it ran (clearcut minimum age applied), else stage 5's.
# Needs stages 4 and 5 (6 recommended): same pipeline, or dependencies on their results.
# =============================================================================
source(file.path(rsyncrosim::ssimEnvironment()$PackageDirectory, "src", "shared.R"))
suppressPackageStartupMessages({ library(terra); library(sf) })
STAGE <- "8 Initial Stocks Spatial"; stage_begin()
progressBar(type = "begin", totalSteps = 5)
src <- read_data_sources(c("FirePerimeterHistoryFile", "SoilCarbonFile"))
opt <- read_ds("BuildOptions", cols = c("StartYear", "EndYear", "SiteProductivity", "CropProductivity", "GrassShrubProductivity", "TidalMarshProductivity")); y0 <- opt$StartYear[1]
ic <- as.data.table(datasheet(scn, "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE))
if (!nrow(ic) || is.na(ic$StateClassFileName[1]) || is.na(ic$AgeFileName[1])) fail("no state class or age map: run stage 5 first (same pipeline, or depend on a stage 5 result)")
cv <- as.data.table(datasheet(scn, ds("InitialStockCurve"), optional = TRUE, lookupsAsFactors = FALSE))
if (!nrow(cv)) fail("Initial Stock Curves are empty: run stage 4 first (same pipeline, or depend on a stage 4 result)")
P <- rast(ic$StratumFileName[1]); S <- rast(ic$StateClassFileName[1]); A <- rast(ic$AgeFileName[1])
home_coverage(P)   # Data Sources read from the home folder must hold the study area (shared.R)
scl <- stsim_list("StateClass"); stl <- stsim_list("Stratum"); stt <- stsim_list("StockType")$Name
st <- read_default("initialstocks", "stock-types.csv")
check(STAGE, "every stock type exists", all(st$StockTypeId %in% stt), paste(setdiff(st$StockTypeId, stt), collapse = "; "))
if (any(vapply(.checks, function(x) x$Status != "Pass", TRUE))) finish_checks()
land <- !is.na(values(P, mat = FALSE)); vP <- values(P, mat = FALSE); vS <- values(S, mat = FALSE); vA <- values(A, mat = FALSE)
cname <- scl$Name[match(vS, as.integer(scl$Id))]; sname <- stl$Name[match(vP, as.integer(stl$Id))]
# disturbed forest classes at the start (to-do 57 step 5; stage 5 starts regrowing cells in them): such a cell takes its forest type's
# pools at its years since disturbance (the type's stock curves, or the forested wetland tables for a twin) for dead wood and soil, and
# its ecodivision's shrub class's live carbon at that age (below, after the class tables). Until then it goes as its type
pid <- vS - 2000L
isD <- land & !is.na(vS) & pid >= 100L & pid <= 999L & pid %in% as.integer(scl$Id)
d_name <- cname[isD]
if (any(isD)) { vS[isD] <- pid[isD]; cname[isD] <- scl$Name[match(pid[isD], as.integer(scl$Id))] }
cell_ha <- (res(P)[1] / 100)^2
progressBar()
# ---- last disturbance: interagency fire perimeters, 1900 to the start year --------------------------------------------------
fp <- read_fire_perimeters(src$FirePerimeterHistoryFile, 1900, y0)
fp <- st_make_valid(st_transform(fp, crs(P)))
bb <- st_as_sfc(st_bbox(c(xmin = xmin(P), ymin = ymin(P), xmax = xmax(P), ymax = ymax(P)), crs = st_crs(crs(P))))
fp <- fp[lengths(st_intersects(fp, bb)) > 0, ]
burned <- if (nrow(fp)) !is.na(values(rasterize(vect(fp), P, field = 1), mat = FALSE)) else rep(FALSE, ncell(P))
say("Last disturbance: %d fire perimeters of 1900-%d intersect the study area; %.1f%% of land cells inside one",
    nrow(fp), y0, 100 * mean(burned[land]))
# outside the perimeters: clearcut, unless Carbon Assumptions: Spin-up sets high-severity fire for the cell's forest type (the
# ecodivision row's choice, else the type's all-ecodivisions row's)
postfire <- burned
sp <- as.data.table(datasheet(scn, ds("Spinup"), optional = TRUE, lookupsAsFactors = FALSE))
if (nrow(sp) && "LastDisturbanceUnburned" %in% names(sp) && any(!is.na(sp$LastDisturbanceUnburned))) {
  sp <- sp[!is.na(LastDisturbanceUnburned)][, `:=`(StratumId = as.character(StratumId), fire = LastDisturbanceUnburned %in% c(2L, "2", "High-severity fire"))]   # a list column reads as its label
  ch <- data.table(sname, cname)
  own <- sp[!is.na(StratumId)][ch, on = .(StratumId = sname, StateClassId = cname), fire, mult = "first"]
  all <- sp[is.na(StratumId)][ch, on = .(StateClassId = cname), fire, mult = "first"]
  uf <- data.table::fcoalesce(own, all); postfire <- burned | (!is.na(uf) & uf)
  say("Spin-up (Carbon Assumptions): high-severity fire as the last disturbance outside the perimeters for %d land cells of %s", sum(land & postfire & !burned),
      paste(sub("^Forest: ", "", unique(sp[fire == TRUE, paste0(ifelse(is.na(StratumId), "", paste0(StratumId, " / ")), StateClassId)])), collapse = ", "))
}
last <- ifelse(postfire, "Fire: High Severity [Type]", "Forest Harvest: Forest Clearcut [Type]")
say("Last disturbance: %.1f%% of land cells post-fire, the rest post-clearcut", 100 * mean(postfire[land]))
progressBar()
tm_part("pools by class")
# ---- pools by class -----------------------------------------------------------------------------------------------------
out <- matrix(0, ncell(P), nrow(st), dimnames = list(NULL, st$StockTypeId)); src_of <- rep(NA_character_, ncell(P))
# forest: stage 4 curves
amax <- max(cv$Age); fk <- paste(cv$StratumId, cv$StateClassId, cv$TransitionGroupId, cv$Age)
isF <- land & !is.na(vS) & vS >= 100 & vS <= 999   # forest type groups; not the disturbed classes (2000 + parent, to-do 57)
key <- paste(sname, cname, last, pmin(pmax(round(vA), 0), amax))
m <- match(key[isF], fk)
check(STAGE, "every forest cell finds its ecodivision x class x last disturbance x age in the stock curves", !anyNA(m),
      sprintf("%d of %d forest cells unmatched (e.g. %s)", sum(is.na(m)), sum(isF), paste(head(unique(key[isF][is.na(m)]), 3), collapse = "; ")))
cc <- which(!is.na(st$CurveColumn))   # Deep Soil has no curve column: forest starts with none
out[which(isF)[!is.na(m)], cc] <- as.matrix(cv[m[!is.na(m)], st$CurveColumn[cc], with = FALSE]); src_of[isF] <- "stock curves (stage 4)"
curve8 <- out[isF, , drop = FALSE]; cc8 <- cc; key8 <- key[isF]   # kept for the FIA draws in the run (the maps by iteration, below)
source(pkg_file("src", "productivity-fill.R"))
# the productivity multipliers' Flow Spatial Multiplier rows, saved once at the end of the stage (put_multipliers_save): each type's
# row replaces the type's row the sheet already holds, every other row kept. When stage 8 is rerun on its own on a Build result
# (tools/quick-test.R) the result already holds the Build's rows, and a second row of one flow group and type stops ST-Sim ("Object
# reference not set", 2026-11-07); in a Build the sheet holds stage 7's Climate rows. One save: a stage's second save of a sheet is not
# kept (2026-11-07: Cropland Productivity, saved after Grass and Shrub Productivity, never reached ST-Sim)
.fsm_new <- list()
# (a type with yearly maps passes its rows: Timestep, FlowGroupId, FlowMultiplierTypeId, MultiplierFileName)
put_multiplier <- function(type, fg = NULL, file = NULL, rows = NULL) .fsm_new[[type]] <<- if (is.null(rows)) data.table(FlowGroupId = fg, FlowMultiplierTypeId = type, MultiplierFileName = file) else rows
put_multipliers_save <- function() {
  if (!length(.fsm_new)) return(invisible())
  new <- rbindlist(.fsm_new, fill = TRUE); x <- as.data.table(datasheet(scn, "stsim_FlowSpatialMultiplier", optional = TRUE, lookupsAsFactors = FALSE))
  # stage 8 writes the sheet as an output only (package.xml): declared as an input too, a rerun's saves were not kept when a
  # dependency held the sheet (2026-11-08). In a Build the sheet holds stage 7's rows; rerun on its own, the dependency's rows are
  # carried over (with their files' full paths), as stage 7 and stage 11 do
  if (!nrow(x)) { d <- dependency_multipliers(stsim_list("FlowMultiplierType")$Name); if (!is.null(d)) { x <- d; say("Flow Spatial Multipliers: %d rows carried over from the dependency", nrow(d)) } }
  if (nrow(x)) x <- x[if ("FlowMultiplierTypeId" %in% names(x)) !FlowMultiplierTypeId %in% new$FlowMultiplierTypeId else TRUE,
                     intersect(names(x), c("Iteration", "Timestep", "FlowGroupId", "FlowMultiplierTypeId", "MultiplierFileName")), with = FALSE]
  write_stsim(rbind(x, new, fill = TRUE), "FlowSpatialMultiplier")
  say("Flow Spatial Multipliers: %s written (%d other rows kept)", paste(unique(new$FlowMultiplierTypeId), collapse = ", "), nrow(x))
  # (an output sheet reads back empty until the stage ends, so the rows cannot be checked here; tests/unit-agriculture.R checks the
  # code path, and a run's result holds them)
  check(STAGE, "each productivity multiplier has one Flow Spatial Multiplier row a year and flow group", !anyDuplicated(new[, .(if ("Iteration" %in% names(new)) Iteration else NA, if ("Timestep" %in% names(new)) Timestep else NA, FlowGroupId, FlowMultiplierTypeId)]) && all(file.exists(new$MultiplierFileName))) }
tm_part("site productivity")
# ---- Site Productivity (Build Options; to-do 35, docs/treemap-plan.md) ------------------------------------------------------
# A forest cell's growth multiplier = sum over FIA site classes of the share of its TreeMap pixels in the class (stage 5) x its forest
# type x ecodivision's multiplier for the class (stage 2). It becomes the Site Productivity flow spatial multiplier on forest growth,
# which multiplies with the Climate one in each cell, so the cell's live carbon follows m x its curve. Its starting live and dead
# carbon are scaled by m too (their inputs all come from live carbon and decay is first order); the deep soil (belowground slow,
# calibrated to gNATSGO) is not. Every other land cell, forest without TreeMap pixels included, takes the multiplier of the forest
# cells near it (src/productivity-fill.R; 2026-11-07), so a cell that becomes forest during a run grows like the forest around it.
spv <- opt$SiteProductivity[1]
site_on <- !is.null(spv) && !is.na(spv) && (identical(suppressWarnings(as.integer(spv)), 2L) || startsWith(as.character(spv), "TreeMap"))
if (site_on) {
  shs <- as.data.table(datasheet(scn, ds("OutputSiteClassMap"), optional = TRUE))
  spm <- as.data.table(datasheet(scn, ds("OutputSiteProductivity"), optional = TRUE, lookupsAsFactors = FALSE))
  if (nrow(shs) != 7) fail("Site Productivity: no site class shares - run stage 5 with Site Productivity on (same pipeline)")
  if (!nrow(spm)) fail("Site Productivity: no multipliers - run stage 2 with Site Productivity on (same pipeline)")
  if (!"Site Productivity" %in% stsim_list("FlowMultiplierType")$Name) fail("Site Productivity: the library has no Flow Multiplier Type 'Site Productivity' - run tools/sync-library.R on it")
  # the share maps sit in this result's folder, or in a dependency's when only stage 8 is rerun
  fpath <- function(fn) { if (file.exists(fn)) return(fn)
    p <- file.path(paste0(main_library(), ".data"), sprintf("Scenario-%d", c(run_scenario_id(), run_dependencies())), ds("OutputSiteClassMap"), basename(fn))
    if (any(file.exists(p))) p[file.exists(p)][1] else fail("Site Productivity: site class share map %s not found", basename(fn)) }
  X <- values(rast(vapply(shs[order(SiteClass), FileName], fpath, "")), mat = TRUE)
  wk <- dcast(spm, StratumId + StateClassId ~ SiteClass, value.var = "Multiplier")
  M <- as.matrix(wk[match(paste(sname, cname), paste(wk$StratumId, wk$StateClassId)), as.character(1:7), with = FALSE])
  has <- rowSums(!is.na(X)) > 0 & !is.na(M[, 1])
  mult <- rep(1, ncell(P)); use <- isF & has; mult[use] <- rowSums(X[use, , drop = FALSE] * M[use, , drop = FALSE], na.rm = TRUE)
  fl <- fill_multiplier(P, mult, use, land & !use); mult <- fl$mult
  check(STAGE, "site productivity: every land cell's multiplier is finite and within 0.3-2.5", all(is.finite(mult[land]) & mult[land] >= 0.3 - 1e-9 & mult[land] <= 2.5 + 1e-9))
  bgs0 <- which(st$StockTypeId == "DOM: Belowground Slow")
  out[isF, -bgs0] <- out[isF, -bgs0] * mult[isF]
  qs <- stats::quantile(mult[isF], c(0.1, 0.5, 0.9))
  say("Site productivity: forest cells' growth multiplier mean %.2f (10%% %.2f, median %.2f, 90%% %.2f); %.1f%% of forest cells have no TreeMap pixels (%.1f%% of them filled from nearby forest); their starting live and dead carbon scaled the same way",
      mean(mult[isF]), qs[1], qs[2], qs[3], 100 * mean(!has[isF]), if (any(isF & !has)) 100 * mean(fl$filled[isF & !has]) else 0)
  say("Site productivity: %.1f%% of the other land cells filled from forest within 10 km of the same ecodivision (mean %.2f); the rest keep 1",
      100 * mean(fl$filled[land & !isF]), if (any(fl$filled[land & !isF])) mean(mult[land & !isF & fl$filled]) else 1)
  fg <- "Net Growth Forest: Total"; if (!fg %in% stsim_list("FlowGroup")$Name) fail("Site Productivity: flow group '%s' not found", fg)
  put_multiplier("Site Productivity", fg, write_raster(setValues(rast(P), ifelse(land, mult, NA)), "SiteProductivity.tif", "FLT4S"))
}
tm_part("forest stocking")
# ---- Forest stocking (Forest Cover page; src/forest-cover.R, stocking_multiplier; user 2026-11-19) ----------------------------------
# A mature forest cell's starting live and dead carbon and its growth are scaled by its mean tree canopy cover over the mean of the
# mature cells of its forest type and ecodivision. It multiplies with the site productivity multiplier and goes into the same flow
# spatial multiplier (Site Productivity on forest growth), the product kept within 0.3-2.5. Young forest, forest that starts in a
# disturbed class and every other land cell take the value of the mature forest near them (src/productivity-fill.R), and a cell keeps
# its multiplier through a fire or a cut: the stand grows back to the density the site carried. The carbon capacity is scaled by the
# same combined multiplier (user 2026-11-19: a fair comparison needs it; the model grows the cell to its type's curve times the
# multiplier, so against an unscaled capacity an open cell never closes its deficit and a dense one overshoots. Olympic: old forest
# at 0.90-1.27 of the unscaled capacity by cell, 0.94-1.02 of the scaled one). It assumes today's canopy is what the site carries.
source(pkg_file("src", "forest-cover.R"))
fo8 <- tryCatch(forest_cover_options(tryCatch(read_ds("ForestCoverOptions"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
stock_out <- NULL; m_cap8 <- if (site_on) mult else NULL   # the multiplier of a forest cell's carbon capacity
if (fo8$stocking == "canopy") {
  tcd <- read_data_sources("TreeCanopyFolder")$TreeCanopyFolder; tf8 <- file.path(tcd, sprintf(TCC_FILE, y0))
  if (!file.exists(tf8)) fail("Forest Cover: stocking by tree canopy cover needs the canopy of %d (%s): tick USFS Tree Canopy Cover on the Data Download page and run it, or set Stocking to the same for every cell on the Forest Cover page", y0, tf8)
  if (!"Site Productivity" %in% stsim_list("FlowMultiplierType")$Name) fail("Forest Cover: stocking needs the Flow Multiplier Type 'Site Productivity' - run tools/sync-library.R on the library")
  fg <- "Net Growth Forest: Total"; if (!fg %in% stsim_list("FlowGroup")$Name) fail("Forest Cover: stocking: flow group '%s' not found", fg)
  cell_canopy <- function(tf) { t30 <- rast(tf); t30 <- crop(t30, terra::project(as.polygons(ext(P) + 3000, crs = crs(P)), crs(t30)))
    values(mask(terra::project(subst(classify(t30, cbind(100.5, Inf, NA)), NA, 0), P, method = "average"), P), mat = FALSE) }   # (no data counts as no canopy)
  cmean <- cell_canopy(tf8)
  mature8 <- isF & !is.na(vA) & vA >= fo8$mature_age
  # the shape of carbon against canopy: fitted to TreeMap 2016 over this study area's mature forest where the Build has TreeMap and
  # the canopy of that year, else carbon in proportion to canopy
  TM_YEAR <- 2016L; fit8 <- NULL; why8 <- ""; source(pkg_file("src", "treemap.R"))
  tmd8 <- tryCatch(read_data_sources("TreeMapFolder", optional = TRUE)$TreeMapFolder, error = function(e) NA_character_); tfm <- file.path(tcd, sprintf(TCC_FILE, TM_YEAR))
  tmf <- if (is.na(tmd8)) NULL else tryCatch(treemap_files(tmd8, TM_YEAR), error = function(e) NULL)
  if (is.null(tmf) || !all(file.exists(unlist(tmf)))) why8 <- "no TreeMap in Data Sources (TreeMapFolder)" else if (!file.exists(tfm)) why8 <- sprintf("no tree canopy cover of %d, TreeMap's year, in %s", TM_YEAR, tcd) else {
    tm8 <- rast(tmf$raster); levels(tm8) <- NULL; tm8 <- crop(tm8, terra::project(as.polygons(ext(P) + 1000, crs = crs(P)), crs(tm8)))
    vat8 <- data.table::as.data.table(foreign::read.dbf(tmf$vat, as.is = TRUE))
    if (!"CARBON_L" %in% names(vat8)) why8 <- "TreeMap's attribute table has no CARBON_L" else { cl8 <- as.numeric(vat8$CARBON_L) * 2.2417; cl8[is.na(cl8) | cl8 < 0] <- 0   # tons/acre to Mg/ha; pixels TreeMap does not map hold none
      tmc8 <- values(mask(terra::project(subst(classify(tm8, cbind(as.integer(vat8$Value), cl8), others = 0), NA, 0), P, method = "average"), P), mat = FALSE)
      # fitted on stands as they stood through TreeMap's year: a cell that burned or lost canopy between the start year and TreeMap's
      # shows what a fire or a cut leaves, not how carbon follows stocking (Yellowstone, 2026-11-19: with the 1988 burns in the fit
      # the curve was too steep and dense stands started with 1.5 times TreeMap's carbon). Left out: cells inside a fire perimeter of
      # those years, and cells whose mean canopy fell by more than 10 points
      ctm8 <- cell_canopy(tfm); fpl <- tryCatch({ q <- read_fire_perimeters(src$FirePerimeterHistoryFile, y0 + 1L, TM_YEAR); q <- st_make_valid(st_transform(q, crs(P))); q <- q[lengths(st_intersects(q, bb)) > 0, ]
        if (nrow(q)) !is.na(values(rasterize(vect(q), P, field = 1), mat = FALSE)) else rep(FALSE, ncell(P)) }, error = function(e) rep(FALSE, ncell(P)))
      fitc8 <- mature8 & !fpl & !is.na(ctm8) & !is.na(cmean) & ctm8 >= cmean - 10; n_fit8 <- sum(fitc8)
      fit8 <- stocking_fit(ctm8[fitc8], tmc8[fitc8], cname[fitc8]); if (is.null(fit8)) why8 <- "too few mature forest cells for a fit" } }
  if (is.null(fit8)) say("Forest stocking: carbon in proportion to canopy (%s)", why8) else {
    say("Forest stocking: carbon against canopy fitted to TreeMap %d over %d mature forest cells with no fire perimeter and no canopy loss since the start year (live carbon = a ceiling x c^b / (c^b + k^b), c the cell's mean canopy): all forest half its ceiling at %g%% canopy, steepness %g (R2 %.2f); %d forest types have their own curve",
        TM_YEAR, fit8$Cells[1], fit8$K[1], fit8$B[1], fit8$R2[1], sum(fit8$Own) - 1L)
    for (i in utils::head(order(-fit8$Cells * (fit8$Type != "(all forest)") * fit8$Own), 6)) if (fit8$Own[i] && fit8$Type[i] != "(all forest)") say("  %s: half at %g%%, steepness %g (R2 %.2f, %d cells)", fit8$Type[i], fit8$K[i], fit8$B[i], fit8$R2[i], fit8$Cells[i]) }
  sk <- stocking_multiplier(if (is.null(fit8)) cmean else stocking_value(cmean, cname, fit8), paste(sname, cname, sep = "|"), mature8)
  smult <- ifelse(is.na(sk$mult), 1, sk$mult); fls <- fill_multiplier(P, smult, sk$own, land & !sk$own); smult <- fls$mult
  m_site8 <- if (site_on) mult else rep(1, ncell(P)); comb <- pmin(pmax(m_site8 * smult, 0.3), 2.5); eff <- comb / m_site8   # the stocking part after the joint cap
  check(STAGE, "forest stocking: every land cell's growth multiplier is finite and within 0.3-2.5", all(is.finite(comb[land]) & comb[land] >= 0.3 - 1e-9 & comb[land] <= 2.5 + 1e-9))
  bgs8 <- which(st$StockTypeId == "DOM: Belowground Slow"); live8 <- which(startsWith(st$StockTypeId, "Biomass")); before8 <- sum(out[isF, live8], na.rm = TRUE)
  out[isF, -bgs8] <- out[isF, -bgs8] * eff[isF]; after8 <- sum(out[isF, live8], na.rm = TRUE)
  qs <- stats::quantile(eff[isF], c(0.1, 0.5, 0.9))
  say("Forest stocking (tree canopy cover %d, USFS Science TCC): a forest cell's starting live and dead carbon and its growth follow its canopy over the mean of the mature forest (%g years or more) of its type and ecodivision; multiplier mean %.2f (10%% %.2f, median %.2f, 90%% %.2f); %d of %d forest cells have their own, the rest take the mature forest's near them",
      y0, fo8$mature_age, mean(eff[isF]), qs[1], qs[2], qs[3], sum(isF & sk$own), sum(isF))
  say("Forest stocking: the forest's starting live carbon goes from %.2f to %.2f Tg C (%+.1f%%); %d of %d forest type x ecodivision groups have too few mature cells for their own mean and keep 1%s",
      before8 * cell_ha / 1e6, after8 * cell_ha / 1e6, 100 * (after8 / before8 - 1), sum(!sk$table$Own), nrow(sk$table), if (site_on) "; multiplied with the site productivity multiplier in the Site Productivity flow multiplier" else "")
  put_multiplier("Site Productivity", fg, write_raster(setValues(rast(P), ifelse(land, comb, NA)), "SiteProductivityStocking.tif", "FLT4S")); m_cap8 <- comb
  stt8 <- data.table(StateClassId = cname, canopy = cmean, m = eff, own = sk$own)[isF]
  stb8 <- stt8[, .(Cells = .N, MatureCells = sum(own), MeanCanopy = mean(canopy, na.rm = TRUE), Multiplier = mean(m), P10 = stats::quantile(m, 0.1), P90 = stats::quantile(m, 0.9)), by = StateClassId][order(-Cells)]
  stb8[, Curve := if (is.null(fit8)) "In proportion to canopy" else { i <- match(StateClassId, fit8$Type); i[is.na(i)] <- 1L; paste0(mapply(stocking_curve_label, fit8$K[i], fit8$B[i]), ifelse(fit8$Own[i] & fit8$Type[i] != "(all forest)", "", " (all forest's)")) }]
  stock_out <- list(table = stb8,
                    maps = data.table(StockingFileName = write_raster(setValues(rast(P), ifelse(land, eff, NA)), "ForestStocking.tif", "FLT4S"), CanopyFileName = write_raster(setValues(rast(P), ifelse(land, cmean, NA)), "MeanTreeCanopy.tif", "FLT4S"), MatureAge = fo8$mature_age))
}
tm_part("class tables")
# class tables: by class (and age for forested wetland, and ecodivision where the table has a StratumID column)
lt_of <- function(x) { setnames(x, gsub("ID$", "Id", names(x)))
  x[, `:=`(Value = as.numeric(Value), AgeMin = suppressWarnings(as.integer(AgeMin)))][StateAttributeTypeId %in% st$Attribute] }
lt <- function(f) lt_of(read_default("initialstocks", f))
# the table's value of every stock type for each of the cells (cells x stock types; NA where the cell finds no row or the table has
# no such pool): what fill_class puts in, and what a draw of the table would (Non-forest draws in the run, below)
class_values <- function(tab, cells, by_age = FALSE) {
  by_eco <- "StratumId" %in% names(tab)
  w <- dcast(tab, as.formula(paste(paste(c(if (by_eco) "StratumId", "StateClassId", if (by_age) "AgeMin"), collapse = " + "), "~ StateAttributeTypeId")), value.var = "Value", fun.aggregate = sum)
  ab <- if (by_age) { cc <- cname[cells]; ag <- pmax(round(vA[cells]), 0); out_a <- ag
    for (cl in unique(cc)) { A <- sort(unique(w[StateClassId == cl, AgeMin])); i <- which(cc == cl); if (length(A)) out_a[i] <- A[pmax(findInterval(ag[i], A), 1)] }
    out_a } else ""
  k <- paste(if (by_eco) sname[cells] else "", cname[cells], ab)
  mm <- match(k, paste(if (by_eco) w$StratumId else "", w$StateClassId, if (by_age) w$AgeMin else ""))
  v <- matrix(NA_real_, sum(cells), nrow(st)); for (j in seq_len(nrow(st))) if (st$Attribute[j] %in% names(w)) v[, j] <- w[[st$Attribute[j]]][mm]
  v }
nf_parts8 <- list()   # the grass and shrub tables' cells, kept for the draws: name -> list(cells, by_age)
fill_class <- function(tab, cells, by_age = FALSE, label) {
  if (!any(cells)) return(invisible())
  by_eco <- "StratumId" %in% names(tab)
  w <- dcast(tab, as.formula(paste(paste(c(if (by_eco) "StratumId", "StateClassId", if (by_age) "AgeMin"), collapse = " + "), "~ StateAttributeTypeId")), value.var = "Value", fun.aggregate = sum)
  # by age: the row whose age is the largest at or below the cell's (tables in age bins, e.g. the sage family's 5-year bins past 39)
  ab <- if (by_age) { cc <- cname[cells]; ag <- pmax(round(vA[cells]), 0); out_a <- ag
    for (cl in unique(cc)) { A <- sort(unique(w[StateClassId == cl, AgeMin])); i <- which(cc == cl); if (length(A)) out_a[i] <- A[pmax(findInterval(ag[i], A), 1)] }
    out_a } else ""
  k <- paste(if (by_eco) sname[cells] else "", cname[cells], ab)
  mm <- match(k, paste(if (by_eco) w$StratumId else "", w$StateClassId, if (by_age) w$AgeMin else ""))
  check(STAGE, sprintf("every %s cell finds its class in the table", label), !anyNA(mm), sprintf("%d unmatched (%s)", sum(is.na(mm)), paste(head(unique(k[is.na(mm)]), 3), collapse = "; ")))
  for (j in seq_len(nrow(st))) if (st$Attribute[j] %in% names(w)) out[which(cells)[!is.na(mm)], j] <<- w[[st$Attribute[j]]][mm[!is.na(mm)]]
  src_of[cells] <<- label }
wf_cls <- unique(lt("wetland-forested-fire.csv")$StateClassId)
isWF <- land & cname %in% wf_cls
fill_class(lt("wetland-forested-fire.csv"), isWF & postfire, TRUE, "forested wetland (post-fire)")
fill_class(lt("wetland-forested-harvest.csv"), isWF & !postfire, TRUE, "forested wetland (post-harvest)")
gs <- lt("grassland-shrubland.csv"); fill_class(gs, land & cname %in% unique(gs$StateClassId), FALSE, "grassland/shrubland")
# chaparral by ecodivision and age (years since fire, from stage 5; to-do 39): the pools after a high-severity fire grown on that long
cp <- lt("chaparral.csv"); fill_class(cp, land & cname %in% unique(cp$StateClassId), TRUE, "chaparral (by age since fire)")
# the sage family by ecodivision and age since fire (to-do 39 step 8; tools/make_grass_shrub.R, defaults/stockflow/shrub-age.csv)
sp <- lt("shrub-age.csv"); fill_class(sp, land & cname %in% unique(sp$StateClassId), TRUE, "sage family (by age since fire)")
nf_parts8 <- list(steady = list(tab = gs, cells = land & cname %in% unique(gs$StateClassId), by_age = FALSE), chaparral = list(tab = cp, cells = land & cname %in% unique(cp$StateClassId), by_age = TRUE),
                  sage = list(tab = sp, cells = land & cname %in% unique(sp$StateClassId), by_age = TRUE))
dist_live8 <- NULL   # the live carbon of forest that starts disturbed, from a set of shrub tables (set below when there is any)
ew <- lt("emergent-wetland.csv"); fill_class(ew, land & cname %in% unique(ew$StateClassId), FALSE, "emergent wetland")
nf_parts8$emergent <- list(tab = ew, cells = land & cname %in% unique(ew$StateClassId), by_age = FALSE)
# cropland and pasture by ecodivision (to-do 39 step 6): the steady state of stage 3's rates (tools/make_agriculture.R); soil the class
# mean under the class (gNATSGO), as grass and shrub
ag <- lt("agriculture.csv"); fill_class(ag, land & cname %in% unique(ag$StateClassId), FALSE, "agriculture")
src_of[land & is.na(src_of)] <- "zero (developed, barren, water, ice)"
# disturbed forest at the start: live carbon from its ecodivision's shrub class (defaults/transitions/post-disturbance-regions.csv) at
# its years since disturbance, as stage 3 grows it (src/disturbed-carbon.R); dead wood and soil stay its type's, from above
if (any(isD)) {
  rgn <- read_default("transitions", "post-disturbance-regions.csv"); shr <- rgn$ShrubClass[match(sname[isD], rgn$Ecodivision)]
  lj <- which(startsWith(st$StockTypeId, "Biomass: "))
  tb <- rbind(lt("shrub-age.csv"), lt("chaparral.csv"), fill = TRUE)[StateAttributeTypeId %in% st$Attribute[lj] & StateClassId %in% unique(shr)]
  w <- dcast(tb, StratumId + StateClassId + AgeMin ~ StateAttributeTypeId, value.var = "Value", fun.aggregate = sum)
  ag <- pmax(round(vA[isD]), 0); ab <- ag; ky <- paste(sname[isD], shr)
  for (k in unique(ky)) { i <- which(ky == k); a <- sort(unique(w[paste(StratumId, StateClassId) == k, AgeMin])); if (length(a)) ab[i] <- a[pmax(findInterval(ag[i], a), 1)] }
  mm <- match(paste(ky, ab), paste(w$StratumId, w$StateClassId, w$AgeMin))
  check(STAGE, "every disturbed forest cell finds its ecodivision's shrub class and age in the shrub tables", !anyNA(mm),
        sprintf("%d of %d unmatched (%s)", sum(is.na(mm)), sum(isD), paste(head(unique(paste(ky, ab)[is.na(mm)]), 3), collapse = "; ")))
  dist_live8 <- local({ ag_ <- ag; ky_ <- ky; shr_ <- unique(shr); lj_ <- lj; ix_ <- which(isD)   # the same look-up in another set of shrub tables (a draw's)
    function(tb2) { w2 <- dcast(tb2[StateAttributeTypeId %in% st$Attribute[lj_] & StateClassId %in% shr_], StratumId + StateClassId + AgeMin ~ StateAttributeTypeId, value.var = "Value", fun.aggregate = sum)
      ab2 <- ag_; for (k in unique(ky_)) { i <- which(ky_ == k); a <- sort(unique(w2[paste(StratumId, StateClassId) == k, AgeMin])); if (length(a)) ab2[i] <- a[pmax(findInterval(ag_[i], a), 1)] }
      m2 <- match(paste(ky_, ab2), paste(w2$StratumId, w2$StateClassId, w2$AgeMin)); v <- matrix(0, length(ix_), length(lj_))
      for (jj in seq_along(lj_)) if (st$Attribute[lj_[jj]] %in% names(w2)) v[, jj] <- w2[[st$Attribute[lj_[jj]]]][m2]
      list(ix = ix_, lj = lj_, v = v) } })
  ix <- which(isD); was <- rowSums(out[ix, lj, drop = FALSE]); out[ix, lj] <- 0
  for (j in lj) if (st$Attribute[j] %in% names(w)) out[ix[!is.na(mm)], j] <- w[[st$Attribute[j]]][mm[!is.na(mm)]]
  src_of[isD] <- "disturbed forest (its type's dead wood and soil, shrub live carbon)"
  say("Disturbed forest at the start: %d cells (%s); live carbon %.1f Mg C/ha from their shrub class (%s), against %.1f on their type's curve; dead wood and soil their type's",
      sum(isD), paste(sprintf("%s %d", sub("^Disturbed: ", "", names(table(d_name))), table(d_name)), collapse = ", "), mean(rowSums(out[ix, lj, drop = FALSE])),
      paste(unique(shr), collapse = ", "), mean(was))
  vS[isD] <- vS[isD] + 2000L; cname[isD] <- d_name
}
tm_part("grass and shrub productivity")
# ---- Grass and Shrub Productivity (Build Options; to-do 39 step 5) ---------------------------------------------------------
# The grass and shrub counterpart of Site Productivity: a cell's growth multiplier = its RAP herbaceous + shrub NPP (mean of
# RAP_YEARS, the years the class targets were sampled from) / its ecodivision x class target NPP (defaults/stockflow/
# grass-shrub-targets.csv, the NPP its growth rows hold; tools/make_grass_shrub.R). As in the targets, 30 m pixels RAP sees as mostly
# trees (tree NPP > herb + shrub) are left out; a cell with none left keeps 1, and the multiplier is capped at 0.3-2.5 as forest's
# is. It becomes the Grass and Shrub Productivity flow spatial multiplier on Net Growth Non Forest: Total (it multiplies with the
# Climate one), and the cell's starting live and dead carbon are scaled by it (inputs all come from growth, decay is first order);
# its soil (BG Slow and Deep Soil) keeps the class mean, as forest's does (user, 2026-11-07). Every other land cell, and a grass or
# shrub cell without RAP pixels, takes the multiplier of the grass and shrub cells near it (src/productivity-fill.R), cells at the
# 0.3 floor (RAP sees them nearly bare: fallow or graded land mapped as grass) not passed on.
# Non-Forest Productivity (user, 2026-11-09): each multiplier's spread by ecodivision x class over the class's own cells, as a result
# table (the run log has the class totals). has = the cell has map data of its own; the rest were filled or keep 1
np_rows <- list()
np_add <- function(name, cells, m, has, source, cap = c(0.3, 2.5)) { if (!any(cells)) return(invisible())
  np_rows[[length(np_rows) + 1]] <<- data.table(StratumId = sname[cells], StateClassId = cname[cells], m = m[cells], has = has[cells])[,
    .(Multiplier = name, Cells = .N, WithData = round(100 * mean(has), 1), Mean = round(mean(m), 3), P10 = round(quantile(m, 0.1, names = FALSE), 3),
      Median = round(quantile(m, 0.5, names = FALSE), 3), P90 = round(quantile(m, 0.9, names = FALSE), 3),
      AtCap = round(100 * mean(m <= cap[1] + 1e-9 | m >= cap[2] - 1e-9), 1), Source = source), by = .(StratumId, StateClassId)][order(StateClassId, -Cells)] }
gpv <- opt$GrassShrubProductivity[1]
gs_on <- !is.null(gpv) && !is.na(gpv) && (identical(suppressWarnings(as.integer(gpv)), 2L) || startsWith(as.character(gpv), "RAP"))
if (gs_on) {
  RAP_YEARS <- 2014:2023; CAP <- c(0.3, 2.5)
  if (!"Grass and Shrub Productivity" %in% stsim_list("FlowMultiplierType")$Name) fail("Grass and Shrub Productivity: the library has no Flow Multiplier Type 'Grass and Shrub Productivity' - run tools/sync-library.R on it")
  rap <- read_data_sources("RapNppFolder")$RapNppFolder
  rf <- file.path(rap, sprintf("rap-npp-v3-%d.tif", RAP_YEARS)); miss <- RAP_YEARS[!file.exists(rf)]
  if (length(miss)) fail("Grass and Shrub Productivity: RAP NPP Folder (%s) lacks %s; run a Data Download with RapNppFolder for years %d-%d", rap, paste(miss, collapse = ", "), min(RAP_YEARS), max(RAP_YEARS))
  tg <- read_default("stockflow", "grass-shrub-targets.csv")[, NPP := as.numeric(NPP)]
  isGS <- land & cname %in% unique(tg$StateClassId)
  # the 30 m mean over the years, herb + shrub, treed pixels out, then each cell's mean of the pixels left
  r0 <- rast(rf[1]); win <- project(as.polygons(ext(P) + 1000, crs = crs(P)), crs(r0))
  # by bands of rows on parallel workers (src/rap-herb.R; 2026-12-08: the years summed one after another over the whole window were 57 of
  # the stage's 160 seconds in a Kitsap test Build). The same pixel values
  source(pkg_file("src", "rap-herb.R")); rw <- rap_window(rf, win); rwa <- rw[c("files", "row0", "col0", "ncols")]
  herb <- setValues(rw$grid, unlist(par_lapply_mem(rw$bands, function(b, a) tryCatch(rap_herb_band(b, a), error = function(e) stop(sprintf("RAP NPP rows from %d: %s", b[1], conditionMessage(e)), call. = FALSE)),
    "Grass and shrub NPP", init = function(cl, nw) parallel::clusterExport(cl, c("rap_herb_band", "RAP_NODATA"), envir = environment(rap_herb_band)), args = function(nw) list(rwa)), use.names = FALSE))
  vN <- values(project(herb, P, method = "average"), mat = FALSE)
  tnpp <- tg$NPP[match(paste(sname, cname), paste(tg$StratumId, tg$StateClassId))]
  gmult <- rep(1, ncell(P)); use <- isGS & !is.na(vN) & !is.na(tnpp) & tnpp > 0
  gmult[use] <- pmin(pmax(vN[use] / tnpp[use], CAP[1]), CAP[2])
  gfl <- fill_multiplier(P, gmult, use & gmult > CAP[1] + 1e-9, land & !use); gmult <- gfl$mult
  check(STAGE, "grass and shrub productivity: every land cell's multiplier is finite and within 0.3-2.5", all(is.finite(gmult[land]) & gmult[land] >= CAP[1] - 1e-9 & gmult[land] <= CAP[2] + 1e-9))
  soilj <- which(st$StockTypeId %in% c("DOM: Belowground Slow", "Deep Soil"))
  out[isGS, -soilj] <- out[isGS, -soilj] * gmult[isGS]
  gsum <- data.table(cls = cname[isGS], m = gmult[isGS], has = use[isGS])[, .(Cells = .N, NoRap = round(100 * mean(!has), 1), Mean = round(mean(m), 2),
            P10 = round(quantile(m, 0.1), 2), P90 = round(quantile(m, 0.9), 2), Capped = round(100 * mean(m <= CAP[1] + 1e-9 | m >= CAP[2] - 1e-9), 1)), by = cls][order(-Cells)]
  say("Grass and shrub productivity (RAP NPP %d-%d): %d cells, multiplier mean %.2f; %.1f%% have no RAP pixels left (filled from nearby grass and shrub); their starting live and dead carbon scaled the same way",
      min(RAP_YEARS), max(RAP_YEARS), sum(isGS), mean(gmult[isGS]), 100 * mean(!use[isGS]))
  for (i in seq_len(nrow(gsum))) with(gsum[i], say("  %s: %d cells, mean %.2f (10%% %.2f, 90%% %.2f), %.1f%% without RAP, %.1f%% at the cap", cls, Cells, Mean, P10, P90, NoRap, Capped))
  np_add("Grass and Shrub Productivity", isGS, gmult, use, sprintf("RAP NPP %d-%d / ecodivision x class target", min(RAP_YEARS), max(RAP_YEARS)), CAP)
  say("Grass and shrub productivity: %.1f%% of the other land cells filled from grass and shrub within 10 km of the same ecodivision (mean %.2f); the rest keep 1",
      100 * mean(gfl$filled[land & !isGS]), if (any(gfl$filled[land & !isGS])) mean(gmult[land & !isGS & gfl$filled]) else 1)
  fg <- "Net Growth Non Forest: Total"; if (!fg %in% stsim_list("FlowGroup")$Name) fail("Grass and Shrub Productivity: flow group '%s' not found", fg)
  put_multiplier("Grass and Shrub Productivity", fg, write_raster(setValues(rast(P), ifelse(land, gmult, NA)), "GrassShrubProductivity.tif", "FLT4S"))
}
tm_part("tidal marsh productivity")
# ---- Tidal Marsh Productivity (Build Options; to-do 39 step 10, user 2026-11-08: "recalibrate and use the map for pattern") ----
# The emergent wetland counterpart: the USGS tidal marsh NPP map (Woltz et al. 2023, 30 m, 2015; Data Sources: TidalMarshNppFolder).
# An estuarine emergent cell's multiplier = the mean NPP of the map's estuarine (EEM) pixels in the cell / the map's mean for its
# ecodivision (defaults/stockflow/tidal-marsh-npp.csv, dev/nonforest/09-tidal-marsh-npp.R); palustrine emergent cells the same from the
# palustrine (PEM) map. So the map sets the pattern within an ecodivision and the level stays the class's growth rows (which, for
# estuarine marsh, tools/make_emergent_wetland.R already took from the map). Capped at 0.3-2.5; a cell without map pixels (inland marsh,
# or tidal marsh the map does not hold) keeps 1, and nothing is passed to other classes. It becomes the Tidal Marsh Productivity flow
# spatial multiplier on Net Growth Wetland: Total (every other cell 1, so forested wetlands are untouched), and the cell's starting
# live and dead carbon are scaled by it; its soil keeps the class mean.
tpv <- opt$TidalMarshProductivity[1]
tm_on <- !is.null(tpv) && !is.na(tpv) && (identical(suppressWarnings(as.integer(tpv)), 2L) || startsWith(as.character(tpv), "USGS"))
if (tm_on) {
  CAP <- c(0.3, 2.5); TM_CLS <- c(EEM = "Wetland: Estuarine Emergent", PEM = "Wetland: Palustrine Emergent")
  if (!"Tidal Marsh Productivity" %in% stsim_list("FlowMultiplierType")$Name) fail("Tidal Marsh Productivity: the library has no Flow Multiplier Type 'Tidal Marsh Productivity' - run tools/sync-library.R on it")
  tdir <- read_data_sources("TidalMarshNppFolder")$TidalMarshNppFolder
  tmt <- read_default("stockflow", "tidal-marsh-npp.csv")[, MapNPP := as.numeric(MapNPP)]
  tmult <- rep(1, ncell(P)); thas <- rep(FALSE, ncell(P))
  for (k in names(TM_CLS)) { isK <- land & cname == TM_CLS[[k]]; if (!any(isK)) next
    f <- list.files(tdir, sprintf("^NPP_CONUSTidal%s_gCm2[.]tif$", k), recursive = TRUE, full.names = TRUE); f <- f[!dir.exists(f)]
    if (length(f) != 1) fail("Tidal Marsh Productivity: TidalMarshNppFolder (%s) holds %d files NPP_CONUSTidal%s_gCm2.tif; run a Data Download with TidalMarshNppFolder", tdir, length(f), k)
    r <- rast(f); levels(r) <- NULL; win <- project(as.polygons(ext(P) + 1000, crs = crs(P)), crs(r))
    cr <- tryCatch(crop(r, win, snap = "out"), error = function(e) NULL)
    if (is.null(cr)) next
    vN <- values(project(cr / 100, P, method = "average"), mat = FALSE)   # Mg C/ha/yr
    mn <- tmt$MapNPP[match(paste(sname, TM_CLS[[k]]), paste(tmt$StratumId, tmt$StateClassId))]
    use <- isK & !is.na(vN) & !is.na(mn) & mn > 0
    tmult[use] <- pmin(pmax(vN[use] / mn[use], CAP[1]), CAP[2]); thas[use] <- TRUE }
  isTM <- land & cname %in% TM_CLS
  check(STAGE, "tidal marsh productivity: every land cell's multiplier is finite and within 0.3-2.5", all(is.finite(tmult[land]) & tmult[land] >= CAP[1] - 1e-9 & tmult[land] <= CAP[2] + 1e-9))
  soilj <- which(st$StockTypeId %in% c("DOM: Belowground Slow", "Deep Soil"))
  out[isTM, -soilj] <- out[isTM, -soilj] * tmult[isTM]
  tsum <- data.table(cls = cname[isTM], m = tmult[isTM], has = thas[isTM])[, .(Cells = .N, Mapped = round(100 * mean(has), 1), Mean = round(mean(m[has]), 2),
            P10 = round(quantile(m[has], 0.1), 2), P90 = round(quantile(m[has], 0.9), 2)), by = cls][order(-Cells)]
  say("Tidal marsh productivity (USGS tidal marsh NPP 2015): %d emergent wetland cells, %.1f%% with map pixels (the rest keep 1); their starting live and dead carbon scaled the same way",
      sum(isTM), 100 * mean(thas[isTM]))
  for (i in seq_len(nrow(tsum))) with(tsum[i], say("  %s: %d cells, %.1f%% mapped, mapped mean %.2f (10%% %.2f, 90%% %.2f)", cls, Cells, Mapped, Mean, P10, P90))
  np_add("Tidal Marsh Productivity", isTM, tmult, thas, "USGS tidal marsh NPP 2015 / ecodivision map mean (no map data = 1)", CAP)
  fg <- "Net Growth Wetland: Total"; if (!fg %in% stsim_list("FlowGroup")$Name) fail("Tidal Marsh Productivity: flow group '%s' not found", fg)
  put_multiplier("Tidal Marsh Productivity", fg, write_raster(setValues(rast(P), ifelse(land, tmult, NA)), "TidalMarshProductivity.tif", "FLT4S"))
}
tm_part("marsh salinity")
# ---- Marsh salinity (2026-11-16): the methane of estuarine emergent cells by salinity zone ---------------------------------------
# Salinity is the largest source of difference in tidal marsh methane (saline marsh about 0.01 Mg C/ha/yr as CH4, oligohaline over 1),
# and the class's regional target (defaults/stockflow/emergent-wetland-regions.csv) is one blend for a whole coast. The model has no
# salinity map, but LANDFIRE EVT 2016 (Data Sources: Evt2016File, the layer stage 5 reads for forest types) names its tidal marsh
# classes by salinity: "Fresh and Oligohaline" and "Salt and Brackish" (on the northern Atlantic coast brackish and salt apart);
# defaults/stockflow/marsh-salinity-evt.csv. C-CAP has already put marsh under 0.5 ppt in the palustrine class, so within the
# estuarine class LANDFIRE's fresh-and-oligohaline marsh is the oligohaline part (0.5 to 5), the rest mesohaline and saltier.
# A cell's methane target = the zone targets of its region (defaults/stockflow/marsh-salinity-ch4.csv) weighted by the share of its
# 30 m pixels in each zone, and the class's regional target for the pixels LANDFIRE gives no zone (open water, burned, other cover).
# It becomes two Flow Spatial Multipliers of type Marsh Salinity: on Emission: Wetland CH4, the cell's target over the class's
# (capped so methane stays within the cap share of the belowground emission); and on Emission: Wetland Methane Source CO2 the factor
# that takes the same carbon off the CO2, (1 - f m) / (1 - f) with f the class's methane fraction, so the cell's soil and litter lose
# what they were fitted to lose and its starting pools hold. Every other cell, and palustrine marsh, is 1. (Marsh elevation, which
# matters as much in cooler marsh, is future work: docs/ui-improvements.md item 66.) A cell that changes class
# later keeps its two factors (the methane fraction they were built on is its first class's).
# Carbon Assumptions: Wetland Methane (src/wetland-params.R) may set the class and zone targets, the cap and ranges. With Uncertainty
# Draws and a range on the estuarine class's target or on a zone's, each of the first draws' iterations gets a pair of maps of its own,
# built from that iteration's draw of every target (the same quantile stage 3 uses for the other classes), so the cell's factors are
# exact in every iteration; the maps without an iteration serve the rest. Without LANDFIRE the cells have no zones and the pair is
# the class's own draw.
SAL_EE <- "Wetland: Estuarine Emergent"; SAL_FG <- c("Emission: Wetland CH4", "Emission: Wetland Methane Source CO2"); isEE <- land & cname == SAL_EE
sal_evt <- if (any(isEE)) read_data_sources("Evt2016File", optional = TRUE)$Evt2016File else NA
if (any(isEE) && (!"Marsh Salinity" %in% stsim_list("FlowMultiplierType")$Name || !all(SAL_FG %in% stsim_list("FlowGroup")$Name))) {
  say("Marsh salinity: this library has no Marsh Salinity multiplier type or wetland methane flow groups (it predates them); estuarine marsh keeps its regional methane target")
} else if (any(isEE)) {
  wopt <- wetland_settings(); cap_share <- wopt$MethaneCapShare
  wct <- wetland_class_targets(read_default("stockflow", "emergent-wetland-regions.csv"), read_default("spinup", "wetland-ch4.csv"), read_wetland("WetlandMethaneTarget"), read_default("stockflow", "wetland-methane-targets.csv"))[StateClassId == SAL_EE]
  zt <- wetland_zone_targets(read_default("stockflow", "marsh-salinity-ch4.csv"), read_wetland("MarshSalinityTarget")); zc <- read_default("stockflow", "marsh-salinity-evt.csv")
  wfit <- read_default("stockflow", "emergent-wetland-fit.csv")[StateClassId == SAL_EE]; zones <- unique(zc$Zone); ee <- which(isEE)
  has_evt <- !(is.null(sal_evt) || is.na(sal_evt) || !file.exists(sal_evt))
  fz <- matrix(0, length(ee), length(zones), dimnames = list(NULL, zones))
  if (has_evt) { ev <- rast(sal_evt); levels(ev) <- NULL; ev <- crop(ev, project(as.polygons(ext(P) + 1000, crs = crs(P)), crs(ev)), snap = "out")
    fr <- vapply(zones, function(z) values(project(classify(ev, cbind(as.integer(zc[Zone == z, Code]), 1), others = 0), P, method = "average"), mat = FALSE), numeric(ncell(P)))
    fr[is.na(fr)] <- 0; fz <- fr[ee, , drop = FALSE]; colnames(fz) <- zones }
  zoned <- pmin(rowSums(fz), 1); k <- match(sname[ee], wfit$StratumId); region <- wfit$Region[k]; kt <- match(region, wct$Region)
  base <- wct$Target[kt]; blo <- wct$Low[kt]; bhi <- wct$High[kt]; bg <- as.numeric(wfit$BelowgroundEmission)[k]; f0 <- as.numeric(wfit$CH4Share)[k]
  # the class's methane fraction at its (central) target, as stage 3 writes it
  fch4 <- ifelse(wct$Source[kt] == "scenario" | f0 > cap_share, wetland_share(base, bg, cap_share), f0)
  zk <- function(col) vapply(zones, function(z) zt[[col]][match(paste(region, z), paste(zt$Region, zt$Zone))], numeric(length(ee)))
  tz <- zk("Target"); tzl <- zk("Low"); tzh <- zk("High"); for (nm in c("tz", "tzl", "tzh")) if (!is.matrix(get(nm))) assign(nm, matrix(get(nm), nrow = length(ee), dimnames = list(NULL, zones)))
  check(STAGE, "marsh salinity: a methane target for every salinity zone of every estuarine region in the study area, and a fitted methane fraction for every estuarine cell",
        !anyNA(tz) && !anyNA(base) && !anyNA(fch4) && all(base > 0), paste(unique(region[rowSums(is.na(tz)) > 0]), collapse = "; "))
  # the pair of factors of every estuarine cell for given class and zone targets (the class's central target and fraction stay the yardstick)
  pair <- function(b, t) { target <- rowSums(fz * t) + (1 - zoned) * b; fa <- wetland_factors(fch4, target / base, cap_share); list(target = target, m = fa$ch4, cf = fa$co2, capped = target / base > cap_share / fch4 + 1e-12) }
  maps <- function(p, tag) { s <- rep(1, ncell(P)); cc <- rep(1, ncell(P)); s[ee] <- p$m; cc[ee] <- p$cf
    c(write_raster(setValues(rast(P), ifelse(land, s, NA)), sprintf("MarshSalinityCH4%s.tif", tag), "FLT4S"), write_raster(setValues(rast(P), ifelse(land, cc, NA)), sprintf("MarshSalinityCO2%s.tif", tag), "FLT4S")) }
  p0 <- pair(base, tz)
  check(STAGE, "marsh salinity: both factors are finite and not negative, and a cell's belowground emission is unchanged (CO2 share x its factor + methane share x its factor = 1)",
        all(is.finite(p0$m) & p0$m >= 0 & is.finite(p0$cf) & p0$cf >= 0) && max(abs((1 - fch4) * p0$cf + fch4 * p0$m - 1)) < 1e-9)
  ranged <- any((!is.na(blo) & blo < base) | (!is.na(bhi) & bhi > base)) || (has_evt && any((!is.na(tzl) & tzl < tz) | (!is.na(tzh) & tzh > tz)))
  if (!has_evt) say("Marsh salinity: no LANDFIRE EVT 2016 (Data Sources: Evt2016File); estuarine marsh keeps its regional methane target%s", if (ranged && wopt$UncertaintyDraws > 0) " (its uncertainty draws are still written)" else "")
  else say("Marsh salinity (LANDFIRE EVT 2016): %d estuarine emergent cells; by pixel share %s, no zone %.1f%%; methane target %.3f -> %.3f Mg C/ha/yr on average (cell range %.3f-%.3f); methane factor %.2f-%.2f, CO2 factor %.2f-%.2f; %d cells held at the cap of %.0f%%",
           length(ee), paste(sprintf("%s %.1f%%", zones, 100 * colMeans(fz)), collapse = ", "), 100 * mean(1 - zoned), mean(base), mean(p0$m * base), min(p0$m * base), max(p0$m * base), min(p0$m), max(p0$m), min(p0$cf), max(p0$cf), sum(p0$capped), 100 * cap_share)
  srows <- NULL
  if (has_evt) srows <- data.table(Iteration = NA_integer_, FlowGroupId = SAL_FG, FlowMultiplierTypeId = "Marsh Salinity", MultiplierFileName = maps(p0, ""))
  if (ranged && wopt$UncertaintyDraws > 0) { q <- wetland_quantiles(wopt$UncertaintyDraws); tm <- numeric(length(q))
    it <- rbindlist(lapply(seq_along(q), function(i) { ti <- matrix(target_at(q[i], as.vector(tz), as.vector(tzl), as.vector(tzh)), nrow = length(ee)); pi <- pair(target_at(q[i], base, blo, bhi), ti); tm[i] <<- mean(pi$m * base)
      data.table(Iteration = i, FlowGroupId = SAL_FG, FlowMultiplierTypeId = "Marsh Salinity", MultiplierFileName = maps(pi, sprintf("_it%03d", i))) }))
    # ST-Sim carries an iteration's rows on to the later iterations, so the one after the last draw goes back to the central maps
    srows <- rbind(srows, it, data.table(Iteration = length(q) + 1L, FlowGroupId = SAL_FG, FlowMultiplierTypeId = "Marsh Salinity", MultiplierFileName = maps(p0, "_central"))); say("Marsh salinity: %d uncertainty draws, a pair of maps for each of iterations 1 to %d; the cells' mean methane target runs %.3f to %.3f Mg C/ha/yr across them (%.3f at the targets)", length(q), length(q), min(tm), max(tm), mean(p0$m * base)) }
  if (!is.null(srows)) put_multiplier("Marsh Salinity", rows = srows)
}
tm_part("organic soil")
# ---- Organic soil (to-do 53: the Peat stock) -------------------------------------------------------------------------------------
# Each cell's share of organic soil: the mean over its 10 m gNATSGO map units of their percent of Histosol components (Data Source
# HistosolFile). A cell with any share starts DOM: Peat at its gNATSGO soil above its class's soil (set below, after the soil step;
# tools/make_organic_soil.R): peat fire, drainage under cropland and pasture, and urbanization take from it. Without the file no
# cell has peat. (Until 2026-11-10 the share was a Flow Spatial Multiplier on those flows, which took from BG Slow.)
os_v <- rep(0, ncell(P)); hf <- read_data_sources("HistosolFile", optional = TRUE)$HistosolFile
if (!is.null(hf) && length(hf) && !is.na(hf) && nzchar(hf) && file.exists(hf)) {
  hr <- rast(hf); win <- project(as.polygons(ext(P) + 1000, crs = crs(P)), crs(hr)); cr <- tryCatch(crop(hr, win, snap = "out"), error = function(e) NULL)
  if (!is.null(cr)) { v <- values(project(cr / 100, P, method = "average"), mat = FALSE); os_v <- ifelse(is.na(v), 0, pmin(pmax(v, 0), 1)) }
  os <- data.table(cls = cname[land], s = os_v[land])[, .(Cells = .N, Organic = sum(s >= 0.5), Mean = mean(s)), by = cls][Organic > 0][order(-Organic)]
  say("Organic Soil Share (gNATSGO Histosols): %d of %d land cells at least half organic (mean share %.3f)", sum(os_v[land] >= 0.5), sum(land), mean(os_v[land]))
  for (i in seq_len(min(nrow(os), 8))) with(os[i], say("  %s: %d of %d cells at least half organic (mean share %.2f)", cls, Organic, Cells, Mean))
} else say("Organic soil: no HistosolFile in the Data Sources (run a Data Download with it), so no cell starts with peat")

tm_part("cropland productivity")
# ---- Cropland Productivity (Build Options; to-do 39 step 6, user 2026-11-07) -------------------------------------------------
# The agriculture counterpart: each 30 m Cropland Data Layer pixel of CDL_YEARS takes its county's NASS growth of its crop group
# (defaults/stockflow/ag-county-crop-npp.csv: the 1985-2023 mean, yields converted with USDA Tech. Bull. 1939 coefficients;
# tools/make_agriculture.R), else the county's ecodivision's (ag-ecodivision-crop-npp.csv), else the group's CONUS mean; a double
# crop takes both crops' growth; fallow and idle cropland counts 0 (NASS yields are per harvested acre, NLCD cropland includes
# fallow); classes NASS does not survey (vegetables, fruit and nuts, vineyards, grassland/pasture, non-crop land) are left out
# (defaults/stockflow/cdl-crops.csv; user 2026-11-07); in California, tomatoes, vegetables, tree fruit, tree nuts and grapes take the
# county's growth from the County Agricultural Commissioners' reports (ag-cac-county-crop-npp.csv; user 2026-11-08). A cell's growth is
# the mean over its pixels and years; its multiplier = that / the ecodivision x class growth the rows hold (ag-targets.csv NPP; user
# 2026-11-08: county scale, so each cell grows at its own crops' county rates; it was the CDL estimate's ecodivision mean, which
# raised Solano's cropland by 1.46), capped at 0.3-2.5 as the other productivity multipliers. It becomes the Cropland Productivity flow spatial multiplier on Net Growth Agriculture: Total (it multiplies with
# Crop Yield and CO2), and the cell's starting litter is scaled by it (soil keeps the class mean). Cropland and pasture cells
# without surveyed crops, and every other land cell (for land that becomes agriculture), take the multiplier of the agriculture
# cells near it (src/productivity-fill.R).
# Crop Harvest (user 2026-11-08), on Harvest: Agriculture: the cell's harvested share of aboveground growth (the sum over its pixels
# and years of each crop's county harvest / its aboveground growth) / the ecodivision x class harvest rate the rows hold
# (nonforest-multipliers-agriculture.csv), capped at 0.3-2.5 and so the rate stays <= 1; filled as Cropland Productivity.
cpv <- opt$CropProductivity[1]
cp_on <- !is.null(cpv) && !is.na(cpv) && (identical(suppressWarnings(as.integer(cpv)), 2L) || startsWith(as.character(cpv), "CDL"))
if (cp_on) {
  CDL_YEARS <- 2014:2025; CAP <- c(0.3, 2.5); AGC <- c("Agriculture: Cropland", "Agriculture: Pasture")
  if (!"Cropland Productivity" %in% stsim_list("FlowMultiplierType")$Name) fail("Cropland Productivity: the library has no Flow Multiplier Type 'Cropland Productivity' - run tools/sync-library.R on it")
  cs <- read_data_sources(c("CdlFolder", "CountiesFile"))
  cf <- file.path(cs$CdlFolder, sprintf("%d_30m_cdls.tif", CDL_YEARS)); miss <- CDL_YEARS[!file.exists(cf)]
  # a year the folder lacks is left out of the mean, with a warning (2026-11-07: the 2022 national zip would not download; 2026-11-08: the
  # user placed 2022, 2024 and 2025 in the folder - 2025 is NASS's nearest-neighbour 30 m version of its 10 m layer); none is an error
  if (length(miss) == length(CDL_YEARS)) fail("Cropland Productivity: Cropland Data Layer Folder (%s) has none of %d-%d; run a Data Download with CdlFolder", cs$CdlFolder, min(CDL_YEARS), max(CDL_YEARS))
  if (length(miss)) { say("Cropland Productivity: WARNING - the Cropland Data Layer Folder lacks %s; the map averages the other %d years", paste(miss, collapse = ", "), length(CDL_YEARS) - length(miss)); cf <- cf[file.exists(cf)] }
  source(pkg_file("src", "cropland.R"))
  xw <- read_default("stockflow", "cdl-crops.csv"); cg <- read_default("stockflow", "ag-county-crop-npp.csv"); eg <- read_default("stockflow", "ag-ecodivision-crop-npp.csv")
  rg <- read_default("stockflow", "ag-cac-county-crop-npp.csv")
  if (!"Crop Harvest" %in% stsim_list("FlowMultiplierType")$Name) fail("Cropland Productivity: the library has no Flow Multiplier Type 'Crop Harvest' - run tools/sync-library.R on it")
  # the divisors: the ecodivision x class growth and harvest rate the agriculture rows hold
  cn <- read_default("stockflow", "ag-targets.csv")[, NPP := as.numeric(NPP)]
  hr <- read_default("stockflow", "nonforest-multipliers-agriculture.csv")[FlowGroupId == "Harvest: Foliage -> Agriculture Sector [Type]", .(StratumId, StateClassId, Rate = as.numeric(Value))]
  isAG <- land & cname %in% AGC
  r0 <- rast(cf[1]); win <- project(as.polygons(ext(P) + 1000, crs = crs(P)), crs(r0)); g30 <- crop(r0, win, snap = "out")
  # counties on the 30 m window, and each county's ecodivision (its most common one on the model grid) for the fallback
  co <- vect(cs$CountiesFile); co <- crop(project(co, crs(r0)), win); co$k <- seq_len(nrow(co))
  vC <- values(project(rasterize(co, P, "k"), P, method = "near"), mat = FALSE)
  ce <- data.table(k = vC, e = sname)[!is.na(k) & !is.na(e), .N, by = .(k, e)][order(-N)][, .SD[1], by = k]
  # every (county, CDL code) pair's growth (src/cropland.R), then each year's pixels averaged onto the model grid
  lk <- tryCatch(cdl_lookup(co$GEOID, ce$e[match(co$k, ce$k)], xw, cg, eg, rg), error = function(e) fail("Cropland Productivity: %s", conditionMessage(e)))
  acc <- matrix(0, ncell(P), 3); nyr <- rep(0, ncell(P))
  # a year a worker (2026-12-08: three seconds a year one after another, 34 of the stage's 160 in a Kitsap test Build); the years are
  # added here in their order, as before
  cdl_year <- function(f, a) { win <- terra::unwrap(a$win); r30 <- terra::crop(terra::rast(f), win, snap = "out")
    ck <- terra::rasterize(terra::unwrap(a$co), terra::crop(terra::rast(a$first), win, snap = "out"), "k")
    terra::values(terra::project(cdl_npp(r30, ck, a$lk, c("NPP", "AG", "Harvest")), lattice_from(a$P), method = "average")) }
  cya <- list(win = wrap(win), co = wrap(co), first = cf[1], lk = lk, P = lattice_spec(P))
  for (vm in par_lapply_mem(cf, function(f, a) tryCatch(cdl_year(f, a), error = function(e) stop(sprintf("Cropland Data Layer %s: %s", basename(f), conditionMessage(e)), call. = FALSE)), "Cropland Data Layer years",
                            init = function(cl, nw) { parallel::clusterExport(cl, c("cdl_year", "cdl_npp", "lattice_from", "clear_syncrosim_proj"), envir = environment(cdl_npp)); parallel::clusterCall(cl, function() { library(terra); library(data.table); clear_syncrosim_proj(); NULL }) },   # (PROJ as the stage has it)
                            args = function(nw) list(cya))) {
    ok <- !is.na(vm[, 1]); acc[ok, ] <- acc[ok, ] + vm[ok, ]; nyr <- nyr + ok }
  vN <- ifelse(nyr > 0, acc[, 1] / nyr, NA); vR <- ifelse(nyr > 0 & acc[, 2] > 0, acc[, 3] / acc[, 2], NA)
  tnpp <- cn$NPP[match(paste(sname, cname), paste(cn$StratumId, cn$StateClassId))]
  trate <- hr$Rate[match(paste(sname, cname), paste(hr$StratumId, hr$StateClassId))]
  cmult <- rep(1, ncell(P)); use <- isAG & !is.na(vN) & !is.na(tnpp) & tnpp > 0
  cmult[use] <- pmin(pmax(vN[use] / tnpp[use], CAP[1]), CAP[2])
  cfl <- fill_multiplier(P, cmult, use & cmult > CAP[1] + 1e-9, land & !use); cmult <- cfl$mult
  check(STAGE, "cropland productivity: every land cell's multiplier is finite and within 0.3-2.5", all(is.finite(cmult[land]) & cmult[land] >= CAP[1] - 1e-9 & cmult[land] <= CAP[2] + 1e-9))
  soilj <- which(st$StockTypeId %in% c("DOM: Belowground Slow", "Deep Soil"))
  out[isAG, -soilj] <- out[isAG, -soilj] * cmult[isAG]
  csum <- data.table(cls = cname[isAG], m = cmult[isAG], has = use[isAG])[, .(Cells = .N, NoCdl = round(100 * mean(!has), 1), Mean = round(mean(m), 2),
            P10 = round(quantile(m, 0.1), 2), P90 = round(quantile(m, 0.9), 2), Capped = round(100 * mean(m <= CAP[1] + 1e-9 | m >= CAP[2] - 1e-9), 1)), by = cls][order(-Cells)]
  say("Cropland productivity (CDL %d-%d x NASS county growth): %d cells, multiplier mean %.2f; %.1f%% have no surveyed crop pixels (filled from nearby cropland and pasture)",
      min(CDL_YEARS), max(CDL_YEARS), sum(isAG), mean(cmult[isAG]), 100 * mean(!use[isAG]))
  for (i in seq_len(nrow(csum))) with(csum[i], say("  %s: %d cells, mean %.2f (10%% %.2f, 90%% %.2f), %.1f%% without surveyed crops, %.1f%% at the cap", cls, Cells, Mean, P10, P90, NoCdl, Capped))
  np_add("Cropland Productivity", isAG, cmult, use, sprintf("CDL %d-%d x NASS county growth / ecodivision x class growth", min(CDL_YEARS), max(CDL_YEARS)), CAP)
  say("Cropland productivity: %.1f%% of the other land cells filled from cropland and pasture within 10 km of the same ecodivision (mean %.2f); the rest keep 1",
      100 * mean(cfl$filled[land & !isAG]), if (any(cfl$filled[land & !isAG])) mean(cmult[land & !isAG & cfl$filled]) else 1)
  fg <- "Net Growth Agriculture: Total"; if (!fg %in% stsim_list("FlowGroup")$Name) fail("Cropland Productivity: flow group '%s' not found - run tools/sync-library.R", fg)
  put_multiplier("Cropland Productivity", fg, write_raster(setValues(rast(P), ifelse(land, cmult, NA)), "CroplandProductivity.tif", "FLT4S"))
  # Crop Harvest: the cell's harvested share of aboveground growth over the rate the rows hold
  hmult <- rep(1, ncell(P)); huse <- isAG & !is.na(vR) & !is.na(trate) & trate > 0
  hmult[huse] <- pmin(pmax(vR[huse] / trate[huse], CAP[1]), CAP[2], 1 / trate[huse])
  hfl <- fill_multiplier(P, hmult, huse, land & !huse); hmult <- hfl$mult
  # a filled agriculture cell takes its neighbours' multiplier, which can belong to a class with a lower rate (pasture filled from
  # cropland): hold it to its own class's limit, as the cells with their own crops are held above
  hover <- isAG & !huse & !is.na(trate) & trate > 0 & hmult * trate > 1
  if (any(hover)) { say("Crop harvest: %d agriculture cells without surveyed crops (%s) took a neighbour's multiplier above their own class's limit; held to all of the foliage",
                        sum(hover), paste(sprintf("%s %d", names(table(cname[hover])), as.integer(table(cname[hover]))), collapse = ", ")); hmult[hover] <- 1 / trate[hover] }
  check(STAGE, "crop harvest: every land cell's multiplier is finite and positive, and no agriculture cell harvests more than its foliage",
        all(is.finite(hmult[land]) & hmult[land] > 0) && all(is.na(trate[isAG]) | hmult[isAG] * trate[isAG] <= 1 + 1e-9))
  hsum <- data.table(cls = cname[isAG], m = hmult[isAG], r = hmult[isAG] * trate[isAG])[, .(Cells = .N, Mean = round(mean(m), 2), Rate = round(mean(r, na.rm = TRUE), 3),
            P10 = round(quantile(m, 0.1), 2), P90 = round(quantile(m, 0.9), 2)), by = cls][order(-Cells)]
  say("Crop harvest (CDL x county harvested share): %d cells, multiplier mean %.2f", sum(isAG), mean(hmult[isAG]))
  for (i in seq_len(nrow(hsum))) with(hsum[i], say("  %s: %d cells, mean %.2f (10%% %.2f, 90%% %.2f), harvested share of foliage %.3f", cls, Cells, Mean, P10, P90, Rate))
  np_add("Crop Harvest", isAG, hmult, huse, "CDL x county harvested share / ecodivision x class harvest rate", CAP)
  hg <- "Harvest: Agriculture"; if (!hg %in% stsim_list("FlowGroup")$Name) fail("Crop Harvest: flow group '%s' not found - run tools/sync-library.R", hg)
  put_multiplier("Crop Harvest", hg, write_raster(setValues(rast(P), ifelse(land, hmult, NA)), "CropHarvest.tif", "FLT4S"))
  # Crop Mix (user 2026-11-08: vary the crop mix through time). The two maps above hold the crops of the CDL years; a California
  # county's yearly crop mix comes from the County Agricultural Commissioners' reports (ag-cac-county-crop-mix.csv: every crop at its
  # fixed county rate, so only the mix and harvested area change; dev/agriculture/06-cac-county-crop-mix.R). Growth multiplier of year y
  # = (the county's NPP / its cropland on the model's annual NLCD in y) / the same over CDL_YEARS; harvest multiplier = (harvest / AG in
  # y) / the same over CDL_YEARS. A year outside the reports takes the nearest one's; the year after the reports end is 1 (the maps'
  # mix). On every land cell of the county except NLCD pasture (81), which keeps 1, as does every cell outside California; the harvest
  # one is capped so the cell's rate stays <= 1. One map a year on Net Growth Agriculture: Total and on Harvest: Agriculture.
  mx <- read_default("stockflow", "ag-cac-county-crop-mix.csv")
  if (!"Crop Mix" %in% stsim_list("FlowMultiplierType")$Name) fail("Crop Mix: the library has no Flow Multiplier Type 'Crop Mix' - run tools/sync-library.R on it")
  nl <- read_ds("OutputNlcdAnnual"); vK <- vC   # the county (co row) of each model cell
  # rerun on its own (tools/quick-test.R) the sheet reads empty (2026-11-08), so it comes from the dependency that holds it
  # (a quick test on a quick test's result: the dependency's dependency, so the search walks down the chain)
  if (!nrow(nl)) { L <- ssimLibrary(main_library()); s <- as.data.table(rsyncrosim::scenario(L, summary = TRUE))
    deps <- function(id) { d <- suppressWarnings(as.integer(rsyncrosim::dependency(rsyncrosim::scenario(L, id))$ScenarioId))
      if (!length(d) && "ParentId" %in% names(s)) { p <- s[ScenarioId == id, ParentId]; if (length(p) == 1 && !is.na(p)) d <- suppressWarnings(as.integer(rsyncrosim::dependency(rsyncrosim::scenario(L, p))$ScenarioId)) }
      d }
    todo <- run_dependencies(); seen <- integer(0)
    while (length(todo) && length(seen) < 10) { id <- todo[1]; todo <- todo[-1]; if (id %in% seen) next; seen <- c(seen, id)
      x <- as.data.table(datasheet(rsyncrosim::scenario(L, id), ds("OutputNlcdAnnual"), optional = TRUE, lookupsAsFactors = FALSE))
      if (nrow(x)) { nl <- x[, FileName := file.path(paste0(main_library(), ".data"), sprintf("Scenario-%d", id), ds("OutputNlcdAnnual"), basename(FileName))][]
        say("Crop mix: annual NLCD from dependency %d", id); break }
      todo <- c(todo, deps(id)) } }
  if (nrow(nl) && !all(file.exists(nl$FileName))) fail("Crop mix: the annual NLCD maps are missing (%s)", nl$FileName[!file.exists(nl$FileName)][1])
  mx <- mx[GEOID %in% co$GEOID][, k := co$k[match(GEOID, co$GEOID)]][, c("NPP", "AG", "Harvest") := lapply(.SD, as.numeric), .SDcols = c("NPP", "AG", "Harvest")][, Year := as.integer(Year)]
  if (nrow(mx) && nrow(nl)) {
    y1 <- opt$EndYear[1]; yrs <- y0:y1; ny <- nl$Year[nl$Year %in% yrs]
    # each county's cropland area (cells) on the model's annual NLCD, years without a map taking the nearest year's
    ca <- rbindlist(lapply(ny, function(y) { v <- values(rast(nl$FileName[match(y, nl$Year)]), mat = FALSE)
      data.table(k = vK, v = v)[land & !is.na(k), .(crop = sum(v == 82, na.rm = TRUE)), by = k][, Year := y] }))
    near <- function(y, have) have[pmax(1, findInterval(y, have))]   # the nearest earlier year (the first year for earlier ones)
    grid <- CJ(k = unique(mx$k), Year = sort(unique(c(yrs, CDL_YEARS))))
    grid[, ry := { h <- sort(unique(mx$Year)); h[pmin(length(h), pmax(1, findInterval(Year, h)))] }]
    grid[, ny := near(Year, sort(ny))]
    grid <- merge(mx[, .(k, ry = Year, NPP, AG, Harvest)][grid, on = .(k, ry)], ca[, .(k, ny = Year, crop)], by = c("k", "ny"))
    grid <- grid[!is.na(NPP) & crop > 0][, `:=`(G = NPP / crop, S = Harvest / AG)]
    base <- grid[Year %in% CDL_YEARS & ry == Year, .(bG = mean(G), bS = sum(Harvest) / sum(AG)), by = k]
    grid <- base[grid, on = "k", nomatch = 0][, `:=`(iG = pmin(pmax(G / bG, CAP[1]), CAP[2]), iH = pmin(pmax(S / bS, CAP[1]), CAP[2]))]
    last <- max(mx$Year); myrs <- yrs[yrs <= last]
    rows <- list(); ones <- write_raster(setValues(rast(P), ifelse(land, 1, NA)), "CropMix_1.tif", "FLT4S")
    for (y in myrs) { g <- grid[Year == y]; if (!nrow(g)) next
      v <- values(rast(nl$FileName[match(near(y, sort(ny)), nl$Year)]), mat = FALSE)
      on <- land & !is.na(vK) & vK %in% g$k & !(v %in% 81)
      mG <- rep(1, ncell(P)); mH <- rep(1, ncell(P)); j <- match(vK[on], g$k)
      mG[on] <- g$iG[j]; hr1 <- hmult[on] * fifelse(is.na(trate[on]), 0, trate[on]); mH[on] <- pmin(g$iH[j], fifelse(hr1 > 0, 1 / hr1, Inf))
      rows[[length(rows) + 1]] <- data.table(Timestep = y, FlowGroupId = c(fg, hg), FlowMultiplierTypeId = "Crop Mix",
        MultiplierFileName = c(write_raster(setValues(rast(P), ifelse(land, mG, NA)), sprintf("CropMixGrowth_%d.tif", y), "FLT4S"),
                               write_raster(setValues(rast(P), ifelse(land, mH, NA)), sprintf("CropMixHarvest_%d.tif", y), "FLT4S"))) }
    if (length(rows)) {
      rows <- rbindlist(rows); rows <- rbind(rows, data.table(Timestep = last + 1, FlowGroupId = c(fg, hg), FlowMultiplierTypeId = "Crop Mix", MultiplierFileName = ones))
      put_multiplier("Crop Mix", rows = rows)
      s <- grid[Year %in% myrs, .(G = mean(iG), H = mean(iH)), by = .(p = fifelse(Year < min(CDL_YEARS), "before", "CDL years"))]
      say("Crop mix (County Agricultural Commissioners' reports, %d counties): %d-%d, growth multiplier mean %.2f before %d and %.2f in the CDL years, harvest %.2f and %.2f",
          uniqueN(grid$k), min(myrs), max(myrs), s[p == "before", G], min(CDL_YEARS), s[p == "CDL years", G], s[p == "before", H], s[p == "CDL years", H])
      check(STAGE, "crop mix: every map is finite and positive", all(is.finite(grid$iG) & grid$iG > 0 & is.finite(grid$iH) & grid$iH > 0))
    }
  } else say("Crop mix: no California county in the study area (or no annual NLCD table); no Crop Mix multiplier")
}
progressBar()
tm_part("soil")
# ---- soil: gNATSGO where the class's belowground slow is 0 -----------------------------------------------------------------
pre_soil8 <- out   # the pools before the soil steps (FIA draws in the run, below)
So <- crop(rast(src$SoilCarbonFile), project(as.polygons(ext(P) + 3000, crs = crs(P)), crs(rast(src$SoilCarbonFile))))
So <- classify(So, cbind(-Inf, 0, NA), include.lowest = TRUE)   # 0 and the undeclared -1920 no-data value are missing (as stage 5)
vSo <- values(project(So, P, method = "average") * 0.01, mat = FALSE)
bgs <- which(st$StockTypeId == "DOM: Belowground Slow"); sub_ <- land & out[, bgs] == 0 & !is.na(vSo)
out[sub_, bgs] <- vSo[sub_]
say("Soil: gNATSGO used for %d cells whose class has no belowground slow carbon (%s)", sum(sub_), paste(names(table(src_of[sub_])), collapse = ", "))
# Peat: on a cell with Histosol components, its gNATSGO soil above the soil its class starts with (BG Slow + Deep Soil), at most its
# organic share of that gNATSGO soil (a mostly mineral cell's soil above its class mean is mineral, not peat). The class's soil is in
# balance with the class's inputs; the peat above it is the cell's own and has no decay, so it holds until the cell burns, is drained
# for farming or is built on (user, 2026-11-10)
pj <- which(st$StockTypeId == "DOM: Peat"); dsj <- which(st$StockTypeId %in% c("DOM: Belowground Slow", "Deep Soil"))
if (!length(pj)) fail("stock-types.csv has no DOM: Peat")
pt <- land & os_v > 0 & !is.na(vSo); out[, pj] <- 0
out[pt, pj] <- pmax(0, pmin(vSo[pt] - rowSums(out[pt, dsj, drop = FALSE]), os_v[pt] * vSo[pt]))
hp <- land & out[, pj] > 0
if (any(hp)) {
  pk <- data.table(cls = cname[hp], p = out[hp, pj], s = os_v[hp])[, .(Cells = .N, Mean = mean(p), Max = max(p), Share = mean(s), Tg = sum(p) * cell_ha / 1e6), by = cls][order(-Tg)]
  say("Peat (gNATSGO soil above the class's, on cells with Histosol components): %d cells, %.2f Tg C, mean %.0f Mg C/ha", sum(hp), sum(pk$Tg), sum(out[hp, pj]) / sum(hp))
  for (i in seq_len(min(nrow(pk), 8))) with(pk[i], say("  %s: %d cells, mean %.0f Mg C/ha (max %.0f), mean organic share %.2f, %.2f Tg C", cls, Cells, Mean, Max, Share, Tg))
} else say("Peat: no cell starts with peat (no Histosol components, or no gNATSGO soil above the class's)")
out[!land, ] <- NA
progressBar()
tm_part("carbon capacity")
# ---- Carbon carrying capacity (src/capacity.R; user 2026-11-18) ---------------------------------------------------------------
# What each cell would hold in live biomass, dead wood and litter under its potential natural vegetation and natural fire regime, as a
# yardstick for the runs (Run Figures, Compare Runs). Forest: the natural-regime mean of its type's stock curve (stage 4) at its return
# interval (the one the spin-up used), times the cell's site productivity multiplier as its starting stocks are. A cell that is forest
# today keeps its type; LANDFIRE BpS decides what developed and farmed land would carry (the hybrid choice; a full BpS crosswalk is
# to-do 69), the forest type being the one stage 5 says the cell would reach (ReforestType). Natural grassland, shrubland and barren
# land keeps its own class, or counts as forest on its BpS forest share when Carbon Capacity Options says so. Grass and the steady
# shrub classes: their starting stock (the steady state of their rates); chaparral and the sage family: their mature stock (no natural
# fire regime for shrubland in the package). Emergent wetland, water and ice: their starting stock. Without BpS (Data Sources:
# BpsFile) developed and farmed land keeps its starting stock too, and the log says so.
source(pkg_file("src", "capacity.R")); source(pkg_file("src", "reforestation.R"))
cap_out <- NULL
if (!all(CAPACITY_GROUPS %in% stsim_list("StockGroup")$Name)) say("Carbon capacity: this library lacks the stock groups %s; not computed", paste(CAPACITY_GROUPS, collapse = ", ")) else {
  # return intervals: the spin-up's (Decay Calibration), else stage 5's, else the package table (which also holds the forested wetlands')
  rtab <- function(x) if (nrow(x) && all(c("StratumId", "StateClassId", "ReturnInterval") %in% names(x))) x[, .(StratumId = as.character(StratumId), StateClassId = as.character(StateClassId), ReturnInterval = as.numeric(ReturnInterval))] else NULL
  ri_c <- rbind(rtab(tryCatch(read_ds("OutputDecayCalibration"), error = function(e) data.table())), rtab(tryCatch(read_ds("OutputReturnInterval"), error = function(e) data.table())),
                read_default("spinup", "return-interval.csv")[, .(StratumId = Stratum, StateClassId = StateClass, ReturnInterval = as.numeric(ReturnInterval))])
  # the forest type stage 5 says each cell would reach (ReforestType), by name
  lcl <- tryCatch(read_ds("OutputLandCoverLayers"), error = function(e) data.table())
  rtf <- dependency_file(if (nrow(lcl) && "ReforestTypeFileName" %in% names(lcl)) lcl$ReforestTypeFileName[1] else NA, ds("OutputLandCoverLayers"))
  if (is.na(rtf)) say("Carbon capacity: no ReforestType map from stage 5 in reach; land off its potential takes its ecodivision's most common forest type")
  ro_c <- tryCatch(reforest_options(read_ds("ReforestationOptions")), error = function(e) list(riparian_as = "forest"))
  bf <- read_data_sources("BpsFile", optional = TRUE)$BpsFile
  secn <- NULL
  if ("SecondaryStratumFileName" %in% names(ic) && !is.na(ic$SecondaryStratumFileName[1]) && file.exists(ic$SecondaryStratumFileName[1])) { sl <- stsim_list("SecondaryStratum")
    secn <- sl$Name[match(values(rast(ic$SecondaryStratumFileName[1]), mat = FALSE), as.integer(sl$Id))] }
  cb <- capacity_build(P = P, land = land, sname = sname, cname = cname, pname = capacity_parent(cname, scl), out = out, st = st, cv = cv, ri = ri_c,
    membership = read_default("stockflow", "stsim_StockTypeGroupMembership.csv"), steady = lt("grassland-shrubland.csv"), aged = rbind(lt("chaparral.csv"), lt("shrub-age.csv"), fill = TRUE),
    regions = read_default("transitions", "post-disturbance-regions.csv"), m_site = m_cap8, m_gs = if (gs_on) gmult else NULL,
    reach = if (is.na(rtf)) NULL else scl$Name[match(values(rast(rtf), mat = FALSE), as.integer(scl$Id))], bps_file = bf, bps = bps_lookup(), bps_groups = read_default("landcover", "bps-groups.csv"),
    riparian_as = ro_c$riparian_as, secondary = secn, say = say,
    natural = tryCatch(capacity_natural(read_ds("CarbonCapacityOptions")), error = function(e) if (grepl("^Carbon Capacity Options", conditionMessage(e))) fail("%s", conditionMessage(e)) else "own"))
  check(STAGE, "carbon capacity: every land cell has a capacity, finite and not negative", all(is.finite(cb$capacity[land]) & cb$capacity[land] >= 0), sprintf("%d cells", sum(!(is.finite(cb$capacity[land]) & cb$capacity[land] >= 0))))
  wr <- function(v, f) write_raster(setValues(rast(P), v), f, "FLT4S")
  cap_out <- list(maps = data.table(CapacityFileName = wr(cb$capacity, "CarbonCapacity.tif"), UpperBoundFileName = wr(cb$upper, "CarbonCapacityUpperBound.tif"),
                                    StartStockFileName = wr(cb$start, "CarbonCapacityStartStock.tif"), LiveFileName = wr(cb$live, "CarbonCapacityLive.tif"), ForestShareFileName = wr(cb$forest_share, "CarbonCapacityForestShare.tif")),
                  type = cb$type, summary = cb$summary)
}
tm_part("checks and outputs")
# ---- checks, summary, outputs -----------------------------------------------------------------------------------------
check(STAGE, "every land cell has every pool, none negative", !anyNA(out[land, ]) && all(out[land, ] >= 0), sprintf("%d NA, %d negative", sum(is.na(out[land, ])), sum(out[land, ] < 0, na.rm = TRUE)))
soil_j <- which(st$StockTypeId %in% c("DOM: Belowground Slow", "Deep Soil", "DOM: Peat"))   # soil = BG Slow + Deep Soil + Peat
live <- grep("^Biomass", st$StockTypeId); dom <- setdiff(seq_len(nrow(st)), c(live, soil_j))
d <- data.table(S = vS, src = src_of, fire = postfire, live = rowSums(out[, live]), dom = rowSums(out[, dom]), soil = rowSums(out[, soil_j, drop = FALSE]))[land]
summ <- d[, .(Cells = .N, PostFire = round(mean(fire), 3), Live = round(mean(live), 1), Dom = round(mean(dom), 1), Soil = round(mean(soil), 1),
              TotalTg = round(sum(live + dom + soil) * cell_ha / 1e6, 2), Source = src[1]), by = S][order(-TotalTg)]
summ[, StateClassId := scl$Name[match(S, as.integer(scl$Id))]]
tot <- d[, sum(live + dom + soil)] * cell_ha / 1e9
say("Initial carbon: %.2f Pg C (live %.2f, dead organic matter %.2f, soil %.2f); forest mean live %.0f, DOM %.0f, soil %.0f Mg C/ha",
    tot, sum(d$live) * cell_ha / 1e9, sum(d$dom) * cell_ha / 1e9, sum(d$soil) * cell_ha / 1e9,
    mean(d[!is.na(S) & S >= 100 & S <= 999, live]), mean(d[!is.na(S) & S >= 100 & S <= 999, dom]), mean(d[!is.na(S) & S >= 100 & S <= 999, soil]))
files <- vapply(seq_len(nrow(st)), function(j) write_raster(setValues(rast(P), out[, j]), sprintf("%s.tif", gsub("[^A-Za-z0-9]+", "-", st$StockTypeId[j])), "FLT4S"), "")
tm_part("draws in the run")
# ---- FIA draws in the run (Growth Curve Options; uncertainty plan, work package 4) ---------------------------------------------
# Iteration k of a run starts from the stocks of draw k: the forest cells' pools from that draw's spin-up (stage 4, FIA Draws: Initial
# Stock Curves) in place of the Build's own, scaled by the same site productivity and stocking multipliers, then the same soil and peat
# steps. Every other pool is the Build's. ST-Sim starts an iteration that has rows of its own from those rows alone (a stock type it
# leaves out starts at zero; checked 2026-12-05), so each iteration gets the full set of stock maps under its own file names. The
# growth multiplier maps are the Build's in every iteration.
source(pkg_file("src", "resample.R")); rdraw8 <- tryCatch(run_draws(as.list(read_ds("GrowthOptions", cols = "RunDraws"))), error = function(e) fail("%s", conditionMessage(e)))
it_rows8 <- NULL
if (!is.na(rdraw8)) {
  dcv <- as.data.table(datasheet(scn, ds("DrawInitialStockCurve"), optional = TRUE, lookupsAsFactors = FALSE))
  if (!nrow(dcv) || !all(seq_len(rdraw8) %in% dcv$Draw)) fail("FIA draws in the run is %d, but FIA Draws: Initial Stock Curves does not hold draws 1 to %d: run stage 4 first", rdraw8, rdraw8)
  fi <- which(isF); Fm <- rep(1, ncell(P)); if (site_on) Fm <- Fm * mult; if (fo8$stocking == "canopy") Fm <- Fm * eff
  FM <- matrix(Fm[fi], length(fi), nrow(st)); FM[, bgs] <- 1
  # the forest cells' pools that do not come from the stock curves: stock types with no curve column, the forested wetland tables'
  # pools, and the live carbon of forest that starts in a disturbed class (its shrub class's)
  over <- matrix(FALSE, length(fi), nrow(st)); over[, -cc8] <- TRUE
  wfa <- unique(c(lt("wetland-forested-fire.csv")$StateAttributeTypeId, lt("wetland-forested-harvest.csv")$StateAttributeTypeId))
  over[isWF[fi], st$Attribute %in% wfa] <- TRUE
  if (any(isD)) over[isD[fi], which(startsWith(st$StockTypeId, "Biomass: "))] <- TRUE
  dev8 <- if (all(over)) 0 else max(abs((curve8 * FM - pre_soil8[fi, , drop = FALSE])[!over]))
  if (!is.finite(dev8) || dev8 > 1e-6) fail("FIA draws in the run: a forest cell's starting pools are no longer its stock curve times its growth multipliers (largest difference %.3g Mg C/ha), so the maps by iteration cannot be made the same way: src/8-initial-stocks-spatial.R needs the new step added to the draws", dev8)
}
# ---- Non-forest draws in the run (Carbon Method; uncertainty plan, work package 5; src/nonforest-draws.R) -----------------------
# Iteration k also starts its grassland and shrubland cells from draw k's pools (the package's tables of draws: the steady state of
# that draw's rates, which stage 3 writes for the same iteration), and forest that starts disturbed from draw k's shrub live carbon.
# A cell's pool is the draw's table value times what the steps above made of the table value (Grass and Shrub Productivity).
source(pkg_file("src", "nonforest-draws.R"))
nfd8 <- tryCatch(nf_draws_n(as.list(read_ds("CarbonOptions", cols = "NonForestDraws"))), error = function(e) fail("%s", conditionMessage(e)))
nit8 <- tryCatch(nf_draws_both(rdraw8, nfd8), error = function(e) fail("%s", conditionMessage(e)))
if (!is.na(nfd8)) {
  path8 <- function(p) pkg_file("defaults", p); eco8 <- unique(sname[land])
  nft8 <- lapply(setNames(names(nf_parts8), names(nf_parts8)), function(n) tryCatch(lt_of(nf_draw_table(path8, n, seq_len(nfd8), eco8)), error = function(e) fail("%s", conditionMessage(e))))
  nf_parts8 <- nf_parts8[vapply(nf_parts8, function(p) any(p$cells), TRUE)]
  for (n in names(nf_parts8)) { p <- nf_parts8[[n]]; t0 <- class_values(p$tab, p$cells, p$by_age); nf_parts8[[n]]$t0 <- t0; nf_parts8[[n]]$has <- which(colSums(!is.na(t0)) > 0)
    if (anyNA(t0[, nf_parts8[[n]]$has])) fail("Non-forest draws in the run: a %s cell no longer finds its class in the package table", n) }
  dl0 <- if (is.null(dist_live8)) NULL else dist_live8(rbind(lt("shrub-age.csv"), lt("chaparral.csv"), fill = TRUE))
  nfc8 <- Reduce(`|`, lapply(nf_parts8, function(p) p$cells), rep(FALSE, ncell(P))) }
if (!is.na(nit8)) {
  tag <- gsub("[^A-Za-z0-9]+", "-", st$StockTypeId); it_rows8 <- vector("list", nit8); dsum <- vector("list", nit8)
  for (k in seq_len(nit8)) { o <- pre_soil8
    if (!is.na(rdraw8)) { cvk <- dcv[Draw == k]; mk <- match(key8, paste(cvk$StratumId, cvk$StateClassId, cvk$TransitionGroupId, cvk$Age))
      if (anyNA(mk)) fail("FIA draw %d: %d forest cells do not find their ecodivision x class x last disturbance x age in that draw's stock curves", k, sum(is.na(mk)))
      ck <- matrix(0, length(fi), nrow(st)); ck[, cc8] <- as.matrix(cvk[mk, st$CurveColumn[cc8], with = FALSE])
      blk <- o[fi, , drop = FALSE]; nw <- ck * FM; blk[!over] <- nw[!over]; o[fi, ] <- blk }
    if (!is.na(nfd8)) {
      for (n in names(nf_parts8)) { p <- nf_parts8[[n]]; ix <- which(p$cells); tk <- class_values(nft8[[n]][Draw == k], p$cells, p$by_age)
        if (anyNA(tk[, p$has])) fail("Non-forest draw %d: %d %s cells do not find their ecodivision, class and age in that draw's table", k, sum(!stats::complete.cases(tk[, p$has, drop = FALSE])), n)
        o[ix, p$has] <- nf_scale_pools(p$t0[, p$has, drop = FALSE], pre_soil8[ix, p$has, drop = FALSE], tk[, p$has, drop = FALSE]) }
      if (!is.null(dl0)) { dlk <- dist_live8(rbind(nft8$sage[Draw == k], nft8$chaparral[Draw == k], fill = TRUE))
        o[dl0$ix, dl0$lj] <- nf_scale_pools(dl0$v, pre_soil8[dl0$ix, dl0$lj, drop = FALSE], dlk$v) } }
    s_ <- land & o[, bgs] == 0 & !is.na(vSo); o[s_, bgs] <- vSo[s_]
    o[, pj] <- 0; o[pt, pj] <- pmax(0, pmin(vSo[pt] - rowSums(o[pt, dsj, drop = FALSE]), os_v[pt] * vSo[pt])); o[!land, ] <- NA
    if (anyNA(o[land, ]) || any(o[land, ] < 0)) fail("Draw %d: a land cell has a missing or negative starting pool", k)
    fk_ <- vapply(seq_len(nrow(st)), function(j) write_raster(setValues(rast(P), o[, j]), sprintf("%s_it%03d.tif", tag[j], k), "FLT4S"), "")
    it_rows8[[k]] <- data.table(Iteration = k, StockTypeId = st$StockTypeId, RasterFileName = fk_)
    dsum[[k]] <- data.table(Draw = k, live = if (is.na(rdraw8)) NA_real_ else mean(rowSums(o[fi, live, drop = FALSE])), dom = if (is.na(rdraw8)) NA_real_ else mean(rowSums(o[fi, dom, drop = FALSE])),
                            soil = if (is.na(rdraw8)) NA_real_ else mean(rowSums(o[fi, soil_j, drop = FALSE])), nf = if (is.na(nfd8) || !any(nfc8)) NA_real_ else mean(rowSums(o[nfc8, , drop = FALSE])), total = sum(o[land, ]) * cell_ha / 1e6) }
  it_rows8 <- rbindlist(it_rows8); dsum <- rbindlist(dsum)
  check(STAGE, "every draw in the run has a starting map of every stock type", nrow(it_rows8) == nit8 * nrow(st) && all(file.exists(it_rows8$RasterFileName)), sprintf("%d draws x %d stock types", nit8, nrow(st)))
  if (!is.na(rdraw8)) say("FIA draws in the run: %d sets of starting stock maps, one for each of iterations 1 to %d. Forest mean across draws (Mg C/ha): live %.0f to %.0f, dead organic matter %.0f to %.0f, soil %.0f to %.0f; all carbon %.2f to %.2f Tg C (the Build's own %.2f)",
      rdraw8, rdraw8, min(dsum$live), max(dsum$live), min(dsum$dom), max(dsum$dom), min(dsum$soil), max(dsum$soil), min(dsum$total), max(dsum$total), tot * 1e3)
  if (!is.na(nfd8)) say("Non-forest draws in the run: iterations 1 to %d start their %d grassland, shrubland and emergent wetland cells from the pools of draws 1 to %d%s: mean %.1f to %.1f Mg C/ha across draws (the Build's own %.1f); all carbon %.2f to %.2f Tg C (the Build's own %.2f)",
      nfd8, sum(nfc8), nfd8, if (is.null(dl0)) "" else sprintf(", and %d disturbed forest cells from their shrub live carbon", length(dl0$ix)), min(dsum$nf), max(dsum$nf), if (any(nfc8)) mean(rowSums(out[nfc8, , drop = FALSE])) else NA_real_,
      min(dsum$total), max(dsum$total), tot * 1e3) }
# ST-Sim carries the last iteration's maps forward (it does not fall back to the rows with no iteration: a run of three iterations on
# two draws started its third from draw 2), so the iteration past the last draw names the Build's own maps, as its rates do in stage 3
if (!is.na(nit8)) it_rows8 <- rbind(it_rows8, data.table(Iteration = nit8 + 1L, StockTypeId = st$StockTypeId, RasterFileName = files))
write_stsim(rbind(data.table(StockTypeId = st$StockTypeId, RasterFileName = files), it_rows8, fill = TRUE), "InitialStockSpatial")
put_multipliers_save()
keep_ic_properties(scn, ic, 8)
write_ds(summ[, .(StateClassId, Cells, PostFire, Live, Dom, Soil, TotalTg, Source)], "OutputInitialStockSummary")
if (length(np_rows)) { np <- rbindlist(np_rows)[, .(Multiplier, StratumId, StateClassId, Cells, WithData, Mean, P10, Median, P90, AtCap, Source)]
  tryCatch(write_ds(np, "OutputNonForestProductivity"), error = function(e) say("Non-Forest Productivity table not written (%s): reopen the library in SyncroSim Studio so it adds the table", conditionMessage(e))) }
# Carbon capacity: its maps and tables (a library made before them has no such sheets until it is opened in SyncroSim Studio)
if (!is.null(stock_out)) tryCatch({ write_ds(stock_out$table, "OutputForestStocking"); write_ds(stock_out$maps, "OutputForestStockingMap") }, error = function(e) say("Forest Stocking tables not written (%s): reopen the library in SyncroSim Studio so it adds them", conditionMessage(e)))
if (!is.null(cap_out)) tryCatch({ write_ds(cap_out$maps, "OutputCarbonCapacityMap"); write_ds(cap_out$type, "OutputCarbonCapacityType"); write_ds(cap_out$summary, "OutputCarbonCapacity") },
  error = function(e) say("Carbon capacity tables not written (%s): reopen the library in SyncroSim Studio so it adds the tables", conditionMessage(e)))
# Stock type maps of every iteration, every year, in a run on this result (src/iteration-stock-maps.R): the package defaults have
# them on; this is for a Build on a Stock-Flow Definitions scenario made before they did. The flow filter is saved with the other two
# (a scenario's own output sheets stand in for the dependency's).
source(pkg_file("src", "iteration-stock-maps.R"))
iso <- iteration_stock_output(datasheet(scn, "stsim_OutputOptionsStockFlow", optional = TRUE, lookupsAsFactors = FALSE), datasheet(scn, "stsim_OutputFilterStocks", optional = TRUE, lookupsAsFactors = FALSE))
if (iso$changed) { iff <- as.data.frame(datasheet(scn, "stsim_OutputFilterFlows", optional = TRUE, lookupsAsFactors = FALSE)); iff <- iff[, setdiff(names(iff), c("OutputFilterFlowsId", "ScenarioId")), drop = FALSE]
  saveDatasheet(scn, iso$filter, "stsim_OutputFilterStocks"); if (nrow(iff)) saveDatasheet(scn, iff, "stsim_OutputFilterFlows"); saveDatasheet(scn, iso$options, "stsim_OutputOptionsStockFlow")
  say("Stock-Flow Output: switched on the maps of every iteration, every year, for %d stock types (the Stock-Flow Definitions this Build depends on had them off); a run on this result keeps them", sum(iso$filter$Spatial))
} else if (nrow(iso$options)) say("Stock-Flow Output: the stock maps of every iteration are on (%d stock groups, every %s year(s)); a run on this result keeps them", sum(iteration_stock_yes(iso$filter$Spatial)), format(iso$options$SpatialOutputSTTimesteps[1])) else
  say("Stock-Flow Output: no options in this scenario (stage 0 not run and no Stock-Flow Definitions dependency), so the stock maps of every iteration are not switched on")
progressBar()
finish_checks()
stage_done()
progressBar(type = "end")
