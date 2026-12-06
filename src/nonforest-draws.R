# =============================================================================
# nonforest-draws.R - draws of the grassland and shrubland rates and starting pools, for rate draws in a run (uncertainty plan,
# work package 5)
# =============================================================================
# (The emergent wetland classes have draws of the same kind, of their regional targets: tools/make_emergent_wetland.R --draws=N. The
# one setting turns on both, and what is said of the grass and shrub tables below holds for them.)
# The package holds, beside each grass and shrub table, the same table for draws 1 to N of its inputs (defaults/stockflow/draws/ and
# defaults/initialstocks/draws/, a Draw column first; tools/make_grass_shrub.R --draws=N). A draw resamples the windows the
# productivity and soil targets come from and changes each literature value by a factor from an assumed spread, then solves the
# rates and the steady-state pools again, so a draw's starting pools are those its own rates hold: a run of it does not drift.
# Carbon Method: Non-Forest Draws in the Run = n makes iteration k of a run use draw k (stage 3: the rates by iteration; stage 8:
# the starting maps by iteration) and iteration n + 1 the package's own tables, as FIA draws in the run does for the forest rates.
# The two are drawn apart (the plan: rates from separate sources are independent); set together they must be the same number, so
# every iteration has one set of forest rates and one of non-forest rates.
# No SyncroSim calls; tests/unit-nonforest-draws.R.
# =============================================================================
suppressPackageStartupMessages(library(data.table))

# .rds (xz), not .csv: the draw tables are N times the package tables, 165 MB as text for 12 draws and about 1 MB as .rds. Each holds
# the text the .csv would (every column character but Draw), so a stage reads the same values either way.
NF_DRAW_FILES <- c(rates = "stockflow/draws/nonforest-multipliers-grassland-shrubland.rds", growth = "stockflow/draws/nonforest-net-growth.rds",
                   steady = "initialstocks/draws/grassland-shrubland.rds", chaparral = "initialstocks/draws/chaparral.rds", sage = "initialstocks/draws/shrub-age.rds",
                   values = "stockflow/draws/grass-shrub-drawn-values.csv",
                   # the emergent wetland classes (tools/make_emergent_wetland.R --draws=N): draws of the regional targets, fitted again
                   wet_rates = "stockflow/draws/nonforest-multipliers-emergent-wetland.rds", wet_growth = "stockflow/draws/nonforest-net-growth-emergent-wetland.rds",
                   emergent = "initialstocks/draws/emergent-wetland.rds", wet_values = "stockflow/draws/emergent-wetland-drawn-values.csv")
# an emergent wetland's methane as the share f of what each belowground pool emits (co2 and ch4: the pools' CO2 and CH4 flow groups, in
# the same order; budgets: StratumId, StateClassId, f), on a rate table g: each pool's CO2 and CH4 shares still add to its emission.
# Stage 3 does this to the package's rows for a class whose target or cap the scenario sets, and to every draw's rows of that class
nf_ch4_share <- function(g, budgets, co2, ch4) {
  for (r in seq_len(nrow(budgets))) for (k in seq_along(co2)) {
    ic <- which(g$StratumId == budgets$StratumId[r] & g$StateClassId == budgets$StateClassId[r] & g$FlowGroupId == co2[k]); ih <- which(g$StratumId == budgets$StratumId[r] & g$StateClassId == budgets$StateClassId[r] & g$FlowGroupId == ch4[k])
    if (length(ic) != 1 || length(ih) != 1) next
    e <- as.numeric(g$Value[ic]) + as.numeric(g$Value[ih]); h <- round(e * budgets$f[r], 8); set(g, ih, "Value", as.character(h)); set(g, ic, "Value", as.character(round(e - h, 10))) }
  invisible(g) }

# the number of non-forest draws in the run a Carbon Method row asks for: NA (none) or 1 to 100
nf_draws_n <- function(opt) { v <- if (is.null(opt) || is.null(opt[["NonForestDraws"]]) || !length(opt[["NonForestDraws"]])) NA else opt[["NonForestDraws"]][1]
  v <- suppressWarnings(as.integer(v)); if (is.na(v)) return(NA_integer_)
  if (v < 1L || v > 100L) stop(sprintf("Carbon Method: Non-forest draws in the run is %d; give a whole number from 1 to 100, or leave it blank", v), call. = FALSE)
  v }

# FIA draws in the run and non-forest draws in the run together: the number of iterations with draws of their own (NA = none)
nf_draws_both <- function(fia, nonforest) {
  if (!is.na(fia) && !is.na(nonforest) && fia != nonforest)
    stop(sprintf("FIA draws in the run (%d, Growth Curve Options) and Non-forest draws in the run (%d, Carbon Method) differ: set the same number, so each iteration has one draw of each", fia, nonforest), call. = FALSE)
  if (!is.na(fia)) fia else nonforest }

# one of the package's draw tables (path = a function from a table's place under defaults/ to its file: in a stage,
# function(p) pkg_file("defaults", p), so the file counts in the stage's resume record), the draws asked for and, where the table
# has ecodivisions, those of the study area; every column as text, as the package tables are read. Stops when a draw asked for is
# not held.
nf_draw_table <- function(path, which, draws, strata = NULL) {
  f <- path(NF_DRAW_FILES[[which]])
  if (!file.exists(f)) stop(sprintf("Non-forest draws in the run: this lucasCore has no table of draws (%s); make them with tools/make_grass_shrub.R --draws=N", NF_DRAW_FILES[[which]]), call. = FALSE)
  x <- if (grepl("\\.rds$", f)) { y <- as.data.table(readRDS(f)); for (cn in setdiff(names(y), "Draw")) set(y, j = cn, value = as.character(y[[cn]])); y } else
    fread(f, colClasses = "character", na.strings = "", encoding = "UTF-8")
  x[, Draw := as.integer(Draw)]
  miss <- setdiff(draws, unique(x$Draw))
  if (length(miss)) stop(sprintf("Non-forest draws in the run: the package holds draws %s of the grass and shrub tables, not draw %s; give a smaller number, or make more with tools/make_grass_shrub.R --draws=N",
                                 paste(range(x$Draw), collapse = " to "), paste(utils::head(miss, 5), collapse = ", ")), call. = FALSE)
  x <- x[Draw %in% draws]; sc <- intersect(c("StratumId", "StratumID"), names(x))
  if (!is.null(strata) && length(sc)) x <- x[is.na(get(sc)) | get(sc) %in% strata]
  x }

# one draw's rows of a draw table, without the Draw column and without columns that hold nothing
nf_draw_rows <- function(x, k) { y <- x[Draw == k][, Draw := NULL]; y[, which(vapply(y, function(v) any(!is.na(v)), TRUE)), with = FALSE] }

# a table with the rows of the drawn classes replaced by a draw's (the other classes' rows kept)
nf_replace <- function(x, rows, classes, col = "StateClassId") rbind(x[!get(col) %in% classes], rows, fill = TRUE)

# a cell's pool in a draw = the draw's table value x what the Build's later steps made of the table value (the productivity
# multipliers): pre / tab where the table value is not 0, else the draw's value as it is. tab, pre, drawn: cells x stock types
nf_scale_pools <- function(tab, pre, drawn) { f <- ifelse(tab != 0, pre / tab, 1); drawn * f }
