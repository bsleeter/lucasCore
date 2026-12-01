# Unit test: src/sea-level.R, coastal marsh drowning by sea-level rise (to-do 2). The Sweet table's levels at a known point, the options,
# each pixel's change step from its classes at each half foot, the spread of a change over its band, shares per model cell and the
# hindcast accretion.
# Usage: Rscript tests/unit-sea-level.R   (from the package folder)
suppressPackageStartupMessages(library(data.table))
source(file.path("src", "sea-level.R"))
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

cat(sprintf("%d passed, %d failed\n", n_ok, n_bad)); if (n_bad) quit(status = 1)
