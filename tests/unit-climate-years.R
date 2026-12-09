# =============================================================================
# unit-climate-years.R - the years' climate maps on parallel workers (src/climate.R: climate_emit_years)
# =============================================================================
# What a worker is sent and what it makes of it, without SyncroSim: the fields of a year (its own, and last year's rain), rasters
# packed and unpacked with nothing lost, and every name a worker is given defined where the stage would find it.
#   Rscript tests/unit-climate-years.R
# =============================================================================
suppressPackageStartupMessages({ library(terra); library(data.table) })
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
ok <- 0; bad <- 0
expect <- function(what, cond) { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, "\n") } }
defs <- function(file, want = NULL) { out <- character(); for (e in parse(file.path(pkg, "src", file), keep.source = FALSE))
  if (is.call(e) && identical(e[[1]], as.name("<-")) && is.name(e[[2]])) { n <- as.character(e[[2]]); out <- c(out, n); if (is.null(want) || n %in% want) eval(e, globalenv()) }; out }
in_climate <- defs("climate.R", c("climate_pack", "climate_unpack", "climate_year_fields", "rap_water_year", "RAP_SEASONS", "CLIMATE_WORKER_NAMES", "climate_worker_year", "climate_emit_years"))
in_shared <- defs("shared.R", character())

# ---- every name a worker is given is defined in climate.R or shared.R ----
expect("the names sent to a worker are all defined", !length(setdiff(CLIMATE_WORKER_NAMES, c(in_climate, in_shared))))
expect("a worker sets PROJ as the stage does", "clear_syncrosim_proj" %in% CLIMATE_WORKER_NAMES &&
  any(grepl("clear_syncrosim_proj()", deparse(parse(file.path(pkg, "src", "climate.R"), keep.source = FALSE)), fixed = TRUE)))
# (a function made inside climate_emit_years would be sent to each worker with that call's rasters)
expect("the worker's function is the top-level one", any(grepl("par_lapply_mem(as.list(years), climate_worker_year,", paste(deparse(climate_emit_years), collapse = " "), fixed = TRUE)))

# ---- rasters packed for a worker come back with the same values and names; tables and NULLs are left alone ----
r <- rast(nrows = 6, ncols = 5, xmin = 0, xmax = 5, ymin = 0, ymax = 6, crs = "EPSG:4326"); set.seed(1)
st <- function(years, k) { x <- rast(lapply(years, function(y) setValues(r, runif(ncell(r)) * k + y))); names(x) <- years; x }
yrs <- 2023:2026; f <- list(T = st(yrs, 1), P = st(yrs, 1000), S = lapply(RAP_SEASONS, function(m) st(yrs, 300)), Sn = lapply(RAP_SEASONS, function(m) setValues(r, 250)),
                            Tn = setValues(r, 8), Pn = setValues(r, 1000), nrm = list(forest = setValues(r, 1200), nonforest = setValues(r, 900)), climate = "test")
b <- list(fm = data.table(FlowGroupId = "g", Model = "Q10"), P = r, prm = list(q10 = list(g = 2), coef = list(), tidal = NULL, draws = NULL), f = f)
p <- climate_pack(b); u <- climate_unpack(p)
same <- function(a, b) identical(values(a), values(b)) && identical(names(a), names(b))
expect("packed: no raster left as it was", !any(vapply(rapply(p, function(x) inherits(x, "SpatRaster"), how = "unlist"), isTRUE, TRUE)))
expect("unpacked: the annual series as sent", same(u$f$T, f$T) && same(u$f$P, f$P))
expect("unpacked: the seasons and their normals as sent", all(vapply(names(RAP_SEASONS), function(k) same(u$f$S[[k]], f$S[[k]]) && same(u$f$Sn[[k]], f$Sn[[k]]), TRUE)))
expect("unpacked: the table, the label and the empty parts as sent", identical(u$fm, b$fm) && identical(u$f$climate, "test") && is.null(u$prm$tidal) && identical(u$prm$q10, b$prm$q10))

# ---- a year's fields: its own temperature and rain, last year's rain, and the water year from the year and the one before ----
x <- climate_year_fields(2025, f)
expect("year: its own temperature and rain", same(x$Ty, f$T[["2025"]]) && same(x$Py, f$P[["2025"]]))
expect("year: last year's rain", same(x$Pl, f$P[["2024"]]))
expect("year: the water year's seasons are the year's", all(vapply(names(RAP_SEASONS), function(k) same(x$wy$S[[k]], f$S[[k]][["2025"]]), TRUE)))
expect("year: the water year's last rain is the sum of the seasons of the year before", identical(values(x$wy$Pl), values(Reduce(`+`, lapply(f$S, `[[`, "2024")))))
f0 <- f; f0["S"] <- list(NULL); expect("year: no water year without seasons", is.null(climate_year_fields(2025, f0)$wy))

cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
