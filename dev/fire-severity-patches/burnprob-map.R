# average annual burn probability per cell: the record (38, 1986-2023), the original projection (46) and pass 2 (70), every
# iteration and year 2024-2050, shown at 1.5 km (mean of 5 x 5 cells), and the difference pass 2 - original
source("patch-stats.R")
bp <- function(s) { f <- list.files(dd(s), "^tg_353[.]it[0-9]+[.]ts[0-9]+[.]tif$", full.names = TRUE); r0 <- rast(f[1]); n <- numeric(ncell(r0))
  for (x in f) { v <- values(rast(x), mat = FALSE); n <- n + (v %in% c(300, 301, 302)) }
  dom <- !is.na(values(r0, mat = FALSE)); out <- n / length(f); out[!dom] <- NA; list(r = setValues(r0, out), n = length(f)) }
A <- bp(38); B <- bp(46); C <- bp(70); cat("maps:", A$n, B$n, C$n, "\n")
ag <- function(r) aggregate(r, 5, mean, na.rm = TRUE)
a <- ag(A$r); b <- ag(B$r); c <- ag(C$r); d <- c - b
for (x in list(A$r, B$r, C$r)) cat(sprintf("mean annual probability %.4f\n", global(x, "mean", na.rm = TRUE)[[1]]))
cat(sprintf("cell correlation (1.5 km) original vs pass 2: %.3f; record vs original %.3f; record vs pass 2 %.3f\n",
  cor(values(b), values(c), use = "complete"), cor(values(a), values(b), use = "complete"), cor(values(a), values(c), use = "complete")))
hi <- quantile(c(values(b), values(c)), .995, na.rm = TRUE); pal <- hcl.colors(100, "YlOrRd", rev = TRUE)
dl <- quantile(abs(values(d)), .995, na.rm = TRUE); dpal <- hcl.colors(100, "Blue-Red 3")
png("burnprob-46-70.png", width = 2800, height = 1500, res = 170); par(mfrow = c(1, 4), oma = c(0, 0, 2, 0))
pm <- function(r, t, z, col) plot(clamp(r, z[1] * .999, z[2] * .999, values = TRUE), range = z, col = col, axes = FALSE, mar = c(1, 0, 3.5, 4.5), main = t, cex.main = .95,
  plg = list(cex = .9))
pm(a, "(a) Record (38)
1986-2023", c(0, hi), pal); pm(b, "(b) Original projection (46)
2024-2050", c(0, hi), pal)
pm(c, "(c) Severity patches, pass 2 (70)
2024-2050", c(0, hi), pal); pm(d, "(d) Difference
pass 2 - original", c(-dl, dl), dpal)
mtext("Average annual burn probability (1.5 km cells; projections: 5 iterations x 27 years)", outer = TRUE, cex = 1.15, font = 2); dev.off()
