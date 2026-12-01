# 03-sabine-ocean-mask.R - test of an ocean-connected mask on the marsh migration maps (to-do 2, 2026-12-01), outside the model
# =============================================================================
# NOAA's marsh migration maps place each pixel by elevation alone, so land behind levees drowns as if open: on Sabine NWR's 1.0 m run
# the whole managed fresh marsh unit went to shore. NOAA's depth maps (Depth_Rasters, the same half-foot steps, by sub-region of a
# state, geographic coordinates) hold only flooding connected to the ocean. The rule tested: a pixel's change at a step counts only
# if the depth map at that step floods it; elsewhere it keeps its 0 ft class. In src/sea-level.R this is a few lines in slr_read
# (read the depth map at each step, look it up at the pixels' centres, V[!connected] <- V[, 1]) and a table of the depth maps'
# sub-regions and extents (as defaults/sea-level/noaa-marsh-migration-states.csv).
# Compares, with and without the mask: the share of marsh the sea cannot reach, the hindcast accretion against the annual NLCD, and
# marsh, shore and water in 2053 and 2100 under 0.5 and 1.0 m. Reuses 02's cached marsh maps (dev/sea-level/out).
# Usage: SWEET_CSV is not needed (the shipped table). Rscript dev/sea-level/03-sabine-ocean-mask.R [refuge] [state=LA] [depth region=LA_West]
# =============================================================================
suppressPackageStartupMessages({ library(terra); library(sf); library(data.table) })
source(file.path("src", "sea-level.R"))
args <- commandArgs(TRUE); REFUGE <- if (length(args) >= 1) args[1] else "Sabine National Wildlife Refuge"; ST <- if (length(args) >= 2) args[2] else "LA"
DR <- if (length(args) >= 3) args[3] else "LA_West"; HOME <- Sys.getenv("LUCAS_DATA_HOME", "E:/lucasData")
OUT <- file.path("dev", "sea-level", "out"); TAG <- gsub("[^A-Za-z]", "", REFUGE); START <- 2023L
DEPTH <- "/vsicurl/https://chs.coast.noaa.gov/htdata/Inundation/SLR/BulkDownload/Depth_Rasters/%s/%s_slr_depth_%sft.tif"
dstep <- function(s) if (s == round(s)) sprintf("%d", as.integer(s)) else sub("[.]", "_", sprintf("%.1f", s))

ref <- st_union(st_make_valid(st_read(file.path(HOME, "study-area", "padus-units", "padus4-units.gpkg"), quiet = TRUE,
                                      query = sprintf("SELECT * FROM \"fws_units\" WHERE Unit_Nm = '%s'", REFUGE))))
tab <- slr_table(file.path("defaults", "sea-level", "sweet-2022-rsl.csv"))
ll <- st_coordinates(st_centroid(st_transform(ref, 4326))); site <- slr_point(tab, ll[1], ll[2])
steps <- seq(0, 3, 0.5)
mm <- lapply(steps, function(s) { f <- file.path(OUT, sprintf("%s-%03d.tif", TAG, round(s * 10)))
  if (!file.exists(f)) { r0 <- rast(sprintf(SLR$url, ST, ST, 0)); rp <- vect(st_transform(ref, crs(r0)))
    writeRaster(mask(crop(rast(sprintf(SLR$url, ST, ST, round(s * 10))), rp), rp), f, datatype = "INT1U") }
  rast(f) })
V <- vapply(mm, function(r) as.integer(values(r, mat = FALSE)), integer(ncell(mm[[1]]))); keep <- which(!is.na(V[, 1]) & V[, 1] != SLR$nodata); V <- V[keep, ]
px_km2 <- prod(res(mm[[1]])) / 1e6
# the ocean-connected flooding at each step, looked up at the pixels' centres
xy <- project(xyFromCell(mm[[1]], keep), crs(mm[[1]]), "EPSG:4269"); bb <- ext(min(xy[, 1]), max(xy[, 1]), min(xy[, 2]), max(xy[, 2])) + 0.002
t0 <- Sys.time()
C <- vapply(steps, function(s) { r <- crop(rast(sprintf(DEPTH, ST, DR, dstep(s))), bb); !is.na(extract(r, xy)[, 1]) }, logical(length(keep)))
cat(sprintf("%s: depth maps %s, %d steps, read in %.1f min\n", REFUGE, DR, length(steps), as.numeric(difftime(Sys.time(), t0, units = "mins"))))
marsh0 <- V[, 1] %in% SLR$marsh
cat(sprintf("marsh at 0 ft: %.1f km2; not reached by the sea at 0 ft %.1f km2 (%.0f%%), at 2 ft %.1f km2 (%.0f%%)\n", sum(marsh0) * px_km2,
            sum(marsh0 & !C[, 1]) * px_km2, 100 * mean(!C[marsh0, 1]), sum(marsh0 & !C[, 5]) * px_km2, 100 * mean(!C[marsh0, 5])))
Vm <- V; for (k in seq_along(steps)[-1]) Vm[!C[, k], k] <- V[!C[, k], 1]   # the mask: no change where the sea does not reach
K <- list(`no mask` = slr_pixel_steps(V), `ocean-connected` = slr_pixel_steps(Vm))
rec <- fread(file.path(OUT, paste0(TAG, "-nlcd-record.csv"))); b <- coef(lm(Emergent ~ Year, rec))[[2]]
rise_h <- slr_level(tab, site, "0.5 - MED", START) - slr_level(tab, site, "0.5 - MED", SLR$epoch); hy <- START - SLR$epoch; rec_loss <- max(0, -b * hy) / px_km2
area_at <- function(k, net) c(water = slr_changed(k$lw, 0, net, steps), shore = slr_changed(k$ls, 0, net, steps), marsh_lost = slr_changed(k$lm, 0, net, steps)) * px_km2
res <- rbindlist(lapply(names(K), function(nm) { k <- K[[nm]]; acc <- slr_hindcast(k$lm, rise_h, hy, rec_loss, steps)
  rbindlist(lapply(c("0.5 - MED", "1.0 - MED"), function(sc) rbindlist(lapply(c(2053L, 2100L), function(y) { net <- max(0, slr_level(tab, site, sc, y) - slr_level(tab, site, sc, START) - acc / 1000 * (y - START))
    a <- area_at(k, net); data.table(Mask = nm, AccretionMm = round(acc, 1), Scenario = sub(" - MED", " m", sc), Year = y, NetCm = round(100 * net, 1),
                                      ToWater = round(a[["water"]], 1), ToShore = round(a[["shore"]], 1), MarshLost = round(a[["marsh_lost"]], 1)) })))) }))
cat(sprintf("hindcast %d-%d: rise %.0f cm; the annual NLCD's emergent wetland %+.1f km2\n", SLR$epoch, START, 100 * rise_h, b * hy)); print(res)
fwrite(res, file.path(OUT, paste0(TAG, "-ocean-mask.csv")))
# a map: marsh at 0 ft the sea cannot reach at 2 ft (the mask's effect), over the 0 ft classes
cl <- mm[[1]]; v <- rep(NA_integer_, ncell(cl)); v[keep] <- ifelse(marsh0 & !C[, 5], 2L, ifelse(V[, 1] == SLR$water, 1L, 3L))
png(file.path("dev", "sea-level", "figures", paste0(TAG, "-ocean-mask.png")), width = 2400, height = 1100, res = 200)
plot(setValues(cl, v), col = c("#2f6fb3", "#c2662d", "#e3e3e3"), breaks = c(0.5, 1.5, 2.5, 3.5), legend = FALSE, axes = FALSE, box = FALSE, mar = c(0.5, 0.5, 3, 12))
title(sprintf("%s: marsh the sea does not reach at 2 ft above MHHW (NOAA ocean-connected depth maps)", sub(" National Wildlife Refuge", " NWR", REFUGE)), adj = 0, font.main = 1, cex.main = 1)
legend("right", inset = c(-0.2, 0), xpd = NA, legend = c("Water at 0 ft", "Marsh not reached (masked)", "Other mapped land"), fill = c("#2f6fb3", "#c2662d", "#e3e3e3"), border = NA, bty = "n")
dev.off(); cat("wrote figure\n")
