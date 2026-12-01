# the ST-Sim test against the original projection (46) and the record (38): severity patch statistics over every iteration, the
# severity mix and burned area by year, and maps of the largest fire year of iteration 1. Usage: Rscript analyze-run.R <result id>
source("patch-stats.R"); rid <- as.integer(commandArgs(TRUE)[1])
mapsall <- function(s) { f <- list.files(dd(s), "^tg_353[.]it[0-9]+[.]ts[0-9]+[.]tif$", full.names = TRUE)
  data.table(File = f, It = as.integer(regmatches(basename(f), regexpr("(?<=[.]it)[0-9]+", basename(f), perl = TRUE))), Year = as.integer(regmatches(basename(f), regexpr("[0-9]{4}(?=[.]tif$)", basename(f), perl = TRUE)))) }
S <- function(s) { m <- mapsall(s); rbindlist(lapply(seq_len(nrow(m)), function(i) { x <- stats_of(rast(m$File[i])); if (!is.null(x)) x[, `:=`(It = m$It[i], Year = m$Year[i])]; x })) }
A <- S(46); B <- S(rid); base <- readRDS("stats-base.rds")
out <- rbind(summ(base$H, "Record (38)"), summ(A, "Projection now (46), all iterations"), summ(B, sprintf("Patch test (%d), all iterations", rid)))
w <- dcast(out, Source ~ Severity, value.var = c("SameNeighbour", "AWPatchHa", "Share"))
print(w[, .(Source, SN_H = SameNeighbour_High, SN_M = SameNeighbour_Medium, SN_L = SameNeighbour_Low, Patch_H = AWPatchHa_High, Patch_M = AWPatchHa_Medium, Share_H = Share_High, Share_M = Share_Medium, Share_L = Share_Low)], digits = 3)
ha <- 9   # 300 m cell
yr <- function(X, lab) X[, .(Burned_km2 = sum(Cells) * ha / 100 / uniqueN(It), High = sum(Cells[Severity == "High"]) / sum(Cells)), by = Year][, Run := lab]
Y <- merge(yr(A, "now"), yr(B, "test"), by = "Year", suffixes = c("_now", "_test"))
cat(sprintf("burned area, mean per year over iterations: now %.0f km2, test %.0f km2 (ratio %.3f)\n", mean(Y$Burned_km2_now), mean(Y$Burned_km2_test), sum(Y$Burned_km2_test) / sum(Y$Burned_km2_now)))
cat(sprintf("high-severity share by year: correlation now vs test %.2f; mean abs difference %.3f\n", cor(Y$High_now, Y$High_test), mean(abs(Y$High_now - Y$High_test))))
fwrite(out, sprintf("stsim-test-%d-stats.csv", rid)); fwrite(Y, sprintf("stsim-test-%d-years.csv", rid))
# maps: the record 2020, the largest fire year of each run's iteration 1
window_of <- function(r, pad = 4000) { b <- classify(r %in% c(300, 301, 302), cbind(0, NA)); pp <- patches(b, directions = 8)
  fq <- as.data.table(freq(pp)); k <- fq[which.max(count), value]; e <- ext(trim(classify(pp, cbind(setdiff(fq$value, k), NA)))); ext(e[1] - pad, e[2] + pad, e[3] - pad, e[4] + pad) }
big <- function(s) { m <- mapsall(s)[It == 1]; m[which.max(vapply(File, function(f) sum(values(rast(f), mat = FALSE) %in% c(300, 301, 302)), 0))] }
Hf <- maps(38); rh <- rast(Hf[["2020"]]); ma <- big(46); mb <- big(rid); ra <- rast(ma$File); rb <- rast(mb$File)
col_of <- function(r) { v <- values(r, mat = FALSE); setValues(r, ifelse(is.na(v), NA, ifelse(v == 300, 4, ifelse(v == 302, 3, ifelse(v == 301, 2, 1))))) }
pal <- c("#e6e6e6", "#f3d27a", "#e0702b", "#7a1c10")
png(sprintf("stsim-test-%d-maps.png", rid), width = 2400, height = 960, res = 150); par(mfrow = c(1, 3), oma = c(3, 0, 0, 0))
pl <- function(r, e, t) plot(crop(col_of(r), e), col = pal, breaks = 0:4 + .5, legend = FALSE, axes = FALSE, mar = c(1, 1, 3, 1), main = t, cex.main = 1.05)
pl(rh, window_of(rh), "(a) Record, 2020"); pl(ra, window_of(ra), sprintf("(b) Projection now (46), it. 1, %d", ma$Year)); pl(rb, window_of(rb), sprintf("(c) ST-Sim with patch maps (%d), it. 1, %d", rid, mb$Year))
par(fig = c(0, 1, 0, 1), oma = c(0, 0, 0, 0), mar = c(0, 0, 0, 0), new = TRUE); plot.new()
legend("bottom", legend = c("Unburned", "Low", "Medium", "High"), fill = pal, horiz = TRUE, bty = "n", cex = 1.1); dev.off()
