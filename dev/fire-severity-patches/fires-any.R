# example fires from the ST-Sim test (result 56): the largest fire (8-connected burned patch) of several iterations and years, with
# shaded relief, each cropped to its own extent
source("patch-stats.R"); RID <- as.integer(commandArgs(TRUE)[1])
m <- list.files(dd(RID), "^tg_353[.]it[0-9]+[.]ts[0-9]+[.]tif$", full.names = TRUE)
info <- rbindlist(lapply(m, function(f) { r <- rast(f); b <- classify(r %in% c(300, 301, 302), cbind(0, NA)); if (all(is.na(values(b)))) return(NULL)
  p <- patches(b, directions = 8); fq <- as.data.table(freq(p))[order(-count)][1:3][!is.na(value)]
  fq[, .(File = f, Patch = value, Cells = count)] }))
info[, `:=`(It = as.integer(regmatches(basename(File), regexpr("(?<=[.]it)[0-9]+", basename(File), perl = TRUE))), Year = as.integer(regmatches(basename(File), regexpr("[0-9]{4}(?=[.]tif$)", basename(File), perl = TRUE))))]
# six fires of different sizes: the largest of the run and five more spread over iterations and years
info <- info[order(-Cells)]; pick <- info[1]; for (k in seq_len(nrow(info))) { x <- info[k]; if (nrow(pick) >= 6) break
  if (!any(pick$It == x$It & pick$Year == x$Year) && x$Cells < 0.85 * min(pick$Cells) && x$Cells > 300) pick <- rbind(pick, x) }
dem <- rast("terrain-p27.tif")[["Elevation"]]; hs <- shade(terrain(dem, "slope", unit = "radians"), terrain(dem, "aspect", unit = "radians"), 40, 270)
pal <- c("#f3d27a", "#e0702b", "#7a1c10")
png(sprintf("stsim-test-%d-fires.png", RID), width = 2400, height = 1650, res = 150); par(mfrow = c(2, 3), oma = c(3, 0, 1, 0))
for (i in seq_len(nrow(pick))) { x <- pick[i]; r <- rast(x$File); p <- patches(classify(r %in% c(300, 301, 302), cbind(0, NA)), directions = 8)
  one <- classify(p, cbind(setdiff(unique(values(p, mat = FALSE)), c(x$Patch, NA)), NA)); e <- ext(trim(one)); e <- ext(e[1] - 3000, e[2] + 3000, e[3] - 3000, e[4] + 3000)
  v <- values(r, mat = FALSE); k <- ifelse(v == 301, 1, ifelse(v == 302, 2, ifelse(v == 300, 3, NA))); kr <- crop(setValues(r, k), e)
  sev <- values(crop(r, e), mat = FALSE)[!is.na(values(crop(one, e), mat = FALSE))]
  plot(crop(hs, e), col = grey.colors(50, .35, .95), legend = FALSE, axes = FALSE, mar = c(1, 1, 3.2, 1),
       main = sprintf("Iteration %d, %d: %s ha\nhigh %.0f%%, medium %.0f%%, low %.0f%%", x$It, x$Year, format(x$Cells * 9, big.mark = ","), 100 * mean(sev == 300), 100 * mean(sev == 302), 100 * mean(sev == 301)), cex.main = 1)
  plot(kr, col = adjustcolor(pal, .92), breaks = c(.5, 1.5, 2.5, 3.5), legend = FALSE, add = TRUE, axes = FALSE)
  lines(as.lines(as.polygons(crop(one, e))), col = "black", lwd = .6)
  sbar <- 5000; xb <- e[1] + 1500; yb <- e[3] + 1500; segments(xb, yb, xb + sbar, yb, lwd = 3); text(xb + sbar / 2, yb + 900, "5 km", cex = .8) }
mtext(sprintf("ST-Sim test with severity patch maps (P27, SSP2-4.5, result %d): six of its fires", RID), outer = TRUE, side = 3, line = -0.2, font = 2)
par(fig = c(0, 1, 0, 1), oma = c(0, 0, 0, 0), mar = c(0, 0, 0, 0), new = TRUE); plot.new()
legend("bottom", legend = c("Low", "Medium", "High", "Outline: the fire; colour outside it: other fires that year"), fill = c(pal, NA), border = c(NA, NA, NA, "black"), horiz = TRUE, bty = "n", cex = 1)
dev.off(); print(pick[, .(It, Year, ha = Cells * 9)])
