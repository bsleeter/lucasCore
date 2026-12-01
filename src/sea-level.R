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
#     annual NLCD (emergent herbaceous wetland, 95): the lowest rate whose implied marsh loss is no more than the record's. All three
#     Louisiana refuges tested gave 7-8 mm a year, about each area's past rate of rise.
#   - v1 (this file): marsh and other wetland to water, and marsh to shore (Barren), placed on the model grid by rank as whole cells,
#     as stage 6 places the historical water change. Upland to marsh (migration) is not yet in: it needs pathways and carbon.
# =============================================================================
SLR <- list(ft = 0.3048, step = 0.5, max_ft = 10, epoch = 1992L, water = 21L, shore = 19L, marsh = c(13L, 14L, 15L, 17L, 18L), nodata = 0L,
            url = "/vsicurl/https://chs.coast.noaa.gov/htdata/Inundation/SLR/BulkDownload/Marsh_Migration/Regional/%s/%s_MarshMigration_%02d.tif",
            states = c("AL", "CA", "CT", "DC", "DE", "FL", "GA", "LA", "MA", "MD", "ME", "MS", "NC", "NH", "NJ", "NY", "OR", "PA", "RI", "SC", "TX", "VA", "WA"),
            scenarios = c("0.3", "0.5", "1.0", "1.5", "2.0"), percentiles = c(LOW = "LOW", MED = "MED", HIGH = "HIGH"),
            # the SSP's median 2100 rise (IPCC AR6: SSP1-2.6 0.44 m, SSP2-4.5 0.56, SSP3-7.0 0.68, SSP5-8.5 0.77) to the nearest Sweet scenario
            ssp = c(ssp126 = "0.5", ssp245 = "0.5", ssp370 = "0.5", ssp585 = "1.0"),
            groups = c(water = "Wetland Change: to Water [Type]", barren = "Wetland Change: to Barren [Type]"))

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
  list(on = on, scenario = if (is.na(sc)) NA_character_ else sprintf("%s - %s", sc, pc), accretion = acc, percent = pct) }

# the half-foot steps needed to cover net rises up to `net_m` (m)
slr_steps <- function(net_m) seq(0, min(SLR$max_ft, ceiling(max(0, net_m, na.rm = TRUE) / SLR$ft / SLR$step) * SLR$step), by = SLR$step)

# per pixel, from its classes at each step (a matrix, pixels x steps, steps in order from 0): the step index (1-based) at which it
# first becomes water (lw) and, for a marsh pixel, first leaves marsh (lm, to shore or water) and first is shore (ls); 0 = never in
# the steps read; NA where the pixel has no class at 0 ft
slr_pixel_steps <- function(V) {
  first <- function(m) { k <- max.col(m, ties.method = "first"); k[!rowSums(m)] <- 0L; k }
  V[is.na(V)] <- SLR$nodata; v0 <- V[, 1]; ok <- v0 != SLR$nodata
  iw <- V == SLR$water; is <- V == SLR$shore; im <- matrix(V %in% SLR$marsh, nrow(V))
  lw <- first(iw); lw[v0 == SLR$water] <- 0L
  marsh0 <- v0 %in% SLR$marsh; lm <- first(!im & V != SLR$nodata); lm[!marsh0] <- 0L
  ls <- first(is); ls[!marsh0 | v0 == SLR$shore | (lw > 0 & ls > lw) | (ls == 0)] <- 0L
  out <- data.table::data.table(lw = lw, lm = lm, ls = ls); out[!ok, `:=`(lw = NA_integer_, lm = NA_integer_, ls = NA_integer_)]; out }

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
# NOAA's maps over the study area: each pixel's change steps (slr_pixel_steps) and its model cell (NA off the study area's land), from
# every state whose map's extent meets the study area (defaults/sea-level/noaa-marsh-migration-states.csv). P: the model grid, land:
# its land cells. Pixels another state's map already gave are skipped.
slr_read <- function(P, land, steps, extents, say = function(...) invisible(), path = function(s, k) sprintf(SLR$url, s, s, round(k * 10))) {
  e <- terra::ext(P); st <- extents[Xmax > e$xmin & Xmin < e$xmax & Ymax > e$ymin & Ymin < e$ymax]
  if (!nrow(st)) return(NULL)
  out <- list(); seen <- integer()
  for (s in st$State) {
    r0 <- terra::rast(path(s, 0)); w <- terra::ext(terra::project(terra::as.polygons(e, crs = terra::crs(P)), terra::crs(r0)))
    w <- terra::intersect(w, terra::ext(r0)); if (is.null(w)) next
    t0 <- Sys.time(); R <- lapply(steps, function(k) terra::crop(terra::rast(path(s, k)), w, snap = "out"))
    V <- vapply(R, function(r) as.integer(terra::values(r, mat = FALSE)), integer(terra::ncell(R[[1]])))
    if (is.null(dim(V))) V <- matrix(V, nrow = 1)
    keep <- which(!is.na(V[, 1]) & V[, 1] != SLR$nodata); if (!length(keep)) next
    xy <- terra::project(terra::xyFromCell(R[[1]], keep), terra::crs(r0), terra::crs(P)); cell <- terra::cellFromXY(P, xy)
    ok <- !is.na(cell) & land[pmax(cell, 1L)] & !(cell %in% seen); keep <- keep[ok]; cell <- cell[ok]
    if (!length(keep)) next
    k <- slr_pixel_steps(V[keep, , drop = FALSE]); k[, cell := cell]; out[[s]] <- k; seen <- c(seen, unique(cell))
    say("Sea level: %s map, %d half-foot steps (0-%.1f ft) over the study area, %.1f km2 of mapped pixels, in %.1f min", s, length(steps), max(steps),
        length(keep) * prod(terra::res(R[[1]])) / 1e6, as.numeric(difftime(Sys.time(), t0, units = "mins"))) }
  if (!length(out)) return(NULL)
  list(px = data.table::rbindlist(out), px_km2 = prod(terra::res(terra::rast(path(st$State[1], 0)))) / 1e6) }

# the record's change in emergent herbaceous wetland (NLCD 95, km2) from `from` to `to`, a linear trend over the Build's annual NLCD on
# the model grid (nlcd: Year, FileName), inside `land`
slr_record_change <- function(nlcd, land, cell_km2, from, to) {
  n <- nlcd[Year >= from & Year <= to]; if (nrow(n) < 5) return(NA_real_)
  a <- vapply(n$FileName, function(f) { v <- terra::values(terra::rast(f), mat = FALSE); sum(v[land] %in% 95L, na.rm = TRUE) * cell_km2 }, 0)
  b <- stats::coef(stats::lm(a ~ n$Year))[[2]]; b * (to - from) }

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
# cells, a share on a cell outside the family (cropland, developed) is dropped. Returns the 0/1 vectors by year and group, and a summary.
slr_place <- function(shares, cur, land, map, cell_km2, years) {
  fam <- unique(unlist(lapply(map, function(m) c(m$from, m$to)))); carry <- setNames(numeric(length(map)), names(map)); sel <- list(); summ <- list()
  for (j in seq_along(years)) { room <- as.numeric(land); nxt <- cur
    for (g in names(map)) { sh <- shares[[g]][, j]; m <- map[[g]]; out <- !(cur %in% fam); drop <- sum(sh[out]); sh[out] <- 0
      can <- land & cur %in% m$from; s <- mortality_select(sh, can, rep(TRUE, length(cur)), room, carry[[g]], can); carry[[g]] <- s$carry
      v <- integer(length(cur)); if (length(s$sel)) { v[s$sel] <- 1L; nxt[s$sel] <- m$to[match(cur[s$sel], m$from)]; room[s$sel] <- 0 }
      sel[[paste(years[j], g)]] <- v
      # Held: the share on cells another change took that year (no room left), not carried, as in stage 6
      summ[[length(summ) + 1]] <- data.table::data.table(Timestep = years[j], TransitionGroupId = g, Flagged = (sum(sh) + drop) * cell_km2, Dropped = drop * cell_km2,
                                                         Held = s$held * cell_km2, Placed = length(s$sel) * cell_km2) }
    cur <- nxt }
  list(sel = sel, summ = data.table::rbindlist(summ), carry = carry) }
