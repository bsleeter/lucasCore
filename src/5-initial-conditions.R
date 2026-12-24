# =============================================================================
# 5-initial-conditions.R - stage 5: state class and stand age maps, annual NLCD, and the per-cell spin-up return intervals and soil
# carbon targets
# =============================================================================
# Replaces the NLCD, MaxForestExtent, LandfireEVT, RCMAP, NOAA CCAP, BuildStateClassMap and StandAgeCMS chunks of "Build LUCAS Model
# CONUS Annual NLCD FIA Update.Rmd" (L227-572, L2314-2408) and the FRI part of "Update FIA Curve Model Parameters.R" (L238-295).
# Changes from the CONUS 1km build:
#   * forest type, grass/shrub and wetland types take the most common class of the 30 m pixels in each cell (the build sampled one
#     30 m pixel per cell)
#   * start-year developed (21-24), agriculture (81, 82), water (11) and ice (12) keep their class; the "forest in any year" rule
#     applies only to natural cells (user decision 2026-10-20: the build turned 69,895 developed/ag cells of 1985 into forest)
#   * one Douglas-fir class (200; user decision 2026-10-21): coastal vs inland is carried by the ecodivision of its curves
#   * the clearcut minimum-age rule needs the clearcut maps and moves to stage 6
#   * stand age (src/stand-age.R, lucasCore 1.6.0): a cell takes the age of the 30 m pixel at its centre, not the mean of its pixels;
#     a forest cell that burned between the start year and the age map's year takes an age from Stand Age Options (a raster, an age
#     by forest type, an earlier age map, or the upper part of the unburned forest's ages), since the map only shows what grew back
# Also writes the annual NLCD at the model's resolution (stage 6 builds the transitions from it), and per ecodivision x forest class
# the replacement-fire return interval (LANDFIRE FRI_REPLAC) and the mean gNATSGO soil carbon that stage 3 calibrates with.
# Needs stage 1 (same pipeline, or a dependency on its result).
# =============================================================================
source(file.path(rsyncrosim::ssimEnvironment()$PackageDirectory, "src", "shared.R"))
suppressPackageStartupMessages({ library(terra); library(sf); library(parallel) })
STAGE <- "5 Initial Conditions"; stage_begin()
progressBar(type = "begin", totalSteps = 9)

src <- read_data_sources(c("EcodivisionFile", "NlcdFolder", "Evt2016File", "CcapFile", "FriFile", "SoilCarbonFile"))   # StandAgeFile is read only for NASA CMS stand age (below): TreeMap needs no CMS map
src$RcmapFile <- read_data_sources("RcmapFile", optional = TRUE)$RcmapFile   # western US only: none (or no overlap) = NLCD types
opt <- read_ds("BuildOptions", cols = c("StartYear", "EndYear", "ForestTypeMap", "StandAgeSource", "LandCoverResampling", "SiteProductivity")); y0 <- opt$StartYear[1]; y1 <- opt$EndYear[1]
ic <- as.data.table(datasheet(scn, "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE))
if (!nrow(ic) || is.na(ic$StratumFileName[1])) fail("no strata rasters: run stage 1 first (same pipeline, or depend on a stage 1 result)")
P <- rast(ic$StratumFileName[1]); R <- rast(P); m <- !is.na(P); res_m <- res(P)[1]
home_coverage(P)   # Data Sources read from the home folder must hold the study area (shared.R)
L <- model_lattice(st_transform(read_sf(src$EcodivisionFile), MODEL_CRS), res_m)
scl <- stsim_list("StateClass"); stl <- stsim_list("Stratum")
say("Grid: %d x %d cells of %d m, %d land cells; years %d-%d", ncol(R), nrow(R), res_m, global(m, "sum", na.rm = TRUE)[[1]], y0, y1)
crop_to <- function(x, buf = 3000) crop(x, project(as.polygons(ext(R) + buf, crs = crs(R)), crs(x)))
lc <- function(f) fread(pkg_file("defaults", "landcover", f))

# ---- Land Cover Crosswalks: the scenario's sheet (users may edit it), else the package default ------------------------------
# One row per Source (EVT 2016, RCMAP, C-CAP, USFS Forest Type Group) x Code -> stsim State Class. Forest types (100-999) come from EVT,
# the USFS map or TreeMap (Build Options), grassland and shrubland types from RCMAP, wetland types (90-96) from C-CAP; nothing else is
# used. "EVT 2001" keeps its place in the list (the sheet stores the position) but is retired (2026-11-01, user: published data only):
# rows a library still holds for it are never read.
XW_SOURCES <- c("EVT 2016", "EVT 2001", "RCMAP", "C-CAP", "USFS Forest Type Group")
xw_def <- read_default("landcover", "land-cover-crosswalks.csv")[, .(Source, Code = as.integer(Code), Description, StateClassId)]
xw <- as.data.table(datasheet(scn, ds("LandCoverCrosswalk"), optional = TRUE, lookupsAsFactors = FALSE))
if (nrow(xw)) {
  if (is.numeric(xw$Source)) xw[, Source := XW_SOURCES[Source]]
  xw <- xw[, .(Source = as.character(Source), Code = as.integer(Code), Description = as.character(Description), StateClassId = as.character(StateClassId))]
  cmp <- merge(xw[, in_sheet := TRUE], xw_def[, in_def := TRUE], by = c("Source", "Code"), all = TRUE, suffixes = c("", ".def"))
  xw[, in_sheet := NULL]; xw_def[, in_def := NULL]
  same <- function(a, b) (is.na(a) & is.na(b)) | (!is.na(a) & !is.na(b) & a == b)
  chg <- cmp[in_sheet %in% TRUE & in_def %in% TRUE & !same(StateClassId, StateClassId.def)]
  chg[is.na(Description), Description := Description.def]
  add <- cmp[in_sheet %in% TRUE & !in_def %in% TRUE]; gone <- cmp[!in_sheet %in% TRUE & in_def %in% TRUE]
  say("Land Cover Crosswalks: the scenario's sheet (%d rows): %d changed from the package default, %d added, %d removed", nrow(xw), nrow(chg), nrow(add), nrow(gone))
  for (i in seq_len(min(nrow(chg), 25))) with(chg[i], say("  %s %d %s: %s -> %s", Source, Code, Description, ifelse(is.na(StateClassId.def), "(none)", StateClassId.def),
                                                         ifelse(is.na(StateClassId), "(none)", StateClassId)))
  if (nrow(chg) > 25) say("  ... and %d more changes", nrow(chg) - 25)
} else { xw <- xw_def; say("Land Cover Crosswalks: the sheet is empty, so the package default (%d rows)", nrow(xw)) }
xw[, Id := as.integer(scl$Id[match(StateClassId, scl$Name)])]
xsrc <- function(s) xw[Source == s & !is.na(Code)]
progressBar()

# ---- annual NLCD on the model grid (parallel over years) --------------------------------------------------------------
years <- y0:y1; nfs <- nlcd_file(src$NlcdFolder, years)
miss <- years[!file.exists(nfs)]; if (length(miss)) fail("Annual NLCD missing for %s", paste(miss, collapse = ", "))
td <- TD(); pf <- ic$StratumFileName[1]; Lw <- lattice_spec(L)
# each cluster: the exports, then terra's memory share split among the workers (after library(terra), which resets it); a step
# that runs out of memory runs again on half the workers (par_lapply_mem, src/shared.R)
here5 <- environment()
# (2026-12-08: the workers' set-up took 70 s a step where the work took 1 to 12 s. Each worker sent terraOptions()'s value back, some
# 3 s a worker to receive, so the call now returns NULL; and wrap() of the lattice, which has no values, is 132 MB at 900 m, sent to
# every worker, so the lattice goes as its rows, columns, extent and projection, lattice_spec() and lattice_from() in src/shared.R)
nlcd_init <- function(names) function(cl, nw) { clusterExport(cl, names, envir = here5); invisible(clusterEvalQ(cl, clear_syncrosim_proj()))
  invisible(clusterCall(cl, function(f) { library(terra); terraOptions(memfrac = f, progress = 0); NULL }, 0.6 / nw)) }
nl_files <- par_lapply_mem(seq_along(years), function(i, years, nfs) tryCatch({ library(terra); P <- rast(pf); L <- lattice_from(Lw)
  n <- mask(nlcd_on_grid(nfs[i], L, rast(P)), P); f <- file.path(td, sprintf("NLCD_%d.tif", years[i]))
  writeRaster(n, f, overwrite = TRUE, datatype = "INT1U", gdal = c("COMPRESS=DEFLATE", "TILED=YES")); f }, error = function(e) stop(sprintf("NLCD %d (%s): %s", years[i], basename(nfs[i]), conditionMessage(e)), call. = FALSE)), "Annual NLCD",
  init = nlcd_init(c("nlcd_on_grid", "grid_blocks", "clear_syncrosim_proj", "lattice_from", "td", "pf", "Lw")), args = function(nw) list(years = years, nfs = nfs))
nl_files <- unlist(nl_files)
say("Annual NLCD: %d years written (modal: each cell's most common 30 m class)", length(years))
# Build Options: Land Cover Resampling. Area-matched replaces the modal maps with maps whose class areas equal the 30 m areas in each
# secondary stratum unit, year by year (src/landcover-match.R); everything downstream reads these maps
lcr <- if ("LandCoverResampling" %in% names(opt) && !is.na(opt$LandCoverResampling[1])) as.character(opt$LandCoverResampling[1]) else "2"   # (blank = area-matched, the package default since 2026-12-07)
if (lcr == "2" || grepl("^Area", lcr)) {
  source(pkg_file("src", "landcover-match.R"))
  t0 <- Sys.time(); cd <- file.path(td, "lc-counts"); dir.create(cd, showWarnings = FALSE)
  cfs <- unlist(par_lapply_mem(seq_along(years), function(i, years, nfs) tryCatch({ library(terra); P <- rast(pf); L <- lattice_from(Lw)
    s <- mask(nlcd_counts_on_grid(nfs[i], L, rast(P)), P); f <- file.path(cd, sprintf("counts_%d.tif", years[i]))
    writeRaster(s, f, overwrite = TRUE, datatype = "INT2U", gdal = c("COMPRESS=DEFLATE", "TILED=YES")); f }, error = function(e) stop(sprintf("NLCD %d (%s): %s", years[i], basename(nfs[i]), conditionMessage(e)), call. = FALSE)), "Annual NLCD class counts",
    init = nlcd_init(c("nlcd_counts_on_grid", "grid_blocks", "clear_syncrosim_proj", "lattice_from", "LC_CLASSES", "cd", "pf", "Lw")), args = function(nw) list(years = years, nfs = nfs)))
  land <- !is.na(values(P, mat = FALSE)); cell_km2 <- (res_m / 1000)^2
  match_step <- lc_matcher(values(rast(ic$SecondaryStratumFileName[1]), mat = FALSE)[land])
  DEVI <- which(LC_CLASSES %in% 21:24); prev <- NULL; pp <- NULL; short <- 0; nrev <- 0; lost <- 0; wrong <- list(); a30 <- list()
  for (i in seq_along(years)) {
    K <- values(rast(cfs[i]), mat = TRUE)[land, , drop = FALSE]; K[is.na(K)] <- 0
    # a hole in the 30 m map (a blank tile from the NLCD service, P26 2026-11-01) leaves land cells with no pixels at all
    z <- sum(rowSums(K) == 0); if (z > 0.01 * nrow(K)) fail("Annual NLCD %d: %d land cells (%.1f%%) have no 30 m land cover; the file has a gap (%s). Download it again",
                                                             years[i], z, 100 * z / nrow(K), nfs[i])
    first <- is.null(prev)
    if (first) { M <- match(values(rast(nl_files[i]), mat = FALSE)[land], LC_CLASSES); prev <- ifelse(is.na(M), max.col(K, ties.method = "first"), M) }   # the first year starts from the modal map
    r <- match_step(prev, K, first); A <- r$cur; short <- short + r$short
    if (!first) { lost <- lost + sum(prev %in% DEVI & !(A %in% DEVI)); if (!is.null(pp)) nrev <- nrev + sum(A == pp & A != prev) }
    px <- colSums(K); a30[[i]] <- px / sum(px) * sum(land) * cell_km2   # the 30 m class areas, scaled to the land cells' area
    wrong[[i]] <- c(modal = sum(abs(tabulate(match(values(rast(nl_files[i]), mat = FALSE)[land], LC_CLASSES), 16) * cell_km2 - a30[[i]])) / 2,
                    matched = sum(abs(tabulate(A, 16) * cell_km2 - a30[[i]])) / 2)
    v <- rep(NA_integer_, ncell(P)); v[land] <- LC_CLASSES[A]   # replaces the year's modal map
    writeRaster(setValues(rast(P), v), nl_files[i], overwrite = TRUE, datatype = "INT1U", gdal = c("COMPRESS=DEFLATE", "TILED=YES"))
    pp <- prev; prev <- A }
  unlink(cd, recursive = TRUE); W <- do.call(rbind, wrong); d30 <- vapply(a30, function(a) sum(a[DEVI]), 0)
  dev_km2 <- function(f) sum(values(rast(f), mat = FALSE) %in% 21:24, na.rm = TRUE) * cell_km2
  say("Land cover resampling: area-matched per secondary stratum unit (%.1f min). Area in the wrong class vs the 30 m areas: %d %.0f km2 (modal %.0f), %d %.0f km2 (modal %.0f), mean %.0f km2 (modal %.0f)",
      as.numeric(Sys.time() - t0, units = "mins"), y0, W[1, "matched"], W[1, "modal"], y1, W[nrow(W), "matched"], W[nrow(W), "modal"], mean(W[, "matched"]), mean(W[, "modal"]))
  say("Developed land: 30 m %.0f -> %.0f km2, matched %.0f -> %.0f km2; developed cells lost %d; A->B->A reversals %.0f km2; cells a class could not be filled for %.0f (sum over years)",
      d30[1], d30[length(d30)], dev_km2(nl_files[1]), dev_km2(nl_files[length(nl_files)]), lost, nrev * cell_km2, short)
  check(STAGE, "area matching: developed land never reverts", lost == 0, sprintf("%d cells", lost))
  check(STAGE, "area matching: less area in the wrong class than modal in every year", all(W[, "matched"] <= W[, "modal"]),
        sprintf("%d years worse", sum(W[, "matched"] > W[, "modal"])))
}
N <- rast(nl_files); names(N) <- years; n0 <- N[[1]]
progressBar()

# ---- forest type (Build Options: Forest Type Map); most common forest type group of the 30 m pixels; cells with none from neighbours
#   LANDFIRE EVT             EVT 2016; where 2016 is not forest (incl. "Recently ...") the cell's other pixels, else its neighbours
#   LANDFIRE EVT, gaps from USFS  EVT 2016, and the USFS forest type group map where 2016 is not forest
#   USFS forest type groups  the NFCMS regional tiles (FIA forest type group codes) that touch the study area, mosaicked
# (EVT 2001 filled the 2016 gaps until 2026-11-01; LANDFIRE no longer publishes it. On P26's ever-forest cells either fill keeps
# about 95-96% of cells' type: dev/libs/rcmap-test, the investigation of 2026-11-01)
ftg <- function(v) { v <- suppressWarnings(as.integer(v)); ifelse(!is.na(v) & v >= 100 & v <= 999, v, NA_integer_) }
FMAPS <- c("LANDFIRE EVT (gaps from neighbouring cells)", "USFS forest type groups", "TreeMap (FIA plots)", "LANDFIRE EVT (gaps from USFS forest type groups)")   # as package.xml lists them (the sheet gives the label)
fmap <- opt$ForestTypeMap[1]
fmap <- if (is.null(fmap) || is.na(fmap)) FMAPS[3] else if (is.numeric(fmap)) FMAPS[fmap] else as.character(fmap)
# Stand Age Source: TreeMap (the default since 2026-12-07; NASA CMS 1990 before): each pixel's FIA plot's stand age, moved from its inventory year to the start year
asrc <- opt$StandAgeSource[1]
asrc <- if (is.null(asrc) || is.na(asrc)) "TreeMap" else if (is.numeric(asrc)) c("NASA CMS", "TreeMap")[asrc] else sub(" .*", "", as.character(asrc))
# TreeMap (to-do 35 with 10, src/treemap.R): its 30 m plot ids over the study area and each plot's forested condition (type, age,
# site class), read once for the forest type and the stand age
# Site Productivity = TreeMap site class (to-do 35 step 4): the share of each cell's TreeMap pixels in each FIA site class, for stage 8
spv <- opt$SiteProductivity[1]
site_on <- !is.null(spv) && !is.na(spv) && (identical(suppressWarnings(as.integer(spv)), 2L) || startsWith(as.character(spv), "TreeMap"))
if (startsWith(fmap, "TreeMap") || identical(asrc, "TreeMap") || site_on) {
  source(pkg_file("src", "treemap.R"))
  tmd <- read_data_sources("TreeMapFolder")$TreeMapFolder; dm <- read_data_sources("FiaDataMartFolder")$FiaDataMartFolder
  tm30 <- treemap_crop(tmd, R); tm30 <- mask(tm30, project(P, tm30, method = "near"))   # P is NA outside the study area
  tpx <- as.data.table(freq(tm30))[, .(Value = as.integer(value), n = count)]
  tpl <- treemap_plots(tmd, tpx$Value, fia_sites(dm)); tcv <- treemap_coverage(tpx, tpl)
  say("TreeMap 2016: %.1f M forest pixels, %d FIA plots; %.1f%% join a forested condition (%.1f%% of TreeMap's type), %.1f%% with a stand age, %.1f%% with a site class",
      tcv$pixels / 1e6, tcv$plots, 100 * tcv$joined, 100 * tcv$matched, 100 * tcv$age, 100 * tcv$site)
  check(STAGE, "TreeMap: at least 95% of the forest pixels join an FIA condition", tcv$joined >= 0.95,
        sprintf("%.1f%% (the FIA DataMart Folder needs every state's COND table the plots come from)", 100 * tcv$joined))
}
if (startsWith(fmap, "TreeMap")) {
  # TreeMap's groups are FIA's own codes, which is what the growth curves are fitted to: map them as Growth Inputs do (a group goes
  # to the forest type whose own group it is before a type that pools several, e.g. Western White Pine's 12 western groups).
  # A group no forest type fits (999 nonstocked, 960 other hardwoods in the package's crosswalk) takes its neighbours' type below.
  source(pkg_file("src", "growth.R"))
  gcw <- read_growth_inputs()$cw
  gm <- gcw[, .(g = as.integer(strsplit(FiaTypeGroups, ";")[[1]])), by = .(id = as.integer(StateClassId))][, k := .N, by = id][order(k)]
  tpl[, sc := gm$id[match(fortyp_grp, gm$g)]]
  un <- merge(tpx, tpl, by = "Value")[is.na(sc), .(px = sum(n)), by = fortyp_grp][order(-px)]
  if (nrow(un)) say("TreeMap: forest type groups with no forest type in Growth Inputs, %.1f%% of the TreeMap pixels, take their neighbours' type: %s",
                    100 * sum(un$px) / tcv$pixels, paste(sprintf("%s %.1f%%", ifelse(is.na(un$fortyp_grp), "none", un$fortyp_grp), 100 * un$px / tcv$pixels), collapse = ", "))
  f30 <- classify(tm30, cbind(tpl$Value, ftg(tpl$sc)), others = NA)
  say("Forest type map: TreeMap 2016 (each pixel's FIA plot's forest type group, mapped as Growth Inputs map FIA groups)")
} else {
  # the USFS forest type group map (NFCMS tiles touching the study area), as the forest type map or to fill EVT 2016's gaps
  usfs_map <- function() {
    ftf <- read_data_sources("ForestTypeGroupFolder")$ForestTypeGroupFolder
    tiles <- list.files(ftf, "_ForestType[.]tif$", full.names = TRUE); if (!length(tiles)) fail("no *_ForestType.tif tiles in %s", ftf)
    win <- function(r) project(as.polygons(ext(R) + 3000, crs = crs(R)), crs(r))
    hit <- Filter(function(f) { r <- rast(f); !is.null(intersect(ext(r), ext(win(r)))) }, tiles)
    if (!length(hit)) fail("no USFS forest type group tile covers the study area (%s)", ftf)
    # the tiles carry no no-data flag: 65535 fills each outside its own region, and would count as a group in the crosswalk check
    # and hide the next tile's pixels in the mosaic (seen where a study area reaches a tile's edge: El Dorado County, PSW and RMS)
    us <- lapply(hit, function(f) { r <- rast(f); levels(r) <- NULL; NAflag(r) <- 65535; crop(r, win(r)) })
    attr_hit <- paste(sub("_ForestType[.]tif$", "", basename(hit)), collapse = ", ")
    r <- if (length(us) == 1) us[[1]] else do.call(merge, us); attr(r, "tiles") <- attr_hit; r }
  ftu <- function(u) { xu <- xsrc("USFS Forest Type Group"); classify(u, cbind(xu$Code, ftg(xu$Id)), others = NA) }
  if (identical(fmap, "USFS forest type groups")) {
    usfs30 <- usfs_map(); f30 <- ftu(usfs30)
    say("Forest type map: USFS forest type groups (%s)", attr(usfs30, "tiles"))
  } else {
    x16 <- xsrc("EVT 2016"); recent <- x16[grepl("Recently", Description), Code]
    e16 <- crop_to(rast(src$Evt2016File)); levels(e16) <- NULL
    f30 <- classify(e16, cbind(x16$Code, ftg(x16$Id)), others = NA); f30[e16 %in% recent] <- NA
    if (grepl("gaps from USFS", fmap)) {
      usfs30 <- usfs_map(); f30 <- cover(f30, project(ftu(usfs30), f30, method = "near"))
      say("Forest type map: LANDFIRE EVT 2016; where 2016 is not forest (incl. recently disturbed), the USFS forest type groups (%s)", attr(usfs30, "tiles"))
    } else say("Forest type map: LANDFIRE EVT 2016; where 2016 is not forest (incl. recently disturbed), the cell's other pixels, else its neighbours")
  }
}
Fz <- project(f30, R, method = "mode")
no_type <- global(mask(is.na(Fz), m), "sum", na.rm = TRUE)[[1]]
Fz <- fill_modal(mask(Fz, m), m, 500)
say("Forest type: %d land cells have no forest type pixel in the map and take their neighbours' (only those that are forest matter)", no_type)
progressBar()

# ---- grassland / shrubland (RCMAP vegetation state 1985) and wetland (C-CAP 2001) types, filled from NLCD then from neighbours ------
# RCMAP: USGS's published vegetation state map (Rigge et al. 2025, doi 10.5066/P13OMU52), same 11 classes as the 2001 prototype
# ("test2") it replaced on 2026-11-01; only the grassland and shrubland classes (2-9) are used
rc <- xsrc("RCMAP")[!is.na(Id)]
rcr <- if (is.na(src$RcmapFile)) NULL else tryCatch({ x <- crop_to(rast(src$RcmapFile)); levels(x) <- NULL; x }, error = function(e) NULL)
if (is.null(rcr)) { say("RCMAP: %s; grassland and shrubland types come from NLCD (52 -> Non-sage Shrubland, 71 -> Natural Perennial Grassland), then neighbours",
                        if (is.na(src$RcmapFile)) "no RcmapFile" else "the vegetation state map does not reach the study area (it covers the western US)")
  rcr <- rast(R, vals = NA_integer_) }
G <- project(classify(rcr, cbind(rc$Code, rc$Id), others = NA), R, method = "mode")
G <- cover(G, classify(n0, rbind(c(71, 72), c(52, 54)), others = NA)); G <- fill_modal(mask(G, m), m, 54)
cx <- xsrc("C-CAP")[!is.na(Id) & Id >= 90]; ccr <- crop_to(rast(src$CcapFile)); levels(ccr) <- NULL
# every code found in the study area window needs a crosswalk row (a missing row would silently count as unmapped)
maps <- c(if (exists("e16")) list(list("EVT 2016", e16)), if (exists("usfs30")) list(list("USFS Forest Type Group", usfs30)))   # TreeMap groups are checked above
miss_codes <- rbindlist(lapply(c(maps, list(list("RCMAP", rcr), list("C-CAP", ccr))), function(z) {
  v <- terra::unique(z[[2]])[[1]]; v <- v[!is.na(v)]; data.table(Source = z[[1]], Code = setdiff(as.integer(v), xsrc(z[[1]])$Code)) }))
check(STAGE, "every land cover code in the study area has a crosswalk row", !nrow(miss_codes),
      if (nrow(miss_codes)) paste(head(paste(miss_codes$Source, miss_codes$Code), 10), collapse = "; ") else "")
W <- project(classify(ccr, cbind(cx$Code, cx$Id), others = NA), R, method = "mode")
W <- cover(W, classify(n0, cbind(90:99, 90:99), others = NA)); W <- fill_modal(mask(W, m), m, 90)
progressBar()

# ---- state class ------------------------------------------------------------------------------------------------------
ever_forest <- app(N, function(x) as.integer(any(x %in% 41:43)))
land_use <- n0 %in% c(11, 12, 21:24, 81, 82)
S <- n0
S <- ifel(S %in% c(52, 71), G, S)
S <- ifel(ever_forest == 1 & !land_use, Fz, S)
S <- ifel(S == 95, W, S)
S <- ifel(S %in% c(90, 91), 91L, S)   # woody wetland: estuarine forested unless it is palustrine (below)
# Forested wetlands (to-do 53): a palustrine woody wetland cell (NLCD 90, or NLCD 95 that C-CAP maps as forested or scrub-shrub
# wetland; ever forest or not) runs as the wetland twin of its forest type group: Spruce/Fir 121, Oak/Gum/Cypress 601,
# Elm/Ash/Cottonwood 701. A cell of another type (or none) takes the twin most common among its ecodivision's hydric FIA plots
# (defaults/growth/wetland-forest-regions.csv, tools/make_wetland_forest_regions.R; user 2026-11-10). Estuarine forested cells
# (C-CAP 16-17: mangroves, tidal swamps) run as Wetland: Estuarine Forested (91, its own parameters; 2026-11-10: they had been
# folded into Wetland: Palustrine Forested, 90, which now starts with no cells and is kept so older libraries stay valid).
wf_reg <- fread(pkg_file("defaults", "growth", "wetland-forest-regions.csv"))
wf_eco <- data.table(Id = as.integer(stl$Id), Twin = unname(c(`Wetland: Spruce/Fir Group` = 121L, `Wetland: Oak/Gum/Cypress Group` = 601L, `Wetland: Elm/Ash/Cottonwood Group` = 701L)[wf_reg$StateClassId[match(stl$Name, wf_reg$Ecodivision)]]))[, Twin := fifelse(is.na(Twin), 701L, Twin)]
woody <- ((n0 == 90 & W != 91) | (n0 == 95 & W == 90)) & m
tw_own <- classify(Fz, rbind(c(120, 121), c(600, 601), c(700, 701)), others = NA)
tw <- cover(tw_own, classify(P, as.matrix(wf_eco[, .(Id, Twin)]), others = NA))
wf_n <- global(woody, "sum", na.rm = TRUE)[[1]]
if (wf_n > 0) {
  t0 <- data.table(Eco = values(P, mat = FALSE), Fz = values(Fz, mat = FALSE), Tw = values(tw, mat = FALSE), Own = !is.na(values(tw_own, mat = FALSE)))[values(woody, mat = FALSE) %in% TRUE]
  say("Forested wetlands: %d woody wetland cells, %.0f%% of their own twin's type group; the rest by ecodivision:", nrow(t0), 100 * mean(t0$Own))
  r <- t0[!(Own), .N, by = .(Eco, Fz, Tw)][order(-N)]
  for (j in seq_len(min(nrow(r), 12))) with(r[j], say("  %s, %s -> %s: %d cells", stl$Name[match(Eco, stl$Id)], if (is.na(Fz)) "no forest type" else scl$Name[match(Fz, scl$Id)], scl$Name[match(Tw, scl$Id)], N)) }
S <- ifel(woody, tw, S)
S <- mask(S, m)
# ---- forest by tree canopy cover (Forest Cover page; src/forest-cover.R) ----------------------------------------------------------
# Annual NLCD calls much open western forest shrub or grass (Yellowstone 2016: 44% of the land forest or woody wetland, FIA 83%).
# With Forest in the Start Year = Annual NLCD and tree canopy cover, a natural cell NLCD calls barren, shrub or grass in the start year
# starts as forest, of the forest type map's type and the age map's age, when at least half of its 30 m pixels have canopy cover at or
# over the threshold in the start year and (the default gate) forest as their LANDFIRE BpS. It is then forest from the start: the
# regrowth, disturbed-start and reforestation rules below, which read when NLCD first shows forest, leave it alone.
source(pkg_file("src", "forest-cover.R")); source(pkg_file("src", "reforestation.R"))
fo <- tryCatch(forest_cover_options(tryCatch(read_ds("ForestCoverOptions"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
canopy_cell <- rep(FALSE, ncell(R))
if (fo$definition == "canopy") {
  if (!y0 %in% TCC_YEARS) fail("Forest Cover: tree canopy cover has the years %d-%d and the start year is %d; choose Annual NLCD on the Forest Cover page", min(TCC_YEARS), max(TCC_YEARS), y0)
  tcd <- read_data_sources("TreeCanopyFolder")$TreeCanopyFolder
  tcf <- file.path(tcd, sprintf(TCC_FILE, y0))
  if (!file.exists(tcf)) fail("Forest Cover: no tree canopy cover for %d (%s): tick USFS Tree Canopy Cover on the Data Download page and run it for this study area and year (or set the folder on the Data Sources page), or choose Annual NLCD on the Forest Cover page", y0, tcf)
  t30 <- crop_to(rast(tcf)); pot30 <- NULL
  if (fo$gate == "bps") {
    bf <- read_data_sources("BpsFile", optional = TRUE)$BpsFile
    if (is.na(bf)) fail("Forest Cover: the canopy rule is set to forest BpS only and needs LANDFIRE BpS (Data Sources: BpsFile; a Data Download fetches it), or set it to Anywhere")
    b30 <- crop_to(rast(bf)); levels(b30) <- NULL; lk <- bps_lookup(); rip <- reforest_options(read_ds("ReforestationOptions"))$riparian_as
    pot30 <- project(classify(b30, cbind(lk$VALUE, as.integer(bps_potential(lk$VALUE, lk, rip) == "forest")), others = 0L), t30, method = "near") }
  Cs <- mask(project(canopy_pass(t30, fo$threshold, pot30), R, method = "average"), m)
  cand_c <- canopy_forest(values(n0, mat = FALSE), values(Cs, mat = FALSE), values(woody, mat = FALSE), 0) & values(m, mat = FALSE) %in% TRUE
  if (fo$rule == "area") {   # as many cells as bring each secondary unit's forest area up to the 30 m rule's (canopy_area_match)
    n30 <- project(crop_to(rast(nfs[1])), t30, method = "near"); rule30 <- ifel(n30 %in% c(41:43, 90), 1, ifel(n30 %in% c(31, 52, 71), canopy_pass(t30, fo$threshold, pot30), 0))
    Rs <- values(mask(project(rule30, R, method = "average"), m), mat = FALSE); vS1 <- values(S, mat = FALSE); ex <- (vS1 >= 100 & vS1 <= 999) | vS1 %in% 91
    un <- if (!is.na(ic$SecondaryStratumFileName[1])) values(rast(ic$SecondaryStratumFileName[1]), mat = FALSE) else 1L; lnd <- values(m, mat = FALSE) %in% TRUE & !(values(n0, mat = FALSE) %in% c(11, 12))
    canopy_cell <- canopy_area_match(values(Cs, mat = FALSE), cand_c, un, Rs, ex, lnd)
    say("Forest Cover: area-matched by secondary stratum unit: the rule gives %.1f%% forest at 30 m; %.1f%% of the cells are forest already; %d of %d candidate cells are added (down to %.2f of a cell's pixels passing)",
        100 * sum(Rs[lnd], na.rm = TRUE) / sum(lnd), 100 * sum(ex & lnd, na.rm = TRUE) / sum(lnd), sum(canopy_cell), sum(cand_c), if (any(canopy_cell)) min(values(Cs, mat = FALSE)[canopy_cell]) else NA_real_)
  } else canopy_cell <- cand_c & values(Cs, mat = FALSE) >= fo$share
  vS <- values(S, mat = FALSE); was_f <- vS >= 100 & vS <= 999; n_land <- global(m, "sum", na.rm = TRUE)[[1]]
  f_before <- sum(was_f | vS == 91, na.rm = TRUE); vS[canopy_cell] <- values(Fz, mat = FALSE)[canopy_cell]; S <- setValues(S, vS)
  f_nlcd <- sum(values(n0, mat = FALSE) %in% 41:43 & values(m, mat = FALSE) %in% TRUE)
  say("Forest Cover: tree canopy cover %d (USFS Science TCC) at or over %g%%%s; %s", y0, fo$threshold, if (fo$gate == "bps") " where LANDFIRE BpS is forest" else "", if (fo$rule == "area") "cells area-matched to the 30 m forest area" else sprintf("cells with at least %g of their 30 m pixels passing", fo$share))
  say("Forest Cover: %d barren, shrub and grass cells of %d start as forest by their canopy (%d of them NLCD shows as forest in a later year); forest cells: NLCD %d %.1f%% of land, with the any-year rule %.1f%%, with the canopy %.1f%%",
      sum(canopy_cell), y0, sum(canopy_cell & was_f, na.rm = TRUE), y0, 100 * f_nlcd / n_land, 100 * f_before / n_land, 100 * sum((vS >= 100 & vS <= 999) | vS == 91, na.rm = TRUE) / n_land)
  ct <- data.table(StateClassId = scl$Name[match(vS[canopy_cell], as.integer(scl$Id))], Nlcd = values(n0, mat = FALSE)[canopy_cell], Later = was_f[canopy_cell] %in% TRUE)
  fc_tab <- ct[, .(Cells = .N, Barren = sum(Nlcd == 31), Shrub = sum(Nlcd == 52), Grass = sum(Nlcd == 71), NlcdForestLater = sum(Later)), by = StateClassId][order(-Cells)]
  for (i in seq_len(min(nrow(fc_tab), 8))) with(fc_tab[i], say("  %s: %d cells (NLCD %d: %d shrub, %d grass, %d barren)", StateClassId, Cells, y0, Shrub, Grass, Barren))
  fCS <- write_raster(Cs, "CanopyForestShare.tif", "FLT4S")
} else say("Forest Cover: Annual NLCD (the any-year rule); tree canopy cover is not used (Forest Cover page)")
forest <- (S >= 100 & S <= 999) | S == 91   # forest type groups (100-999); disturbed classes (2000 + parent, to-do 57) are not forest
progressBar()

# ---- stand age (Build Options: Stand Age Source), shifted to the start year, filled from neighbours, forest and forested wetland only
#   NASA CMS            CMS Forest Age 1990, averaged over the cell, minus (1990 - start year)
#   TreeMap             each 30 m pixel's FIA plot's STDAGE minus (its inventory year - start year), averaged over the cell's pixels
#                       with an age; a plot younger than that (a stand that started after the start year) counts as unknown
# A cell left without an age (or 0 or less: started after the start year) takes its neighbours'
# Stand Age Options (src/stand-age.R; lucasCore 1.6.0): a cell takes the age of the 30 m pixel at its centre (default; where that pixel
# has none, the mean of the cell's pixels that do), or the mean of its pixels as before, which leaves the landscape short of young
# and old stands. A_px always holds the centre pixel's age: the ages of stands, for the unknown-age percentiles below
source(pkg_file("src", "stand-age.R"))
ao <- tryCatch(age_options(tryCatch(read_ds("StandAgeOptions"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
if (identical(asrc, "TreeMap")) {
  ok <- tpl[!is.na(stdage) & !is.na(invyr)]
  a30 <- classify(tm30, cbind(ok$Value, as.numeric(ok$stdage - (ok$invyr - y0))), others = NA); a30[a30 <= 0] <- NA
  A_mean <- round(project(a30, R, method = "average")); A_px <- round(project(a30, R, method = "near")); age_map_year <- 2016L
  say("Stand age: TreeMap 2016 (FIA plot stand age moved from each plot's inventory year, %d-%d, to %d)", min(ok$invyr), max(ok$invyr), y0)
} else {
  c30 <- crop_to(rast(read_data_sources("StandAgeFile")$StandAgeFile))
  A_mean <- round(project(c30, R, method = "average") - (1990 - y0)); A_px <- round(project(c30, R, method = "near") - (1990 - y0)); age_map_year <- 1990L
  say("Stand age: NASA CMS Forest Age 1990, moved to %d", y0)
}
A_mean[A_mean <= 0] <- NA; A_px[A_px <= 0] <- NA
A <- if (ao$aggregate == "centre") cover(A_px, A_mean) else A_mean
say("Stand age of a cell: %s (Stand Age Options)", if (ao$aggregate == "centre") "the 30 m pixel at its centre, or the mean of its pixels where that one has no age" else "the mean of its 30 m pixels")
if (site_on) {   # 7 single-band maps: share of the cell's TreeMap pixels (with a site class) in site class 1 ... 7; no pixels = NA
  s30 <- classify(tm30, cbind(tpl$Value, as.numeric(tpl$siteclcd)), others = NA)
  sh <- lapply(1:7, function(k) mask(project(ifel(is.na(s30), NA, s30 == k), R, method = "average"), P))
  tot <- Reduce(`+`, lapply(sh, function(x) ifel(is.na(x), 0, x)))
  vf <- values(mask(ifel(S >= 100 & S <= 999, 1, NA), P), mat = FALSE); vt <- values(tot, mat = FALSE)
  cov <- mean(!is.na(vt[which(vf == 1)]) & vt[which(vf == 1)] > 0)
  check(STAGE, "site class shares add up to 1 wherever a cell has TreeMap pixels", all(abs(vt[!is.na(vt) & vt > 0] - 1) < 1e-4))
  say("Site class shares (TreeMap): %.1f%% of forest cells have TreeMap pixels with a site class (the rest get multiplier 1 in stage 8); shares of the study area's TreeMap pixels: %s",
      100 * cov, { pp <- merge(tpx, tpl, by = "Value"); paste(sprintf("%d %.0f%%", 1:7, 100 * vapply(1:7, function(k) pp[siteclcd %in% k, sum(n)] / tcv$pixels, 0)), collapse = ", ") })
  write_ds(data.table(SiteClass = 1:7, FileName = vapply(1:7, function(k) write_raster(sh[[k]], sprintf("SiteClassShare%d.tif", k), "FLT4S"), "")), "OutputSiteClassMap")
}
A <- fill_modal(mask(A, m), m, round(global(A, "mean", na.rm = TRUE)[[1]]))
A <- mask(ifel(forest, max(A, 1), 0), m)
# ---- stand age where the age map cannot know it (src/stand-age.R; lucasCore 1.6.0) --------------------------------------------
# A forest cell inside a fire perimeter of a year after the start year, up to the age map's year, shows in the map as what grew back
# or as its unburned remnants. Its age is, in order: the user's stand age raster (which applies to every forest cell it covers), the
# user's age for its forest type (the Stand Age page's manual ages), NASA CMS 1990 where that saw the stand before its fire (a TreeMap Build), the given
# percentile of the unburned forest of its type in its ecodivision, else the map's own value. The regrowth and reforestation rules
# below still set the age of the cells they pick.
fa <- values(forest, mat = FALSE) %in% 1; cls_a <- scl$Name[match(values(S, mat = FALSE), as.integer(scl$Id))]; eco_a <- stl$Name[match(values(P, mat = FALSE), as.integer(stl$Id))]
src_age <- values(A, mat = FALSE); burn_yr <- rep(NA_integer_, ncell(R))
if (ao$unknown == "default" && age_map_year > y0) {
  fpf_a <- read_data_sources("FirePerimeterHistoryFile", optional = TRUE)$FirePerimeterHistoryFile
  if (is.na(fpf_a)) say("Stand age: no fire perimeter file (Data Sources: FirePerimeterHistoryFile), so cells burned between %d and the age map's year (%d) are not looked for", y0, age_map_year) else {
    fpa <- read_fire_perimeters(fpf_a, y0 + 1, age_map_year)
    if (nrow(fpa)) { fpa <- sf::st_make_valid(sf::st_transform(fpa, crs(R))); burn_yr <- as.integer(values(rasterize(vect(fpa), R, field = "yr", fun = "min"), mat = FALSE)) } } }
# ---- the age map against the study area's FIA plots (src/stand-age.R; user 2026-11-19) -----------------------------------------
# The plots inside the study area (newest visit of each, stand age moved to the start year) give how much forest of each age there
# is; Build Figures draws them beside the age map and the Build. Stand Age page, "Match the age map to the FIA plots": the forest
# cells whose age the map knows keep the map's order within their forest type and take the plots' ages at the same rank, as does
# the centre-pixel age the unknown-age percentiles are taken from. Off by default; too few plots = not matched, and the log says so
map_age <- src_age; fia_age <- NULL; fia_tab <- NULL; fia_pl <- NULL
afo <- tryCatch(age_fia_options(tryCatch(read_ds("StandAgeFia"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
# Growth Curve Options: FIA Plot Resampling Seed (src/resample.R) - read only when the ages are matched to the plots, so a Build that
# does not match them does not rerun this stage for a seed
fseed <- NA_integer_
if (afo$match) { source(pkg_file("src", "resample.R")); fseed <- tryCatch(fia_seed(read_ds("GrowthOptions", cols = "FiaResampleSeed")), error = function(e) fail("%s", conditionMessage(e)))
  if (!is.na(fseed)) say("Stand age, FIA plots: resampled with seed %d (each plot repeated by its own draw, the same in every fit of this Build)", fseed) }
tryCatch({
  dma <- read_data_sources("FiaDataMartFolder", optional = TRUE)$FiaDataMartFolder
  if (is.na(dma)) say("Stand age, FIA plots: no FIA DataMart Folder (Data Sources), so the age map is not compared with the plots") else {
    bx <- as.vector(ext(project(as.polygons(ext(R), crs = crs(R)), "EPSG:4269")))[c(1, 3, 2, 4)]; fia_pl <- fia_plots_box(dma, bx)
    if (nrow(fia_pl)) fia_pl <- fia_pl[!is.na(extract(P, project(as.matrix(fia_pl[, .(LON, LAT)]), from = "EPSG:4269", to = crs(P)))[[1]])]
    if (!exists("fia_forest_types")) source(pkg_file("src", "treemap.R")); ftr <- fia_forest_types(dma)
    fia_age <- age_fia_plots(fia_pl, age_fia_conds(dma, fia_pl), y0, function(code) ftr$TYPGRPCD[match(code, ftr$VALUE)], seed = fseed)
    if (nrow(fia_age$plots)) say("Stand age, FIA plots: %d forest conditions with a stand age on the newest visit (%d-%d) of the plots inside the study area; median age in %d %.0f years (the age map: %.0f over the forest cells). %d more left out: their stand started after %d. Plot locations are approximate",
                                 nrow(fia_age$plots), fia_age$visits[1], fia_age$visits[2], y0, age_quantile(fia_age$plots$Age, fia_age$plots$Weight, 0.5), stats::median(map_age[fa], na.rm = TRUE), fia_age$dropped, y0) else
      say("Stand age, FIA plots: no FIA plot with a stand age inside the study area") } },
  error = function(e) say("Stand age, FIA plots: not read (%s)", conditionMessage(e)))
if (afo$match) {
  n_fia <- if (is.null(fia_age)) 0L else nrow(fia_age$plots)
  if (n_fia < afo$min_plots) say("Stand age: the age map is NOT matched to the FIA plots (the Stand Age page asks for it): %d plots with a stand age inside the study area, fewer than the %d it needs", n_fia, afo$min_plots) else {
    ty_a <- as.integer(values(S, mat = FALSE)); ty_a[!(ty_a >= 100 & ty_a <= 999)] <- NA; kn_a <- fa & is.na(burn_yr)
    fm <- age_fia_match(src_age, ty_a, kn_a, fia_age$plots, afo$min_plots); src_age <- fm$age
    pxa <- values(A_px, mat = FALSE); A_px <- setValues(A_px, age_fia_match(pxa, ty_a, kn_a & !is.na(pxa), fia_age$plots, afo$min_plots)$age)
    fia_tab <- fm$table[, .(ForestType = ifelse(is.na(Group), "Other forest types (matched to all the plots)", scl$Name[match(Group, as.integer(scl$Id))]), Plots, Cells, MapMedianAge = round(MapMedian), PlotMedianAge = round(PlotMedian), MatchedMedianAge = round(Median))]
    say("Stand age matched to the FIA plots (Stand Age page): %d of %d forest cells keep the age map's order within their forest type and take the plots' ages at the same rank; their median age goes from %.0f to %.0f years",
        sum(fm$matched), sum(fa), stats::median(map_age[fm$matched]), stats::median(src_age[fm$matched]))
    for (i in seq_len(nrow(fia_tab))) say("  %s: %d plots, %d cells, median %d -> %d years", fia_tab$ForestType[i], fia_tab$Plots[i], fia_tab$Cells[i], fia_tab$MapMedianAge[i], fia_tab$MatchedMedianAge[i])
    check(STAGE, "stand age matched to FIA: every matched cell has an age of at least 1", all(src_age[fm$matched] >= 1)) } }
ras_age <- rep(NA_real_, ncell(R))
if (!is.na(ao$raster)) { if (!file.exists(ao$raster)) fail("Stand Age Options: the stand age raster %s was not found", ao$raster)
  ry <- if (is.na(ao$raster_year)) y0 else ao$raster_year; ras_age <- values(project(crop_to(rast(ao$raster)[[1]]), R, method = "near"), mat = FALSE) - (ry - y0); ras_age[!is.na(ras_age) & ras_age < 1] <- NA
  say("Stand age raster (Stand Age Options): %s, ages of %d; it gives %d of the %d forest cells an age", basename(ao$raster), ry, sum(fa & !is.na(ras_age)), sum(fa)) }
early <- rep(NA_real_, ncell(R)); early_yr <- NA_integer_
if (identical(asrc, "TreeMap") && any(fa & !is.na(burn_yr) & burn_yr > 1990)) { cmsf <- read_data_sources("StandAgeFile", optional = TRUE)$StandAgeFile
  if (!is.na(cmsf)) { early <- values(project(crop_to(rast(cmsf)), R, method = "near"), mat = FALSE) - (1990 - y0); early[!is.na(early) & early < 1] <- NA; early_yr <- 1990L } }
utab <- tryCatch(age_type_table(tryCatch(read_ds("StandAgeUnknown"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
apct <- age_percentiles(eco_a, cls_a, values(A_px, mat = FALSE), fa & is.na(burn_yr), ao$percentile)
aa <- age_assign(fa, eco_a, cls_a, src_age, burn_yr, ras_age, early, early_yr, utab, apct, ao$unknown); A <- setValues(A, aa$age)
age_tab <- age_summary(cls_a, aa$rule, aa$age, src_age); n_unk <- sum(fa & !is.na(burn_yr))
if (ao$unknown == "source") say("Stand age: forest burned before the age map's year keeps the age map's value (the Stand Age page)") else
  say("Stand age unknown to the age map: %d of %d forest cells (%.1f%%) are inside a fire perimeter of %d-%d", n_unk, sum(fa), 100 * n_unk / max(sum(fa), 1), y0 + 1, age_map_year)
ar <- data.table(r = aa$rule, a = aa$age, s = src_age)[!is.na(r) & r != "source", .(Cells = .N, Age = mean(a), Was = mean(s)), by = r]
for (i in seq_len(nrow(ar))) say("  %s: %d cells, mean age %.0f (the age map gave %.0f)", AGE_RULES[[ar$r[i]]], ar$Cells[i], ar$Age[i], ar$Was[i])
if (n_unk && ao$unknown == "default" && any(aa$rule %in% "percentile")) { up <- apct[!is.na(StateClassId)][paste(StratumId, StateClassId) %in% unique(paste(eco_a, cls_a)[aa$rule %in% "percentile"])][order(-Cells)]
  # one part per ecodivision, named: a forest type has a percentile in each ecodivision it grows in (P26, 2026-11-18: two ponderosa ages, unlabelled)
  ue <- up[, .(Txt = paste(sprintf("%s %.0f", sub("^Forest: ", "", StateClassId), Age), collapse = ", ")), by = StratumId]
  say("  the %gth percentile of the unburned forest (one pixel a cell), by ecodivision: %s", ao$percentile, paste(sprintf("%s: %s", ue$StratumId, ue$Txt), collapse = "; ")) }
check(STAGE, "stand age: every forest cell has an age of at least 1 after the unknown-age rules", all(aa$age[fa] >= 1), sprintf("%d cells", sum(!(aa$age[fa] >= 1))))
# regrowing forest (src/regrowth-age.R; to-do 57, user decision 2026-11-11): a cell that is forest only by the any-year rule (grass,
# shrub or barren in the start year) and that NLCD shows regrowing takes its starting age from the record, not from CMS or TreeMap
source(pkg_file("src", "regrowth-age.R")); rg <- regrowth_settings(read_default("landcover", "regrowth-age.csv"))
# the reforestation cutoff (to-do 57 steps 2-4; Reforestation Options): years after the start from which a first NLCD forest is not
# regrowth. It also bounds which cells count as regrowing (in place of RegrowthLag), so a cell either regrows or reforests
source(pkg_file("src", "reforestation.R")); ro <- reforest_options(read_ds("ReforestationOptions"))
eco_nm <- stl$Name[match(values(P, mat = FALSE), as.integer(stl$Id))]
cut_all <- if (ro$enabled) reforest_cutoff(eco_nm, override = ro$cutoff) else rep(rg$lag, ncell(P))
if (ro$enabled) { cu <- unique(data.table(e = eco_nm, c = cut_all)[!is.na(e)])
  say("Reforestation: on; cutoff %s (%s)", if (is.na(ro$cutoff)) "fitted by ecodivision" else sprintf("%d years, set on Reforestation Options", as.integer(ro$cutoff)),
      paste(sprintf("%s %d", cu$e, as.integer(cu$c)), collapse = ", ")) } else say("Reforestation: off (Reforestation Options); regrowth up to RegrowthLag (%d years)", as.integer(rg$lag))
# (a cell forest by its start-year tree canopy is forest from the start: none of these rules, which date forest from NLCD, touch it)
rc <- which(values(forest, mat = FALSE) %in% 1 & values(n0, mat = FALSE) %in% c(31, 52, 71) & !canopy_cell)
rule <- which(values(forest, mat = FALSE) %in% 1 & values(n0, mat = FALSE) %in% c(31, 52, 71, 95) & !values(woody, mat = FALSE) %in% TRUE & !canopy_cell)   # (to-do 57 step 6: the start rule map)
kind <- rep(NA_integer_, ncell(R)); kind[rule] <- 5L
if (length(rc)) {
  ra <- regrowth_age(as.matrix(N[rc]), years, rg$lag, rg$share, rg$nonforest_years, cutoff = cut_all[rc]); hit <- !is.na(ra)
  kind[rc[hit]] <- 1L
  va <- values(A, mat = FALSE); was <- va[rc[hit]]; va[rc[hit]] <- ra[hit]; A <- setValues(A, va)
  say("Regrowing forest: %d of %d cells that are forest only by the any-year rule take their age from NLCD (median %s years, was %s; the rest keep the %s age)",
      sum(hit), length(rc), if (any(hit)) as.integer(stats::median(ra[hit])) else "-", if (any(hit)) as.integer(stats::median(was)) else "-", asrc)
  # to-do 57 step 5: a regrowing cell starts in its type's disturbed class (Disturbed: <type>, Id 2000 + the type's), as a cell burned
  # in the historical run would be, and returns to its type when stage 6's maps show NLCD forest; its age is the years since the
  # disturbance (from the latest fire perimeter where one dates it, else the regrowth age). Setting DisturbedStart (regrowth-age.csv)
  di <- rc[hit]; pid <- values(S, mat = FALSE)[di]; did <- 2000L + as.integer(pid)
  if (length(di) && rg$disturbed_start != "None") {
    if (!all(did %in% as.integer(scl$Id))) {
      say("Regrowing forest: the library has no disturbed classes (Disturbed: <type>, library update 1.4); %d cells start as forest", length(di))
    } else {
      # each cell's window: its forest type's in its ecodivision (src/post-disturbance.R)
      source(pkg_file("src", "post-disturbance.R")); pnm <- scl$Name[match(pid, as.integer(scl$Id))]; enm <- stl$Name[match(values(P, mat = FALSE)[di], as.integer(stl$Id))]
      res5 <- pd_resolve(read_default("transitions", "post-disturbance-settings.csv"), unique(pnm), rep(TRUE, length(unique(pnm))), unique(enm))
      win <- as.integer(res5$Window[match(paste(pnm, enm), paste(res5$Parent, res5$Ecodivision))])
      check(STAGE, "every regrowing cell has a post-disturbance window for its type and ecodivision", !anyNA(win), sprintf("%d cells without one", sum(is.na(win))))
      fpf <- read_data_sources("FirePerimeterHistoryFile", optional = TRUE)$FirePerimeterHistoryFile; lf <- rep(NA_integer_, length(di))
      if (!is.na(fpf)) { fp <- read_fire_perimeters(fpf, y0 - max(win, na.rm = TRUE), y0)
        if (nrow(fp)) { fp <- sf::st_make_valid(sf::st_transform(fp, crs(R))); lf <- as.integer(values(rasterize(vect(fp), R, field = "yr", fun = "max"), mat = FALSE)[di]) } }
      dst <- disturbed_start(ra[hit], lf, y0, rg$lag, win, rg$disturbed_start)
      vs <- values(S, mat = FALSE); vs[di[dst$use]] <- did[dst$use]; S <- setValues(S, vs)
      kind[di[dst$use]] <- 2L
      va <- values(A, mat = FALSE); va[di[dst$use]] <- dst$age[dst$use]; A <- setValues(A, va)
      say("Disturbed at the start (DisturbedStart %s): %d of the %d regrowing cells start in their type's disturbed class, %d dated by a fire perimeter of %d-%d (median %s years since the fire)%s",
          rg$disturbed_start, sum(dst$use), length(di), sum(dst$use & dst$dated), y0 - max(win, na.rm = TRUE), y0,
          if (any(dst$use & dst$dated)) as.integer(stats::median(dst$age[dst$use & dst$dated])) else "-", if (is.na(fpf)) " (no fire perimeter file)" else "")
    }
  }
}
# reforestation (to-do 57 step 4; user 2026-11-12): a natural cell not forest at the start that NLCD later shows as forest (two years
# running, then in 2/3 of the years after) starts as its start-year class, not forest, when its potential vegetation (LANDFIRE BpS
# 2020) is not forest (encroachment), or is forest and its first forest comes at or after its cutoff (slow recovery). Stage 6's
# Reforestation transition then takes it to forest in the year NLCD does. Cells a fire perimeter starts disturbed keep that; woody
# wetlands stay forested wetland; flickering cells and cells on other potential (water, fill) keep the any-year rule's forest.
# ReforestType: the forest type every land cell would reach (its own where it starts as forest or disturbed, the any-year rule's
# where it reforests, else its neighbours'), for stage 6's type gates and the projection. BpsForestShare: the share of each cell's
# 30 m pixels on forest potential (a projection covariate, step 8).
vS <- values(S, mat = FALSE); typ_all <- ifelse(vS >= 100 & vS <= 999, vS, ifelse(vS >= 2100 & vS <= 2999, vS - 2000L, NA_integer_))
n_rf <- 0L
if (ro$enabled) {
  bf <- read_data_sources("BpsFile", optional = TRUE)$BpsFile
  if (is.na(bf)) fail("Reforestation Options: the reforestation transition is on and needs LANDFIRE BpS (Data Sources: BpsFile; a Data Download fetches it), or turn it off")
  b30 <- crop_to(rast(bf)); levels(b30) <- NULL; lk <- bps_lookup(); POT <- c("forest", "non-forest", "other")
  b30 <- classify(b30, cbind(lk$VALUE, match(bps_potential(lk$VALUE, lk, ro$riparian_as), POT)), others = 3L)
  Bp <- mask(project(b30, R, method = "mode"), m); Bf <- mask(project(ifel(b30 == 1, 1, 0), R, method = "average"), m)
  v0a <- values(n0, mat = FALSE); vW <- values(W, mat = FALSE)
  cand <- which(vS >= 100 & vS <= 999 & v0a %in% c(31, 52, 71, 95) & !values(woody, mat = FALSE) %in% TRUE & !(v0a == 95 & vW %in% c(90, 91)) & !canopy_cell)
  if (length(cand)) {
    pot <- POT[values(Bp, mat = FALSE)[cand]]; pot[is.na(pot)] <- "other"
    pk <- reforest_pick(as.matrix(N[cand]), years, pot, cut_all[cand], rg$share); rf <- cand[pk$reforest]; n_rf <- length(rf)
    if (n_rf) kind[rf] <- ifelse(pot[pk$reforest] == "non-forest", 4L, 3L)
    if (n_rf) { v0 <- v0a[rf]
      vS[rf] <- ifelse(v0 %in% c(52, 71), values(G, mat = FALSE)[rf], ifelse(v0 == 95, vW[rf], v0)); S <- setValues(S, vS)
      va <- values(A, mat = FALSE); va[rf] <- 0; A <- setValues(A, va) }
    rd <- data.table(eco = eco_nm[cand], pot, first = pk$first, rf = pk$reforest)
    say("Reforestation: %d of %d natural cells forest only by the any-year rule start as their start-year class (%d on BpS non-forest, %d on BpS forest at or after the cutoff; median first forest %s years after the start); %d stay forest (%d on BpS forest before the cutoff, %d flicker or never forest two years running, %d on other BpS)",
        n_rf, length(cand), sum(pk$reforest & pot == "non-forest"), sum(pk$reforest & pot == "forest"), if (n_rf) as.integer(stats::median(pk$first[pk$reforest])) else "-",
        length(cand) - n_rf, sum(pk$persistent & pot == "forest" & pk$first < cut_all[cand]), sum(!pk$persistent & pot != "other"), sum(pot == "other"))
    for (e in unique(rd$eco[rd$rf])) say("  %s: %d cells reforest (%d encroachment, %d slow recovery)", e, sum(rd$rf & rd$eco == e), sum(rd$rf & rd$eco == e & rd$pot == "non-forest"), sum(rd$rf & rd$eco == e & rd$pot == "forest"))
  }
  fBf <- write_raster(Bf, "BpsForestShare.tif", "FLT4S")
}
tt <- table(typ_all); ft0 <- if (length(tt)) as.integer(names(tt)[which.max(tt)]) else 220L   # (no forest at all: Douglas-fir)
ft <- setValues(rast(R), typ_all); ft <- fill_modal(mask(ft, m), m, ft0)
fRT <- write_raster(ft, "ReforestType.tif")
# how each natural cell forest only by the any-year rule starts (to-do 57 step 6, Build Figures): 1 forest with the NLCD regrowth age,
# 2 disturbed at the start (fire-dated), 3 reforests later on BpS forest (slow recovery), 4 reforests later on BpS non-forest
# (encroachment), 5 forest with the CMS or TreeMap age (flickers, or first forest late on other potential, or reforestation off);
# and the year NLCD first shows it as forest two years running
# 6 (Forest Cover: tree canopy): forest from the start by its start-year canopy cover, with the CMS or TreeMap age
if (length(rule) || any(canopy_cell)) { kv <- rep(NA_integer_, ncell(R)); fv <- rep(NA_integer_, ncell(R))
  if (length(rule)) { ffy <- reforest_pick(as.matrix(N[rule]), years, "other", Inf)$first; kv[rule] <- kind[rule]; fv[rule] <- as.integer(y0 + ffy) }
  kv[canopy_cell] <- 6L
  fSR <- write_raster(setValues(rast(R), kv), "StartRule.tif", "INT1U"); if (length(rule)) fFY <- write_raster(setValues(rast(R), fv), "FirstForestYear.tif", "INT2U")
  if (length(rule)) say("Start of the %d natural cells forest only by the any-year rule: %s", length(rule), paste(sprintf("%s %d", c("regrowth age", "disturbed", "slow recovery", "encroachment", "source age"),
      tabulate(kind[rule], 5)), collapse = ", ")) }
forest <- (S >= 100 & S <= 999) | S == 91
# chaparral (to-do 39, 2026-11-06: it grows by age since fire): the years since the last interagency fire perimeter of 1900 to the start
# year over the cell's centre; never burned since 1900: the start year - 1900 (user decision; on the age curve's plateau)
# The sage family the same way (to-do 39 step 8, 2026-11-08: its shrubs regrow over decades after fire; defaults/stockflow/
# shrub-age.csv), except that a cell never burned since 1900 takes its class's mature age (AgeMax), since sagebrush is still
# recovering at the start year - 1900
shrub_age <- read_default("stockflow", "shrub-age.csv")[StateClassId %in% scl$Name]
AGE_CLS <- c("Shrubland: Chaparral", shrub_age$StateClassId)
age_id <- as.integer(scl$Id[match(intersect(AGE_CLS, scl$Name), scl$Name)])
vS0 <- values(S, mat = FALSE); isC <- vS0 %in% age_id
if (any(isC, na.rm = TRUE)) {
  fpf <- read_data_sources("FirePerimeterHistoryFile", optional = TRUE)$FirePerimeterHistoryFile
  last <- rep(NA_real_, ncell(R))
  if (!is.na(fpf)) { fp <- read_fire_perimeters(fpf, 1900, y0); fp <- sf::st_make_valid(sf::st_transform(fp, crs(R)))
    if (nrow(fp)) last <- values(rasterize(vect(fp), R, field = "yr", fun = "max"), mat = FALSE) }
  cn <- scl$Name[match(vS0, as.integer(scl$Id))]
  mature <- ifelse(cn %in% shrub_age$StateClassId, pmax(y0 - 1900, as.integer(shrub_age$AgeMax[match(cn, shrub_age$StateClassId)])), y0 - 1900)
  ca <- ifelse(is.na(last), mature, y0 - last); va <- values(A, mat = FALSE); va[which(isC)] <- ca[which(isC)]; A <- setValues(A, va)
  for (k in intersect(AGE_CLS, unique(cn[which(isC)]))) { i <- which(isC & cn == k)
    say("%s age: %d cells; %.0f%% burned since 1900 (median %s years since fire), the rest %d years old%s", sub("^Shrubland: ", "", k), length(i),
        100 * mean(!is.na(last[i])), if (any(!is.na(last[i]))) as.integer(stats::median(ca[i][!is.na(last[i])])) else "-", as.integer(mature[i[1]]),
        if (is.na(fpf)) " (no fire perimeter file)" else "") }
}
progressBar()

# ---- per ecodivision x forest class: replacement-fire return interval and mean gNATSGO soil carbon ---------------------
fri <- lc("LF16_FRI_200.csv")
Fr <- classify(crop_to(rast(src$FriFile)), cbind(as.integer(fri$Value), ifelse(fri$FRI_REPLAC > 0, as.numeric(fri$FRI_REPLAC), NA)), others = NA)
Fr <- project(Fr, R, method = "average")
# the interval of replacement and mixed-severity fire together (Carbon Method: Spin-up Fire Return Interval, an alternative for an
# ensemble member, 2026-12-05): the two yearly rates add, so the interval is 1 / (1/replacement + 1/mixed); a setting with one of
# the two has that one's interval
fri_rm <- { a <- ifelse(fri$FRI_REPLAC > 0, 1 / as.numeric(fri$FRI_REPLAC), 0); b <- ifelse(fri$FRI_MIXED > 0, 1 / as.numeric(fri$FRI_MIXED), 0); ifelse(a + b > 0, 1 / (a + b), NA) }
Frm <- project(classify(crop_to(rast(src$FriFile)), cbind(as.integer(fri$Value), fri_rm), others = NA), R, method = "average")
# gNATSGO soc 0-999 (g C/m2): 0 and its undeclared no-data value (-1920, the CONUS median: ocean and unmapped areas) are missing
So <- crop_to(rast(src$SoilCarbonFile)); So <- classify(So, cbind(-Inf, 0, NA), include.lowest = TRUE); So <- project(So, R, method = "average") * 0.01
z <- data.table(P = values(P, mat = FALSE), S = values(S, mat = FALSE), fri = values(Fr, mat = FALSE), frm = values(Frm, mat = FALSE), soil = values(So, mat = FALSE))[!is.na(P) & S >= 100 & S <= 999]
z[, `:=`(StratumId = stl$Name[match(P, as.integer(stl$Id))], StateClassId = scl$Name[match(S, as.integer(scl$Id))])]
ri <- z[!is.na(fri), .(ReturnInterval = as.integer(round(mean(fri))), Cells = .N), by = .(StratumId, StateClassId)]
st <- z[!is.na(soil) & soil > 0, .(SoilTarget = round(mean(soil), 2), Cells = .N), by = .(StratumId, StateClassId)]
fc <- unique(z[, .(StratumId, StateClassId)])
# An ecodivision x class whose cells have no replacement-fire interval on the LANDFIRE map (a few cells of a rare type, all on a
# setting with no replacement fire) takes the median of its class in the other ecodivisions, or of every class: the rule stage 3
# uses for a class it has no interval for (Olympic NP + NF Build, 2026-11-20: 21 of 22 had one, and the Build stopped here).
ri_fill <- fc[!ri, on = .(StratumId, StateClassId)]
if (nrow(ri_fill) && nrow(ri)) {
  ri_fill[, Cells := z[.SD, on = .(StratumId, StateClassId), .N, by = .EACHI]$N]
  ri_fill[, ReturnInterval := vapply(StateClassId, function(k) { v <- ri[StateClassId == k, ReturnInterval]; as.integer(round(median(if (length(v)) v else ri$ReturnInterval))) }, 1L)]
  say("Return intervals: %d ecodivision x class with no replacement-fire interval on the map take the median of their class elsewhere (or of every class): %s",
      nrow(ri_fill), paste(sprintf("%s / %s (%d cells) %d yr", ri_fill$StratumId, ri_fill$StateClassId, ri_fill$Cells, ri_fill$ReturnInterval), collapse = "; "))
  ri <- rbind(ri, ri_fill[, .(StratumId, StateClassId, ReturnInterval, Cells)]) }
# replacement and mixed-severity fire: the same mean over the cells; an ecodivision x class with none on the map takes the median of
# its class elsewhere, else its replacement interval. Never longer than the replacement interval (the cells averaged can differ).
rim <- z[!is.na(frm), .(m = mean(frm)), by = .(StratumId, StateClassId)]
ri[, ReturnIntervalMixed := rim$m[match(paste(StratumId, StateClassId), paste(rim$StratumId, rim$StateClassId))]]
ri[is.na(ReturnIntervalMixed), ReturnIntervalMixed := vapply(StateClassId, function(k) { v <- rim[StateClassId == k, m]; if (length(v)) median(v) else NA_real_ }, 1)]
ri[, ReturnIntervalMixed := as.integer(pmax(1, round(pmin(ReturnIntervalMixed, ReturnInterval, na.rm = TRUE))))]
setcolorder(ri, c("StratumId", "StateClassId", "ReturnInterval", "ReturnIntervalMixed", "Cells"))
progressBar()

# ---- checks -----------------------------------------------------------------------------------------------------------
vS <- values(S, mat = FALSE); vP <- values(P, mat = FALSE); v0 <- values(n0, mat = FALSE); vA <- values(A, mat = FALSE); vF <- values(forest, mat = FALSE)
check(STAGE, "every land cell has a state class", !any(!is.na(vP) & is.na(vS)), sprintf("%d land cells without one", sum(!is.na(vP) & is.na(vS))))
miss <- raster_ids_in_list(S, "StateClass")
check(STAGE, "state class values are stsim State Class Ids", !length(miss), if (length(miss)) paste("not in the list:", paste(miss, collapse = ", ")) else "")
lu <- !is.na(v0) & v0 %in% c(11, 12, 21:24, 81, 82)
check(STAGE, "start-year developed, agriculture, water and ice keep their class", all(vS[lu] == v0[lu]), sprintf("%d cells", sum(lu)))
vC <- vS %in% age_id; vD <- !is.na(vS) & vS >= 2000   # disturbed classes (to-do 57 step 5): age = years since the disturbance
bad_age <- which((vF %in% 1 & !(vA >= 1)) | (vD & !(vA >= 1)) | (vF %in% 0 & !vC & !vD & !(vA == 0)) | (vC & !(vA >= 0 & vA <= max(y0 - 1900, as.integer(shrub_age$AgeMax)))))
check(STAGE, "forest and disturbed cells have an age of at least 1, chaparral and the sage family their years since fire and other cells 0", !length(bad_age),
      if (length(bad_age)) { b <- data.table(S = vS[bad_age], A = vA[bad_age])[, .(n = .N, ages = paste(range(A, na.rm = TRUE), collapse = "-")), by = S]
        paste(sprintf("%s: %d cells, age %s", scl$Name[match(b$S, as.integer(scl$Id))], b$n, b$ages), collapse = "; ") } else "")
check(STAGE, "every forest ecodivision x class has a return interval", nrow(ri) == nrow(fc), sprintf("%d of %d", nrow(ri), nrow(fc)))
say("Forest cells: %d (%.1f%% of land); natural cells made forest by the any-year rule: %d; by tree canopy cover: %d; developed/ag/water/ice kept: %d",
    sum(vF == 1, na.rm = TRUE), 100 * mean(vF[!is.na(vP)] == 1), sum(!is.na(v0) & !(v0 %in% 41:43) & vS >= 100 & vS <= 999 & !lu & !canopy_cell, na.rm = TRUE), sum(canopy_cell), sum(lu))
# ---- forest area against FIA (src/forest-cover.R; user 2026-11-18: a check after a Build, to tune the Forest Cover settings) ------
# FIA's forest share of the study area's land (the newest visit of each plot inside it, the last 12 inventory years) beside the
# Build's in the start year. FIA keeps a burned or cut stand as forest land, so the Build's disturbed classes count as forest here.
# Not a pass or fail: the years differ (FIA's are recent, the Build's is the start year) and the estimate is approximate.
fa_tab <- tryCatch({
  dmf <- read_data_sources("FiaDataMartFolder", optional = TRUE)$FiaDataMartFolder
  if (is.na(dmf)) { say("Forest area check: no FIA DataMart Folder (Data Sources), so the Build's forest area is not compared with FIA"); NULL } else {
    if (!is.null(fia_pl)) pl <- fia_pl else {   # (the stand age block above has read them)
      bx <- as.vector(ext(project(as.polygons(ext(R), crs = crs(R)), "EPSG:4269")))[c(1, 3, 2, 4)]; pl <- fia_plots_box(dmf, bx)
      if (nrow(pl)) pl <- pl[!is.na(extract(P, project(as.matrix(pl[, .(LON, LAT)]), from = "EPSG:4269", to = crs(P)))[[1]])] }
    fi <- fia_forest_share(pl, fia_conds(dmf, pl))
    landc <- !is.na(vP) & !(vS %in% c(11, 12)); pc <- function(k) sum(k & landc, na.rm = TRUE) / sum(landc)
    b_for <- pc(vF %in% 1 | (vS >= 2091 & vS <= 2999)); n_for <- pc(v0 %in% c(41:43, 90)); verdict <- forest_area_verdict(b_for, fi$share, fi$se)
    if (is.na(fi$share)) say("Forest area check: %d FIA plots in the study area, too few to compare (the Build: %.1f%% of the land is forest in %d)", fi$plots, 100 * b_for, y0) else
      say("Forest area check: the Build starts with forest on %.1f%% of the land, water and ice left out (%d; the modal NLCD of that year %.1f%%); FIA has %.1f%% (s.e. %.1f; %d plots, newest visits %d-%d): %s. FIA's years are later than the start year, and its plot locations are approximate",
          100 * b_for, y0, 100 * n_for, 100 * fi$share, 100 * fi$se, fi$plots, fi$from, fi$to, verdict)
    data.table(Source = c(sprintf("The Build, %d (forest, forested wetland and disturbed forest)", y0), sprintf("Annual NLCD %d on the model grid (forest and woody wetland)", y0), "FIA forest land"),
               ForestPercent = round(100 * c(b_for, n_for, fi$share), 1), StdError = c(NA, NA, round(100 * fi$se, 1)), Plots = c(NA, NA, fi$plots),
               Note = c(verdict, if (fo$definition == "canopy") sprintf("before the any-year and canopy rules (Forest Cover: canopy %g%%, %s, %s)", fo$threshold, if (fo$gate == "bps") "on BpS forest" else "anywhere", if (fo$rule == "area") "area-matched" else sprintf("cell share %g", fo$share)) else "before the any-year rule",
                        if (is.na(fi$share)) "too few plots" else sprintf("newest visit of each plot, %d-%d (median %d); a ratio over plots, not FIA's stratified estimate", fi$from, fi$to, fi$median))) } },
  error = function(e) { say("Forest area check not made (%s)", conditionMessage(e)); NULL })
say("Return intervals: %d cells, %d-%d yr (median %d); with mixed-severity fire %d-%d yr (median %d); gNATSGO soil targets: %d cells, median %.0f Mg C/ha",
    nrow(ri), min(ri$ReturnInterval), max(ri$ReturnInterval), as.integer(median(ri$ReturnInterval)),
    min(ri$ReturnIntervalMixed), max(ri$ReturnIntervalMixed), as.integer(median(ri$ReturnIntervalMixed)), nrow(st), median(st$SoilTarget))
progressBar()

# ---- outputs ----------------------------------------------------------------------------------------------------------
fS <- write_raster(S, "StateClass.tif"); fA <- write_raster(A, "StandAge.tif")
row <- ic[1]; row$StateClassFileName <- fS; row$AgeFileName <- fA
saveDatasheet(scn, as.data.frame(row), "stsim_InitialConditionsSpatial")
write_ds(data.frame(Year = years, FileName = nl_files), "OutputNlcdAnnual")
write_ds(data.frame(ForestTypeFileName = write_raster(Fz, "ForestType.tif"), GrassShrubFileName = write_raster(G, "GrassShrubType.tif"),
                    WetlandFileName = write_raster(W, "WetlandType.tif"), EverForestFileName = write_raster(mask(ever_forest, m), "EverForest.tif", datatype = "INT1U"),
                    ReforestTypeFileName = fRT, BpsForestShareFileName = if (exists("fBf")) fBf else NA_character_,
                    StartRuleFileName = if (exists("fSR")) fSR else NA_character_, FirstForestYearFileName = if (exists("fFY")) fFY else NA_character_),
         "OutputLandCoverLayers")
write_ds(ri, "OutputReturnInterval"); write_ds(st, "OutputSoilTarget")
# how each forest type's stand ages were set (a library made before lucasCore 1.6.0 has no such sheet until it is opened in Studio)
if (nrow(age_tab)) tryCatch(write_ds(age_tab, "OutputStandAge"), error = function(e) say("Stand Age Summary not written (%s): reopen the library in SyncroSim Studio so it adds the table", conditionMessage(e)))
# the share of forest by age class in the start year: the age map, the study area's FIA plots and the Build (Build Figures draws it),
# for all forest and for each forest type with at least 10 plots; and the groups of the FIA matching when it ran
tryCatch({
  dist1 <- function(src, ft, a, w = rep(1, length(a)), n) { d <- age_distribution(a, w); k <- !is.na(a) & a >= 1
    cbind(data.table(Source = src, ForestType = ft, Number = n, MedianAge = if (any(k)) round(age_quantile(a[k], w[k], 0.5)) else NA_real_), d[, .(AgeClass, Percent = round(Percent, 2))]) }
  ffin <- vF %in% 1; tyf <- ifelse(vS >= 100 & vS <= 999, vS, NA); fp <- if (is.null(fia_age)) NULL else fia_age$plots
  types <- if (is.null(fp)) integer() else fp[!is.na(Group), .N, by = Group][N >= 10 & Group %in% tyf[ffin], Group]
  ad <- list(dist1("Age map", "All forest", map_age[fa], n = sum(fa)), dist1("The Build", "All forest", vA[ffin], n = sum(ffin)))
  if (!is.null(fp) && nrow(fp)) ad[[length(ad) + 1]] <- dist1("FIA plots", "All forest", fp$Age, fp$Weight, nrow(fp))
  for (g in types) { nm <- scl$Name[match(g, as.integer(scl$Id))]; km <- fa & tyf %in% g; kb <- ffin & tyf %in% g
    ad <- c(ad, list(dist1("Age map", nm, map_age[km], n = sum(km)), dist1("The Build", nm, vA[kb], n = sum(kb)), dist1("FIA plots", nm, fp[Group %in% g, Age], fp[Group %in% g, Weight], fp[Group %in% g, .N]))) }
  write_ds(rbindlist(ad), "OutputStandAgeDistribution")
  if (!is.null(fia_tab) && nrow(fia_tab)) write_ds(fia_tab, "OutputStandAgeFia") },
  error = function(e) say("Stand Age Distribution not written (%s): reopen the library in SyncroSim Studio so it adds the table", conditionMessage(e)))
# the rule that set each forest cell's age (1 raster, 2 forest type value, 3 earlier age map, 4 unburned forest of its type, 5 the age
# map) and the centre pixel's age: stage 6 gives the stands cut between the start year and the age map's year the same rules
tryCatch(write_ds(data.frame(RuleFileName = write_raster(setValues(rast(R), match(aa$rule, names(AGE_RULES))), "StandAgeRule.tif", "INT1U"),
                            PixelAgeFileName = write_raster(mask(A_px, m), "StandAgePixel.tif", "INT2U")), "OutputStandAgeMap"),
         error = function(e) say("Stand Age Maps not written (%s): reopen the library in SyncroSim Studio so it adds the table", conditionMessage(e)))
# Forest Cover = tree canopy: the share of each cell's pixels that pass the rule, and the cells it made forest by forest type
if (exists("fCS")) tryCatch({ write_ds(data.frame(CanopyShareFileName = fCS, Threshold = fo$threshold, Gate = unname(FOREST_GATE[fo$gate]), CellShare = if (fo$rule == "area") NA_real_ else fo$share, Cells = sum(canopy_cell)), "OutputForestCoverMap")
  if (nrow(fc_tab)) write_ds(fc_tab, "OutputForestCover") }, error = function(e) say("Forest Cover outputs not written (%s): reopen the library in SyncroSim Studio so it adds the tables", conditionMessage(e)))
if (!is.null(fa_tab)) tryCatch(write_ds(fa_tab, "OutputForestAreaCheck"), error = function(e) say("Forest Area Check not written (%s): reopen the library in SyncroSim Studio so it adds the table", conditionMessage(e)))
summ <- data.table(S = vS, A = vA)[!is.na(S), .(Cells = .N, MeanAge = round(mean(A), 1)), by = S][, StateClassId := scl$Name[match(S, as.integer(scl$Id))]]
write_ds(summ[order(-Cells), .(StateClassId, Cells, MeanAge)], "OutputStateClassSummary")
progressBar()
finish_checks()
stage_done()
progressBar(type = "end")
