# =============================================================================
# unit-resample.R - the seeded resampling of FIA plots shared by every fit of a Build (src/resample.R)
# =============================================================================
# Plain R, made-up plots, no SyncroSim. Checks that a blank seed changes nothing, that a plot's count depends only on the seed and
# the plot (not on the other plots, the order or the call), that the counts are a Poisson draw with mean 1, that rows are repeated by
# their plot's count in the condition tables, the measured dead wood tables and the stand age plots, and that R's own random numbers
# are left as they were.
# Usage: Rscript tests/unit-resample.R
# =============================================================================
suppressPackageStartupMessages(library(data.table))
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
source(file.path(pkg, "src", "resample.R")); source(file.path(pkg, "src", "stand-age.R")); source(file.path(pkg, "src", "calibrate.R"))
ok <- 0; bad <- 0
expect <- function(what, cond) { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, "\n") } }
err <- function(e) inherits(try(e, silent = TRUE), "try-error")

# ---- the seed -------------------------------------------------------------------------------------------------------------------
expect("seed: blank, missing and an empty sheet are no resampling", is.na(fia_seed(list())) && is.na(fia_seed(list(FiaResampleSeed = NA))) && is.na(fia_seed(data.table())) && is.na(fia_seed(NULL)))
expect("seed: a number is read; zero and negatives are refused", fia_seed(list(FiaResampleSeed = 7)) == 7L && fia_seed(data.table(FiaResampleSeed = 12L)) == 12L && err(fia_seed(list(FiaResampleSeed = 0))) && err(fia_seed(list(FiaResampleSeed = -3))) && err(fia_seed(list(FiaResampleSeed = 2000000))))

# ---- the counts -----------------------------------------------------------------------------------------------------------------
pid <- fia_pid(rep(c(53L, 41L, 6L), each = 20000), 1:3, rep(1:300, 200), 1:60000)
expect("plot id: as the fitting data writes it", fia_pid(53, 1, 9, 12) == "53-1-009-00012" && fia_pid(6, 3, 105, 4321) == "06-3-105-04321")
expect("no seed: every plot counts once", all(fia_draw(pid[1:50], NA) == 1L))
set.seed(99); r0 <- runif(1); set.seed(99); k1 <- fia_draw(pid, 1L); r1 <- runif(1)
expect("R's own random numbers are left as they were", identical(r0, r1))
expect("counts: whole numbers of 0 or more, one per plot asked for", length(k1) == length(pid) && all(k1 >= 0) && all(k1 == round(k1)))
expect("counts: a Poisson draw with mean 1 (mean, variance and the share left out)", abs(mean(k1) - 1) < 0.02 && abs(var(k1) - 1) < 0.04 && abs(mean(k1 == 0) - exp(-1)) < 0.01)
rm(list = ls(.fia_draws), envir = .fia_draws)   # (forget the stored counts: the next calls draw them again)
sub <- sample(length(pid), 500)
expect("counts: a plot's count is the same alone, in a subset, in another order and when asked again", identical(fia_draw(pid[sub], 1L), k1[sub]) && identical(fia_draw(rev(pid), 1L), rev(k1)) && identical(fia_draw(pid[7], 1L), k1[7]))
k2 <- fia_draw(pid, 2L)
expect("counts: another seed is another draw, unrelated to the first", !identical(k1, k2) && abs(cor(k1, k2)) < 0.02 && abs(mean(k2) - 1) < 0.02)
expect("counts: neighbouring plots are unrelated", abs(cor(k1[-1], k1[-length(k1)])) < 0.02)
expect("counts: repeated ids take the same count", { d <- fia_draw(c(pid[1:5], pid[1:5]), 1L); identical(d[1:5], d[6:10]) })

# ---- rows repeated by their plot's count ------------------------------------------------------------------------------------------
x <- data.table(pid = rep(pid[1:200], each = 2), condid = 1:2, v = seq_len(400))
expect("rows: no seed leaves the table as it is", identical(fia_resample(x, NA), x))
y <- fia_resample(x, 1L)
expect("rows: every row of a plot is repeated by the plot's count, and a plot drawn zero times is left out", identical(y[, .N, by = .(pid, condid)][order(pid, condid)]$N, rep(k1[1:200][k1[1:200] > 0][order(pid[1:200][k1[1:200] > 0])], each = 2)) && !any(y$pid %in% pid[1:200][k1[1:200] == 0]))
expect("rows: an empty table stays empty", nrow(fia_resample(x[0], 1L)) == 0)

# measured dead wood: the tables hold the visit, the draw is the plot's
cond <- data.table(plt_cn = sprintf("cn%03d", 1:300), statecd = 53L, unitcd = 1L, countycd = 9L, plot = rep(1:150, 2))   # two visits of each plot
dw <- list(key = "k", dwm = data.table(plt_cn = cond$plt_cn, condid = 1L, cwd = 1), fall = data.table(plt_cn = rep(cond$plt_cn[1:100], 3), condid = 1L, wC = 1))
z <- fia_resample_dw(dw, cond, 3L); kk <- fia_draw(fia_pid(53L, 1L, 9L, 1:150), 3L)
expect("dead wood: no seed leaves the tables as they are", identical(fia_resample_dw(dw, cond, NA), dw))
expect("dead wood: both visits of a plot take the plot's count, in both tables; the other columns are kept", nrow(z$dwm) == 2 * sum(kk) && nrow(z$fall) == 3 * sum(kk[1:100]) && identical(names(z$dwm), names(dw$dwm)) && identical(z$key, "k") &&
       identical(z$dwm[, .N, by = plt_cn][order(plt_cn)]$N, rep(kk, 2)[rep(kk, 2) > 0]))
expect("dead wood: the caller's tables are not changed", nrow(dw$dwm) == 300 && !"pid" %in% names(dw$dwm))

# the dead carbon calibration data: counts and means follow the draw
cd <- data.table(plt_cn = sprintf("c%04d", 1:1000), condid = 1L, statecd = 53L, unitcd = 1L, countycd = 9L, plot = 1:1000, invyr = 2015L, stdage = 80, ecodiv = "M240", fortyp_grp = 200L,
                 c_ag_standing_dead_trees_short_tons_per_acre = (1:1000) / 100, c_down_dead_tons_per_acre = 1, c_litter_tons_per_acre = 1)
di <- data.table(plt_cn = cd$plt_cn, condid = 1L, dstrbcd1 = 0L, trtcd1 = 0L); cw <- data.table(StateClassId = 201L, FiaTypeGroups = "200")
a <- fia_dom_data(cd, di, list(MinInventoryYear = 1997), cw); b <- fia_dom_data(cd, di, list(MinInventoryYear = 1997), cw, seed = 5L); k5 <- fia_draw(fia_pid(53L, 1L, 9L, 1:1000), 5L)
expect("calibration data: no seed is the plots as sampled", a$obs$n == 1000 && identical(a, fia_dom_data(cd, di, list(MinInventoryYear = 1997), cw, seed = NA)))
expect("calibration data: with a seed the count and the mean are the drawn plots'", b$obs$n == sum(k5) && isTRUE(all.equal(b$obs$standing_dead, sum(k5 * (1:1000) / 100 * 2.2417) / sum(k5))))

# the stand age plots
pl <- data.table(CN = sprintf("p%03d", 1:200), INVYR = 2015L, STATECD = 53L, UNITCD = 1L, COUNTYCD = 9L, PLOT = 1:200)
cq <- data.table(PLT_CN = pl$CN, CONDID = 1L, COND_STATUS_CD = 1L, CONDPROP_UNADJ = 1, STDAGE = 100 + 1:200, FORTYPCD = 201L)
f0 <- age_fia_plots(pl, cq, 1985L); f1 <- age_fia_plots(pl, cq, 1985L, seed = 4L); k4 <- fia_draw(fia_pid(53L, 1L, 9L, 1:200), 4L)
expect("stand age plots: no seed is every plot once; with a seed each plot's stand is repeated by its count", nrow(f0$plots) == 200 && nrow(f1$plots) == sum(k4) && identical(sort(f1$plots$Age), sort(rep(70 + 1:200, k4))) && identical(names(f1$plots), names(f0$plots)))

# ---- a national growth library: FIA Draws, and which result a Build copies (src/growth-draws.R, src/growth-copy.R) ------------------
source(file.path(pkg, "src", "growth-copy.R")); source(file.path(pkg, "src", "growth-draws.R"))
expect("draws in the run: blank is none; a number is read; 0 and over 100 are refused", is.na(run_draws(list())) && is.na(run_draws(list(RunDraws = NA))) && run_draws(list(RunDraws = 2)) == 2L && err(run_draws(list(RunDraws = 0))) && err(run_draws(list(RunDraws = 101))))
expect("draws: blank is none; a number is read; 0 and over 100 are refused",is.na(fia_draws(list())) && is.na(fia_draws(list(FiaDraws = NA))) && fia_draws(list(FiaDraws = 20)) == 20L && err(fia_draws(list(FiaDraws = 0))) && err(fia_draws(list(FiaDraws = 101))))
res <- data.table(ScenarioId = c(40L, 30L, 20L, 10L), Seed = c(NA, 7L, NA, 3L), Draws = list(1:20, integer(), integer(), integer()))   # newest first: a national result, a seeded Build, a plain Build
p <- copy_choose(res, NA); expect("choose: no seed takes the newest result fitted to the plots as sampled, its own curves", p$sid == 40L && p$from == "own")
p <- copy_choose(res, 5L); expect("choose: a seed takes that draw of the national result", p$sid == 40L && p$from == "draw")
p <- copy_choose(res, 7L); expect("choose: the newest result with the draw wins over an older one fitted with the seed", p$sid == 40L && p$from == "draw")
p <- copy_choose(res[-1], 7L); expect("choose: a result fitted with the seed is copied as its own curves", p$sid == 30L && p$from == "own")
p <- copy_choose(res, 25L); expect("choose: a draw nobody holds is not copied, and the reason names the draws there", is.na(p$sid) && grepl("draws 1 to 20", p$why))
p <- copy_choose(res[Seed %in% c(7L, 3L)], NA); expect("choose: no seed is not served by results that each have a seed", is.na(p$sid) && grepl("as sampled", p$why))
p <- copy_choose(res, 3L, sid = 20L); expect("choose: a named result is the only one looked at", is.na(p$sid))
p <- copy_choose(res, 3L, sid = 10L); expect("choose: a named result fitted with the seed", p$sid == 10L && p$from == "own")
p <- copy_choose(res, NA, sid = 99L); expect("choose: a named result with no curves", is.na(p$sid) && grepl("no growth curves", p$why))
if (requireNamespace("RSQLite", quietly = TRUE)) {
  f <- tempfile(fileext = ".ssim"); con <- DBI::dbConnect(RSQLite::SQLite(), f)
  DBI::dbWriteTable(con, "lucasCore_OutputGrowthParameter", data.frame(ScenarioId = c(10L, 10L, 40L)))
  DBI::dbWriteTable(con, "lucasCore_GrowthOptions", data.frame(ScenarioId = c(10L, 40L), FiaResampleSeed = c(3L, NA)))
  DBI::dbWriteTable(con, "lucasCore_DrawGrowthParameter", data.frame(ScenarioId = 40L, Draw = rep(1:4, each = 2)))
  r <- copy_results(con); DBI::dbDisconnect(con)
  expect("results: newest first, each with its own seed and the draws it holds", identical(r$ScenarioId, c(40L, 10L)) && is.na(r$Seed[1]) && r$Seed[2] == 3L && identical(sort(r$Draws[[1]]), 1:4) && !length(r$Draws[[2]]))
  p <- copy_plan(list(CurveLibrary = f, CurveScenarioId = NA), 2L); expect("plan: read from the library file", p$sid == 40L && p$from == "draw")
  con <- DBI::dbConnect(RSQLite::SQLite(), f); DBI::dbRemoveTable(con, "lucasCore_DrawGrowthParameter"); DBI::dbExecute(con, "ALTER TABLE lucasCore_GrowthOptions DROP COLUMN FiaResampleSeed"); r <- copy_results(con); DBI::dbDisconnect(con)
  expect("results: a library made before seeds and draws has neither", all(is.na(r$Seed)) && !length(unlist(r$Draws)))
  expect("plan: a library that cannot be read is left to the copy to explain", isTRUE(copy_plan(list(CurveLibrary = file.path(tempdir(), "none.ssim")), NA)$unread)) }
sets <- data.table(FiaTypeGroups = c("200", "910", "180;200"), LagClass = c("WestSoftwood", "WestHardwood", "WestSoftwood")); lag_of <- function(k) c("class:WestSoftwood" = 12, "class:WestHardwood" = 5, "type:200" = 9)[k]
l <- draw_lags(sets, c(5000, 300, 6000), lag_of, list(MinPlotsLag = 2000), FALSE)
expect("draw lags: a type with enough plots in the draw takes its own lag, another its class lag", identical(unname(l$Lag), c(9, 5, NA)) && identical(l$LagSource, c("Type", "Class WestHardwood", "Type")))
expect("draw lags: a fixed lag is every type's", all(draw_lags(sets, c(1, 1, 1), lag_of, list(MinPlotsLag = 2000, LagYears = 8), TRUE)$Lag == 8))

cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
