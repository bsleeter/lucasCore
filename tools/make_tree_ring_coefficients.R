# =============================================================================
# make_tree_ring_coefficients.R - defaults/climate/tree-ring-coefficients.csv from the ITRDB chronologies and annual PRISM
# =============================================================================
# Runs dev/climate/05-itrdb-parse.R (site table and ring-width series) and dev/climate/07-itrdb-full-period.R (per-site fits of the
# standard ring-width index on PRISM, 1895-2023, pooled by ecodivision with a random-effects mean), then writes one row per FIA
# ecodivision:
#   multiplier = 1 + PrecipCoef * (P / P normal - 1) + PrecipLagCoef * (P last year / P normal - 1) + TempCoef * (T - T normal)
# Ecodivisions with fewer than MIN_SITES sites take the pooled CONUS coefficients. Inputs: Data Sources/ITRDB/chronologies (NOAA
# NCEI ITRDB, CONUS base sites) and Data Sources/Climate/prism/annual-us25m (PRISM current release).
# Usage: Rscript tools/make_tree_ring_coefficients.R [--refit]   (without --refit, reuses dev/climate/itrdb-full-site-fits.csv)
# =============================================================================
suppressPackageStartupMessages(library(data.table))
MIN_SITES <- 10
ARGS <- commandArgs(TRUE); arg <- function(n, d = NA) { v <- sub(paste0("^--", n, "=?"), "", grep(paste0("^--", n, "(=|$)"), ARGS, value = TRUE)); if (length(v)) v[1] else d }
# --fits=<file>: the site fits to pool (default dev/climate/itrdb-full-site-fits.csv; dev/ lives in the main checkout only);
# --out=<folder>: write under it in place of defaults/; --draws=N: also the coefficients of N draws of the sites (below)
FITS <- arg("fits", "dev/climate/itrdb-full-site-fits.csv"); OUT <- arg("out", "defaults"); NDRAW <- suppressWarnings(as.integer(arg("draws", "0")))
if ("--refit" %in% ARGS || !file.exists(FITS))
  for (s in c("dev/climate/05-itrdb-parse.R", "dev/climate/07-itrdb-full-period.R")) { cat("== running", s, "\n"); source(s, local = new.env()) }
st <- fread(FITS)[nzchar(ecodiv)]
dl <- function(est, se) { w <- 1 / se^2; m <- sum(w * est) / sum(w); Q <- sum(w * (est - m)^2); k <- length(est)
  tau2 <- max(0, (Q - (k - 1)) / (sum(w) - sum(w^2) / sum(w))); ws <- 1 / (se^2 + tau2); sum(ws * est) / sum(ws) }
co <- function(s) data.table(PrecipCoef = dl(s$bp, s$bp_se), PrecipLagCoef = dl(s$bl, s$bl_se), TempCoef = dl(s$bt, s$bt_se), MiamiBeta = dl(s$beta, s$beta_se))
# the package's stratum list (FIA/EcoDivision_Strata.csv has a stray "M260 = Mediterranean" row)
eco <- fread("defaults/stsim/stsim_Stratum.csv")
num <- c("PrecipCoef", "PrecipLagCoef", "TempCoef", "MiamiBeta")
# the table of a set of site fits: an ecodivision's own pooled coefficients, or the CONUS pooled ones under MIN_SITES sites (own:
# which ecodivisions use their own, by name; the draws keep the package table's choice whatever a resample holds)
table_of <- function(st, own = NULL) { all <- co(st)
  out <- rbindlist(lapply(seq_len(nrow(eco)), function(i) { e <- eco$Name[i]; s <- st[ecodiv == e]
    if (if (is.null(own)) nrow(s) >= MIN_SITES else own[[e]]) cbind(data.table(StratumId = e, Id = eco$Id[i], Sites = nrow(s), Source = "ecodivision"), co(s))
    else cbind(data.table(StratumId = e, Id = eco$Id[i], Sites = nrow(s), Source = "CONUS pooled"), all) }))
  out[, (num) := lapply(.SD, round, 4), .SDcols = num]; out }
put <- function(x, ...) { f <- file.path(OUT, ...); dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE); fwrite(x, f) }
out <- table_of(st); if (!"--draws-only" %in% ARGS) { put(out, "climate", "tree-ring-coefficients.csv"); print(out) }   # --draws-only: leave the package table as it is

# ---- draws (--draws=N): the coefficients of N draws of the tree-ring sites, for Climate response draws in the run -----------------
# (uncertainty plan, work package 5: how well a method's coefficients are known. Which method is right is another matter, and a
# member setting of the ensemble.) An ecodivision's coefficients are the pooled mean of its sites' fits, so their error is that of a
# mean over sites that differ: draw k (seed TR_SEED + k, so a draw is the same whatever N is) draws the sites again with replacement
# inside each ecodivision, each site keeping its three coefficients together, and pools them the same way. An ecodivision that takes
# the CONUS pooled coefficients gets the spread found between ecodivisions (below).
# Writes climate/draws/tree-ring-coefficients.csv (Draw, StratumId, Id, the coefficients).
TR_SEED <- 5700L
if (!is.na(NDRAW) && NDRAW > 0) {
  own <- setNames(out$Source == "ecodivision", out$StratumId)
  D <- rbindlist(lapply(seq_len(NDRAW), function(k) { set.seed(TR_SEED + k)
    s <- st[, .SD[sample.int(.N, .N, replace = TRUE)], by = ecodiv]; tb <- table_of(s, own)
    # An ecodivision on the CONUS pooled coefficients: what is not known there is how far its own response lies from the national
    # one, which the error of the national mean (a few thousandths) does not hold. The ecodivisions with coefficients of their own
    # show how far one lies from another, so in each draw such an ecodivision takes the national value plus the departure of one of
    # them, picked at random, from their mean in the package table (its coefficients kept together; drawn after the resample, so the
    # draws of the others are as before). The draws then centre on the table value with the spread found between ecodivisions.
    for (e in names(own)[!own]) { p <- sample(names(own)[own], 1)
      for (c in num) set(tb, which(tb$StratumId == e), c, out[[c]][out$StratumId == e] + tb[[c]][tb$StratumId == p] - mean(out[[c]][own[out$StratumId]])) }
    cbind(Draw = k, tb[, c("StratumId", "Id", num), with = FALSE]) }))
  # A draw is written as the package table's value plus the draw's departure from this pooling of the same site fits, so the draws
  # sit about the table the model uses even when the site fits have been made again since (2026-12-06: the fits on disk pool to
  # values a few thousandths from the package table's, well inside the standard errors)
  pk <- fread(file.path("defaults", "climate", "tree-ring-coefficients.csv")); i <- match(D$StratumId, out$StratumId); j <- match(D$StratumId, pk$StratumId)
  for (k in num) set(D, j = k, value = round(pk[[k]][j] + D[[k]] - out[[k]][i], 4))
  put(D, "climate", "draws", "tree-ring-coefficients.csv"); out <- pk
  se <- D[, lapply(.SD, sd), by = StratumId, .SDcols = num]; v <- function(k) out[[k]][match(se$StratumId, out$StratumId)]
  cat(sprintf("%d draws written under %s/climate/draws. The package value and, after +/-, the standard deviation across draws (its standard error):\n", NDRAW, OUT))
  print(data.table(StratumId = se$StratumId, Sites = out$Sites[match(se$StratumId, out$StratumId)], Source = out$Source[match(se$StratumId, out$StratumId)],
                   Precip = sprintf("%.3f +/- %.3f", v("PrecipCoef"), se$PrecipCoef), PrecipLag = sprintf("%.3f +/- %.3f", v("PrecipLagCoef"), se$PrecipLagCoef),
                   Temp = sprintf("%.4f +/- %.4f", v("TempCoef"), se$TempCoef))) }
