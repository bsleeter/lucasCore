# the prototype field with terrain: z = wt x terrain (fit-terrain.R's predictor, standardized) + wc x broad + fine + a x noise
source("patch-stats.R")
eta <- values(rast("terrain-eta.tif"), mat = FALSE)
one <- function(r, Lc) { g <- rast(ext(r), resolution = res(r) * Lc, crs = crs(r)); g <- extend(g, 2); values(g) <- rnorm(ncell(g))
  f <- values(resample(g, r, method = "cubicspline"), mat = FALSE); f / sd(f, na.rm = TRUE) }
field <- function(r, p) { e <- eta; e[is.na(e)] <- 0; p$wt * e + p$wc * one(r, p$Lb) + one(r, p$Lf) + p$a * rnorm(ncell(r)) }
proto <- function(r, p) { v <- values(r, mat = FALSE); b <- v %in% c(300, 301, 302); if (!any(b)) return(NULL)
  sh <- c(H = mean(v[b] == 300), M = mean(v[b] == 302)); z <- field(r, p); ok <- !is.na(v)
  qH <- quantile(z[ok], 1 - sh[["H"]], na.rm = TRUE); qM <- quantile(z[ok], 1 - sh[["H"]] - sh[["M"]], na.rm = TRUE)
  w <- v; w[b] <- ifelse(z[b] >= qH, 300, ifelse(z[b] >= qM, 302, 301)); setValues(r, w) }
auc <- function(pos, neg) { r <- rank(c(pos, neg)); (sum(r[seq_along(pos)]) - length(pos) * (length(pos) + 1) / 2) / (length(pos) * as.numeric(length(neg))) }
# how well terrain ranks high severity in a set of maps (the same test as the record's AUC 0.64)
terrain_auc <- function(rs) { d <- rbindlist(lapply(rs, function(r) { v <- values(r, mat = FALSE); i <- which(v %in% c(300, 301, 302)); data.table(H = v[i] == 300, e = eta[i]) }))[!is.na(e)]; auc(d[H == TRUE, e], d[H == FALSE, e]) }
if (sys.nframe() == 0) {
  Pf <- maps(46); Hf <- maps(38)
  PS <- list(list(wt = 0, wc = .5, Lb = 32, Lf = 6, a = .6), list(wt = .5, wc = .5, Lb = 32, Lf = 6, a = .6), list(wt = 1, wc = .5, Lb = 32, Lf = 6, a = .6),
             list(wt = 1, wc = .3, Lb = 32, Lf = 6, a = .5), list(wt = 1.5, wc = .3, Lb = 32, Lf = 6, a = .5))
  lab <- function(p) sprintf("terrain %.1f, broad %.1f, fine 1.8 km, noise %.1f", p$wt, p$wc, p$a)
  rows <- lapply(PS, function(p) { set.seed(27); R <- lapply(Pf, function(f) proto(rast(f), p)); R <- R[!vapply(R, is.null, TRUE)]
    S <- rbindlist(lapply(names(R), function(y) stats_of(R[[y]])[, Year := as.integer(y)])); summ(S, lab(p))[, AUC := terrain_auc(R)] })
  base <- readRDS("stats-base.rds")
  out <- rbind(summ(base$H, "Record")[, AUC := terrain_auc(lapply(Hf, rast))], summ(base$P, "Projection now")[, AUC := terrain_auc(lapply(Pf, rast))], rbindlist(rows))
  w <- dcast(out, Source + AUC ~ Severity, value.var = c("SameNeighbour", "AWPatchHa"))
  print(w[, .(Source, TerrainAUC = AUC, SN_H = SameNeighbour_High, SN_M = SameNeighbour_Medium, SN_L = SameNeighbour_Low, Patch_H = AWPatchHa_High, Patch_M = AWPatchHa_Medium)], digits = 3)
  fwrite(out, "severity-patch-stats-terrain.csv") }
