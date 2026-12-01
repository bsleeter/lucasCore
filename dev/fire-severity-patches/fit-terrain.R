# severity against terrain in the record (historical run 38, every burned cell of every year): an ordered logit Low < Medium < High,
# with the year as a factor (each year's own mix) and terrain as splines; the terrain part of the linear predictor is the map that
# stage 9 could use. Prints the record's high-severity share by terrain class, and how well terrain alone ranks severity.
source("patch-stats.R"); suppressPackageStartupMessages(library(splines))
T <- rast("terrain-p27.tif"); Hf <- maps(38)
D <- rbindlist(lapply(names(Hf), function(y) { v <- values(rast(Hf[[y]]), mat = FALSE); i <- which(v %in% c(300, 301, 302)); if (!length(i)) return(NULL)
  data.table(Year = y, Cell = i, Sev = factor(c(`301` = "Low", `302` = "Medium", `300` = "High")[as.character(v[i])], levels = c("Low", "Medium", "High"))) }))
X <- as.data.table(values(T, mat = TRUE)); D <- cbind(D, X[D$Cell]); D <- D[complete.cases(D)]
cat(sprintf("%d burned cell-years, %d years\n", nrow(D), uniqueN(D$Year)))
for (k in c("Elevation", "Slope", "Northness", "TPI1km", "TPI3km")) { D[, cls := cut(get(k), unique(quantile(get(k), 0:5 / 5)), include.lowest = TRUE)]
  cat(k, ": high share by quintile ", paste(sprintf("%.2f", D[, mean(Sev == "High"), keyby = cls]$V1), collapse = " "), "; low ", paste(sprintf("%.2f", D[, mean(Sev == "Low"), keyby = cls]$V1), collapse = " "), "\n") }
f <- MASS::polr(Sev ~ factor(Year) + ns(Elevation, 3) + ns(Slope, 3) + Northness + Eastness + ns(TPI1km, 3) + ns(TPI3km, 3), data = D, Hess = FALSE)
# the terrain part of the predictor, on every cell of the grid (the year terms dropped)
mm <- function(d) model.matrix(~ ns(Elevation, 3, knots = attr(ns(D$Elevation, 3), "knots"), Boundary.knots = attr(ns(D$Elevation, 3), "Boundary.knots")) +
  ns(Slope, 3, knots = attr(ns(D$Slope, 3), "knots"), Boundary.knots = attr(ns(D$Slope, 3), "Boundary.knots")) + Northness + Eastness +
  ns(TPI1km, 3, knots = attr(ns(D$TPI1km, 3), "knots"), Boundary.knots = attr(ns(D$TPI1km, 3), "Boundary.knots")) +
  ns(TPI3km, 3, knots = attr(ns(D$TPI3km, 3), "knots"), Boundary.knots = attr(ns(D$TPI3km, 3), "Boundary.knots")), d)[, -1]
b <- coef(f); b <- b[!startsWith(names(b), "factor(Year)")]
ok <- complete.cases(X); eta <- rep(NA_real_, nrow(X)); Xo <- as.data.frame(X[ok]); M <- mm(Xo); eta[ok] <- drop(M %*% b)
eta <- (eta - mean(eta, na.rm = TRUE)) / sd(eta, na.rm = TRUE)
writeRaster(setValues(rast(T, nlyrs = 1), eta), "terrain-eta.tif", overwrite = TRUE)
D[, e := eta[Cell]]
auc <- function(pos, neg) { r <- rank(c(pos, neg)); (sum(r[seq_along(pos)]) - length(pos) * (length(pos) + 1) / 2) / (length(pos) * as.numeric(length(neg))) }
cat(sprintf("terrain alone ranks High above the rest: AUC %.2f; above Low: %.2f; Medium above Low: %.2f\n", auc(D[Sev == "High", e], D[Sev != "High", e]), auc(D[Sev == "High", e], D[Sev == "Low", e]), auc(D[Sev == "Medium", e], D[Sev == "Low", e])))
cat(sprintf("share of the record's high severity in the top 17%% of terrain (burned cells, by year): %.2f\n", D[, { q <- quantile(e, 1 - mean(Sev == "High")); mean(e[Sev == "High"] >= q) }, by = Year][, weighted.mean(V1, D[, .N, by = Year]$N)]))
