# =============================================================================
# 10-transition-suitability.R - stage 10: where projected transitions go (Projection Setup)
# =============================================================================
# Stage 9 sets how much of each transition happens per unit and year; until now its Target groups were placed at random among the
# allowed cells. Projection Allocation (an empty sheet uses defaults/projection/allocation.csv) gives each group a method:
#   Fitted  a logistic GAM on the annual NLCD record (user decisions 2026-10-22, tested on P26 in dev/urban): an event is a pixel
#           whose class the year before is one of the surface's Source Classes (blank = not developed, water or ice) and that changes
#           to one of its Event Classes (NLCD codes, or LANDFIRE:<disturbance type> for selection harvest); controls are eligible
#           pixels that stay within the Source Classes. Pixels on the GAP status the Target group excludes (Projection Transitions) and
#           pixels inside a fire perimeter of the last Burn Window years are left out (post-fire relabelling); every event and a
#           weighted sample of unchanged pixels per year, fitted on the Suitability Fitting Region (blank = the study area) at the
#           Fitting Resolution (30 m = native NLCD; coarser is faster), with the covariates switched on in Suitability Covariates.
#           Tested out of sample (fit before the last Test Years, map from that year, scored on the change since), then refitted
#           on all years and predicted from the historical end year over the study area. A map that does no better than random in
#           that test (AUC 0.5 or below) is not used: the surface places at random among the allowed cells, as None does
#   Rules   the old LUCAS rules: a weight per WUI class (SILVIS 2020) and per GAP status (Rule Weights; defaults from the CONUS 1km
#           build), multiplied
#   None    stage 9's map (random among allowed cells)
# Each surface is averaged onto the model grid, scaled to 0-1 and multiplied by the group's stage 9 map (its excluded GAP status),
# and replaces that map from the historical end + 1. Adjacency (ST-Sim, updated in the run): the share of developed land around a
# cell (state attribute Developed, written here) scales its multiplier - for Fitted surfaces by the fitted developed-share curve
# (that covariate is then held at a typical value in the static surface, so it is not counted twice), for Rules by the old
# threshold (none below 12% developed, full above 88%); a surface of agriculture events uses the agriculture share (attribute
# Agriculture) the same way.
# Covariates per surface (Suitability Covariates, Surface blank = every surface; empty sheet = defaults/projection/covariates.csv).
# Patch sizes (user decision 2026-10-22, Suitability Options): the events of each year are joined into patches (8-neighbour pixels of
# the fitting grid), and each Target group gets their sizes in model cells as an ST-Sim Transition Size Distribution (relative amount =
# number of patches per size class), so a 30-150 m model places patches rather than scattered cells; skipped when nearly all
# patches are one model cell.
# Run in a Projection Setup scenario after stage 9 (tools/new-projection-setup.R); projections depend on its result.
# =============================================================================
source(file.path(rsyncrosim::ssimEnvironment()$PackageDirectory, "src", "shared.R"))
source(pkg_file("src", "strata.R"))
suppressPackageStartupMessages({ library(terra); library(sf); library(mgcv); library(parallel) })
STAGE <- "10 Transition Suitability"
progressBar(type = "begin", totalSteps = 8)
nz <- function(v, d) if (is.null(v) || !length(v) || is.na(v[1])) d else v[1]

opt <- read_ds("BuildOptions"); pend <- projection_end()
nl <- read_ds("OutputNlcdAnnual"); if (!nrow(nl)) fail("no annual NLCD table: run stage 5 first")
y0 <- min(nl$Year); y1 <- max(nl$Year)
sched <- read_ds("OutputProjectionSchedule"); if (!nrow(sched)) fail("no projection schedule: run stage 9 first")
al <- read_ds("ProjectionAllocation")
if (!nrow(al)) { al <- read_default("projection", "allocation.csv"); al_src <- "defaults/projection/allocation.csv" } else al_src <- "the Projection Allocation sheet"
al[, Method := sub(" .*", "", Method)]; al[, Adjacency := toupper(as.character(Adjacency)) %in% c("YES", "TRUE", "-1", "1")]
al <- al[Method %in% c("Fitted", "Rules", "Adjacency")]
if (!nrow(al)) { say("Projection Allocation: every group None - stage 9's maps stay"); progressBar(type = "end"); finish_checks(); quit(save = "no") }
so <- read_ds("SuitabilityOptions")
res_f <- nz(so$FitResolution, 30L); if (res_f %% 30 != 0) fail("Suitability Options: the fitting resolution must be a multiple of 30 m (NLCD)")
burn_w <- nz(so$BurnWindow, 3L); nctrl <- nz(so$ControlsPerYear, 25000L); test_y <- nz(so$TestYears, 11L); adj_up <- nz(so$AdjacencyUpdate, 5L)
say("Projection Allocation (%s): %s", al_src, paste(al[, sprintf("%s -> %s %s", TransitionGroupId, Method, Surface)], collapse = "; "))

ic <- as.data.table(datasheet(scn, "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE))
P <- rast(ic$StratumFileName[1]); land <- !is.na(values(P, mat = FALSE)); res_m <- res(P)[1]
home_coverage(P)   # Data Sources read from the home folder must hold the study area (shared.R)
adj_r <- nz(so$AdjacencyRadius, 3 * res_m)
sm <- as.data.table(datasheet(scn, "stsim_TransitionSpatialMultiplier", optional = TRUE, lookupsAsFactors = FALSE)); if (!"Iteration" %in% names(sm)) sm[, Iteration := NA_integer_]
pt <- read_ds("ProjectionTransition"); if (!nrow(pt)) pt <- read_default("projection", "transitions.csv")
pt[, Method := sub(" .*", "", Method)]
# a Target group's surface, or one of its members' (a type group of the named group Urbanization: the spatial allocation decides the type)
ttg <- stsim_list("TransitionTypeGroup")
grp_types <- function(g) if (endsWith(g, " [Type]")) substr(g, 1, nchar(g) - 7) else ttg[TransitionGroupId == g, TransitionTypeId]
t_types <- unlist(lapply(pt[Method == "Target", TransitionGroupId], grp_types))
notT <- al$TransitionGroupId[!vapply(al$TransitionGroupId, function(g) { ty <- grp_types(g); length(ty) > 0 && all(ty %in% t_types) }, TRUE)]
if (length(notT)) { say("Not Target groups in Projection Transitions (allocation applies to Target groups only): %s - skipped", paste(notT, collapse = "; ")); al <- al[!TransitionGroupId %in% notT] }
# each allocated group's Target group (itself, or the named group it belongs to): its excluded GAP status and its size distribution
tg <- pt[Method == "Target"]
al[, Target := vapply(TransitionGroupId, function(g) { ty <- grp_types(g); tg$TransitionGroupId[vapply(tg$TransitionGroupId, function(t) all(ty %in% grp_types(t)), TRUE)][1] }, "")]
codes_of <- function(s) if (is.null(s) || is.na(s) || !nzchar(s)) integer() else as.integer(strsplit(s, "[|,; ]+")[[1]])
al[, ExGap := vapply(Target, function(t) paste(codes_of(tg[TransitionGroupId == t, ExcludeGap][1]), collapse = "|"), "")]
if (!"SourceClasses" %in% names(al)) al[, SourceClasses := NA_character_]
NOT_SOURCE <- c(21:24, 11, 12)   # blank Source Classes: every class but developed, water and ice
NLCD_CODES <- c(11L, 12L, 21:24, 31L, 41:43, 52L, 71L, 81L, 82L, 90L, 95L)
MIN_FIT_EVENTS <- 30L   # fewer events in the fitting region: no covariate fit, adjacency only (to-do 60)
src <- read_data_sources(c("NlcdFolder", "FirePerimeterHistoryFile", "RoadsFile", "ElevationFile", "WuiFolder"))

# ---- covariates, per surface ---------------------------------------------------------------------------------------------------
BUILTIN <- c(`Distance to developed land` = "s(lDistDev, k = 8)", `Developed share within 1 km` = "s(DevShare, k = 6)", `Housing density (census decade)` = "s(lHU, k = 6)",
             `Distance to roads` = "s(lDistRoad, k = 6)", Slope = "s(Slope, k = 6)", Elevation = "s(Elev, k = 6)", `Land cover` = "LC", `GAP status` = "GAP", County = "s(County, bs = \"re\")",
             `Distance to agriculture` = "s(lDistAg, k = 6)", `Agriculture share within 1 km` = "s(AgShare, k = 6)", `Crop productivity (NCCPI)` = "s(Nccpi, k = 6)", `Forest owner type` = "Owner",
             `Forest potential (BpS)` = "s(BpsForest, k = 6)", `Distance to forest` = "s(lDistFor, k = 6)", `Forest share within 1 km` = "s(ForShare, k = 6)")   # (the last three: to-do 57, Reforestation)
cv <- read_ds("SuitabilityCovariate"); cv_src <- "the Suitability Covariates sheet"
if (!nrow(cv)) { cv <- read_default("projection", "covariates.csv"); cv_src <- "defaults/projection/covariates.csv" }
for (k in c("Surface", "Name", "File")) if (!k %in% names(cv)) cv[, (k) := NA_character_]
cv[, Include := toupper(as.character(Include)) %in% c("YES", "TRUE", "-1", "1")]; cv[is.na(Surface), Surface := ""]
# a surface's covariates: the rows for every surface, with its own rows added (a built-in on both: its own row decides)
cov_for <- function(s) { o <- cv[Surface == s]; b <- cv[Surface == "" & !(Covariate != "Custom raster" & Covariate %in% o$Covariate)]; rbind(b, o)[Include == TRUE] }
fitted_s <- unique(al[Method == "Fitted", Surface])
need <- unique(unlist(lapply(fitted_s, function(s) cov_for(s)$Covariate)))
custom <- unique(cv[Include == TRUE & Covariate == "Custom raster", .(Name, File)])
lf_types <- unique(sub("^LANDFIRE:\\s*", "", grep("^LANDFIRE:", al[Method == "Fitted", EventClasses], value = TRUE)))
lc_kinds <- unique(sub("^LCMS:\\s*", "", grep("^LCMS:", al[Method == "Fitted", EventClasses], value = TRUE)))
if (any(!lc_kinds %in% c("standrep", "partial"))) fail("Projection Allocation: LCMS events are LCMS:standrep or LCMS:partial")
ag_ev <- function(e) { k <- suppressWarnings(codes_of(e)); length(k) > 0 && all(k %in% 81:82) }
need_ag <- any(c("Distance to agriculture", "Agriculture share within 1 km") %in% need) || any(al[Method == "Fitted" & Adjacency == TRUE, vapply(EventClasses, ag_ev, TRUE)])
need_for <- any(c("Distance to forest", "Forest share within 1 km") %in% need); need_bps <- "Forest potential (BpS)" %in% need
rf_ev <- function(e) identical(trimws(as.character(e)), "Reforestation")   # Event Classes "Reforestation": the stage 5 rule per pixel (below)
need_rf <- any(vapply(al[Method == "Fitted", EventClasses], rf_ev, TRUE))
rows <- sources_from_sheet(as.data.table(datasheet(prj, ds("StratumSource"), optional = TRUE, lookupsAsFactors = FALSE)))
by_num <- setNames(rows, vapply(rows, function(s) as.character(s$Number), ""))
ul <- stsim_list("SecondaryStratum"); ul[, Id := as.integer(Id)]
progressBar()

# ---- the fitting region and the study area as polygons --------------------------------------------------------------------
units_poly <- function(names) { uid <- ul$Id[match(names, ul$Name)]; if (anyNA(uid)) fail("units not in the unit list: %s", paste(names[is.na(uid)], collapse = ", "))
  parts <- split(unit_native(uid), unit_source(uid))
  do.call(rbind, lapply(names(parts), function(k) { s <- by_num[[k]]; p <- strata_polygons(s, env$PackageDirectory); p <- p[p$StratumId %in% parts[[k]], ]; st_sf(geometry = st_union(st_geometry(p))) })) }
sa <- read_ds("StudyArea"); sr <- read_ds("SuitabilityRegion")
if (!"Surface" %in% names(sr)) sr[, Surface := NA_character_]; sr[is.na(Surface), Surface := ""]
study <- if (!is.null(bd <- study_boundary())) bd$poly else if (nrow(sa)) st_union(units_poly(as.character(sa$UnitId))) else st_as_sfc(st_bbox(ext(P), crs = st_crs(crs(P))))
# each surface's fitting region (user decision 2026-10-23: agriculture fits where there is agriculture): its own rows, else the rows
# for every surface, else the study area. The fitting grid covers all of them and the study area.
reg_units <- function(s) { u <- sr[Surface == s, UnitId]; if (!length(u)) u <- sr[Surface == "", UnitId]; sort(as.character(u)) }
reg_sets <- unique(lapply(unique(al$Surface), reg_units)); reg_key <- function(u) if (!length(u)) "study" else substr(gsub("[^A-Za-z0-9]+", "", paste(u, collapse = "")), 1, 60)
reg_poly <- lapply(reg_sets, function(u) if (length(u)) st_union(units_poly(u)) else study); names(reg_poly) <- vapply(reg_sets, reg_key, "")
region <- st_union(do.call(c, unname(reg_poly)))
for (s in unique(al$Surface)) { u <- reg_units(s); say("Fitting region of %s: %s", s, if (length(u)) paste(u, collapse = ", ") else "the study area") }
say("Study area: %s", if (nrow(sa)) paste(sa$UnitId, collapse = ", ") else "all")

# ---- the fitting grid (NLCD 30 m lattice, aggregated to the fitting resolution) and its layer cache ---------------------------
nl_file <- function(y) nlcd_file(src$NlcdFolder, y)
ref <- rast(nl_file(y1)); both <- st_transform(st_union(c(st_transform(region, crs(ref)), st_transform(study, crs(ref)))), crs(ref))
E30 <- align(ext(vect(both)) + 2000, ref, snap = "out"); fact <- res_f / 30
home_coverage(vect(E30, crs = crs(ref)), c("NlcdFolder", "FirePerimeterHistoryFile", "RoadsFile", "ElevationFile", "WuiFolder", "NccpiFile", "ForestOwnerFile"), "the fitting region")
G <- if (fact > 1) aggregate(rast(crop(ref, E30)), fact) else rast(crop(ref, E30))
key <- sprintf("r%d_%d_%d_%d_%d_%d-%d", res_f, round(xmin(G)), round(ymin(G)), ncol(G), nrow(G), y0, y1)
CA <- file.path(paste0(main_library(), ".data"), "lucasCore-suitability", key); dir.create(CA, recursive = TRUE, showWarnings = FALSE)
cf <- function(k) file.path(CA, paste0(k, ".tif"))
# masks: "region" = every surface's region together (a grid template too), "study", and one per region set (rewritten each run:
# the same grid can come with other units)
writeRaster(rasterize(vect(st_transform(region, crs(G))), G, 1), cf("region"), datatype = "INT1U", gdal = "COMPRESS=DEFLATE", overwrite = TRUE)
if (!file.exists(cf("study"))) writeRaster(rasterize(vect(st_transform(study, crs(G))), G, 1), cf("study"), datatype = "INT1U", gdal = "COMPRESS=DEFLATE")
for (k in names(reg_poly)) writeRaster(rasterize(vect(st_transform(reg_poly[[k]], crs(G))), G, 1), cf(paste0("region_", k)), datatype = "INT1U", gdal = "COMPRESS=DEFLATE", overwrite = TRUE)
reg_file <- function(s) cf(paste0("region_", reg_key(reg_units(s))))
say("Fitting grid: %d x %d cells of %d m (cache %s)", ncol(G), nrow(G), res_f, key)
DEV <- 21:24; YRS <- y0:y1; EPOCHS <- unique(c(seq(y0, y1, 5), y1)); nl_c <- function(y) cf(sprintf("nlcd_%d", y))
todo <- YRS[!file.exists(vapply(YRS, nl_c, ""))]
if (length(todo)) { cl <- makeCluster(min(20, length(todo))); on.exit(stopCluster(cl), add = TRUE)
  a <- list(nf = vapply(todo, nl_file, ""), out = vapply(todo, nl_c, ""), E = as.vector(E30), fact = fact, clear = clear_syncrosim_proj)
  parLapply(cl, seq_along(todo), function(i, a) { library(terra); a$clear(); terraOptions(progress = 0, memfrac = 0.04)
    r <- crop(rast(a$nf[i]), ext(a$E)); levels(r) <- NULL; if (a$fact > 1) r <- aggregate(r, a$fact, "modal")
    writeRaster(r, a$out[i], datatype = "INT1U", gdal = "COMPRESS=DEFLATE", overwrite = TRUE); NULL }, a = a); stopCluster(cl); on.exit() }
win <- 2 * round(500 / res_f) + 1
ep_c <- function(e, k) cf(sprintf("%s_%d", k, e))
todo <- EPOCHS[!file.exists(vapply(EPOCHS, ep_c, "", k = "devshare"))]
if (length(todo)) { cl <- makeCluster(length(todo)); a <- list(inp = vapply(todo, nl_c, ""), dd = vapply(todo, ep_c, "", k = "distdev"), ds = vapply(todo, ep_c, "", k = "devshare"), win = win, clear = clear_syncrosim_proj)
  parLapply(cl, seq_along(todo), function(i, a) { library(terra); a$clear(); terraOptions(progress = 0, memfrac = 0.06)
    d <- rast(a$inp[i]) %in% 21:24
    writeRaster(distance(ifel(d, 1, NA)), a$dd[i], datatype = "FLT4S", gdal = "COMPRESS=DEFLATE", overwrite = TRUE)
    writeRaster(focal(d, w = a$win, fun = "mean", na.rm = TRUE), a$ds[i], datatype = "FLT4S", gdal = "COMPRESS=DEFLATE", overwrite = TRUE); NULL }, a = a); stopCluster(cl) }
epoch_of <- function(y) max(EPOCHS[EPOCHS <= y])
progressBar()

# static layers: roads, elevation and slope, GAP status, county, housing density by census decade, fire perimeters by year
G30 <- function(f, fun) { r <- crop(rast(f), E30, snap = "out"); levels(r) <- NULL; if (fact > 1) r <- aggregate(r, fact, fun, na.rm = TRUE); resample(r, G, method = "near") }
if (!file.exists(cf("distroad"))) { r <- G30(src$RoadsFile, "max"); writeRaster(distance(ifel(!is.na(r) & r > 0, 1, NA)), cf("distroad"), datatype = "FLT4S", gdal = "COMPRESS=DEFLATE") }
if (!file.exists(cf("slope"))) { d <- G30(src$ElevationFile, "mean"); writeRaster(d, cf("elev"), datatype = "FLT4S", gdal = "COMPRESS=DEFLATE"); writeRaster(terrain(d, "slope"), cf("slope"), datatype = "FLT4S", gdal = "COMPRESS=DEFLATE") }
Gm <- init(G, 1)
if (!file.exists(cf("gap"))) { g <- strata_raster(rows[["GAP Status"]], env$PackageDirectory, G, Gm); writeRaster(g, cf("gap"), datatype = "INT1U", gdal = "COMPRESS=DEFLATE") }
if (!file.exists(cf("county"))) { cp <- strata_polygons(rows[["Counties"]], env$PackageDirectory, bbox = st_bbox(st_transform(both, 5070)))   # no fill: a 30 m modal fill over 29 km is too slow
  writeRaster(rasterize(vect(st_transform(cp, crs(G))), G, "StratumId"), cf("county"), datatype = "INT4S", gdal = "COMPRESS=DEFLATE") }
DECS <- c(1990, 2000, 2010, 2020); decade_of <- function(y) max(DECS[DECS <= max(y, 1990)]); hu_c <- function(d) cf(sprintf("hu_%d", d))
if (!file.exists(hu_c(2020))) {
  stp <- strata_polygons(rows[["States"]], env$PackageDirectory, bbox = st_bbox(st_transform(both, 5070)))
  ab <- state.abb[match(sub("^State: ", "", ul$Name[match(unit_id(rows[["States"]]$Number, stp$StratumId), ul$Id)]), state.name)]
  gdb <- file.path(src$WuiFolder, sprintf("%s_wui_block_1990_2020_change_v4.gdb", ab)); gdb <- gdb[file.exists(gdb)]
  if (!length(gdb)) fail("no SILVIS WUI blocks for the area in %s (states %s)", src$WuiFolder, paste(ab, collapse = ", "))
  b <- do.call(rbind, lapply(gdb, function(f) read_sf(f)[, c(sprintf("HUDEN%d", DECS), "WUICLASS2020")])); b <- st_transform(b, crs(G))
  b <- b[lengths(st_intersects(b, st_transform(both, crs(G)))) > 0, ]
  for (d in DECS) writeRaster(rasterize(vect(b), G, sprintf("HUDEN%d", d)), hu_c(d), datatype = "FLT4S", gdal = "COMPRESS=DEFLATE", overwrite = TRUE)
  saveRDS(st_drop_geometry(b)[, "WUICLASS2020", drop = FALSE], file.path(CA, "wui_classes.rds")); write_sf(b[, "WUICLASS2020"], file.path(CA, "wui.gpkg")) }
bf <- function(y) cf(sprintf("burn_%d", y))
if (!file.exists(bf(y1))) { fp <- read_fire_perimeters(src$FirePerimeterHistoryFile, y0 - burn_w, y1)
  fp <- st_make_valid(st_transform(fp, crs(G))); fp <- fp[lengths(st_intersects(fp, st_as_sfc(st_bbox(ext(G), crs = st_crs(crs(G)))))) > 0, ]
  for (y in (y0 - burn_w):y1) { s <- fp[fp$yr == y, ]; r <- if (nrow(s)) !is.na(rasterize(vect(s), G, field = 1)) else init(G, 0)
    writeRaster(r, bf(y), datatype = "INT1U", gdal = "COMPRESS=DEFLATE", overwrite = TRUE) } }
# agriculture distance and share by epoch (agriculture covariates, or adjacency on an agriculture surface)
if (need_ag) { todo <- EPOCHS[!file.exists(vapply(EPOCHS, ep_c, "", k = "agshare"))]
  if (length(todo)) { cl <- makeCluster(length(todo)); a <- list(inp = vapply(todo, nl_c, ""), dd = vapply(todo, ep_c, "", k = "distag"), ds = vapply(todo, ep_c, "", k = "agshare"), win = win, clear = clear_syncrosim_proj)
    parLapply(cl, seq_along(todo), function(i, a) { library(terra); a$clear(); terraOptions(progress = 0, memfrac = 0.06)
      d <- rast(a$inp[i]) %in% c(81, 82)
      writeRaster(distance(ifel(d, 1, NA)), a$dd[i], datatype = "FLT4S", gdal = "COMPRESS=DEFLATE", overwrite = TRUE)
      writeRaster(focal(d, w = a$win, fun = "mean", na.rm = TRUE), a$ds[i], datatype = "FLT4S", gdal = "COMPRESS=DEFLATE", overwrite = TRUE); NULL }, a = a); stopCluster(cl) } }
# crop productivity: Data Source NccpiFile, or fetched for the fitting grid from Planetary Computer (src/nccpi.R); no soil data = 0
if ("Crop productivity (NCCPI)" %in% need && !file.exists(cf("nccpi"))) {
  nf <- read_data_sources("NccpiFile", optional = TRUE)$NccpiFile   # blank, and nothing in the home folder: fetched below
  r30 <- rast(E30, res = 30, crs = crs(ref))
  if (is.null(nf) || is.na(nf) || !nzchar(nf)) { source(pkg_file("src", "nccpi.R")); nf <- file.path(CA, "nccpi_30m.tif")
    if (!file.exists(nf)) { say("NCCPI: fetching gNATSGO nccpi3all for the fitting grid from Planetary Computer"); fetch_nccpi(r30, nf) } }
  if (!file.exists(nf)) fail("Data Sources: NccpiFile not found (%s)", nf)
  n <- crop(rast(nf), E30, snap = "out"); if (!compareGeom(n, r30, stopOnError = FALSE)) n <- resample(n, r30, method = "bilinear")
  if (fact > 1) n <- aggregate(n, fact, "mean", na.rm = TRUE)
  n <- resample(n, G, method = "near"); cov_n <- global((!is.na(n)) & (!is.na(rast(cf("region")))), "sum")[[1]] / max(1, global(!is.na(rast(cf("region"))), "sum")[[1]])
  if (cov_n < 0.5) fail("NCCPI covers %.0f%% of the fitting region (%s): fetch it for the region (tools/fetch-nccpi.R) or clear Data Source NccpiFile", 100 * cov_n, nf)
  writeRaster(ifel(is.na(n), 0, n), cf("nccpi"), datatype = "FLT4S", gdal = "COMPRESS=DEFLATE"); say("NCCPI: %.0f%% of the fitting region has soil data (the rest = 0)", 100 * cov_n) }
# forest owner type (USFS forest ownership circa 2017; not forest = 0)
OWNERS <- c(`0` = "Not forest", `1` = "Family", `2` = "Corporate", `3` = "TIMO/REIT", `4` = "Other private", `5` = "Federal", `6` = "State", `7` = "Local", `8` = "Tribal")
if ("Forest owner type" %in% need && !file.exists(cf("owner"))) { of <- read_data_sources("ForestOwnerFile")$ForestOwnerFile
  o <- rast(of); bx <- project(as.polygons(E30, crs = crs(ref)), crs(o)); o <- crop(o, bx, snap = "out"); levels(o) <- NULL
  o <- project(o, rast(E30, res = 30, crs = crs(ref)), method = "near"); if (fact > 1) o <- aggregate(o, fact, "modal", na.rm = TRUE)
  o <- resample(o, G, method = "near"); writeRaster(ifel(is.na(o), 0, o), cf("owner"), datatype = "INT1U", gdal = "COMPRESS=DEFLATE") }
# LANDFIRE disturbance events by year (selection harvest: LANDFIRE:Thinning), as the share of each fitting cell's pixels (an event when >= half)
lf_c <- function(t, y) cf(sprintf("lf_%s_%d", gsub("[^A-Za-z0-9]+", "", t), y))
for (t in lf_types) { todo <- YRS[-1][!file.exists(vapply(YRS[-1], lf_c, "", t = t))]
  if (!length(todo)) next
  src$LandfireDisturbanceFolder <- read_data_sources("LandfireDisturbanceFolder")$LandfireDisturbanceFolder
  files <- lapply(todo, function(y) { d <- file.path(src$LandfireDisturbanceFolder, sprintf("US_DIST%d", y)); tif <- Sys.glob(file.path(d, "*", "Tif", "*.tif")); csv <- Sys.glob(file.path(d, "*", "CSV_Data", "*.csv"))
    if (!length(tif) || !length(csv)) return(NULL); at <- fread(csv[1]); setnames(at, toupper(names(at))); list(tif = tif[1], codes = as.integer(at[DIST_TYPE %in% strsplit(t, "|", fixed = TRUE)[[1]], VALUE])) })
  miss <- todo[vapply(files, is.null, TRUE)]; if (length(miss)) say("LANDFIRE disturbance missing for %s: no %s events in those years", paste(range(miss), collapse = "-"), t)
  cl <- makeCluster(min(10, length(todo))); a <- list(f = files, out = vapply(todo, lf_c, "", t = t), E = as.vector(E30), fact = fact, G = cf("region"), clear = clear_syncrosim_proj)
  parLapply(cl, seq_along(todo), function(i, a) { library(terra); a$clear(); terraOptions(progress = 0, memfrac = 0.04); g <- rast(a$G)
    if (is.null(a$f[[i]])) { writeRaster(init(g, 0), a$out[i], datatype = "INT1U", gdal = "COMPRESS=DEFLATE", overwrite = TRUE); return(NULL) }
    r <- rast(a$f[[i]]$tif); r <- crop(r, project(as.polygons(ext(a$E), crs = crs(g)), crs(r)), snap = "out"); levels(r) <- NULL
    e <- r %in% a$f[[i]]$codes; e <- project(e, rast(ext(a$E), res = 30, crs = crs(g)), method = "near"); if (a$fact > 1) e <- aggregate(e, a$fact, "mean", na.rm = TRUE)
    writeRaster(resample(e, g, method = "near") >= 0.5, a$out[i], datatype = "INT1U", gdal = "COMPRESS=DEFLATE", overwrite = TRUE); NULL }, a = a); stopCluster(cl) }
# LCMS Tree Removal (class 9) by year on the fitting grid (an event when >= half the cell's pixels); stand-replacing or partial is
# decided per surface from the NLCD of the following years, as in stage 6
lc_c <- function(y) cf(sprintf("lcms9_%d", y))
if (length(lc_kinds)) { todo <- YRS[-1][!file.exists(vapply(YRS[-1], lc_c, ""))]
  if (length(todo)) { lcd <- read_data_sources("LcmsFolder")$LcmsFolder
    files <- vapply(todo, function(y) { f <- Sys.glob(file.path(lcd, y, sprintf("*Change_%d.tif", y))); if (length(f)) f[1] else NA_character_ }, "")
    if (anyNA(files)) say("LCMS missing for %s: no harvest events in those years", paste(todo[is.na(files)], collapse = ", "))
    cl <- makeCluster(min(10, length(todo))); a <- list(f = files, out = vapply(todo, lc_c, ""), E = as.vector(E30), fact = fact, G = cf("region"), clear = clear_syncrosim_proj)
    parLapply(cl, seq_along(todo), function(i, a) { library(terra); a$clear(); terraOptions(progress = 0, memfrac = 0.04); g <- rast(a$G)
      if (is.na(a$f[i])) { writeRaster(init(g, 0), a$out[i], datatype = "INT1U", gdal = "COMPRESS=DEFLATE", overwrite = TRUE); return(NULL) }
      r <- rast(a$f[i]); r <- crop(r, project(as.polygons(ext(a$E), crs = crs(g)), crs(r)), snap = "out"); levels(r) <- NULL
      e <- r == 9; e <- project(e, rast(ext(a$E), res = 30, crs = crs(g)), method = "near"); if (a$fact > 1) e <- aggregate(e, a$fact, "mean", na.rm = TRUE)
      writeRaster(resample(e, g, method = "near") >= 0.5, a$out[i], datatype = "INT1U", gdal = "COMPRESS=DEFLATE", overwrite = TRUE); NULL }, a = a); stopCluster(cl) } }
# ---- reforestation layers (to-do 57 step 8) ---------------------------------------------------------------------------------------
# forest distance and share by epoch (NLCD 41-43), as the agriculture ones
if (need_for) { todo <- EPOCHS[!file.exists(vapply(EPOCHS, ep_c, "", k = "forshare"))]
  if (length(todo)) { cl <- makeCluster(length(todo)); a <- list(inp = vapply(todo, nl_c, ""), dd = vapply(todo, ep_c, "", k = "distfor"), ds = vapply(todo, ep_c, "", k = "forshare"), win = win, clear = clear_syncrosim_proj)
    parLapply(cl, seq_along(todo), function(i, a) { library(terra); a$clear(); terraOptions(progress = 0, memfrac = 0.06)
      d <- rast(a$inp[i]) %in% 41:43
      writeRaster(distance(ifel(d, 1, NA)), a$dd[i], datatype = "FLT4S", gdal = "COMPRESS=DEFLATE", overwrite = TRUE)
      writeRaster(focal(d, w = a$win, fun = "mean", na.rm = TRUE), a$ds[i], datatype = "FLT4S", gdal = "COMPRESS=DEFLATE", overwrite = TRUE); NULL }, a = a); stopCluster(cl) } }
# BpS potential on the fitting grid (src/reforestation.R; Reforestation Options for riparian and savanna): the forest share of each
# fitting cell's 30 m pixels (covariate Forest potential (BpS)) and the most common potential (1 forest, 2 non-forest, 3 other)
if (need_bps || need_rf) { source(pkg_file("src", "reforestation.R")); ro10 <- reforest_options(read_ds("ReforestationOptions"))
  if (!file.exists(cf("bpsforest")) || !file.exists(cf("bpspot"))) { bfile <- read_data_sources("BpsFile")$BpsFile
    lk <- bps_lookup(); b <- crop(rast(bfile), project(as.polygons(E30, crs = crs(ref)), crs(rast(bfile))), snap = "out"); levels(b) <- NULL
    b <- classify(b, cbind(lk$VALUE, match(bps_potential(lk$VALUE, lk, ro10$riparian_as), c("forest", "non-forest", "other"))), others = 3L)
    b <- project(b, rast(E30, res = 30, crs = crs(ref)), method = "near")
    bfr <- if (fact > 1) aggregate(b == 1, fact, "mean", na.rm = TRUE) else (b == 1); bpo <- if (fact > 1) aggregate(b, fact, "modal", na.rm = TRUE) else b
    writeRaster(resample(bfr, G, method = "near"), cf("bpsforest"), datatype = "FLT4S", gdal = "COMPRESS=DEFLATE", overwrite = TRUE)
    writeRaster(resample(bpo, G, method = "near"), cf("bpspot"), datatype = "INT1U", gdal = "COMPRESS=DEFLATE", overwrite = TRUE) } }
# Event Classes "Reforestation": the year each fitting cell reforests by stage 5's rule (src/reforestation.R reforest_pick): not forest
# at the start, first forest (41-43) two years running from the second year on, forest in 2/3 of the years after, and on BpS non-forest
# or at or after its ecodivision's cutoff on BpS forest. The event is that first forest year; earlier regrowth (before the cutoff, as
# after a clearcut or fire) is neither event nor control once the cell is forest
rfy_c <- cf(sprintf("refoyear_c%s", if (need_rf && !is.na(ro10$cutoff)) as.integer(ro10$cutoff) else "fit"))
if (need_rf && !file.exists(rfy_c)) {
  ep <- read_sf(read_data_sources("EcodivisionFile")$EcodivisionFile); stl10 <- stsim_list("Stratum")
  eco_r <- rasterize(vect(st_transform(ep, crs(G))), G, field = "StrtmId"); en10 <- stl10$Name[match(values(eco_r, mat = FALSE), as.integer(stl10$Id))]
  cut <- reforest_cutoff(en10, override = ro10$cutoff); pot <- c("forest", "non-forest", "other")[values(rast(cf("bpspot")), mat = FALSE)]; pot[is.na(pot)] <- "other"
  NL <- rast(vapply(YRS, nl_c, "")); m <- values(NL); keep <- which(!is.na(m[, 1]) & !(m[, 1] %in% 41:43) & rowSums(m >= 41 & m <= 43, na.rm = TRUE) > 0)
  out <- rep(NA_integer_, nrow(m))
  if (length(keep)) { pk <- reforest_pick(m[keep, , drop = FALSE], YRS, pot[keep], cut[keep]); hit <- keep[pk$reforest]; out[hit] <- as.integer(y0 + pk$first[pk$reforest]) }
  writeRaster(setValues(rast(G), out), rfy_c, datatype = "INT2U", gdal = "COMPRESS=DEFLATE", overwrite = TRUE)
  say("Reforestation events: %d fitting cells reforest by the stage 5 rule (cutoff %s), %d-%d", sum(!is.na(out)), if (is.na(ro10$cutoff)) "fitted by ecodivision" else ro10$cutoff, min(c(out, NA), na.rm = TRUE), max(c(out, NA), na.rm = TRUE)) }
for (i in seq_len(nrow(custom))) { k <- make.names(custom$Name[i]); if (is.na(custom$File[i]) || !file.exists(custom$File[i])) fail("Suitability Covariates: custom raster %s not found (%s)", custom$Name[i], custom$File[i])
  f <- cf(paste0("custom_", k)); if (!file.exists(f)) writeRaster(resample(rast(custom$File[i]), G, method = "bilinear"), f, overwrite = TRUE) }
say("Fitting layers ready: annual NLCD %d-%d, developed%s distance and share (epochs %s), roads, terrain, GAP, county, housing density 1990-2020, fire perimeters%s%s%s%s",
    y0, y1, if (need_ag) " and agriculture" else "", paste(EPOCHS, collapse = ", "), if (file.exists(cf("nccpi"))) ", NCCPI" else "",
    if (file.exists(cf("owner"))) ", forest owner" else "", if (length(lf_types)) paste0(", LANDFIRE ", paste(lf_types, collapse = ", ")) else "", if (length(lc_kinds)) ", LCMS Tree Removal" else "")
say("Covariates (%s): %s", cv_src, paste(vapply(fitted_s, function(s) sprintf("%s = %s", s, paste(cov_for(s)[, ifelse(Covariate == "Custom raster", Name, Covariate)], collapse = ", ")), ""), collapse = "; "))
progressBar()
lc_group <- function(n) data.table::fcase(n %in% 41:43, "Forest", n == 52, "Shrub", n == 71, "Grass", n %in% 81:82, "Agriculture", n %in% c(90, 95), "Wetland", n == 31, "Barren", default = NA_character_)

# the covariate table of a set of cells for conditions in year y (cells of G)
layer_paths <- function(y) c(DistDev = ep_c(epoch_of(y), "distdev"), DevShare = ep_c(epoch_of(y), "devshare"), HU = hu_c(decade_of(y)), DistRoad = cf("distroad"),
  Slope = cf("slope"), Elev = cf("elev"), GAP = cf("gap"), County = cf("county"),
  if (need_ag) c(DistAg = ep_c(epoch_of(y), "distag"), AgShare = ep_c(epoch_of(y), "agshare")),
  if (file.exists(cf("nccpi"))) c(Nccpi = cf("nccpi")), if (file.exists(cf("owner"))) c(Owner = cf("owner")),
  if (need_for) c(DistFor = ep_c(epoch_of(y), "distfor"), ForShare = ep_c(epoch_of(y), "forshare")), if (need_bps) c(BpsForest = cf("bpsforest")),
  setNames(vapply(make.names(custom$Name), function(k) cf(paste0("custom_", k)), ""), make.names(custom$Name)))
covs <- function(d) { d[, `:=`(lDistDev = log1p(DistDev), lDistRoad = log1p(DistRoad), lHU = log1p(HU))]; if ("DistAg" %in% names(d)) d[, lDistAg := log1p(DistAg)]
  if ("DistFor" %in% names(d)) d[, lDistFor := log1p(DistFor)]
  if ("Owner" %in% names(d)) d[, Owner := OWNERS[as.character(Owner)]]; d }
# a surface's model terms
terms_for <- function(s) { on <- cov_for(s); cu <- on[Covariate == "Custom raster"]
  c(unname(BUILTIN[intersect(on$Covariate, names(BUILTIN))]), if (nrow(cu)) sprintf("s(%s, k = 6)", make.names(cu$Name))) }
# patches: the sizes (in fitting cells) of 8-connected groups of event cells, by label propagation (cells = indices of a grid nc wide)
patch_sizes <- function(ev, nc) { if (!length(ev)) return(integer()); ev <- sort(ev); col <- (ev - 1) %% nc
  a <- integer(); b <- integer()
  for (o in list(c(1, 1), c(nc - 1, -1), c(nc, 0), c(nc + 1, 1))) { j <- ev + o[1]; ok <- if (o[2] == 1) col < nc - 1 else if (o[2] == -1) col > 0 else rep(TRUE, length(ev))
    m <- match(j[ok], ev); k <- which(ok)[!is.na(m)]; a <- c(a, k); b <- c(b, m[!is.na(m)]) }
  lab <- seq_along(ev)
  repeat { old <- lab; x <- data.table(k = c(a, b), v = c(lab[b], lab[a]))[, .(v = min(v)), by = k]; lab[x$k] <- pmin(lab[x$k], x$v); lab <- lab[lab]; if (identical(lab, old)) break }
  as.integer(table(lab)) }

# ---- per surface: sample, fit, test, predict -----------------------------------------------------------------------------------
cl <- makeCluster(10); on.exit(stopCluster(cl), add = TRUE)
clusterExport(cl, c("lc_group"), envir = environment()); invisible(clusterEvalQ(cl, { library(terra); library(data.table) }))
out_sum <- list(); out_curve <- list(); out_map <- list(); adj_set <- list(); adj_mult <- list(); surf_file <- list(); patches <- list()
std_m <- values(rast(cf("study")), mat = FALSE); gapv <- values(rast(cf("gap")), mat = FALSE)
flick_n <- nz(so$FlickerYears, 5L)
to_model <- function(r) { a <- project(r, P, method = "average"); mask(a, P) }
for (sname in unique(al$Surface)) {
  gs <- al[Surface == sname]; meth <- gs$Method[1]; adj <- any(gs$Adjacency)
  if (uniqueN(gs$Method) > 1) fail("Projection Allocation: surface %s has groups with different methods", sname)
  # who is eligible (Source Classes, the Target group's excluded GAP status) and what an event is (Event Classes)
  sc <- codes_of(gs$SourceClasses[1]); exg <- codes_of(gs$ExGap[1]); inS <- function(x) if (length(sc)) x %in% sc else !(x %in% NOT_SOURCE)
  lft <- if (grepl("^LANDFIRE:", gs$EventClasses[1])) sub("^LANDFIRE:\\s*", "", gs$EventClasses[1]) else NA_character_
  lck <- if (grepl("^LCMS:", gs$EventClasses[1])) sub("^LCMS:\\s*", "", gs$EventClasses[1]) else NA_character_
  rft <- rf_ev(gs$EventClasses[1])
  to <- if (is.na(lft) && is.na(lck) && !rft) suppressWarnings(codes_of(gs$EventClasses[1])) else if (rft) 41:43 else integer()
  if (meth == "Fitted" && is.na(lft) && is.na(lck) && (!length(to) || anyNA(to))) fail("Projection Allocation: surface %s needs Event Classes (NLCD codes, LANDFIRE:<type> or LCMS:standrep|partial)", sname)
  # adjacency in the run: developed share for developed events, agriculture share for agriculture events
  # (Method Adjacency: the share of the class the cell becomes - pasture for cropland to pasture, cropland for the reverse)
  attr_k <- if (meth == "Adjacency") c(`81` = "Pasture", `82` = "Cropland")[as.character(to[1])] else if (length(to) && all(to %in% DEV)) "Developed" else if (length(to) && all(to %in% 81:82)) "Agriculture" else NA_character_
  if (meth == "Adjacency" && (!length(sc) || length(to) != 1 || is.na(attr_k))) fail("Projection Allocation: an Adjacency surface (%s) needs Source Classes and one Event Class, 81 or 82", sname)
  if (meth == "Adjacency") adj <- TRUE
  if (adj && is.na(attr_k)) { say("%s: adjacency applies to developed or agriculture events only - off", sname); adj <- FALSE }
  share_k <- c(Developed = "DevShare", Agriculture = "AgShare")[attr_k]
  # NLCD agriculture flicker (pasture <-> grass or wetland: 45% of P26's ag expansion pixels were agriculture within 5 years): an
  # expansion event on a pixel that was in the event classes in the last N years, or a contraction event whose pixel is back in its
  # source classes within N years, is no event (and no control)
  fk <- if (length(to) && all(to %in% 81:82)) "return" else if (length(sc) && all(sc %in% 81:82)) "bounce" else NA_character_
  if (!is.na(fk) && flick_n > 0) say("%s: agriculture flicker filter - %s within %d years dropped", sname, if (fk == "return") "re-expansion onto recent agriculture" else "contraction that reverts", flick_n)
  if (meth == "Adjacency") {
    # Adjacency only (Ag Change, user decision 2026-11-05): every allowed cell weighs 1, and ST-Sim's adjacency multiplier, read from the
    # model grid's annual maps, does the placing (src/adjacency-curve.R); no covariates, no fitting region
    source(pkg_file("src", "adjacency-curve.R"))
    wm <- focalMat(rast(P), adj_r, "circle"); wm[wm > 0] <- 1
    cnt <- list(); ps <- list(); fl <- function(y) rast(nl$FileName[nl$Year == y])
    for (y in (y0 + 1):y1) { x <- adjacency_counts(fl(y - 1), fl(y), sc, to, to, wm); cnt[[length(cnt) + 1]] <- x$counts
      ps[[length(ps) + 1]] <- data.table(Year = y, Cells = patch_sizes(x$events, ncol(P)) * (res_m / res_f)^2) }
    acv <- adjacency_curve(rbindlist(cnt)); patches[[sname]] <- rbindlist(ps)
    nev <- sum(acv$Events); say("%s: %d events (%.1f km2), %d-%d; rate per 1,000 cells a year by %s share within %g m: %s", sname, nev, nev * res_m^2 / 1e6, y0 + 1, y1,
      tolower(attr_k), adj_r, paste(sprintf("%.1f", 1000 * acv$Rate[c(1, 2, 3, 6, 11)]), c("(0)", "(0.1)", "(0.2)", "(0.5)", "(1)"), collapse = ", "))
    if (nev < 10) say("%s: only %d events: the curve is uncertain", sname, nev)
    surf <- mask(init(rast(P), 1), P)
    for (g in gs$TransitionGroupId) { adj_set[[g]] <- data.table(TransitionGroupId = g, StateAttributeTypeId = attr_k, NeighborhoodRadius = adj_r, UpdateFrequency = adj_up)
      adj_mult[[g]] <- data.table(TransitionGroupId = g, AttributeValue = acv$AttributeValue, Amount = acv$Amount) }
    out_sum[[length(out_sum) + 1]] <- data.table(Surface = sname, Item = c("Events (km2)", "Rate at no neighbours (per 1,000 cells a year)", "Highest rate (per 1,000 cells a year)"),
      Value = c(nev * res_m^2 / 1e6, 1000 * acv$Rate[1], 1000 * max(acv$Rate)), Note = sprintf("%s share within %g m, model grid, %d-%d", attr_k, adj_r, y0 + 1, y1))
    out_curve[[length(out_curve) + 1]] <- data.table(Surface = sname, Covariate = paste(attr_k, "share"), X = acv$AttributeValue, Effect = log(pmax(acv$Amount, 1e-6)))
  } else if (meth == "Fitted") {
    terms <- terms_for(sname); if (!length(terms)) fail("Suitability Covariates: no covariate is switched on for surface %s", sname)
    a <- list(nl = setNames(vapply(YRS, nl_c, ""), YRS), lp = lapply(setNames(YRS[-1], YRS[-1]), function(y) layer_paths(y - 1)), bf = setNames(vapply((y0 - burn_w):y1, bf, ""), (y0 - burn_w):y1),
              lf = if (!is.na(lft)) setNames(vapply(YRS[-1], lf_c, "", t = lft), YRS[-1]) else NULL, reg = reg_file(sname), gap = cf("gap"), sc = sc, nots = NOT_SOURCE, exg = exg,
              lc = if (!is.na(lck)) setNames(vapply(YRS[-1], lc_c, ""), YRS[-1]) else NULL, kind = lck, y0 = y0, y1 = y1, fk = if (flick_n > 0) fk else NA_character_, fn = flick_n,
              to = to, nctrl = nctrl, bw = burn_w, nc = ncol(G), patch = patch_sizes, clear = clear_syncrosim_proj, rfy = if (rft) rfy_c else NULL)
    res_y <- parLapply(cl, YRS[-1], function(y, a) { a$clear(); terraOptions(progress = 0, memfrac = 0.04)
      v <- function(f) values(rast(f), mat = FALSE); inS <- function(x) if (length(a$sc)) x %in% a$sc else !(x %in% a$nots)
      p <- v(a$nl[[as.character(y - 1)]]); q <- v(a$nl[[as.character(y)]]); g <- v(a$gap); rg <- v(a$reg)
      burn <- Reduce(`|`, lapply((y - a$bw):y, function(k) { b <- v(a$bf[[as.character(k)]]); !is.na(b) & b > 0 }))
      el <- which(!is.na(rg) & !is.na(p) & inS(p) & !(g %in% a$exg) & !burn)
      # LCMS: Tree Removal, stand-replacing when NLCD shows shrub or grass that year or within two; no tree removal is a control
      tr <- if (!is.null(a$lc)) { e <- v(a$lc[[as.character(y)]])[el]; !is.na(e) & e > 0 } else rep(FALSE, length(el))
      isev <- if (!is.null(a$rfy)) { e <- v(a$rfy)[el]; !is.na(e) & e == y   # Reforestation: the stage 5 rule's year
      } else if (!is.null(a$lf)) { e <- v(a$lf[[as.character(y)]])[el]; !is.na(e) & e > 0
      } else if (!is.null(a$lc)) { sr <- Reduce(`|`, lapply(y:min(y + 2, a$y1), function(k) v(a$nl[[as.character(k)]])[el] %in% c(52, 71)))
        if (a$kind == "standrep") tr & sr else tr & !sr
      } else q[el] %in% a$to
      ks <- if (is.na(a$fk)) integer() else if (a$fk == "return") max(a$y0, y - 1 - a$fn):(y - 2) else if (y < a$y1) (y + 1):min(y + a$fn, a$y1) else integer()
      ks <- ks[ks >= a$y0 & ks <= a$y1 & (a$fk != "return" | ks <= y - 2)]
      fl <- if (length(ks)) Reduce(`|`, lapply(ks, function(k) v(a$nl[[as.character(k)]])[el] %in% (if (a$fk == "return") a$to else a$sc))) else rep(FALSE, length(el))
      ev <- el[isev & !fl]; ne <- el[!isev & !tr & inS(q[el])]   # controls: eligible cells that stayed within the source classes
      set.seed(y); ctrl <- if (length(ne)) sample(ne, min(a$nctrl, length(ne))) else integer(); cells <- c(ev, ctrl)
      d <- data.table(Year = y, Event = rep(c(1L, 0L), c(length(ev), length(ctrl))), W = rep(c(1, length(ne) / max(1, length(ctrl))), c(length(ev), length(ctrl))), LC = lc_group(p[cells]))
      for (k in names(a$lp[[as.character(y)]])) d[[k]] <- v(a$lp[[as.character(y)]][[k]])[cells]
      list(d = d, ps = data.table(Year = y, Cells = a$patch(ev, a$nc))) }, a = a)
    smp <- rbindlist(lapply(res_y, `[[`, "d")); patches[[sname]] <- rbindlist(lapply(res_y, `[[`, "ps"))
    smp <- covs(smp[!is.na(LC) & !is.na(County) & !is.na(Slope)]); smp[, `:=`(LC = factor(LC), GAP = factor(GAP), County = factor(County))]
    if ("Owner" %in% names(smp)) smp[, Owner := factor(Owner)]
    nev <- smp[Event == 1, .N]; say("%s: %d events (%.1f km2 of %d m cells) and %d controls, %d-%d", sname, nev, nev * res_f^2 / 1e6, res_f, smp[Event == 0, .N], y0 + 1, y1)
    if (nev < MIN_FIT_EVENTS) {
      # to-do 60 (user 2026-11-13: "If too few transitions occur during historical, the covariate approach should be dropped and use
      # only adjacency"): a study area with few events of a kind (a park with almost no urbanization) no longer stops the setup.
      # No covariates: every allowed cell weighs 1, and for developed or agriculture events ST-Sim's adjacency multiplier, read
      # from the model grid's annual maps as Method Adjacency does (src/adjacency-curve.R), places the change near existing change
      fb <- if (is.na(attr_k)) "no adjacency for these events, so every allowed cell weighs 1 (random within the strata)" else sprintf("adjacency only (%s share within %g m)", tolower(attr_k), adj_r)
      say("%s: %d events in the fitting region, under %d to fit covariates: covariates dropped, %s", sname, nev, MIN_FIT_EVENTS, fb)
      surf <- mask(init(rast(P), 1), P)
      if (!is.na(attr_k)) {
        source(pkg_file("src", "adjacency-curve.R"))
        wm <- focalMat(rast(P), adj_r, "circle"); wm[wm > 0] <- 1; fl <- function(y) rast(nl$FileName[nl$Year == y])
        src_c <- if (length(sc)) sc else setdiff(NLCD_CODES, NOT_SOURCE); shc <- if (attr_k == "Developed") DEV else c(81L, 82L)
        acv <- adjacency_curve(rbindlist(lapply((y0 + 1):y1, function(y) adjacency_counts(fl(y - 1), fl(y), src_c, to, shc, wm)$counts)))
        nadj <- sum(acv$Events)
        if (nadj > 0) {
          for (g in gs$TransitionGroupId) { adj_set[[g]] <- data.table(TransitionGroupId = g, StateAttributeTypeId = attr_k, NeighborhoodRadius = adj_r, UpdateFrequency = adj_up)
            adj_mult[[g]] <- data.table(TransitionGroupId = g, AttributeValue = acv$AttributeValue, Amount = acv$Amount) }
          out_curve[[length(out_curve) + 1]] <- data.table(Surface = sname, Covariate = paste(attr_k, "share"), X = acv$AttributeValue, Effect = log(pmax(acv$Amount, 1e-6)))
          say("%s: adjacency curve from %d events on the model grid, rate per 1,000 cells a year by %s share: %s", sname, nadj, tolower(attr_k),
              paste(sprintf("%.1f", 1000 * acv$Rate[c(1, 2, 3, 6, 11)]), c("(0)", "(0.1)", "(0.2)", "(0.5)", "(1)"), collapse = ", "))
        } else say("%s: no events on the model grid either: no adjacency curve, every allowed cell weighs 1", sname) }
      out_sum[[length(out_sum) + 1]] <- data.table(Surface = sname, Item = "Covariates dropped: too few events to fit", Value = nev,
        Note = sprintf("events in the fitting region, %d-%d (at least %d needed); %s", y0 + 1, y1, MIN_FIT_EVENTS, fb))
    } else {
    tm <- terms; if (nlevels(smp$GAP) < 2) tm <- setdiff(tm, "GAP"); if (nlevels(smp$County) < 2) tm <- tm[!grepl("County", tm)]; if (nlevels(smp$LC) < 2) tm <- setdiff(tm, "LC")
    if ("Owner" %in% tm && nlevels(smp$Owner) < 2) tm <- setdiff(tm, "Owner")
    form <- as.formula(paste("Event ~", paste(tm, collapse = " + ")))
    # a smooth's basis cannot be larger than its covariate's distinct values in the sample (mgcv stops: "fewer unique covariate
    # combinations than specified maximum degrees of freedom"; Lassen 150 m, Reforestation): k shrinks to the distinct values - 1,
    # and a covariate with fewer than 4 distinct values leaves the model
    fit_terms <- function(d, tm) { out <- character(); for (t in tm) { m <- regmatches(t, regexec("^s\\(([A-Za-z0-9_]+), k = ([0-9]+)\\)$", t))[[1]]
        if (!length(m)) { out <- c(out, t); next }
        u <- uniqueN(d[[m[2]]][!is.na(d[[m[2]]])]); if (u < 4) { say("%s: %s dropped (%d distinct values in the sample)", sname, m[2], u); next }
        out <- c(out, if (u - 1 < as.integer(m[3])) sprintf("s(%s, k = %d)", m[2], u - 1L) else t) }
      out }
    tm <- fit_terms(smp, tm); form <- as.formula(paste("Event ~", paste(tm, collapse = " + ")))
    fitm <- function(d) { tt <- fit_terms(d, tm); f <- if (identical(tt, tm)) form else as.formula(paste("Event ~", paste(tt, collapse = " + ")))
      bam(f, family = binomial, data = d, weights = W / mean(W), discrete = TRUE, nthreads = min(32, detectCores() - 4)) }
    lev <- list(LC = levels(smp$LC), GAP = levels(smp$GAP), County = levels(smp$County), Owner = if ("Owner" %in% names(smp)) levels(smp$Owner))
    # predict over chosen cells of G from year y conditions; hold the share that adjacency carries in the run at a typical value
    share_t <- if (adj) sprintf("s(%s, k = 6)", share_k) else NA_character_
    hold <- if (adj && any(startsWith(tm, sprintf("s(%s,", share_k)))) median(smp[Event == 0][[share_k]], na.rm = TRUE) else NA_real_
    pred_g <- function(m, y, cells) { lp <- layer_paths(y); n <- values(rast(nl_c(y)), mat = FALSE)[cells]; p <- rep(0, length(cells))
      ok <- !is.na(n) & inS(n) & !(gapv[cells] %in% exg)
      d <- data.table(LC = lc_group(n)); for (k in names(lp)) d[[k]] <- values(rast(lp[[k]]), mat = FALSE)[cells]
      ok <- ok & !is.na(d$LC) & !is.na(d$Slope) & (as.character(d$County) %in% lev$County | !any(grepl("County", tm)))
      d <- covs(d[ok]); if (!is.na(hold)) d[[share_k]] <- hold
      d[, `:=`(LC = factor(LC, lev$LC), GAP = factor(GAP, lev$GAP), County = factor(County, lev$County))]
      if ("Owner" %in% names(d)) d[, Owner := factor(Owner, lev$Owner)]
      if (nrow(d)) p[ok] <- predict(m, d, type = "response", block.size = 5e5); p[is.na(p)] <- 0; p }
    rnd <- FALSE   # TRUE: the fitted map did no better than random out of sample, so the surface places at random (below)
    if (test_y > 0 && y1 - test_y > y0 + 5) { ty <- y1 - test_y
      m1 <- fitm(smp[Year <= ty]); cells <- which(!is.na(values(rast(reg_file(sname)), mat = FALSE)))
      pr <- pred_g(m1, ty, cells); a0 <- values(rast(nl_c(ty)), mat = FALSE)[cells]
      hit <- if (!is.na(lft)) Reduce(`|`, lapply((ty + 1):y1, function(k) { e <- values(rast(lf_c(lft, k)), mat = FALSE)[cells]; !is.na(e) & e > 0 }))
        else if (!is.na(lck)) Reduce(`|`, lapply((ty + 1):y1, function(k) { e <- values(rast(lc_c(k)), mat = FALSE)[cells]; t <- !is.na(e) & e > 0
          sr <- Reduce(`|`, lapply(k:min(k + 2, y1), function(j) values(rast(nl_c(j)), mat = FALSE)[cells] %in% c(52, 71))); if (lck == "standrep") t & sr else t & !sr }))
        else values(rast(nl_c(y1)), mat = FALSE)[cells] %in% to
      burn <- Reduce(`|`, lapply((ty - burn_w):y1, function(k) { b <- values(rast(bf(k)), mat = FALSE)[cells]; !is.na(b) & b > 0 }))
      el <- !is.na(a0) & inS(a0) & !(gapv[cells] %in% exg) & !burn
      v <- data.table(p = pr[el], n = hit[el])[order(-p)][, `:=`(land = seq_len(.N) / .N, got = cumsum(n) / max(1, sum(n)))]
      top <- vapply(c(0.01, 0.10), function(q) v[which(land >= q)[1], got], 0)
      r <- frank(v$p); n1 <- as.numeric(sum(v$n)); n0 <- as.numeric(sum(!v$n)); aucv <- (sum(r[v$n]) - n1 * (n1 + 1) / 2) / (n1 * n0)
      say("%s, out of sample (fit %d-%d, map from %d, %.1f km2 of change %d-%d): AUC %.3f; the top 1%% / 10%% of eligible land held %.0f%% / %.0f%% of it",
          sname, y0 + 1, ty, ty, n1 * res_f^2 / 1e6, ty + 1, y1, aucv, 100 * top[1], 100 * top[2])
      out_sum[[length(out_sum) + 1]] <- data.table(Surface = sname, Item = c("Test AUC", "Test share of change in the top 1% of land", "Test share of change in the top 10% of land", "Test change (km2)"),
        Value = c(aucv, top, n1 * res_f^2 / 1e6), Note = sprintf("fit %d-%d, map from %d, scored on %d-%d; random placement: 0.5, 0.01, 0.10", y0 + 1, ty, ty, ty + 1, y1))
      # a map no better than random (AUC 0.5 or below, or no change in the test years to score it on) does not stop the setup
      # (user 2026-12-03, Alligator River selection harvest, AUC 0.478): the surface falls back to random placement among the allowed
      # cells - no covariates, no adjacency; the stage 9 map (excluded GAP status) and the patch sizes still apply
      rnd <- !(is.finite(aucv) && aucv > 0.5)
      check(STAGE, sprintf("%s: placed by the fitted map only where it beats random placement out of sample", sname), TRUE,
            sprintf("AUC %.3f: %s", aucv, if (rnd) "no better than random, so placed at random" else "the fitted map is used"))
      if (rnd) { say("%s: the out-of-sample map does no better than random placement (AUC %.3f): covariates dropped, every allowed cell weighs 1 (random within the strata, no adjacency)", sname, aucv)
        out_sum[[length(out_sum) + 1]] <- data.table(Surface = sname, Item = "Covariates dropped: no better than random out of sample", Value = aucv,
          Note = sprintf("test AUC %.3f (random placement: 0.5); every allowed cell weighs 1, no adjacency", aucv)) } }
    if (rnd) surf <- mask(init(rast(P), 1), P) else {
    m <- fitm(smp); sm_m <- summary(m)
    out_sum[[length(out_sum) + 1]] <- data.table(Surface = sname, Item = c("Events (km2)", "Controls", "Deviance explained"), Value = c(nev * res_f^2 / 1e6, smp[Event == 0, .N], sm_m$dev.expl),
      Note = c(sprintf("%d m cells, %d-%d, fitting region", res_f, y0 + 1, y1), "weighted to the unchanged land of each year", paste(tm, collapse = " + ")))
    # response curves (others at typical unchanged-land values)
    CONT <- c("lDistDev", "DevShare", "lHU", "lDistRoad", "Slope", "Elev", "lDistAg", "AgShare", "Nccpi", "BpsForest", "lDistFor", "ForShare", make.names(custom$Name))
    base <- smp[Event == 0][1][rep(1, 60)]; vs <- intersect(CONT, all.vars(form))
    for (k in vs) {
      xs <- seq(quantile(smp[[k]], 0.01, na.rm = TRUE), quantile(smp[[k]], 0.99, na.rm = TRUE), length.out = 60); nd <- copy(base)
      for (j in vs) nd[[j]] <- median(smp[Event == 0][[j]], na.rm = TRUE)
      nd[[k]] <- xs; ef <- predict(m, nd, type = "link", exclude = grep("County", tm, value = TRUE))
      out_curve[[length(out_curve) + 1]] <- data.table(Surface = sname, Covariate = k, X = if (grepl("^l", k)) expm1(xs) else xs, Effect = ef - max(ef)) }
    # the surface from the historical end year over the study area, on the model grid
    cells <- which(!is.na(std_m)); pv <- rep(NA_real_, ncell(G)); pv[cells] <- pred_g(m, y1, cells)
    surf <- to_model(setValues(rast(G), pv))
    # adjacency: the fitted share curve, scaled to 1 at its highest
    if (adj && any(startsWith(tm, sprintf("s(%s,", share_k)))) { xs <- seq(0, 1, 0.05); nd <- smp[Event == 0][1][rep(1, length(xs))]
      for (j in setdiff(vs, share_k)) nd[[j]] <- median(smp[Event == 0][[j]], na.rm = TRUE)
      nd[[share_k]] <- xs; ef <- predict(m, nd, type = "link", exclude = grep("County", tm, value = TRUE)); amt <- exp(ef - max(ef))
      for (g in gs[Adjacency == TRUE, TransitionGroupId]) { adj_set[[g]] <- data.table(TransitionGroupId = g, StateAttributeTypeId = attr_k, NeighborhoodRadius = adj_r, UpdateFrequency = adj_up)
        adj_mult[[g]] <- data.table(TransitionGroupId = g, AttributeValue = xs, Amount = round(amt, 5)) } }
    }   # (the fitted map is used)
    }   # (enough events to fit)
  } else {
    # Rules: WUI class weight x GAP status weight on the model grid
    rw <- read_ds("RuleWeight"); if (!nrow(rw)) rw <- read_default("projection", "rule-weights.csv"); rw <- rw[Surface == sname]
    if (!nrow(rw)) say("Rule Weights: none for surface %s - every allowed cell weighs 1", sname)
    rw[, Weight := as.numeric(Weight)]; ws <- rw[grepl("^WUI", Layer)]; wg <- rw[grepl("^GAP", Layer)]
    surf <- mask(init(rast(P), 1), P)
    if (nrow(ws)) { wb <- read_sf(file.path(CA, "wui.gpkg")); wb$w <- ws$Weight[match(wb$WUICLASS2020, ws$Class)]; wb$w[is.na(wb$w)] <- 1
      surf <- surf * cover(rasterize(vect(st_transform(wb, crs(P))), P, "w"), init(rast(P), 1)) }
    if (nrow(wg)) { gm <- strata_raster(rows[["GAP Status"]], env$PackageDirectory, rast(P), P); w <- wg$Weight[match(values(gm, mat = FALSE), as.integer(wg$Class))]; w[is.na(w)] <- 1
      surf <- surf * setValues(rast(P), w) }
    surf <- mask(surf, P)
    out_sum[[length(out_sum) + 1]] <- data.table(Surface = sname, Item = "Rule weights", Value = nrow(rw), Note = paste(unique(rw$Layer), collapse = " x "))
    if (adj) for (g in gs[Adjacency == TRUE, TransitionGroupId]) { adj_set[[g]] <- data.table(TransitionGroupId = g, StateAttributeTypeId = attr_k, NeighborhoodRadius = adj_r, UpdateFrequency = adj_up)
      adj_mult[[g]] <- data.table(TransitionGroupId = g, AttributeValue = c(0, 0.12, 0.88), Amount = c(0, 0, 1)) }
  }
  q <- global(surf, fun = function(x) quantile(x[x > 0], 0.995, na.rm = TRUE))[[1]]
  surf <- clamp(surf / max(q, 1e-12), 0, 1)
  surf_file[[sname]] <- write_raster(surf, sprintf("Suitability-%s.tif", gsub("[^A-Za-z0-9]+", "-", sname)), "FLT4S")
  out_map[[sname]] <- data.table(Surface = sname, FileName = surf_file[[sname]])
  out_sum[[length(out_sum) + 1]] <- data.table(Surface = sname, Item = "Land with a multiplier above 0 (share of model cells)", Value = global(surf > 0, "mean", na.rm = TRUE)[[1]], Note = meth)
  progressBar()
}

# ---- multipliers: the surface times each group's stage 9 map, from the historical end + 1 --------------------------------------
new_rows <- list()
for (i in seq_len(nrow(al))) { g <- al$TransitionGroupId[i]
  old <- sm[TransitionGroupId == g & Timestep == y1 + 1 & is.na(Iteration), MultiplierFileName]
  if (length(old) && grepl("^Suitability-", basename(old[1]))) fail("%s already has a stage 10 surface: base the Projection Setup on the Build result, not on another Projection Setup", g)
  s <- rast(surf_file[[al$Surface[i]]]); if (length(old) && !is.na(old[1])) s <- s * rast(old[1])
  f <- write_raster(s, sprintf("Suitability-%s.tif", gsub("[^A-Za-z0-9]+", "-", sub(" [Type]", "", g, fixed = TRUE))), "FLT4S")
  new_rows[[g]] <- data.table(Iteration = NA_integer_, Timestep = y1 + 1L, TransitionGroupId = g, MultiplierFileName = f) }
sm_out <- rbind(sm[!(TransitionGroupId %in% al$TransitionGroupId & Timestep == y1 + 1 & is.na(Iteration)), .(Iteration, Timestep, TransitionGroupId, MultiplierFileName)], rbindlist(new_rows))
write_stsim(sm_out, "TransitionSpatialMultiplier")
# post-disturbance return (to-do 57): a disturbed forest cell returns sooner with more live forest around it (its seed source); the
# share of every forest type counts (P26: own type adds nothing, dev/fire/p26-seed-source.R). One adjacency calculation, every adj_up years
pda <- read_default("projection", "post-disturbance-adjacency.csv")
for (g in intersect(unique(pda$TransitionGroupId), unique(sm$TransitionGroupId))) { x <- pda[TransitionGroupId == g]
  adj_set[[g]] <- data.table(TransitionGroupId = g, StateAttributeTypeId = x$StateAttributeTypeId[1], NeighborhoodRadius = adj_r, UpdateFrequency = adj_up)
  adj_mult[[g]] <- data.table(TransitionGroupId = g, AttributeValue = as.numeric(x$AttributeValue), Amount = as.numeric(x$Amount)) }
# replanting priority (to-do 58, Management Actions: Far from live forest): the inverse of natural return's seed-source curve, so the
# cells least likely to come back on their own are planted first (weight = the lowest return multiplier / the cell's, 1 where no live
# forest is near). ST-Sim spreads a target over cells by their weights
source(pkg_file("src", "management.R"))
mrows <- management_rows(read_ds("ManagementAction"), y1, projection_end(), say, fail)
if (!is.null(mrows) && any(mrows$Priority == "Far from live forest")) {
  fr <- pda[TransitionGroupId == "Post-disturbance: Forest Return [Type]"]
  if (!nrow(fr)) fail("Management Actions: priority Far from live forest needs the forest return seed-source curve (defaults/projection/post-disturbance-adjacency.csv)")
  am <- as.numeric(fr$Amount); g <- MG_REPLANT_GROUP
  adj_set[[g]] <- data.table(TransitionGroupId = g, StateAttributeTypeId = fr$StateAttributeTypeId[1], NeighborhoodRadius = adj_r, UpdateFrequency = adj_up)
  adj_mult[[g]] <- data.table(TransitionGroupId = g, AttributeValue = as.numeric(fr$AttributeValue), Amount = round(min(am) / am, 5))
  say("Management Actions: replanting far from live forest first (weight %.2f with no live forest within %g m, %.2f surrounded)", 1, adj_r, min(am) / max(am)) }
if (length(adj_set)) {
  # the state attributes adjacency reads: 1 on developed (NLCD 21-24) or agriculture (81, 82) classes, or on forest type groups (Live Forest)
  scl <- stsim_list("StateClass"); used <- unique(rbindlist(adj_set)$StateAttributeTypeId); ATTR <- list(Developed = DEV, Agriculture = c(81L, 82L), Pasture = 81L, Cropland = 82L, `Live Forest` = 100:999)
  sav <- as.data.table(datasheet(scn, "stsim_StateAttributeValue", optional = TRUE, lookupsAsFactors = FALSE))
  if (nrow(sav)) sav <- sav[!StateAttributeTypeId %in% names(ATTR)]
  dv <- rbindlist(lapply(used, function(k) data.table(StateClassId = scl$Name, StateAttributeTypeId = k, Value = as.numeric(as.integer(scl$Id) %in% ATTR[[k]]))))
  sv <- rbind(sav, dv, fill = TRUE); write_stsim(sv[, setdiff(names(sv), c("StateAttributeValueId", "ScenarioId")), with = FALSE], "StateAttributeValue")
  # (rows this stage does not make are kept: stage 9 writes the drought and insect mortality group's own, src/mortality.R)
  keep10 <- function(name, mine) { x <- as.data.table(datasheet(scn, paste0("stsim_", name), optional = TRUE, lookupsAsFactors = FALSE))
    if (nrow(x)) x[!TransitionGroupId %in% mine, setdiff(names(x), c(paste0(name, "Id"), "ScenarioId")), with = FALSE] else NULL }
  mine10 <- unique(rbindlist(adj_set)$TransitionGroupId)
  write_stsim(rbind(keep10("TransitionAdjacencySetting", mine10), rbindlist(adj_set), fill = TRUE), "TransitionAdjacencySetting")
  write_stsim(rbind(keep10("TransitionAdjacencyMultiplier", mine10), rbindlist(adj_mult), fill = TRUE), "TransitionAdjacencyMultiplier")
  say("Adjacency: %s; share within %g m, updated every %d years", paste(rbindlist(adj_set)[, sprintf("%s (%s)", TransitionGroupId, StateAttributeTypeId)], collapse = ", "), adj_r, adj_up) }

# ---- patch sizes: each Target group's historical event sizes as an ST-Sim size distribution ------------------------------------
# A patch's area in model cells (at least 1); size classes of 1, 2, 3, 5, 10, 20, 50, ... cells up to the largest patch; relative
# amount = the number of patches in the class (ST-Sim samples event sizes from it until they sum to the target). The classes are
# always written to Historical Patch Sizes; the ST-Sim size distribution follows the group's Size Distribution setting (user
# decision 2026-10-23): Auto = only when at least 5% of patches span several model cells (a 1 km model gains nothing from it and
# event-based simulation costs time), On = always, Off = never; Suitability Options Patch Sizes off = none at all.
psz <- nz(so$PatchSizes, TRUE); psz <- isTRUE(as.logical(psz)) || identical(psz, -1L) || identical(psz, 1L)
if (!"SizeDistribution" %in% names(al)) al[, SizeDistribution := NA_character_]
al[, SizeMode := { m <- sub(" .*", "", as.character(SizeDistribution)); m[is.na(m) | !nzchar(m)] <- "Auto"; m }]
# a Target group's setting from its rows: Off wins, then On, else Auto
size_mode <- function(t) { m <- al[Target == t, SizeMode]; if ("Off" %in% m) "Off" else if ("On" %in% m) "On" else "Auto" }
ps_rows <- list()
if (length(patches)) {
  term <- as.data.table(datasheet(prj, "stsim_Terminology", optional = TRUE, lookupsAsFactors = FALSE))
  au <- if (nrow(term) && !is.na(term$AmountUnits[1])) tolower(term$AmountUnits[1]) else "hectares"
  per_ha <- c(acres = 2.4710538, hectares = 1, `square kilometers` = 0.01, `square meters` = 1e4, `square miles` = 0.003861022)[[au]]
  cell_ha <- res_m^2 / 1e4; fit_ha <- res_f^2 / 1e4
  breaks <- c(1, 2, 3, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000)
  sd_rows <- list()
  for (t in unique(al[Surface %in% names(patches), Target])) {
    p <- rbindlist(patches[unique(al[Target == t & Surface %in% names(patches), Surface])])
    if (!nrow(p)) next
    n <- pmax(1, round(p$Cells * fit_ha / cell_ha)); top <- breaks[min(which(breaks >= max(n)))]; br <- breaks[breaks <= top]
    cnt <- as.numeric(table(factor(findInterval(n, c(0, br), left.open = TRUE), levels = seq_along(br))))
    one <- mean(n == 1)
    out_sum[[length(out_sum) + 1]] <- data.table(Surface = t, Item = c("Historical patches", "Patches of one model cell (share)", "Largest patch (model cells)", "Median patch (ha)"),
      Value = c(length(n), one, max(n), median(p$Cells) * fit_ha), Note = sprintf("%d m model cells; 8-connected event pixels of %d m, one year", res_m, res_f))
    mode <- size_mode(t); write <- psz && (mode == "On" || (mode == "Auto" && one < 0.95))
    ps_rows[[t]] <- data.table(TransitionGroup = t, MaximumCells = as.integer(br), MaximumArea = br * cell_ha * per_ha, Patches = as.integer(cnt), Share = cnt / sum(cnt), Written = write)
    if (!write) { say("%s: no size distribution (%s; %.0f%% of %d historical patches are one model cell)", t,
                      if (!psz) "Patch Sizes off" else if (mode == "Off") "Size Distribution Off" else "Auto", 100 * one, length(n)); next }
    sd_rows[[t]] <- data.table(TransitionGroupId = t, MaximumArea = br * cell_ha * per_ha, RelativeAmount = cnt)[RelativeAmount > 0]
    say("%s: size distribution (%s) from %d historical patches (median %.1f ha, largest %d cells; %.0f%% one cell)", t, mode, length(n), median(p$Cells) * fit_ha, max(n), 100 * one) }
  if (length(ps_rows)) write_ds(rbindlist(ps_rows), "OutputPatchSize")
  # from the historical end + 1, replacing only these groups' rows (stage 9 writes fire's)
  pri <- if (length(sd_rows)) data.table(TransitionGroupId = names(sd_rows), Priority = "None", MaximizeFidelityToDistribution = TRUE, MaximizeFidelityToTotalArea = TRUE) else data.table()
  write_size_dist(rbindlist(sd_rows), pri, unique(al$Target), y1 + 1L)
}
check(STAGE, "every allocated group has a multiplier from the historical end + 1", all(al$TransitionGroupId %in% names(new_rows)))
write_ds(rbindlist(out_sum, fill = TRUE), "OutputSuitability")
if (length(out_curve)) write_ds(rbindlist(out_curve), "OutputSuitabilityCurve")
write_ds(rbindlist(out_map), "OutputSuitabilityMap")
progressBar()
finish_checks()
