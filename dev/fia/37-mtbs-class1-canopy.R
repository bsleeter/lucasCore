# =============================================================================
# 37-mtbs-class1-canopy.R - does MTBS class 1 (unburned to low) lose tree canopy like low severity (class 2), or like unburned forest?
# =============================================================================
# The Build burns MTBS classes 1 and 2 as low-severity fire (defaults/transitions/sources.csv). For the Sierra Nevada window and four
# large fire years: a random sample of 30 m pixels of each MTBS class and of forest outside the mapped fires in the same window, with
# tree canopy cover (USFS science TCC) of 20% or more the year before the fire. Reported: canopy before, the change to the first and
# second year after, and the share of pixels losing a quarter and a half of their canopy. Writes out-fire-budget/mtbs-class-canopy.csv.
# Read-only. Usage: Rscript dev/fia/37-mtbs-class1-canopy.R
# =============================================================================
pkg <- local({ d <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); while (!file.exists(file.path(d, "package.xml")) && dirname(d) != d) d <- dirname(d); d })
suppressPackageStartupMessages({library(terra); library(data.table)}); options(width = 200)
home <- Sys.getenv("LUCAS_NATIONAL_HOME", "E:/lucasData"); N <- 60000L; set.seed(37)
mt <- function(y) rast(file.path(home, "disturbance/mtbs", sprintf("mtbs_CONUS_%d.tif", y))); tc <- function(y) rast(file.path(home, "land-cover/tree-canopy", sprintf("science_tcc_conus_%d.tif", y)))
win <- project(vect(ext(-121.8, -117.8, 35.3, 40.5), crs = "EPSG:4326"), crs(mt(2020)))
out <- rbindlist(lapply(c(2013, 2018, 2020, 2021), function(y) { m <- crop(mt(y), win); v <- values(m, mat = FALSE)
  rbindlist(lapply(0:4, function(k) { i <- which(if (k == 0) is.na(v) | v == 0 else v == k); if (!length(i)) return(NULL); i <- i[sample.int(length(i), min(N, length(i)))]
    p <- project(vect(xyFromCell(m, i), crs = crs(m)), crs(tc(y))); g <- function(yy) extract(tc(yy), p, ID = FALSE)[[1]]
    d <- data.table(year = y, class = k, b = g(y - 1), a1 = g(y + 1), a2 = g(y + 2))[!is.na(b) & b >= 20 & b <= 100 & a1 <= 100 & a2 <= 100]
    d[, .(year = y, class = k, n = .N, before = mean(b), change1 = mean(a1 - b), change2 = mean(a2 - b), rel2 = sum(a2 - b) / sum(b), lost25 = mean(a2 <= 0.75 * b), lost50 = mean(a2 <= 0.5 * b))] })) }))
out[, class := c("outside mapped fire", "1 unburned to low", "2 low", "3 moderate", "4 high")[class + 1L]]
print(out[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)]); fwrite(out, file.path(pkg, "dev/fia/out-fire-budget/mtbs-class-canopy.csv"))
cat("\nall four years, pixel-weighted\n"); print(out[, .(n = sum(n), before = round(weighted.mean(before, n), 1), change2 = round(weighted.mean(change2, n), 1), rel2 = round(weighted.mean(rel2, n), 3), lost25 = round(weighted.mean(lost25, n), 3), lost50 = round(weighted.mean(lost50, n), 3)), by = class])
