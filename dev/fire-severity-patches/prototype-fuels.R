source("patch-stats.R")   # after proto-fuels.R (proto-fuels-eta.rds) and prototype-terrain.R
E <- readRDS("proto-fuels-eta.rds"); ETA <- E$ETA
one <- function(r, Lc) { g <- rast(ext(r), resolution = res(r) * Lc, crs = crs(r)); g <- extend(g, 2); values(g) <- rnorm(ncell(g))
  f <- values(resample(g, r, method = "cubicspline"), mat = FALSE); f / sd(f, na.rm = TRUE) }
af <- list.files(dd(46), "^tg_353[.]it[0-9]+[.]ts[0-9]+[.]tif$", full.names = TRUE)
pb <- Reduce(`+`, lapply(af, function(f) as.numeric(values(rast(f), mat = FALSE) %in% c(300, 301, 302)))) / length(af)
wq <- function(z, w, p) { o <- order(z); cw <- cumsum(w[o]) / sum(w[o]); z[o][which(cw >= p)[1]] }
protow <- function(r, y, p) { v <- values(r, mat = FALSE); b <- v %in% c(300, 301, 302); if (!any(b)) return(NULL)
  e <- ETA[[y]]; e[is.na(e)] <- 0; z <- p$wt * e + p$wc * one(r, 32) + one(r, 6) + p$a * rnorm(ncell(r))
  sh <- c(H = mean(v[b] == 300), M = mean(v[b] == 302)); ok <- which(!is.na(v) & !is.na(z) & pb > 0)
  qH <- wq(z[ok], pb[ok], 1 - sh[["H"]]); qM <- wq(z[ok], pb[ok], 1 - sh[["H"]] - sh[["M"]])
  w <- v; w[b] <- ifelse(z[b] >= qH, 300, ifelse(z[b] >= qM, 302, 301)); setValues(r, w) }
auc <- function(pos, neg) { r <- rank(c(pos, neg)); (sum(r[seq_along(pos)]) - length(pos) * (length(pos) + 1) / 2) / (length(pos) * as.numeric(length(neg))) }
model_auc <- function(R) { d <- rbindlist(lapply(names(R), function(y) { v <- values(R[[y]], mat = FALSE); i <- which(v %in% c(300, 301, 302)); data.table(H = v[i] == 300, e = ETA[[y]][i]) }))[!is.na(e)]; auc(d[H == TRUE, e], d[H == FALSE, e]) }
Pf <- maps(46); base <- readRDS("stats-base.rds")
PS <- list(list(wt = .85, wc = .5, a = .3), list(wt = .85, wc = .6, a = 0))
lab <- function(p) sprintf("full model %.2f, broad %.1f, noise %.1f", p$wt, p$wc, p$a)
RR <- list(); rows <- lapply(seq_along(PS), function(i) { p <- PS[[i]]; set.seed(27); R <- Map(function(f, y) protow(rast(f), y, p), Pf, names(Pf)); R <- R[!vapply(R, is.null, TRUE)]; RR[[i]] <<- R
  S <- rbindlist(lapply(names(R), function(y) stats_of(R[[y]])[, Year := as.integer(y)])); summ(S, lab(p))[, AUC := model_auc(R)] })
now <- lapply(Pf, rast)
out <- rbind(summ(base$H, "Record")[, AUC := E$recordAUC], summ(base$P, "Projection now")[, AUC := model_auc(now)], rbindlist(rows))
w <- dcast(out, Source + AUC ~ Severity, value.var = c("SameNeighbour", "AWPatchHa", "Share"))
print(w[, .(Source, ModelAUC = AUC, SN_H = SameNeighbour_High, SN_M = SameNeighbour_Medium, SN_L = SameNeighbour_Low, Patch_H = AWPatchHa_High, Patch_M = AWPatchHa_Medium, Share_H = Share_High, Share_M = Share_Medium)], digits = 3)
fwrite(out, "severity-patch-stats-fuels2.csv"); saveRDS(RR, "proto-fuels-maps2.rds")
# maps: record 2020; projection now 2031; field + terrain (prototype-terrain.R's best); field + full model (the first of PS)
Hf <- maps(38); ba <- function(f) sum(values(rast(f), mat = FALSE) %in% c(300, 301, 302)); yh <- names(Hf)[which.max(vapply(Hf, ba, 0))]; yp <- names(Pf)[which.max(vapply(Pf, ba, 0))]
window_of <- function(r, pad = 4000) { b <- classify(r %in% c(300, 301, 302), cbind(0, NA)); pp <- patches(b, directions = 8)
  fq <- as.data.table(freq(pp)); k <- fq[which.max(count), value]; e <- ext(trim(classify(pp, cbind(setdiff(fq$value, k), NA)))); ext(e[1] - pad, e[2] + pad, e[3] - pad, e[4] + pad) }
er <- rast("terrain-eta.tif"); s3 <- values(focal(er, matrix(1, 3, 3), "mean", na.rm = TRUE), mat = FALSE); te <- (s3 - mean(s3, na.rm = TRUE)) / sd(s3, na.rm = TRUE); te[is.na(te)] <- 0
rp <- rast(Pf[[yp]]); set.seed(27); v <- values(rp, mat = FALSE); bb <- v %in% c(300, 301, 302); z <- .75 * te + .5 * one(rp, 32) + one(rp, 6) + .6 * rnorm(ncell(rp)); ok <- which(!is.na(v) & pb > 0)
sh <- c(H = mean(v[bb] == 300), M = mean(v[bb] == 302)); qH <- wq(z[ok], pb[ok], 1 - sh[["H"]]); qM <- wq(z[ok], pb[ok], 1 - sh[["H"]] - sh[["M"]]); w <- v; w[bb] <- ifelse(z[bb] >= qH, 300, ifelse(z[bb] >= qM, 302, 301)); rt <- setValues(rp, w)
rh <- rast(Hf[[yh]]); eh <- window_of(rh); ep <- window_of(rp)
col_of <- function(r) { v <- values(r, mat = FALSE); setValues(r, ifelse(is.na(v), NA, ifelse(v == 300, 4, ifelse(v == 302, 3, ifelse(v == 301, 2, 1))))) }
pal <- c("#e6e6e6", "#f3d27a", "#e0702b", "#7a1c10")
png("severity-compare-fuels.png", width = 3000, height = 1000, res = 150); par(mfrow = c(1, 4), oma = c(3, 0, 0, 0))
pl <- function(r, e, t) plot(crop(col_of(r), e), col = pal, breaks = 0:4 + .5, legend = FALSE, axes = FALSE, mar = c(1, 1, 3, 1), main = t, cex.main = 1.05)
pl(rh, eh, sprintf("(a) Record, %s", yh)); pl(rp, ep, sprintf("(b) Projection now, %s", yp)); pl(rt, ep, "(c) Field + terrain"); pl(RR[[1]][[yp]], ep, "(d) Field + terrain, vegetation, fuels, time since fire")
par(fig = c(0, 1, 0, 1), oma = c(0, 0, 0, 0), mar = c(0, 0, 0, 0), new = TRUE); plot.new()
legend("bottom", legend = c("Unburned", "Low", "Medium", "High"), fill = pal, horiz = TRUE, bty = "n", cex = 1.1); dev.off()
