# =============================================================================
# unit-climate-draws.R - Climate response draws in the run (uncertainty plan, work package 5; no SyncroSim)
# =============================================================================
# Checks that Climate Options, the update method and the options page know the setting; that the package's table of draws holds every
# stratum in every draw and sits about the package's own coefficients; and, on a small grid, that the emitter writes one forest growth
# map per draw and year with that draw's coefficients, that the iteration after the last draw is given the package's own maps, and
# that a method without draws ignores the setting.
# Usage: Rscript tests/unit-climate-draws.R
# =============================================================================
suppressPackageStartupMessages({ library(data.table); library(terra) })
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
ok <- 0; bad <- 0
expect <- function(what, cond, detail = "") { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, detail, "\n") } }
rd <- function(...) paste(readLines(file.path(pkg, ...)), collapse = "\n")
px <- rd("package.xml"); cl <- readLines(file.path(pkg, "src/climate.R")); ui <- rd("ui/ClimateOptionsView.cs"); up <- rd("ui/LucasCoreUpdates.cs")
fmt <- fread(file.path(pkg, "defaults/climate/flow-multipliers.csv"), colClasses = "character", na.strings = "")
expect("package.xml: Climate Options has ResponseDraws, an optional whole number from 1 to 100",
       grepl('name="ResponseDraws"[^>]*dataType="Integer"[^>]*isOptional="True"[^>]*formula1="1"[^>]*formula2="100"', px))
expect("an update method adds the column to existing libraries", grepl('AddColumn(store, "lucasCore_ClimateOptions", "ResponseDraws", "INTEGER")', up, fixed = TRUE))
expect("the Climate Options page writes and shows the setting", grepl('Write("ResponseDraws", v)', ui, fixed = TRUE) && grepl('Value("ResponseDraws")', ui, fixed = TRUE))

# the package's table of draws
D <- fread(file.path(pkg, "defaults/climate/draws/tree-ring-coefficients.csv")); C <- fread(file.path(pkg, "defaults/climate/tree-ring-coefficients.csv"))
nd <- max(D$Draw)
expect("the package holds draws 1 to N of the tree-ring coefficients, each with every stratum of the package table once",
       setequal(D$Draw, seq_len(nd)) && nd >= 10 && all(D[, .(ok = setequal(Id, C$Id) && .N == nrow(C)), by = Draw]$ok))
m <- D[, .(bp = mean(PrecipCoef), sp = sd(PrecipCoef)), by = Id]; m[, own := C$PrecipCoef[match(Id, C$Id)]]
expect("the draws differ, and their mean precipitation coefficient is within two of their standard deviations of the package's", all(m$sp > 0) && all(abs(m$bp - m$own) < 2 * m$sp),
       paste(sprintf("%s %.3f vs %.3f (sd %.3f)", m$Id, m$bp, m$own, m$sp)[abs(m$bp - m$own) >= 2 * m$sp], collapse = "; "))

e <- new.env(); eval(parse(text = cl), envir = e); wd <- tempfile(); dir.create(wd); said <- character(); checks <- list()
ids <- C$Id[1:2]; st <- data.table(Name = C$StratumId[1:2], Id = ids)
stubs <- list(write_raster = function(r, f, type) { f <- file.path(wd, f); terra::writeRaster(r, f, overwrite = TRUE); f },
              pkg_file = function(...) file.path(pkg, ...),
              read_default = function(...) fread(file.path(pkg, "defaults", ...), colClasses = "character", na.strings = ""),
              check = function(stage, what, cond, detail = "") checks[[length(checks) + 1]] <<- list(what = what, ok = isTRUE(cond)),
              say = function(...) said <<- c(said, sprintf(...)), fail = function(...) stop(sprintf(...), call. = FALSE),
              stsim_list = function(x) if (x == "FlowGroup") data.table(Name = unique(fmt$FlowGroupId)) else if (x == "Stratum") st else data.table(Name = character(), Id = integer()),
              read_dom_parameters = function() fread(file.path(pkg, "defaults/cbm/dom-parameters.csv"), na.strings = "")[, .(StratumId = NA_character_, Pool, BaseDecayRate, ReferenceTemperature, Q10, ShareEmitted, TransferToBGSlow)])
for (n in names(stubs)) assign(n, stubs[[n]], envir = e)

# the number of draws
expect("blank means none; a number is read; outside 1 to 100 stops", is.na(e$climate_draws_n(list())) && is.na(e$climate_draws_n(data.frame(ResponseDraws = NA))) &&
       identical(e$climate_draws_n(data.frame(ResponseDraws = 5)), 5L) && inherits(try(e$climate_draws_n(list(ResponseDraws = 0)), silent = TRUE), "try-error") &&
       inherits(try(e$climate_draws_n(list(ResponseDraws = 101)), silent = TRUE), "try-error"))
cf <- e$climate_draw_coefs(D, 3, ids)
expect("the coefficients of a draw are the table's rows of that draw, in the order of the strata asked for", length(cf) == 3 &&
       isTRUE(all.equal(cf[[2]]$bp, D[Draw == 2][match(ids, Id), PrecipCoef])) && isTRUE(all.equal(cf[[3]]$bt, D[Draw == 3][match(ids, Id), TempCoef])))
expect("asking for more draws than the package holds stops with the number it holds", grepl(sprintf("draws 1 to %d", nd), tryCatch(e$climate_draw_coefs(D, nd + 1L, ids), error = conditionMessage)))
expect("a stratum the draws lack stops", grepl("no tree-ring coefficients for stratum 999", tryCatch(e$climate_draw_coefs(D, 2, c(ids, 999L)), error = conditionMessage)))
expect("a draw's multiplier: 1 at the normal climate, floored at 0, NA outside the land",
       all(e$climate_draw_values(cf[[1]], ids, 1, 1, 0) == 1) && e$climate_draw_values(data.frame(Id = 1L, bp = 2, bl = 0, bt = 0), 1L, 0.2, 1, 0) == 0 && is.na(e$climate_draw_values(cf[[1]], NA_integer_, 1, 1, 0)))

# the emitter on a 2 x 2 grid of two strata, two years, three draws; forest growth by tree ring, everything else off
P <- rast(nrows = 2, ncols = 2, xmin = 0, xmax = 2000, ymin = 0, ymax = 2000, crs = "EPSG:5070", vals = c(ids[1], ids[2], ids[1], ids[2]))
co <- data.frame(ForestGrowthModel = 3L, NonForestGrowthModel = 1L, DecompositionModel = 1L, WetlandGrowthModel = 1L, ResponseDraws = 3L)
run <- function(co) { fm <- e$climate_flows(co, "t"); prm <- e$climate_params(fm, P, "t", NULL); em <- e$climate_emitter(fm, P, prm); Tn <- 10; Pn <- 1000
  for (y in 2001:2002) em$emit(y, init(P, Tn + 1), init(P, Pn * 0.8), init(P, Pn * 1.1), init(P, Tn), init(P, Pn), e$climate_normals(init(P, Tn), init(P, Pn)), "test")
  list(fm = fm, out = e$climate_finish(em, fm, P, "t")) }
r <- run(co); rows <- r$out$rows; g <- r$fm$FlowGroupId; ng <- length(g)
expect("forest growth by tree ring has flow groups here", ng >= 1)
expect("one map per draw, flow group and year, as rows of iterations 1 to 3", nrow(rows[Iteration %in% 1:3 & Timestep <= 2002]) == 3 * ng * 2 &&
       all(file.exists(rows$MultiplierFileName)) && uniqueN(rows[Iteration %in% 1:3 & Timestep <= 2002, MultiplierFileName]) == 3 * ng * 2)
val <- function(it, y) values(rast(rows[(if (is.na(it)) is.na(Iteration) else Iteration %in% it) & Timestep == y & FlowGroupId == g[1], MultiplierFileName]), mat = FALSE)
want <- function(k) { x <- D[Draw == k][match(c(ids[1], ids[2], ids[1], ids[2]), Id)]; round(pmax(1 + x$PrecipCoef * (0.8 - 1) + x$PrecipLagCoef * (1.1 - 1) + x$TempCoef * 1, 0), 3) }
expect("each draw's map holds that draw's coefficients, stratum by stratum", all(vapply(1:3, function(k) isTRUE(all.equal(val(k, 2001), want(k), tolerance = 1e-6)), TRUE)),
       paste(val(2, 2001), collapse = " "))
own <- { x <- C[match(c(ids[1], ids[2], ids[1], ids[2]), Id)]; round(pmax(1 + x$PrecipCoef * -0.2 + x$PrecipLagCoef * 0.1 + x$TempCoef, 0), 3) }
expect("the rows with no iteration keep the package's own map", isTRUE(all.equal(val(NA, 2001), own, tolerance = 1e-6)))
expect("the iteration after the last draw names the package's own maps", identical(sort(rows[Iteration == 4 & Timestep <= 2002, MultiplierFileName]), sort(rows[is.na(Iteration) & Timestep <= 2002, MultiplierFileName])))
expect("every iteration, and the rows with none, has the 1.0 map the year after the last", all(basename(rows[Timestep == 2003, MultiplierFileName]) == "One.tif") &&
       nrow(rows[Timestep == 2003 & !is.na(Iteration)]) == 4 * ng && nrow(rows[Timestep == 2003 & is.na(Iteration)]) == ng)
expect("the stage's checks pass and the log names the draws", all(vapply(checks, `[[`, TRUE, "ok")) && any(grepl("every draw has a map", vapply(checks, `[[`, "", "what"))) && any(grepl("3 draws of the tree-ring coefficients", said)))
# no draws asked for: no Iteration rows; Miami NPP with a number: said and ignored
r0 <- run(within(co, ResponseDraws <- NA)); expect("blank: the rows are as before, with no iteration", !"Iteration" %in% names(r0$out$rows) || all(is.na(r0$out$rows$Iteration)))
said <- character(); r2 <- run(within(co, ForestGrowthModel <- 2L))
expect("forest growth by Miami NPP: the setting is ignored and the log says so", (!"Iteration" %in% names(r2$out$rows) || all(is.na(r2$out$rows$Iteration))) && any(grepl("has no draws", said)))
expect("stage 7 stops when another set of draws in the run has a different number", any(grepl("give the same number in each", readLines(file.path(pkg, "src/7-climate-multipliers.R")), fixed = TRUE)))
cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
