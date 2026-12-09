# =============================================================================
# unit-suitability-fit.R - what a stage 10 worker runs for one surface (src/suitability-fit.R)
# =============================================================================
# Without SyncroSim, on a small made-up fitting grid: a year's sample is the same whether a surface is sampled alone or with the
# others (the layers they share are read once), a year's events and controls are what the rules say, and the model terms shrink
# or leave with the distinct values of a covariate.
#   Rscript tests/unit-suitability-fit.R
# =============================================================================
suppressPackageStartupMessages({ library(terra); library(data.table) })
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
ok <- 0; bad <- 0
expect <- function(what, cond) { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, "\n") } }
source(file.path(pkg, "src", "suitability-fit.R"))
lc_group <- function(n) data.table::fcase(n %in% 41:43, "Forest", n == 52, "Shrub", n == 71, "Grass", n %in% 81:82, "Agriculture", default = NA_character_)

# ---- a made-up fitting grid: three years of land cover, a region, GAP status, burns and two covariates ----
td <- file.path(tempdir(), "suit"); dir.create(td, showWarnings = FALSE); g <- rast(nrows = 20, ncols = 25, xmin = 0, xmax = 750, ymin = 0, ymax = 600, crs = "EPSG:5070"); n <- ncell(g)
wr <- function(v, name) { f <- file.path(td, paste0(name, ".tif")); writeRaster(setValues(g, v), f, overwrite = TRUE); f }
set.seed(3); lc0 <- sample(c(41, 52, 71, 81, 21), n, TRUE); lc1 <- lc0; ev1 <- sample(which(lc0 %in% c(41, 52, 71)), 30); lc1[ev1] <- 22
lc2 <- lc1; ev2 <- sample(which(lc1 %in% c(41, 52, 71)), 20); lc2[ev2] <- 22
gap <- sample(1:4, n, TRUE); reg <- rep(1, n); reg[1:25] <- NA; burn <- rep(0, n); burn[26:50] <- 1
files <- list(nl = c(`2000` = wr(lc0, "nl0"), `2001` = wr(lc1, "nl1"), `2002` = wr(lc2, "nl2")), gap = wr(gap, "gap"), reg = wr(reg, "reg"),
              bf = c(`2000` = wr(rep(0, n), "b0"), `2001` = wr(burn, "b1"), `2002` = wr(rep(0, n), "b2")), slope = wr(runif(n) * 30, "slope"), elev = wr(runif(n) * 900, "elev"))
A <- function(to, exg = integer(), sc = integer()) list(nl = files$nl, lp = list(`2001` = c(Slope = files$slope, Elev = files$elev), `2002` = c(Slope = files$slope, Elev = files$elev)), bf = files$bf, lf = NULL,
  reg = files$reg, gap = files$gap, sc = sc, nots = c(21:24, 11, 12), exg = exg, lc = NULL, kind = NA_character_, y0 = 2000L, y1 = 2002L, fk = NA_character_, fn = 5L, to = to, nctrl = 40L, bw = 1L, nc = ncol(g),
  patch = function(ev, nc) length(ev), clear = function() NULL, rfy = NULL)
reads <- 0; v <- function(f) { reads <<- reads + 1; values(rast(f), mat = FALSE) }

# ---- a year's sample ----
s1 <- suit_sample_year(2001L, A(22L), v); d <- s1$d
want <- setdiff(ev1, c(1:25, 26:50))   # not outside the region, not on a burn of the year or the year before
expect("events: the cells that became the event class, in the region and not burned", d[Event == 1, .N] == length(want) && s1$ps$Cells == length(want))
expect("controls: as many as asked, weighted to the unchanged land", d[Event == 0, .N] == 40L && all(d[Event == 0, W] > 1) && all(d[Event == 1, W] == 1))
expect("covariates: a column for each layer, a value for each cell", all(c("Slope", "Elev", "LC") %in% names(d)) && !anyNA(d$Slope))
expect("the same year again draws the same controls", isTRUE(all.equal(suit_sample_year(2001L, A(22L), v)$d, d, check.attributes = FALSE)))   # (not identical(): the table above has been queried, which marks it)
s2 <- suit_sample_year(2001L, A(22L, exg = 1L), v)
expect("an excluded GAP status takes its cells out", s2$d[Event == 1, .N] == sum(gap[want] != 1))
s3 <- suit_sample_year(2002L, A(22L), v); burned <- 26:50
expect("the year after a burn is still inside the burn window", s3$d[Event == 1, .N] == length(setdiff(ev2, c(1:25, burned))))

# ---- every surface in one pass: the same samples, the shared layers read once ----
SA <- list(Dev = A(22L), DevNoGap1 = A(22L, exg = 1L), FromForest = A(22L, sc = 41L)); reads <- 0
alone <- lapply(SA, function(a) suit_sample_year(2001L, a, v)); r_alone <- reads
tog <- suit_sample_surfaces(2001L, SA)
expect("together: each surface's sample is the one it has alone", identical(names(tog), names(SA)) && all(vapply(names(SA), function(k) identical(tog[[k]]$d, alone[[k]]$d) && identical(tog[[k]]$ps, alone[[k]]$ps), TRUE)))
reads <- 0; memo <- new.env(); vm <- function(f) { if (is.null(memo[[f]])) { reads <<- reads + 1; memo[[f]] <- values(rast(f), mat = FALSE) }; memo[[f]] }
for (a in SA) suit_sample_year(2001L, a, vm)
expect("together: a layer is read once, not once a surface", reads == 8 && r_alone == 3 * reads)

# ---- model terms ----
notes <- character(); note <- function(s) notes <<- c(notes, s)
dd <- data.table(a = rep(1:3, 10), b = rep(1:5, 6), c = seq_len(30))
tm <- suit_fit_terms(dd, c("s(a, k = 6)", "s(b, k = 6)", "s(c, k = 6)", "LC", "s(County, bs = \"re\")"), "Test", note)
expect("terms: under 4 distinct values leaves, with a note", !any(grepl("s\\(a,", tm)) && length(notes) == 1 && grepl("Test: a dropped \\(3 distinct values", notes))
expect("terms: a basis larger than the distinct values shrinks to them less one", "s(b, k = 4)" %in% tm)
expect("terms: the others are left as they are", all(c("s(c, k = 6)", "LC", "s(County, bs = \"re\")") %in% tm))
notes <- character(); expect("terms: a second pass changes nothing and notes nothing", identical(suit_fit_terms(dd, tm, "Test", note), tm) && !length(notes))

cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
