# Unit test: src/sea-level.R, coastal marsh drowning by sea-level rise (to-do 2). The Sweet table's levels at a known point, the options,
# each pixel's change step from its classes at each half foot, the spread of a change over its band, shares per model cell and the
# hindcast accretion.
# Usage: Rscript tests/unit-sea-level.R   (from the package folder)
suppressPackageStartupMessages(library(data.table))
source(file.path("src", "sea-level.R")); source(file.path("src", "mortality.R"))   # (mortality_select: the ranked placement)
n_ok <- 0; n_bad <- 0
check <- function(what, ok) { if (isTRUE(ok)) n_ok <<- n_ok + 1 else { n_bad <<- n_bad + 1; cat("FAIL", what, "\n") } }

# ---- the Sweet 2022 table -------------------------------------------------------------------------------------------------------
tab <- slr_table(file.path("defaults", "sea-level", "sweet-2022-rsl.csv"))
check("table: 15 scenarios at every point", all(tab[, .N, by = Site]$N == 15) && uniqueN(tab$Scenario) == 15)
site <- slr_point(tab, -93.58, 29.90)
check("nearest point to Sabine NWR is 30 N 94 W", site == "grid_30.0_266.0")
lv <- slr_level(tab, site, "0.5 - MED", c(1992, 2024, 2100))
check("level: 0 at the epoch, about 25 cm by 2024 and 96 cm by 2100 (0.5 m, median)", lv[1] == 0 && abs(lv[2] - 0.25) < 0.01 && abs(lv[3] - 0.96) < 0.01)
check("level: the 1.0 m scenario above the 0.5 m one by 2100", slr_level(tab, site, "1.0 - MED", 2100) > lv[3])
check("level: years outside the table stop", inherits(tryCatch(slr_level(tab, site, "0.5 - MED", 1980), error = identity), "error"))

# ---- options --------------------------------------------------------------------------------------------------------------------
o <- slr_options(data.table(Enabled = -1L), ssp = "SSP5-8.5")
check("options: on, scenario from the SSP (SSP5-8.5 -> 1.0 m), median, accretion from the record", o$on && o$scenario == "1.0 - MED" && is.na(o$accretion))
check("options: blank sheet is off", !slr_options(data.table())$on)
check("options: a chosen scenario and percentile", slr_options(data.table(Enabled = TRUE, Scenario = "1.5 m", Percentile = "High", Accretion = 4))$scenario == "1.5 - HIGH")
check("options: accretion percentage blank = 100, a value as given", slr_options(data.table(Enabled = -1L, Scenario = 2L))$percent == 100 &&
      slr_options(data.table(Enabled = -1L, Scenario = 2L, AccretionPercent = 50))$percent == 50)
check("options: an accretion percentage above 200 stops", inherits(tryCatch(slr_options(data.table(Enabled = -1L, Scenario = 2L, AccretionPercent = 250)), error = identity), "error"))
check("options: the list's codes (3 = 1.0 m, 3 = High)", slr_options(data.table(Enabled = -1L, Scenario = 3L, Percentile = 3L))$scenario == "1.0 - HIGH")
check("options: no scenario and an SSP without a default stops", inherits(tryCatch(slr_options(data.table(Enabled = -1L), ssp = "historical"), error = identity), "error"))

# ---- pixel steps --------------------------------------------------------------------------------------------------------------
steps <- slr_steps(0.5)   # 0, 0.5, ..., 2.0 ft
check("steps: 0 to the half foot above 0.5 m", identical(steps, seq(0, 2, 0.5)))
V <- rbind(c(18, 18, 21, 21, 21),    # salt marsh, water at step 3
           c(18, 19, 19, 21, 21),    # salt marsh, shore at 2, water at 4
           c(15, 15, 15, 15, 15),    # fresh marsh, unchanged
           c(21, 21, 21, 21, 21),    # water from the start
           c(8, 8, 15, 17, 21),      # upland to marsh, then water at 5
           c(NA, NA, NA, NA, NA))    # outside the maps
k <- slr_pixel_steps(V)
check("pixel steps: water", identical(k$lw[1:5], c(3L, 4L, 0L, 0L, 5L)))
check("pixel steps: leaving marsh (marsh at 0 ft only)", identical(k$lm[1:5], c(3L, 2L, 0L, 0L, 0L)))
check("pixel steps: shore before water", identical(k$ls[1:5], c(0L, 2L, 0L, 0L, 0L)))
check("pixel steps: no class at 0 ft is NA", is.na(k$lw[6]))

# ---- marsh migration (2.5) ------------------------------------------------------------------------------------------------------
check("options: migration blank = on; unticked = off", slr_options(data.table(Enabled = -1L, Scenario = 2L))$migrate &&
      !slr_options(data.table(Enabled = -1L, Scenario = 2L, Migration = 0L))$migrate && slr_options(data.table(Enabled = -1L, Scenario = 2L, Migration = -1L))$migrate)
check("pixel steps: upland to fresh marsh at 3, salt marsh at 4 (row 5)", k$lp[5] == 3L && k$le[5] == 4L)
check("pixel steps: no migration for marsh, water or fresh marsh that stays", identical(k$le[1:4], c(0L, 0L, 0L, 0L)) && identical(k$lp[1:4], c(0L, 0L, 0L, 0L)))
M <- rbind(c(13, 13, 18, 18, 21),    # swamp forest to salt marsh at 3 (ghost forest), water at 5
           c(8, 18, 18, 19, 21),     # upland to salt marsh at 2, shore at 4, water at 5
           c(8, 8, 21, 21, 21),      # upland straight to water: no migration
           c(8, 19, 19, 21, 21),     # upland straight to shore: neither migration nor shore
           c(3, 3, 3, 3, 3),         # developed: never
           c(15, 15, 17, 17, 17),    # fresh marsh to salt marsh at 3
           c(8, 8, 8, 18, 18))       # upland to salt marsh at 4 (no fresh step)
km <- slr_pixel_steps(M)
check("migration: to salt marsh", identical(km$le, c(3L, 2L, 0L, 0L, 0L, 3L, 4L)))
check("migration: to fresh marsh only from dry land, only before salt marsh", identical(km$lp, rep(0L, 7)))
check("migration: a migrated pixel then goes to shore; upland straight to shore does not", identical(km$ls, c(0L, 4L, 0L, 0L, 0L, 0L, 0L)))
check("migration: water after migration still counts", identical(km$lw, c(5L, 5L, 3L, 4L, 0L, 0L, 0L)))
check("migration: hindcast's marsh loss is unchanged by migration (swamp forest to salt marsh stays marsh)", km$lm[1] == 5L)
# placement: a cropland cell (class 2) takes migration; a developed cell (class 9) drops it; a water cell (class 3) is never taken
# for migration: its share adds to the year's area, placed on the cells that can take it (0.9 + 0.6 + 0.7 = 2 cells)
map <- list(`W` = list(from = c(5L, 6L), to = c(3L, 3L)), `S` = list(from = c(5L, 4L, 2L), to = c(6L, 6L, 6L)))
shares <- list(W = matrix(0, 5, 1), S = matrix(c(0.9, 0.8, 0.7, 0, 0.6), 5, 1))
pl <- slr_place(shares, cur = c(2L, 9L, 3L, 4L, 5L), land = rep(TRUE, 5), map = map, cell_km2 = 1, years = 2030L, base = "W")
z <- pl$summ[TransitionGroupId == "S"]
check("placement: migration takes the cropland cell, drops the share on developed land, and moves the water cell's share on", identical(pl$sel[["2030 S"]], c(1L, 0L, 0L, 0L, 1L)) && abs(z$Dropped - 0.8) < 1e-9)
check("placement: a drowning share on cropland is still dropped", { p2 <- slr_place(list(W = matrix(c(1, 0, 0, 0, 0), 5, 1), S = matrix(0, 5, 1)), c(2L, 9L, 3L, 4L, 5L), rep(TRUE, 5), map, 1, 2030L, base = "W")
  p2$summ[TransitionGroupId == "W", Dropped] == 1 && !any(p2$sel[["2030 W"]] > 0) })

# ---- spreading a change over its band ----------------------------------------------------------------------------------------
hf <- SLR$ft * SLR$step
check("band: a band fully inside counts whole", abs(slr_band_frac(3L, 0, 1, steps) - 1) < 1e-12)
check("band: half the band counts half", abs(slr_band_frac(3L, hf, 1.5 * hf, steps) - 0.5) < 1e-12)
check("changed: two pixels in band 3, half of it reached", abs(slr_changed(c(3L, 3L, 0L), 0, 1.5 * hf, steps) - 1) < 1e-12)
check("changed: years add up to the whole", abs(sum(vapply(1:10, function(i) slr_changed(c(2L, 3L, 4L, 5L), (i - 1) * 0.07, i * 0.07, steps), 0)) - 4) < 1e-9)
sh <- slr_cell_share(c(2L, 2L, 3L, 0L), c(1L, 1L, 2L, 2L), 0, 2 * hf, steps, 3, 2)
check("cell share: by model cell, over its pixels", isTRUE(all.equal(sh, c(1, 0.5, 0))))

# ---- hindcast accretion ---------------------------------------------------------------------------------------------------------
lm <- c(rep(2L, 50), rep(3L, 50), rep(0L, 100))
check("hindcast: no record loss -> the rate that cancels the whole rise", abs(slr_hindcast(lm, 0.25, 32, 0, steps) - 250 / 32) < 0.01)
check("hindcast: the maps' own loss with no accretion -> 0", slr_hindcast(lm, 0.25, 32, 1e6, steps) == 0)
r <- slr_hindcast(lm, 0.25, 32, 20, steps); check("hindcast: a partial loss lies between", r > 0 && r < 250 / 32 && abs(slr_changed(lm, 0, 0.25 - r / 1000 * 32, steps) - 20) < 0.01)

# the record's migration (slr_record_migration): dry land, farmland or woody wetland at the start that is emergent wetland at the end,
# each end the most common class of three years (a one-year flicker does not count), inside the land mask
library(terra)
mk <- function(v) { r <- rast(nrows = 1, ncols = 6, xmin = 0, xmax = 6, ymin = 0, ymax = 1); values(r) <- v; f <- tempfile(fileext = ".tif"); writeRaster(r, f); f }
yrs <- 1991:2023; cls <- list(c(41, 82, 90, 95, 21, 90), c(95, 95, 95, 95, 95, 90))   # start and end classes; cell 6 flickers to 95 in one end year
fl <- vapply(yrs, function(y) mk(if (y <= 1993) cls[[1]] else if (y == 2022) c(95, 95, 95, 95, 95, 95) else if (y >= 2021) cls[[2]] else cls[[1]]), "")
nl <- data.table(Year = yrs, FileName = fl); lnd <- c(TRUE, TRUE, TRUE, TRUE, TRUE, FALSE)
check("record migration: forest, farm and woody wetland to emergent count; emergent, developed and off-land cells do not",
      abs(slr_record_migration(nl, lnd, 0.5, 1992L, 2023L) - 3 * 0.5) < 1e-9)
check("record migration: a one-year flicker to emergent is not migration", abs(slr_record_migration(nl, rep(TRUE, 6), 1, 1992L, 2023L) - 3) < 1e-9)
dr <- data.table(Year = yrs, FileName = vapply(yrs, function(y) mk(if (y <= 1993) c(95, 95, 95, 41, 11, 95) else c(11, 31, 95, 95, 11, 95)), ""))
check("record drowning: emergent to water or barren counts; marsh gained (41 to 95) does not offset it; water staying water does not count",
      abs(slr_record_drowning(dr, rep(TRUE, 6), 1, 1992L, 2023L) - 2) < 1e-9)
check("record migration: NA without two years at an end", is.na(slr_record_migration(nl[Year > 1993], lnd, 1, 1992L, 2023L)))
# the lag fit is the drowning's fit on the migrating pixels' steps: a big first step the record does not show gives a lag near the rise
le <- c(rep(2L, 300), rep(3L, 40)); lp <- c(rep(2L, 60), 0L)
lag <- slr_hindcast(c(le, lp), 0.197, 31, 16, steps)
check("migration lag: implied migration over the record equals the record's 16 pixels, at a lag below the past rate of rise",
      abs(slr_changed(c(le, lp), 0, 0.197 - lag / 1000 * 31, steps) - 16) < 0.01 && lag > 0 && lag < 197 / 31)

# the first steps (slr_pixel_firsts) cut at n give slr_pixel_steps over the first n steps, for every n: one 30 m file of all 21 maps
# serves every scenario
set.seed(3); V21 <- matrix(sample(c(0L, 2:21), 21 * 4000, TRUE), ncol = 21)
for (j in 2:21) { ch <- runif(nrow(V21)) < 0.12; V21[ch, j] <- sample(c(8L, 13L, 15L, 17L, 18L, 19L, 21L), sum(ch), TRUE) }   # classes that move with the rise
V21[sample(length(V21), 300)] <- NA_integer_; F21 <- slr_pixel_firsts(V21)
check("first steps cut at n match slr_pixel_steps over n steps, n = 1-21", all(vapply(1:21, function(n)
  isTRUE(all.equal(slr_steps_from_firsts(F21, n), slr_pixel_steps(V21[, 1:n, drop = FALSE]))), TRUE)))

# the 30 m file (slr_build_30m): NOAA's 10 m maps on the NLCD 30 m grid, each 30 m pixel the 10 m pixel at its centre; written and read
# in blocks of rows (2026-12-03: one matrix of every step passed R's 2^31 elements and crashed R on Alligator River's 572 million
# pixels), so blocks of any size give the same file and the same pixels
suppressPackageStartupMessages(library(terra))
td <- file.path(tempdir(), "slr-30m"); unlink(td, recursive = TRUE); dir.create(td); set.seed(7)
x0 <- SLR_30M_ORIGIN[1] + 30 * 1000; y1 <- SLR_30M_ORIGIN[2] - 30 * 2000        # on the NLCD grid: 30 m cells hold 3 x 3 10 m pixels
e10 <- ext(x0, x0 + 2910, y1 - 2190, y1)                   # 291 x 219 pixels of 10 m: 97 x 73 cells of 30 m
nc10 <- 291; nr10 <- 219; M <- matrix(sample(c(0L, 2:21), nc10 * nr10, TRUE), nr10)
for (k in 0:20) { if (k) { ch <- runif(length(M)) < 0.08 & M != 0L; M[ch] <- sample(c(19L, 21L, 13L, 15L, 17L), sum(ch), TRUE) }
  writeRaster(rast(M, extent = e10, crs = "EPSG:5070"), file.path(td, sprintf("XX_MarshMigration_%02d.tif", k * 5L)), overwrite = TRUE, datatype = "INT1U") }
pth <- function(s, k) file.path(td, sprintf("%s_MarshMigration_%02d.tif", s, round(k * 10)))
slr_block_cells <- 1e8; f1 <- slr_build_30m(pth, "XX", file.path(td, "one.tif"))
slr_block_cells <- 97 * 21 * 4; f4 <- slr_build_30m(pth, "XX", file.path(td, "four.tif"))   # 4 rows a block: the last block 1 row
r1 <- rast(f1); check("30 m file: on the NLCD grid, 97 x 73 cells of 30 m, 6 bands", all(res(r1) == 30) && ncol(r1) == 97 && nrow(r1) == 73 && nlyr(r1) == 6 &&
  (xmin(r1) - SLR_30M_ORIGIN[1]) %% 30 == 0 && (SLR_30M_ORIGIN[2] - ymax(r1)) %% 30 == 0)
check("30 m file: blocks of 4 rows write the same file", isTRUE(all.equal(values(r1), values(rast(f4)))))
cen <- function(m) m[seq(2, nr10, 3), seq(2, nc10, 3)]                              # each 30 m cell's centre 10 m pixel
S <- sapply(0:20, function(k) as.integer(t(cen(as.matrix(rast(pth("XX", k / 2)), wide = TRUE)))))
Fc <- as.matrix(slr_pixel_firsts(S)); Fc[Fc[, 1] == 0L, ] <- NA_integer_
check("30 m file: every band is the centre 10 m pixel's class and first steps", isTRUE(all.equal(unname(values(r1)), unname(Fc), check.attributes = FALSE)))
Pm <- rast(ext(x0, x0 + 2910, y1 - 2190, y1), resolution = 90, crs = "EPSG:5070"); values(Pm) <- 1; lnd <- runif(ncell(Pm)) > 0.1
xt <- data.table(State = "XX", Xmin = x0, Xmax = x0 + 2910, Ymin = y1 - 2190, Ymax = y1)
stp <- seq(0, 3, 0.5); slr_block_cells <- 1e8; a <- slr_read(Pm, lnd, stp, xt, path = pth)     # makes XX_MarshMigration_30m.tif beside the maps
check("slr_read: makes the 30 m file beside the maps once", file.exists(file.path(td, "XX_MarshMigration_30m.tif")))
slr_block_cells <- 1; b <- slr_read(Pm, lnd, stp, xt, path = pth)                     # 1 row a block, from the file now there
check("slr_read: 30 m pixels (0.0009 km2), blocks of 1 row give the same pixels", isTRUE(a$px_km2 == 9e-4) && isTRUE(all.equal(a$px, b$px)))
i <- which(!is.na(Fc[, 1])); cl <- cellFromXY(Pm, xyFromCell(r1, i)); i <- i[lnd[cl]]; cl <- cl[lnd[cl]]
ref <- slr_pixel_steps(S[i, seq_along(stp), drop = FALSE])[, cell := cl]
check("slr_read: the change steps over 7 steps (0-3 ft) and model cells of the centre pixels", isTRUE(all.equal(a$px, ref)))

cat(sprintf("%d passed, %d failed\n", n_ok, n_bad)); if (n_bad) quit(status = 1)
