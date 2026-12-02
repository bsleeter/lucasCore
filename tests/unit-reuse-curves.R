# Fast test of tools/reuse-curves.R find_curves (no SyncroSim): a Build copies growth curves only from a library whose result was fitted
# with the same Growth Curve Options (blanks = package defaults), PRISM grid and FIA DataMart folder; the newest such library wins.
# Run: Rscript tests/unit-reuse-curves.R (from the package root)
suppressPackageStartupMessages({ library(data.table); library(DBI) })
source(file.path("tools", "reuse-curves.R"))
fails <- 0L; n <- 0L
check <- function(what, ok) { n <<- n + 1L; if (!isTRUE(ok)) fails <<- fails + 1L; cat(if (isTRUE(ok)) "PASS " else "FAIL ", what, "\n", sep = "") }
dflt <- c(curve_defaults(".", "GrowthOptions"), curve_defaults(".", "ClimateOptions"))
dir <- tempfile("libs"); dir.create(dir); FIA <- "E:/lucasData/forest/fia-datamart"
# a stand-in library: result `id` with curves, its Growth Curve Options, PRISM grid and stage 2 FIA folder
mk <- function(name, id, go = list(), prism = NA, fia = FIA, curves = TRUE, age = 0) {
  f <- file.path(dir, name); con <- dbConnect(RSQLite::SQLite(), f)
  dbWriteTable(con, "lucasCore_OutputGrowthParameter", data.frame(ScenarioId = if (curves) id else integer(), Value = if (curves) 1 else numeric()))
  g <- data.frame(ScenarioId = id); for (k in CURVE_FIT_COLS) g[[k]] <- if (!is.null(go[[k]])) go[[k]] else NA; dbWriteTable(con, "lucasCore_GrowthOptions", g)
  dbWriteTable(con, "lucasCore_ClimateOptions", data.frame(ScenarioId = id, PrismGrid = prism))
  dbWriteTable(con, "lucasCore_OutputDataSources", data.frame(ScenarioId = id, Stage = "2 Growth Curves", DataSource = "FiaDataMartFolder", Path = fia))
  dbDisconnect(con); Sys.setFileTime(f, Sys.time() - age); f }
want <- curve_key(list(), NA, FIA, dflt)
a <- mk("a.ssim", 5, age = 300); b <- mk("b.ssim", 9, age = 100)
check("the newest library fitted with the same options (blanks = defaults) is chosen", identical(find_curves(want, dir, dflt = dflt)$library, normalizePath(b, winslash = "/")))
check("the result with the curves is named", identical(find_curves(want, dir, dflt = dflt)$scenario, 9L))
check("the library being built is never its own source", identical(find_curves(want, dir, exclude = b, dflt = dflt)$library, normalizePath(a, winslash = "/")))
invisible(mk("c.ssim", 3, go = list(Penalty = 0.5)))
check("a different fitting setting does not match", is.null(find_curves(curve_key(list(Penalty = 0.2), NA, FIA, dflt), dir, dflt = dflt)))
check("the same non-default setting matches", identical(find_curves(curve_key(list(Penalty = 0.5), NA, FIA, dflt), dir, dflt = dflt)$scenario, 3L))
check("a different FIA DataMart folder does not match", is.null(find_curves(curve_key(list(), NA, "D:/other/fia", dflt), dir, exclude = character(), dflt = dflt)))
invisible(mk("d.ssim", 4, prism = 2L))
check("a different PRISM grid does not match", identical(find_curves(curve_key(list(), 2L, FIA, dflt), dir, dflt = dflt)$scenario, 4L) &&
      !identical(find_curves(want, dir, dflt = dflt)$scenario, 4L))
invisible(mk("e.ssim", 7, curves = FALSE))
check("a library with no fitted curves is skipped", !identical(find_curves(want, dir, dflt = dflt)$library, normalizePath(file.path(dir, "e.ssim"), winslash = "/")))
writeLines("not a database", file.path(dir, "f.ssim"))
check("an unreadable file is skipped", !is.null(find_curves(want, dir, dflt = dflt)))
unlink(dir, recursive = TRUE)
cat(sprintf("%d checks, %d failed\n", n, fails)); if (fails) quit(status = 1)
