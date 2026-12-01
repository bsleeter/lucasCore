# reburn suppression: per year, the burned share of cells by time-since-fire class, relative to what the setup's fire pattern map
# (the FSim burn probability, the same every year) predicts for those cells; record years 2000-2023 (time since fire known back 14+
# years), and result 46 iteration 1 for comparison
source("patch-stats.R")
S40 <- file.path(paste0(L, ".data"), "Scenario-40", "stsim_TransitionSpatialMultiplier")
pb <- values(rast(file.path(S40, "Projection-Fire-Pattern.tif")), mat = FALSE); ok <- !is.na(pb) & pb > 0
cls <- function(t) cut(t, c(-1, 5, 10, 20, 39, 1e4), labels = c("1-5", "6-10", "11-20", "21-39", "40+/none"))
rate <- function(files, from, last0 = rep(NA_integer_, length(pb))) { last <- last0; R <- list()
  for (y in sort(as.integer(names(files)))) { b <- values(rast(files[[as.character(y)]]), mat = FALSE) %in% c(300, 301, 302)
    if (y >= from) { c <- cls(ifelse(is.na(last), 9999L, y - last)); R[[length(R) + 1]] <- data.table(c = c[ok], b = b[ok], p = pb[ok]) }
    last[b] <- y }
  d <- rbindlist(R); tot <- d[, sum(b) / sum(p)]
  d[, .(Share = sum(b) / d[, sum(b)], Relative = (sum(b) / sum(p)) / tot), keyby = c] }
Hf <- maps(38); rh <- rate(Hf, 2000L)
last0 <- rep(NA_integer_, length(pb)); for (y in sort(as.integer(names(Hf)))) last0[values(rast(Hf[[as.character(y)]]), mat = FALSE) %in% c(300, 301, 302)] <- y
rp <- rate(maps(67), 2024L, last0); rc <- rate(maps(70), 2024L, last0)
print(merge(merge(rh, rp, by = "c", suffixes = c("_record", "_run67")), rc[, .(c, Share_run70 = Share, Relative_run70 = Relative)], by = "c"), digits = 2)
