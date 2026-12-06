# =============================================================================
# resample.R - one seeded resampling of the FIA plots, shared by every fit of a Build (uncertainty plan, work package 3)
# =============================================================================
# Growth Curve Options: FIA Plot Resampling Seed. Blank = the plots as sampled, exactly as before. With a seed, every FIA plot gets a
# count (0, 1, 2, ...) drawn from the seed and the plot's own number: a Poisson draw with mean 1, the per-plot form of the bootstrap
# (user decision 2026-12-05). A plot's count does not depend on which other plots a fit reads, so the growth curves, carbon shares,
# site productivity, dead wood calibration, snag fall and the stand age matching all see the same plot the same number of times,
# also in a Build that copies part of its work. The rows of a plot are repeated by its count (0 = left out) after each fit's own
# filters, so counts, means, quantiles and weighted fits all follow without their own weights.
# The plot is the physical plot (state, unit, county, plot number), the same over its visits; plt_cn is one visit.
# =============================================================================

# the physical plot's id, as growth_data(), carbon_data() and fia_dom_data() write it
fia_pid <- function(statecd, unitcd, countycd, plot) sprintf("%02d-%d-%03d-%05d", as.integer(statecd), as.integer(unitcd), as.integer(countycd), as.integer(plot))

# the seed of an options row or list (Growth Curve Options); NA = no resampling
fia_seed <- function(opt) { v <- if (is.null(opt) || is.null(opt[["FiaResampleSeed"]]) || !length(opt[["FiaResampleSeed"]])) NA else opt[["FiaResampleSeed"]][1]
  v <- suppressWarnings(as.integer(v)); if (is.na(v)) return(NA_integer_)
  if (v < 1L || v > 1000000L) stop(sprintf("Growth Curve Options: the FIA plot resampling seed is %d; give a whole number from 1 to 1,000,000, or leave it blank", v), call. = FALSE)
  v }

# Growth Curve Options: FIA Draws - how many draws of the plots stage 2 fits beside its own curves (src/growth-draws.R); NA = none
fia_draws <- function(opt) { v <- if (is.null(opt) || is.null(opt[["FiaDraws"]]) || !length(opt[["FiaDraws"]])) NA else opt[["FiaDraws"]][1]
  v <- suppressWarnings(as.integer(v)); if (is.na(v)) return(NA_integer_)
  if (v < 1L || v > 100L) stop(sprintf("Growth Curve Options: FIA draws is %d; give a whole number from 1 to 100, or leave it blank", v), call. = FALSE)
  v }

# Growth Curve Options: FIA Draws in the Run - a Build whose run iteration k uses draw k of the source library's curves, with decay
# rates, a spin-up and starting stock maps of that draw (stages 2, 3, 4, 8); NA = none
run_draws <- function(opt) { v <- if (is.null(opt) || is.null(opt[["RunDraws"]]) || !length(opt[["RunDraws"]])) NA else opt[["RunDraws"]][1]
  v <- suppressWarnings(as.integer(v)); if (is.na(v)) return(NA_integer_)
  if (v < 1L || v > 100L) stop(sprintf("Growth Curve Options: FIA draws in the run is %d; give a whole number from 1 to 100, or leave it blank", v), call. = FALSE)
  v }

# a plot id -> a whole number below 2^31 - 1 (doubles hold every step exactly)
.fia_key <- function(pid) { p <- data.table::tstrsplit(pid, "-", fixed = TRUE); M <- 2147483647
  n <- lapply(p, function(v) { v <- suppressWarnings(as.numeric(v)); v[is.na(v)] <- 0; v }); h <- rep(7, length(pid))
  for (v in n) h <- (h * 100003 + v) %% M
  h }

# whole numbers below 2^31 - 1 scrambled, so plots with neighbouring numbers get unrelated draws (shift, exclusive-or and multiply
# rounds; every product stays below 2^53)
.fia_mix <- function(h) { M <- 2147483647; x <- function(h, s) as.numeric(bitwXor(as.integer(h), as.integer(h %/% s)))
  for (r in 1:2) { h <- (x(h, 32768) * 2654435) %% M; h <- (x(h, 8192) * 1597463) %% M; h <- (x(h, 65536) * 3266489) %% M }
  x(h, 4096) %% M }

.fia_draws <- new.env()
# the count of each plot under a seed: the same for a plot wherever and whenever it is asked for. NA seed = 1 for every plot.
fia_draw <- function(pid, seed) {
  if (is.na(seed)) return(rep(1L, length(pid)))
  pid <- as.character(pid); u <- unique(pid); ck <- as.character(seed)
  have <- .fia_draws[[ck]]; new <- setdiff(u, names(have))
  if (length(new)) {   # (a hash, not R's random numbers: those stay as they were, and no R version changes a draw)
    cnt <- stats::qpois((.fia_mix((.fia_key(new) + seed * 104729) %% 2147483647) + 0.5) / 2147483647, 1)
    have <- c(have, stats::setNames(as.integer(cnt), new)); assign(ck, have, envir = .fia_draws) }
  unname(have[pid]) }

# the rows of x repeated by their plot's count; key: the column holding the plot id. NA seed = x as it is.
fia_resample <- function(x, seed, key = "pid") {
  if (is.na(seed) || !nrow(x)) return(x)
  x <- data.table::as.data.table(x); x[rep.int(seq_len(nrow(x)), fia_draw(x[[key]], seed))] }

# the measured dead wood tables (fia_dead_wood(): dwm, fall), which hold the visit (plt_cn): its plot from the condition table
fia_resample_dw <- function(dw, cond, seed) {
  if (is.na(seed) || is.null(dw)) return(dw)
  pm <- unique(data.table::as.data.table(cond)[, .(plt_cn = as.character(plt_cn), pid = fia_pid(statecd, unitcd, countycd, plot))])
  for (k in c("dwm", "fall")) { x <- data.table::copy(data.table::as.data.table(dw[[k]])); x[, pid := pm$pid[match(as.character(plt_cn), pm$plt_cn)]]
    x <- fia_resample(x[!is.na(pid)], seed); x[, pid := NULL]; dw[[k]] <- x }
  dw }
