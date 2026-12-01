source("patch-stats.R")   # run from this folder: Rscript prototype.R (patch-stats.R first, for stats-base.rds)
one <- function(r, Lc) { g <- rast(ext(r), resolution = res(r) * Lc, crs = crs(r)); g <- extend(g, 2); values(g) <- rnorm(ncell(g))
  f <- values(resample(g, r, method = "cubicspline"), mat = FALSE); f / sd(f, na.rm = TRUE) }
field <- function(r, p) p$wc * one(r, p$Lb) + one(r, p$Lf) + p$a * rnorm(ncell(r))
proto <- function(r, p) { v <- values(r, mat = FALSE); b <- v %in% c(300, 301, 302); if (!any(b)) return(NULL)
  sh <- c(H = mean(v[b] == 300), M = mean(v[b] == 302)); z <- field(r, p); ok <- !is.na(v)
  qH <- quantile(z[ok], 1 - sh[["H"]], na.rm = TRUE); qM <- quantile(z[ok], 1 - sh[["H"]] - sh[["M"]], na.rm = TRUE)
  w <- v; w[b] <- ifelse(z[b] >= qH, 300, ifelse(z[b] >= qM, 302, 301)); setValues(r, w) }
p <- list(Lb = 32, Lf = 6, wc = 0.5, a = 0.6); Pf <- maps(46); Hf <- maps(38)
set.seed(27); S <- rbindlist(lapply(names(Pf), function(y) { r <- proto(rast(Pf[[y]]), p); if (is.null(r)) return(NULL); s <- stats_of(r); s[, Year := as.integer(y)] }))
base <- readRDS("stats-base.rds"); out <- rbind(summ(base$H, "Record"), summ(base$P, "Projection now"), summ(S, "Prototype"))
w <- dcast(out, Source ~ Severity, value.var = c("SameNeighbour", "AWPatchHa", "Share"))
print(w[, .(Source, SN_H = SameNeighbour_High, SN_M = SameNeighbour_Medium, SN_L = SameNeighbour_Low, Patch_H = AWPatchHa_High, Patch_M = AWPatchHa_Medium, Share_H = Share_High, Share_M = Share_Medium, Share_L = Share_Low)], digits = 3)
fwrite(out, "severity-patch-stats.csv")
# maps: the record's largest fire year, the projection's largest, and the prototype on the same projection fires
ba <- function(f) sum(values(rast(f), mat = FALSE) %in% c(300, 301, 302))
yh <- names(Hf)[which.max(vapply(Hf, ba, 0))]; yp <- names(Pf)[which.max(vapply(Pf, ba, 0))]
rh <- rast(Hf[[yh]]); rp <- rast(Pf[[yp]]); set.seed(5); rq <- proto(rp, p)
window_of <- function(r, pad = 4000) { b <- classify(r %in% c(300, 301, 302), cbind(0, NA)); pp <- patches(b, directions = 8)
  fq <- as.data.table(freq(pp)); k <- fq[which.max(count), value]; e <- ext(trim(classify(pp, cbind(setdiff(fq$value, k), NA)))); ext(e[1] - pad, e[2] + pad, e[3] - pad, e[4] + pad) }
eh <- window_of(rh); ep <- window_of(rp)
col_of <- function(r) { v <- values(r, mat = FALSE); setValues(r, ifelse(is.na(v), NA, ifelse(v == 300, 4, ifelse(v == 302, 3, ifelse(v == 301, 2, 1))))) }
pal <- c("#e6e6e6", "#f3d27a", "#e0702b", "#7a1c10")
png("severity-compare.png", width = 2400, height = 960, res = 150); par(mfrow = c(1, 3), oma = c(3, 0, 0, 0))
pl <- function(r, e, t) plot(crop(col_of(r), e), col = pal, breaks = 0:4 + .5, legend = FALSE, axes = FALSE, mar = c(1, 1, 3, 1), main = t, cex.main = 1.1)
pl(rh, eh, sprintf("(a) Record: historical run, %s", yh)); pl(rp, ep, sprintf("(b) Projection now: SSP2-4.5 it. 1, %s", yp)); pl(rq, ep, sprintf("(c) Prototype on the same fires, %s", yp))
par(fig = c(0, 1, 0, 1), oma = c(0, 0, 0, 0), mar = c(0, 0, 0, 0), new = TRUE); plot.new()
legend("bottom", legend = c("Unburned", "Low", "Medium", "High"), fill = pal, horiz = TRUE, bty = "n", cex = 1.1); dev.off()
