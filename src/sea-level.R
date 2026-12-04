# =============================================================================
# sea-level.R - coastal marsh drowning by sea-level rise in projections, from NOAA's marsh migration maps (to-do 2; stage 11)
# =============================================================================
# Design (to-do 2 doc "Sea-level rise in projections", 2026-12-01; tests dev/sea-level/01-sabine-noaa-test.R, 02-sabine-anchored.R):
#   - Relative sea level by decade at the study area's nearest coastal 1-degree point, Sweet et al. 2022 (defaults/sea-level, land
#     motion included), for the chosen scenario (0.3-2.0 m by 2100; blank = by the SSP) and percentile.
#   - NOAA Sea Level Rise Viewer marsh migration maps (C-CAP based, 10 m, a map per half foot of rise above MHHW, 0-10 ft; cloud-
#     optimized GeoTIFFs by state) say what each pixel becomes. The start year's landscape is the 0 ft map: each later year is read at
#     the rise since the start less the accretion since then. (Reading the maps at sea level above the 1983-2001 datum put Sabine NWR's
#     2024 start 45 km2 of marsh short of the record: NOAA's lidar surface is newer than the datum and holds the accretion until then.)
#   - Each pixel's step: the first half-foot map at which it is water (or shore, before water). A change is spread evenly over its
#     half-foot band (the maps hold no finer elevation), so the area changes smoothly with the rise.
#   - Accretion (blank = from the record): a hindcast of the same rule from 1992 to the Build's historical end against the Build's
#     annual NLCD: the lowest rate whose implied marsh loss is no more than the record's loss of emergent herbaceous wetland (95) to
#     open water and barren (slr_record_drowning; from 2026-12-02 the loss, not the net change, which migration gains offset). All three
#     Louisiana refuges tested gave 7-8 mm a year, about each area's past rate of rise (on the net change; not rerun on the loss).
#   - Marsh and other wetland to water, and marsh to shore (Barren), placed on the model grid by rank as whole cells, as stage 6 places
#     the historical water change.
#   - Marsh migration (2.5, user 2026-12-01; the Sea Level page's Migration, blank = on): dry land (NOAA's upland, cropland and pasture
#     included: "Farmland too") that the maps turn to salt or brackish marsh becomes Wetland Change: to Estuarine Emergent, and to fresh
#     marsh, to Palustrine Emergent; forested and fresh wetland that turns to salt marsh (ghost forest) becomes Estuarine Emergent too.
#     The plants die in place (wetland-change-carbon.R wcc_rows). Developed land does not migrate (NOAA holds it as it is, and the model
#     has no pathway). Upland the maps turn to forested wetland, or straight to shore, is not placed.
#   - Migration lag (user 2026-12-02, "fit it on the historical just like drowning"): the maps' first half foot holds land already at
#     marsh height but still dry or wooded (Dorchester County, MD: 304 km2 at 0.5 ft against 30-50 km2 at each later step), so the
#     maps read at the full rise turn far more land to marsh than the record shows (Dorchester 1992-2023: 320 km2 against 16 km2 in the
#     annual NLCD). Migration is read at the rise less its own rate, fitted as accretion is: the slowest rate whose implied migration
#     from 1992 to the historical end is no more than the record's (slr_record_migration). Without the Build's NLCD, the accretion rate.
# =============================================================================
SLR <- list(ft = 0.3048, step = 0.5, max_ft = 10, epoch = 1992L, water = 21L, shore = 19L, marsh = c(13L, 14L, 15L, 17L, 18L), nodata = 0L,
            url = "/vsicurl/https://chs.coast.noaa.gov/htdata/Inundation/SLR/BulkDownload/Marsh_Migration/Regional/%s/%s_MarshMigration_%02d.tif",
            states = c("AL", "CA", "CT", "DC", "DE", "FL", "GA", "LA", "MA", "MD", "ME", "MS", "NC", "NH", "NJ", "NY", "OR", "PA", "RI", "SC", "TX", "VA", "WA"),
            scenarios = c("0.3", "0.5", "1.0", "1.5", "2.0"), percentiles = c(LOW = "LOW", MED = "MED", HIGH = "HIGH"),
            # the SSP's median 2100 rise (IPCC AR6: SSP1-2.6 0.44 m, SSP2-4.5 0.56, SSP3-7.0 0.68, SSP5-8.5 0.77) to the nearest Sweet scenario
            ssp = c(ssp126 = "0.5", ssp245 = "0.5", ssp370 = "0.5", ssp585 = "1.0"),
            groups = c(water = "Wetland Change: to Water [Type]", barren = "Wetland Change: to Barren [Type]"),
            # migration (2.5): NOAA's classes (C-CAP codes): dry land (6-12; NOAA's maps hold it as 8), forested and scrub wetland (13, 14,
            # 16), fresh marsh (15) and salt or brackish marsh (17, 18); the groups that carry it
            upland = 6:12, wooded = c(13L, 14L, 16L), fresh = 15L, salt = c(17L, 18L),
            migrate = c(salt = "Wetland Change: to Estuarine Emergent [Type]", fresh = "Wetland Change: to Palustrine Emergent [Type]"),
            # the model's classes migration may take (the Build's pathways also hold Water and Barren to marsh, which stage 6 uses for the
            # record; the maps' migration is not placed on them)
            migrate_from = "^(Forest|Disturbed|Shrubland|Grassland|Agriculture|Wetland): ",
            # the annual NLCD classes the record's migration starts from (slr_record_migration): forest, shrub, grass, farm, woody wetland
            nlcd_migrate_from = c(41L, 42L, 43L, 52L, 71L, 81L, 82L, 90L))

# the Sweet 2022 table (tools/make_sea_level.R)
slr_table <- function(path) data.table::fread(path)

# the coastal grid point nearest a lon/lat (degrees)
slr_point <- function(tab, lon, lat) { g <- unique(tab[, .(Site, Lat, Lon)])
  g$Site[which.min((g$Lat - lat)^2 + ((g$Lon - lon) * cos(lat * pi / 180))^2)] }

# relative sea level (m) above the 1992 level (the 1983-2001 tidal epoch's centre) at a point, scenario ("0.5 - MED") and years
slr_level <- function(tab, site, scenario, years) {
  r <- tab[Site == site & Scenario == scenario]; if (nrow(r) != 1) stop(sprintf("sea level: no single row for %s, %s", site, scenario))
  yc <- grep("^RSL[0-9]{4}$", names(r), value = TRUE); x <- c(SLR$epoch, 2000L, as.integer(substr(yc, 4, 7)))
  y <- c(0, r$Off1992to2000, r$Off1992to2000 + r$Off2000to2005 + as.numeric(unlist(r[, ..yc])))
  if (any(years < min(x) | years > max(x))) stop(sprintf("sea level: years outside %d-%d", min(x), max(x)))
  stats::approx(x, y, xout = years)$y / 100 }

# the Sea Level page (single row). Blank = off; scenario blank = by the SSP; percentile blank = median; accretion blank = from the record
slr_options <- function(x, ssp = NA_character_) {
  x <- data.table::as.data.table(x); g <- function(k) if (nrow(x) && k %in% names(x)) x[[k]][1] else NA
  on <- isTRUE(as.logical(g("Enabled"))) || identical(suppressWarnings(as.integer(g("Enabled"))), -1L)
  sc <- as.character(g("Scenario")); if (!is.na(sc)) sc <- if (grepl("^[1-5]$", sc)) SLR$scenarios[as.integer(sc)] else sub("^([0-9.]+).*", "\\1", sc)
  if (is.na(sc) || !nzchar(sc)) { k <- tolower(gsub("[^A-Za-z0-9]", "", as.character(ssp))); sc <- if (k %in% names(SLR$ssp)) SLR$ssp[[k]] else NA_character_ }
  if (on && (is.na(sc) || !sc %in% SLR$scenarios)) stop(sprintf("Sea Level: choose a scenario (no default for climate scenario '%s')", ssp))
  pc <- toupper(as.character(g("Percentile"))); if (!is.na(pc) && grepl("^[1-3]$", pc)) pc <- unname(SLR$percentiles)[as.integer(pc)]
  pc <- if (is.na(pc) || !nzchar(pc)) "MED" else sub("^(LOW|MED|HIGH).*", "\\1", sub("^MEDIAN", "MED", pc))
  if (!pc %in% SLR$percentiles) stop(sprintf("Sea Level: percentile '%s' is not low, median or high", pc))
  acc <- suppressWarnings(as.numeric(g("Accretion"))); if (!is.na(acc) && (acc < 0 || acc > 30)) stop("Sea Level: accretion must be 0-30 mm a year")
  # the rate from the record, slowed or sped up (user 2026-12-01): a percentage of it, 0-200 (blank = 100); ignored when a rate is set
  pct <- suppressWarnings(as.numeric(g("AccretionPercent"))); if (is.na(pct)) pct <- 100
  if (pct < 0 || pct > 200) stop("Sea Level: the accretion percentage must be 0-200 (100 = the rate from the record)")
  # migration onto upland, blank = on (the to-do 2 design: "Marsh migration onto upland: on")
  mg <- g("Migration"); migrate <- is.na(mg) || isTRUE(as.logical(mg)) || identical(suppressWarnings(as.integer(mg)), -1L)
  list(on = on, scenario = if (is.na(sc)) NA_character_ else sprintf("%s - %s", sc, pc), accretion = acc, percent = pct, migrate = migrate) }

# the half-foot steps needed to cover net rises up to `net_m` (m)
slr_steps <- function(net_m) seq(0, min(SLR$max_ft, ceiling(max(0, net_m, na.rm = TRUE) / SLR$ft / SLR$step) * SLR$step), by = SLR$step)

# per pixel, from its classes at each step (a matrix, pixels x steps, steps in order from 0): the step index (1-based) at which it
# first becomes water (lw) and, for a marsh pixel, first leaves marsh (lm, to shore or water) and first is shore (ls). Migration: the
# step at which dry land, or forested or fresh wetland, first is salt marsh (le), and dry land first is fresh marsh (lp, when before le).
# A pixel that migrated can then go to shore (ls, after it migrated) and to water (lw). 0 = never in the steps read (for le and lp, also
# when water came first); NA where the pixel has no class at 0 ft
slr_pixel_steps <- function(V) slr_steps_from_firsts(slr_pixel_firsts(V), ncol(V))

# what slr_pixel_steps needs, per pixel: its class at 0 ft (v0) and the step index (1-based, 0 = never) at which it first is water (fw),
# mapped but not marsh (fm), shore (fs), salt marsh (fe) and fresh marsh (fp). Over the first n steps the first steps are these, with any
# past n set to 0, so one read of all 21 maps (the 30 m file, slr_build_30m) serves every scenario's steps
slr_pixel_firsts <- function(V) {
  first <- function(m) { k <- max.col(m, ties.method = "first"); k[!rowSums(m)] <- 0L; as.integer(k) }
  V[is.na(V)] <- SLR$nodata; n <- nrow(V)
  data.table::data.table(v0 = as.integer(V[, 1]), fw = first(V == SLR$water), fm = first(matrix(!(V %in% SLR$marsh) & V != SLR$nodata, n)),
    fs = first(V == SLR$shore), fe = first(matrix(V %in% SLR$salt, n)), fp = first(V == SLR$fresh)) }

# the change steps of slr_pixel_steps from the first steps (slr_pixel_firsts), over the first n steps
slr_steps_from_firsts <- function(F, n) {
  cut <- function(x) { x <- as.integer(x); x[!is.na(x) & x > n] <- 0L; x }
  v0 <- F$v0; v0[is.na(v0)] <- SLR$nodata; ok <- v0 != SLR$nodata
  lw <- cut(F$fw); lm <- cut(F$fm); ls <- cut(F$fs); le <- cut(F$fe); lp <- cut(F$fp)
  lw[v0 == SLR$water] <- 0L
  marsh0 <- v0 %in% SLR$marsh; lm[!marsh0] <- 0L
  up0 <- v0 %in% SLR$upland; le[!(up0 | v0 %in% c(SLR$wooded, SLR$fresh))] <- 0L
  lp[!up0 | (le > 0 & lp >= le)] <- 0L
  le[lw > 0 & lw < le] <- 0L; lp[lw > 0 & lw < lp] <- 0L
  mig <- ifelse(lp > 0, lp, le)
  ls[!((marsh0 & v0 != SLR$shore) | (mig > 0 & ls > mig)) | (lw > 0 & ls > lw) | (ls == 0)] <- 0L
  out <- data.table::data.table(lw = lw, lm = lm, ls = ls, le = le, lp = lp)
  out[!ok, `:=`(lw = NA_integer_, lm = NA_integer_, ls = NA_integer_, le = NA_integer_, lp = NA_integer_)]; out }

# the share of a half-foot band (step index b, b >= 2: the band (steps[b-1], steps[b]]) that lies in (lo, hi] (m)
slr_band_frac <- function(b, lo, hi, steps) { a <- steps[pmax(b - 1L, 1L)] * SLR$ft; z <- steps[b] * SLR$ft
  pmax(0, pmin(hi, z) - pmax(lo, a)) / pmax(z - a, 1e-12) }

# area-weighted count of pixels changing in (lo, hi] of net rise, from their step indices (0 = never; step 1 is the 0 ft map itself)
slr_changed <- function(k, lo, hi, steps) { k <- k[!is.na(k) & k >= 2L]; if (!length(k)) return(0)
  tb <- tabulate(k, length(steps)); b <- which(tb > 0); sum(tb[b] * slr_band_frac(b, lo, hi, steps)) }

# per model cell: the share of its pixels changing in (lo, hi], for one kind (k: step index per pixel, cell: model cell per pixel, npx:
# pixels per model cell)
slr_cell_share <- function(k, cell, lo, hi, steps, ncell, npx) {
  s <- numeric(ncell); i <- which(!is.na(k) & k >= 2L & !is.na(cell)); if (!length(i)) return(s)
  f <- slr_band_frac(k[i], lo, hi, steps); keep <- f > 0; if (!any(keep)) return(s)
  a <- tapply(f[keep], cell[i][keep], sum); s[as.integer(names(a))] <- as.numeric(a) / npx; s }

# hindcast accretion (mm a year): the lowest rate whose implied marsh loss over `years` (a rise of `rise` m) is no more than the record's
# loss `rec_loss` (pixels, >= 0; a record gain counts as no loss). lm: each pixel's step leaving marsh.
slr_hindcast <- function(lm, rise, years, rec_loss, steps, max_rate = 30) {
  loss <- function(r) slr_changed(lm, 0, max(0, rise - r / 1000 * years), steps)
  if (loss(0) <= rec_loss) return(0)
  if (loss(max_rate) > rec_loss) return(max_rate)
  lo <- 0; hi <- max_rate; for (i in 1:40) { m <- (lo + hi) / 2; if (loss(m) > rec_loss) lo <- m else hi <- m }; hi }

# ---- stage 11: reading the maps and placing the change ----------------------------------------------------------------------------
# NOAA's 10 m maps go onto the national NLCD 30 m grid once per state and region (slr_build_30m), as each pixel's class at 0 ft and its
# first steps (slr_pixel_firsts): the land-cover record, the accretion fit and every other source are 30 m, and the 10 m maps took
# 13 minutes a run to read over Alligator River, NC (572 million pixels a step). The 30 m pixel is the 10 m pixel at its centre
# (nearest neighbour), an unbiased sample of NOAA's classes (a majority rule would over-count each cell's common class and lose the
# narrow shore and marsh edges). Rows are read and written in blocks: one matrix of every step passed R's 2^31 elements and crashed R
# outright on Alligator River (exit code -1073741819).
slr_block_cells <- 1e8                          # values read at a time: about 0.4 GB of integers
SLR_30M_FILE <- "%s_MarshMigration_30m.tif"     # beside the state's 10 m maps: bands v0, fw, fm, fs, fe, fp (255 = no data)
SLR_30M_ORIGIN <- c(-2415585, 3314805)          # the national NLCD grid's top-left corner, EPSG:5070 (download-sources.R NLCD_NATIONAL_EXT)

# the 30 m file of state s from its 21 maps (path(s, k): the map at k ft), written to dest
slr_build_30m <- function(path, s, dest) {
  src <- vapply(seq(0, SLR$max_ft, SLR$step), function(k) path(s, k), "")
  if (!all(file.exists(src))) stop(sprintf("Sea Level: %s lacks NOAA marsh migration maps up to %g ft (%s): run the Data Download again for this study area",
                                            dirname(src[1]), SLR$max_ft, paste(basename(src[!file.exists(src)]), collapse = ", ")), call. = FALSE)
  r0 <- terra::rast(src[1]); b <- terra::ext(terra::project(terra::as.polygons(terra::ext(r0), crs = terra::crs(r0)), "EPSG:5070")); o <- SLR_30M_ORIGIN
  x0 <- o[1] + floor((b$xmin - o[1]) / 30) * 30; x1 <- o[1] + ceiling((b$xmax - o[1]) / 30) * 30
  y1 <- o[2] - floor((o[2] - b$ymax) / 30) * 30; y0 <- o[2] - ceiling((o[2] - b$ymin) / 30) * 30
  td <- tempfile("slr30-"); dir.create(td); on.exit(unlink(td, recursive = TRUE), add = TRUE)
  W <- vapply(seq_along(src), function(i) { f <- file.path(td, sprintf("s%02d.tif", i))
    sf::gdal_utils("warp", src[i], f, options = c("-t_srs", "EPSG:5070", "-te", sprintf("%.0f", c(x0, y0, x1, y1)), "-tr", "30", "30", "-r", "near",
                                                    "-ot", "Byte", "-co", "COMPRESS=DEFLATE", "-co", "TILED=YES", "-multi", "-wo", "NUM_THREADS=ALL_CPUS")); f }, "")
  R <- lapply(W, terra::rast); nc0 <- terra::ncol(R[[1]]); nr0 <- terra::nrow(R[[1]]); bn <- max(1L, floor(slr_block_cells / (nc0 * length(R))))
  out <- terra::rast(R[[1]], nlyrs = 6); names(out) <- c("v0", "fw", "fm", "fs", "fe", "fp")
  part <- sprintf("%s.%d.part.tif", dest, Sys.getpid())
  for (r in R) terra::readStart(r)
  terra::writeStart(out, part, overwrite = TRUE, datatype = "INT1U", NAflag = 255, gdal = c("COMPRESS=DEFLATE", "TILED=YES", "BIGTIFF=IF_SAFER"))
  for (row in seq(1L, nr0, by = bn)) { nr <- min(bn, nr0 - row + 1L)
    V <- vapply(R, function(r) as.integer(terra::readValues(r, row = row, nrows = nr)), integer(nr * nc0)); if (is.null(dim(V))) V <- matrix(V, nrow = 1)
    F <- as.matrix(slr_pixel_firsts(V)); F[F[, 1] == SLR$nodata, ] <- NA_integer_
    terra::writeValues(out, F, row, nr) }
  terra::writeStop(out); for (r in R) terra::readStop(r)
  if (file.exists(dest)) unlink(part) else file.rename(part, dest)   # (another run may have made it meanwhile)
  dest }

# the 30 m file of state s: beside its 10 m maps, made there the first time a run needs it (or in the session's temporary folder
# when that folder cannot be written)
slr_30m <- function(path, s, say = function(...) invisible()) {
  d <- dirname(path(s, 0)); dest <- file.path(d, sprintf(SLR_30M_FILE, s)); if (file.exists(dest)) return(dest)
  if (file.access(d, 2) != 0) { dest <- file.path(tempdir(), sprintf(SLR_30M_FILE, s)); if (file.exists(dest)) return(dest) }
  t0 <- Sys.time(); slr_build_30m(path, s, dest)
  say("Sea level: %s marsh migration maps put on the 30 m grid once (%s), in %.1f min", s, dest, as.numeric(difftime(Sys.time(), t0, units = "mins"))); dest }

# NOAA's maps over the study area, from the 30 m files: each pixel's change steps over `steps` (slr_steps_from_firsts) and its model
# cell (NA off the study area's land), from every state whose map's extent meets the study area (defaults/sea-level/
# noaa-marsh-migration-states.csv). P: the model grid, land: its land cells. Pixels another state's map already gave are skipped.
slr_read <- function(P, land, steps, extents, say = function(...) invisible(), path = function(s, k) sprintf(SLR$url, s, s, round(k * 10))) {
  e <- terra::ext(P); st <- extents[Xmax > e$xmin & Xmin < e$xmax & Ymax > e$ymin & Ymin < e$ymax]
  if (!nrow(st)) return(NULL)
  out <- list(); seen <- integer(); n <- length(steps); px_km2 <- NA_real_
  for (s in st$State) {
    r <- terra::rast(slr_30m(path, s, say)); px_km2 <- prod(terra::res(r)) / 1e6
    w <- terra::intersect(terra::ext(terra::project(terra::as.polygons(e, crs = terra::crs(P)), terra::crs(r))), terra::ext(r)); if (is.null(w)) next
    t0 <- Sys.time(); r <- terra::crop(r, w, snap = "out"); nc0 <- terra::ncol(r); nr0 <- terra::nrow(r); bn <- max(1L, floor(slr_block_cells / (nc0 * 6)))
    same <- terra::same.crs(r, P); blk <- list(); prev <- seen
    terra::readStart(r)
    for (row in seq(1L, nr0, by = bn)) { nr <- min(bn, nr0 - row + 1L)
      v <- terra::readValues(r, row = row, nrows = nr, mat = TRUE)
      keep <- which(!is.na(v[, 1]) & v[, 1] != SLR$nodata); if (!length(keep)) next
      xy <- terra::xyFromCell(r, (row - 1) * nc0 + keep); if (!same) xy <- terra::project(xy, terra::crs(r), terra::crs(P)); cell <- terra::cellFromXY(P, xy)
      ok <- !is.na(cell) & land[pmax(cell, 1L)] & !(cell %in% prev); keep <- keep[ok]; cell <- cell[ok]
      if (!length(keep)) next
      F <- data.table::as.data.table(v[keep, , drop = FALSE]); data.table::setnames(F, c("v0", "fw", "fm", "fs", "fe", "fp"))
      k <- slr_steps_from_firsts(F, n); k[, cell := cell]; blk[[length(blk) + 1]] <- k }
    terra::readStop(r)
    if (!length(blk)) next
    out[[s]] <- data.table::rbindlist(blk); seen <- c(seen, unique(out[[s]]$cell))
    say("Sea level: %s map (NOAA's 10 m maps on the 30 m grid), %d half-foot steps (0-%.1f ft) over the study area, %.1f km2 of mapped pixels, in %.1f min", s, n, max(steps),
        nrow(out[[s]]) * px_km2, as.numeric(difftime(Sys.time(), t0, units = "mins"))) }
  if (!length(out)) return(NULL)
  list(px = data.table::rbindlist(out), px_km2 = px_km2) }

# the record's change in emergent herbaceous wetland (NLCD 95, km2) from `from` to `to`, a linear trend over the Build's annual NLCD on
# the model grid (nlcd: Year, FileName), inside `land`
slr_record_change <- function(nlcd, land, cell_km2, from, to) {
  n <- nlcd[Year >= from & Year <= to]; if (nrow(n) < 5) return(NA_real_)
  a <- vapply(n$FileName, function(f) { v <- terra::values(terra::rast(f), mat = FALSE); sum(v[land] %in% 95L, na.rm = TRUE) * cell_km2 }, 0)
  b <- stats::coef(stats::lm(a ~ n$Year))[[2]]; b * (to - from) }

# the record's marsh migration (km2) from `from` to `to`: land cells (inside `land`) that were dry land, farmland or woody wetland
# (NLCD 41-43, 52, 71, 81, 82, 90) and became emergent herbaceous wetland (95), each end the most common class of three years (the
# annual NLCD flickers between neighbouring classes from year to year); NA with fewer than two years at either end
slr_record_migration <- function(nlcd, land, cell_km2, from, to) slr_record_moved(nlcd, land, cell_km2, from, to, SLR$nlcd_migrate_from, 95L)

# the record's marsh drowning (km2) from `from` to `to`: emergent herbaceous wetland (95) that became open water (11) or barren (31),
# the ends as in slr_record_migration. (User 2026-12-02: the drowning looked far too small. Before, the accretion fit used the net
# change in emergent wetland, so the marsh the record gains by migration hid what it lost: Dorchester 1992-2023 gained 16.5 km2 and
# lost 7.6, a net +11 that read as no loss, and the fit cancelled the whole rise, 6.35 mm a year; on the loss alone, 5.7.)
slr_record_drowning <- function(nlcd, land, cell_km2, from, to) slr_record_moved(nlcd, land, cell_km2, from, to, 95L, c(11L, 31L))

# land cells in class `a_cls` at the start and `z_cls` at the end, km2; each end the most common class of three years (the annual NLCD
# flickers between neighbouring classes); NA with fewer than two years at either end
slr_record_moved <- function(nlcd, land, cell_km2, from, to, a_cls, z_cls) {
  end_class <- function(ys) { f <- nlcd[Year %in% ys, FileName]; if (length(f) < 2) return(NULL)
    terra::values(terra::app(terra::rast(f), "modal", na.rm = TRUE), mat = FALSE) }
  a <- end_class((from - 1L):(from + 1L)); z <- end_class((to - 2L):to); if (is.null(a) || is.null(z)) return(NA_real_)
  sum(land & a %in% a_cls & z %in% z_cls, na.rm = TRUE) * cell_km2 }

# the classes of the model grid at the historical end: the Build's start classes with its historical water change applied in order
# (rows: Timestep, TransitionGroupId, MultiplierFileName of the WaterChange maps; map: per group, destination by source class)
slr_classes_at_end <- function(v0, rows, map) {
  cur <- v0; for (y in sort(unique(rows$Timestep))) { nxt <- cur
    for (i in which(rows$Timestep == y)) { f <- rows$MultiplierFileName[i]; if (is.na(f) || !file.exists(f)) next
      v <- terra::values(terra::rast(f), mat = FALSE); s <- which(v %in% 1L); m <- map[[rows$TransitionGroupId[i]]]; if (is.null(m) || !length(s)) next
      to <- m$to[match(cur[s], m$from)]; nxt[s[!is.na(to)]] <- to[!is.na(to)] }
    cur <- nxt }
  cur }

# each year's whole-cell placement (as stage 6's water change, src/mortality.R mortality_select): per group, the share of each cell
# changing that year; a share on a cell of a class with no pathway in the family (wetland, water, barren) lands on the next-ranked
# cells, a share on a cell outside the family (cropland, developed) is dropped. The family is the classes of the drowning groups
# (`base`); a migration group adds its own source classes (dry land and farmland), so only its share on developed land is dropped.
# Returns the 0/1 vectors by year and group, and a summary.
slr_place <- function(shares, cur, land, map, cell_km2, years, base = unname(SLR$groups)) {
  fam <- unique(unlist(lapply(map[intersect(names(map), base)], function(m) c(m$from, m$to)))); carry <- setNames(numeric(length(map)), names(map)); sel <- list(); summ <- list()
  for (j in seq_along(years)) { room <- as.numeric(land); nxt <- cur
    for (g in names(map)) { sh <- shares[[g]][, j]; m <- map[[g]]; out <- !(cur %in% if (g %in% base) fam else union(fam, m$from)); drop <- sum(sh[out]); sh[out] <- 0
      can <- land & cur %in% m$from; s <- mortality_select(sh, can, rep(TRUE, length(cur)), room, carry[[g]], can); carry[[g]] <- s$carry
      v <- integer(length(cur)); if (length(s$sel)) { v[s$sel] <- 1L; nxt[s$sel] <- m$to[match(cur[s$sel], m$from)]; room[s$sel] <- 0 }
      sel[[paste(years[j], g)]] <- v
      # Held: the share on cells another change took that year (no room left), not carried, as in stage 6
      summ[[length(summ) + 1]] <- data.table::data.table(Timestep = years[j], TransitionGroupId = g, Flagged = (sum(sh) + drop) * cell_km2, Dropped = drop * cell_km2,
                                                         Held = s$held * cell_km2, Placed = length(s$sel) * cell_km2) }
    cur <- nxt }
  list(sel = sel, summ = data.table::rbindlist(summ), carry = carry) }
