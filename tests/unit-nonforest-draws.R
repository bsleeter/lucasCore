# =============================================================================
# unit-nonforest-draws.R - the helpers of Non-forest draws in the run (src/nonforest-draws.R)
# =============================================================================
# Plain R, made-up tables, no SyncroSim: the setting, the two kinds of draws together, reading a table of draws, replacing a class's
# rows and scaling a draw's pools by what the Build made of the table value. The draws themselves (tools/make_grass_shrub.R --draws=N)
# and a Build with them are checked on a library.
# Usage: Rscript tests/unit-nonforest-draws.R
# =============================================================================
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
source(file.path(pkg, "src", "nonforest-draws.R"))
ok <- 0; bad <- 0
expect <- function(what, cond) { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, "\n") } }
stops <- function(e) inherits(tryCatch(e, error = function(x) x), "error")

# ---- the setting ----
expect("setting: blank, missing or no row is no draws", is.na(nf_draws_n(list(NonForestDraws = NA))) && is.na(nf_draws_n(list())) && is.na(nf_draws_n(NULL)) && is.na(nf_draws_n(list(NonForestDraws = integer()))))
expect("setting: a number from 1 to 100", nf_draws_n(list(NonForestDraws = 7)) == 7L && nf_draws_n(list(NonForestDraws = "20")) == 20L)
expect("setting: 0 and 101 stop", stops(nf_draws_n(list(NonForestDraws = 0))) && stops(nf_draws_n(list(NonForestDraws = 101))))
expect("together: either alone, or neither", nf_draws_both(5L, NA) == 5L && nf_draws_both(NA, 3L) == 3L && is.na(nf_draws_both(NA_integer_, NA_integer_)))
expect("together: the same number", nf_draws_both(4L, 4L) == 4L)
expect("together: different numbers stop", stops(nf_draws_both(4L, 5L)))

# ---- a table of draws ----
tmp <- file.path(tempdir(), "unit-nonforest-draws"); unlink(tmp, recursive = TRUE); dir.create(file.path(tmp, "stockflow", "draws"), recursive = TRUE)
d <- data.table(Draw = rep(1:3, each = 4), StratumId = rep(c("Prairie", "Prairie", "Desert", "Desert"), 3), StateClassId = rep(c("Grass", "Shrub"), 6), FlowGroupId = "Decay", Value = seq(0.1, 1.2, by = 0.1), AgeMin = NA)
saveRDS(as.data.frame(d[, lapply(.SD, as.character)][, Draw := as.integer(Draw)]), file.path(tmp, NF_DRAW_FILES[["rates"]])); path <- function(p) file.path(tmp, p)
x <- nf_draw_table(path, "rates", 1:2, "Prairie")
expect("table: the draws asked for and the study area's ecodivisions", nrow(x) == 4 && all(x$Draw %in% 1:2) && all(x$StratumId == "Prairie") && is.character(x$Value))
expect("table: every ecodivision without a study area", nrow(nf_draw_table(path, "rates", 3L)) == 4)
expect("table: a draw the package does not hold stops", stops(nf_draw_table(path, "rates", 1:4)))
expect("table: a missing table stops", stops(nf_draw_table(path, "growth", 1L)))
r <- nf_draw_rows(x, 2L); expect("rows: one draw, without the Draw column or an empty column", nrow(r) == 2 && !"Draw" %in% names(r) && !"AgeMin" %in% names(r) && all(r$Value == c("0.5", "0.6")))
base <- data.table(StratumId = c("Prairie", "Prairie", "Prairie"), StateClassId = c("Grass", "Shrub", "Marsh"), FlowGroupId = "Decay", Value = c("9", "9", "7"))
y <- nf_replace(base, r, c("Grass", "Shrub"))
expect("replace: the drawn classes' rows are the draw's, another class's row is kept", nrow(y) == 3 && y[StateClassId == "Marsh", Value] == "7" && setequal(y[StateClassId != "Marsh", Value], c("0.5", "0.6")))

# ---- an emergent wetland's methane share on a rate table ----
g <- data.table(StratumId = "Marine", StateClassId = rep(c("Marsh", "Fen"), each = 4), FlowGroupId = rep(c("soil co2", "soil ch4", "root co2", "root ch4"), 2), Value = c("0.49", "0.01", "0.38", "0.02", "0.5", "0.1", "0.3", "0.1"))
nf_ch4_share(g, data.table(StratumId = "Marine", StateClassId = "Marsh", f = 0.1), c("soil co2", "root co2"), c("soil ch4", "root ch4")); v <- as.numeric(g$Value)
expect("methane share: each pool's methane is the share of its emission, and CO2 the rest", isTRUE(all.equal(v[1:4], c(0.45, 0.05, 0.36, 0.04))))
expect("methane share: a class without a share of its own is left alone", all(g[StateClassId == "Fen", Value] == c("0.5", "0.1", "0.3", "0.1")))
expect("methane share: no budgets changes nothing", identical(copy(g), nf_ch4_share(copy(g), g[0, .(StratumId, StateClassId, f = numeric())], "soil co2", "soil ch4")))

# ---- a draw's pools ----
tab <- matrix(c(2, 0, 10, 4), 2); pre <- matrix(c(3, 0, 10, 6), 2); drawn <- matrix(c(4, 1, 12, 2), 2)
s <- nf_scale_pools(tab, pre, drawn)
expect("pools: the draw's value times what the Build made of the table value", isTRUE(all.equal(s, matrix(c(6, 1, 12, 3), 2))))
expect("pools: the table's own values give the Build's pools back", isTRUE(all.equal(nf_scale_pools(tab, pre, tab), pre)))

unlink(tmp, recursive = TRUE)
cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
