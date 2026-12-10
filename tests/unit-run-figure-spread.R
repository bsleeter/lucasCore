# unit-run-figure-spread.R - the maps the spread of carbon figure adds up, by iteration (src/run-figures.R, it_stock_files). Plain R.
# Run: Rscript tests/unit-run-figure-spread.R
here <- tryCatch(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE)))), error = function(e) "tests")
suppressPackageStartupMessages(library(data.table))
source(file.path(here, "..", "src", "run-figures.R"))
n <- 0L; ok <- function(what, cond) { n <<- n + 1L; if (!isTRUE(cond)) stop("FAIL: ", what); cat("pass:", what, "\n") }
d <- file.path(tempdir(), "spread"); dir.create(d, showWarnings = FALSE)
mk <- function(it, grp) { f <- file.path(d, sprintf("%s.it%d.tif", gsub("[^A-Za-z]+", "", grp), it)); writeLines("x", f); data.table(Iteration = it, Grp = grp, File = f) }
LIVE <- c("Biomass: Foliage", "Biomass: Merchantable"); DEAD <- c("DOM: Snag Stem", "Deep Soil")
mem <- rbind(data.table(Grp = "Total Ecosystem", Typ = c(LIVE, DEAD)), data.table(Grp = "Biomass: Total", Typ = LIVE))
types <- function(its) rbindlist(lapply(its, function(i) rbindlist(lapply(paste0(c(LIVE, DEAD), " [Type]"), function(g) mk(i, g)))))
# a run on a 2.6.0 Build: the stock types of every iteration, no summary group
X <- list(stk_it = types(1:3), stk_mem = mem)
te <- it_stock_files(X, "Total Ecosystem"); lv <- it_stock_files(X, "Biomass: Total")
ok("stock types: every iteration, the four types of Total Ecosystem", identical(names(te), c("1", "2", "3")) && all(lengths(te) == 4L))
ok("stock types: live carbon adds up the biomass types alone", all(lengths(lv) == 2L) && all(grepl("Biomass", basename(unlist(lv)))))
# an earlier run with the maps of every iteration switched on by hand: the summary group's own map is used
X2 <- list(stk_it = rbind(types(1:2), mk(1, "Total Ecosystem"), mk(2, "Total Ecosystem")), stk_mem = mem)
te2 <- it_stock_files(X2, "Total Ecosystem")
ok("the group's own map: one file an iteration", all(lengths(te2) == 1L) && all(grepl("TotalEcosystem", unlist(te2))))
# an iteration missing a type, or whose file is gone, is left out; fewer than two iterations: no figure
X3 <- X; X3$stk_it <- X$stk_it[!(Iteration == 2 & Grp == "Deep Soil [Type]")]
ok("an iteration lacking a stock type is left out", identical(names(it_stock_files(X3, "Total Ecosystem")), c("1", "3")) && length(it_stock_files(X3, "Biomass: Total")) == 3L)
file.remove(X$stk_it[Iteration == 3 & Grp == "Biomass: Foliage [Type]", File])
ok("an iteration whose file is missing is left out", identical(names(it_stock_files(X, "Biomass: Total")), c("1", "2")))
ok("one iteration with maps: none", is.null(it_stock_files(list(stk_it = types(1), stk_mem = mem), "Total Ecosystem")))
ok("no maps of each iteration: none", is.null(it_stock_files(list(stk_it = data.table(), stk_mem = mem), "Total Ecosystem")) && is.null(it_stock_files(list(), "Total Ecosystem")))
ok("no membership and no group map: none", is.null(it_stock_files(list(stk_it = types(1:2), stk_mem = mem[0]), "Total Ecosystem")))
cat(sprintf("\nALL %d CHECKS PASSED\n", n))
