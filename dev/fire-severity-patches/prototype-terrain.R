source("proto-terrain.R")
# the chance of burning per cell (weights of the split): the projection's burn frequency over all its iterations and years; in stage 9
# this is the fire group's pattern map
af <- list.files(dd(46), "^tg_353[.]it[0-9]+[.]ts[0-9]+[.]tif$", full.names = TRUE)
pb <- Reduce(`+`, lapply(af, function(f) { v <- values(rast(f), mat = FALSE); as.numeric(v %in% c(300, 301, 302)) })) / length(af)
wq <- function(z, w, p) { o <- order(z); cw <- cumsum(w[o]) / sum(w[o]); z[o][which(cw >= p)[1]] }
er <- rast("terrain-eta.tif"); s3 <- values(focal(er, matrix(1, 3, 3), "mean", na.rm = TRUE), mat = FALSE); eta <- (s3 - mean(s3, na.rm = TRUE)) / sd(s3, na.rm = TRUE)
protow <- function(r, p) { v <- values(r, mat = FALSE); b <- v %in% c(300, 301, 302); if (!any(b)) return(NULL)
  sh <- c(H = mean(v[b] == 300), M = mean(v[b] == 302)); z <- field(r, p); ok <- which(!is.na(v) & !is.na(z) & pb > 0)
  qH <- wq(z[ok], pb[ok], 1 - sh[["H"]]); qM <- wq(z[ok], pb[ok], 1 - sh[["H"]] - sh[["M"]])
  w <- v; w[b] <- ifelse(z[b] >= qH, 300, ifelse(z[b] >= qM, 302, 301)); setValues(r, w) }
Pf <- maps(46); Hf <- maps(38); base <- readRDS("stats-base.rds")
PS <- list(list(wt = 0, wc = .5, Lb = 32, Lf = 6, a = .6), list(wt = .75, wc = .5, Lb = 32, Lf = 6, a = .6), list(wt = .8, wc = .4, Lb = 32, Lf = 6, a = .7))
lab <- function(p) sprintf("terrain %.2f, broad %.1f, noise %.1f; split by burn chance", p$wt, p$wc, p$a)
RR <- list(); rows <- lapply(seq_along(PS), function(i) { p <- PS[[i]]; set.seed(27); R <- lapply(Pf, function(f) protow(rast(f), p)); R <- R[!vapply(R, is.null, TRUE)]; RR[[i]] <<- R
  S <- rbindlist(lapply(names(R), function(y) stats_of(R[[y]])[, Year := as.integer(y)])); summ(S, lab(p))[, AUC := terrain_auc(R)] })
out <- rbind(summ(base$H, "Record")[, AUC := terrain_auc(lapply(Hf, rast))], summ(base$P, "Projection now")[, AUC := terrain_auc(lapply(Pf, rast))], rbindlist(rows))
w <- dcast(out, Source + AUC ~ Severity, value.var = c("SameNeighbour", "AWPatchHa", "Share"))
print(w[, .(Source, TerrainAUC = AUC, SN_H = SameNeighbour_High, SN_M = SameNeighbour_Medium, SN_L = SameNeighbour_Low, Patch_H = AWPatchHa_High, Patch_M = AWPatchHa_Medium, Share_H = Share_High, Share_M = Share_Medium)], digits = 3)
fwrite(out, "severity-patch-stats-terrain.csv")
# maps: record 2020; projection 2031 now; the prototype without terrain; with terrain (0.75)
ba <- function(f) sum(values(rast(f), mat = FALSE) %in% c(300, 301, 302)); yh <- names(Hf)[which.max(vapply(Hf, ba, 0))]; yp <- names(Pf)[which.max(vapply(Pf, ba, 0))]
window_of <- function(r, pad = 4000) { b <- classify(r %in% c(300, 301, 302), cbind(0, NA)); pp <- patches(b, directions = 8)
  fq <- as.data.table(freq(pp)); k <- fq[which.max(count), value]; e <- ext(trim(classify(pp, cbind(setdiff(fq$value, k), NA)))); ext(e[1] - pad, e[2] + pad, e[3] - pad, e[4] + pad) }
rh <- rast(Hf[[yh]]); rp <- rast(Pf[[yp]]); eh <- window_of(rh); ep <- window_of(rp)
col_of <- function(r) { v <- values(r, mat = FALSE); setValues(r, ifelse(is.na(v), NA, ifelse(v == 300, 4, ifelse(v == 302, 3, ifelse(v == 301, 2, 1))))) }
pal <- c("#e6e6e6", "#f3d27a", "#e0702b", "#7a1c10")
png("severity-compare-terrain.png", width = 3000, height = 1000, res = 150); par(mfrow = c(1, 4), oma = c(3, 0, 0, 0))
pl <- function(r, e, t) plot(crop(col_of(r), e), col = pal, breaks = 0:4 + .5, legend = FALSE, axes = FALSE, mar = c(1, 1, 3, 1), main = t, cex.main = 1.05)
pl(rh, eh, sprintf("(a) Record, %s", yh)); pl(rp, ep, sprintf("(b) Projection now, %s", yp)); pl(RR[[1]][[yp]], ep, "(c) Random field only"); pl(RR[[2]][[yp]], ep, "(d) Random field + terrain")
par(fig = c(0, 1, 0, 1), oma = c(0, 0, 0, 0), mar = c(0, 0, 0, 0), new = TRUE); plot.new()
legend("bottom", legend = c("Unburned", "Low", "Medium", "High"), fill = pal, horiz = TRUE, bty = "n", cex = 1.1); dev.off()
