# =============================================================================
# 33-library-fire-cells.R - the Yellowstone copy, cell by cell: forest cells burned at high severity in 1988 in both runs
# =============================================================================
# The old run (Historical 15 on Build 14, 15 Nov 2026) and the new (19 on 17) share their growth curves but not their forest area
# (59% and 87% of land: forest by canopy cover came in between), so totals do not compare. Cells do: those with the same forest class in
# 1987 in both runs, a stand age within 10 years, and a high-severity fire in 1988 in both. For them, per hectare: live carbon before,
# the carbon emitted in 1988 (LULC: Emission), and standing and down dead wood before and after. Read-only.
# Usage: Rscript dev/fia/33-library-fire-cells.R
# =============================================================================
suppressPackageStartupMessages({ library(DBI); library(data.table); library(terra) })
pkg <- local({ d <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); while (!file.exists(file.path(d, "package.xml")) && dirname(d) != d) d <- dirname(d); d })
lib <- file.path(pkg, "dev/libs/Yellowstone fire test.ssim"); O <- 15L; N <- 19L
con <- dbConnect(RSQLite::SQLite(), sprintf("file:%s?mode=ro&immutable=1", lib), flags = RSQLite::SQLITE_RO); q <- function(s) as.data.table(dbGetQuery(con, s))
fg <- q("SELECT FlowGroupId id, Name FROM stsim_FlowGroup"); sg <- q("SELECT StockGroupId id, Name FROM stsim_StockGroup"); tg <- q("SELECT TransitionGroupId id, Name FROM stsim_TransitionGroup"); scl <- q("SELECT Id id, Name FROM stsim_StateClass")   # the maps hold the class Id; dbDisconnect(con)
d <- function(s, ...) file.path(paste0(lib, ".data"), paste0("Scenario-", s), ...)
r <- function(f) { if (!file.exists(f)) stop("no map ", f); values(rast(f))[, 1] }
flow <- function(s, name, y) r(d(s, "stsim_OutputAverageSpatialFlowGroup", sprintf("avgflog_%d.it0.ts%d.tif", fg[Name == name, id], y)))
stock <- function(s, name, y) r(d(s, "stsim_OutputAverageSpatialStockGroup", sprintf("avgstkg_%d.it0.ts%d.tif", sg[Name == name, id], y)))
hs <- tg[Name == "Fire", id]   # the Fire group map holds each type's map id: 300 high, 301 low, 302 medium severity
x <- data.table(cell = seq_len(ncell(rast(d(O, "stsim_OutputSpatialState", "sc.it1.ts1987.tif")))))
for (w in c("o", "n")) { s <- if (w == "o") O else N
  x[, paste0("sc_", w) := r(d(s, "stsim_OutputSpatialState", "sc.it1.ts1987.tif"))][, paste0("age_", w) := r(d(s, "stsim_OutputSpatialAge", "age.it1.ts1987.tif"))]
  f <- d(s, "stsim_OutputSpatialTransition", sprintf("tg_%d.it1.ts1988.tif", hs)); x[, paste0("hs_", w) := { v <- r(f); !is.na(v) & v == 300 }]
  x[, paste0("emit_", w) := flow(s, "LULC: Emission", 1988)]
  x[, paste0("mort_", w) := flow(s, "LULC: Mortality", 1988)]
  for (y in c(1987, 1988, 1995)) { g <- function(n) stock(s, n, y)   # the run maps each stock type, and of the groups only live, dead wood, litter and soil
    x[, paste0("live", y, "_", w) := g("Biomass: Total")][, paste0("stem", y, "_", w) := g("Biomass: Merchantable [Type]")][, paste0("snag", y, "_", w) := g("DOM: Snag Stem [Type]") + g("DOM: Snag Branch [Type]")]
    x[, paste0("down", y, "_", w) := g("DOM: Aboveground Medium [Type]") + g("DOM: Aboveground Fast [Type]")][, paste0("litter", y, "_", w) := g("DOM: Litter")] } }
x[, type := scl$Name[match(sc_o, scl$id)]]
k <- x[!is.na(sc_o) & sc_o == sc_n & grepl("^Forest: ", type) & hs_o & hs_n & age_o >= 11 & age_n >= 11]; k[, near := abs(age_o - age_n) <= 10]
cat(sprintf("High-severity cells in 1988: old %d, new %d, both %d. Same forest class in both and age 11 or more: %d (%.0f km2), of which stand age within 10 years: %d\n", sum(x$hs_o), sum(x$hs_n), sum(x$hs_o & x$hs_n), nrow(k), nrow(k) * 0.09, sum(k$near)))
options(width = 220); m <- function(v) round(mean(v, na.rm = TRUE), 1)
S <- function(z) z[, .(cells = .N, age_old = m(age_o), age_new = m(age_n), live_before_old = m(live1987_o), live_before_new = m(live1987_n), stems_before_old = m(stem1987_o), stems_before_new = m(stem1987_n),
  killed_old = m(mort_o), killed_new = m(mort_n), emitted_old = m(emit_o), emitted_new = m(emit_n), snags_before_old = m(snag1987_o), snags_before_new = m(snag1987_n), snags_after_old = m(snag1988_o), snags_after_new = m(snag1988_n),
  snags_1995_old = m(snag1995_o), snags_1995_new = m(snag1995_n), down_before_old = m(down1987_o), down_before_new = m(down1987_n), down_after_old = m(down1988_o), down_after_new = m(down1988_n), down_1995_old = m(down1995_o), down_1995_new = m(down1995_n),
  litter_before_old = m(litter1987_o), litter_before_new = m(litter1987_n), litter_after_old = m(litter1988_o), litter_after_new = m(litter1988_n), live_after_old = m(live1988_o), live_after_new = m(live1988_n))]
show <- function(k, title) { R <- rbind(k[, S(.SD), by = .(type = sub("^Forest: ", "", sub(" Group$", "", type)))][cells >= 50][order(-cells)], cbind(type = "All", S(k)))
  cat("\n", title, " (Mg C/ha)\n", sep = ""); a <- t(R[, -1]); colnames(a) <- R$type; print(a)
  R[, `:=`(emitted_of_live_old = round(emitted_old / live_before_old, 3), emitted_of_live_new = round(emitted_new / live_before_new, 3),
           snag_gain_of_stems_old = round((snags_after_old - snags_before_old) / stems_before_old, 2), snag_gain_of_stems_new = round((snags_after_new - snags_before_new) / stems_before_new, 2))]
  cat("\nShares:\n"); print(R[, .(type, cells, emitted_old, emitted_new, emitted_of_live_old, emitted_of_live_new, snag_gain_of_stems_old, snag_gain_of_stems_new)]); R }
R <- show(k, "A. Same forest class, any stand age"); R2 <- show(k[near == TRUE], "B. Same forest class and stand age within 10 years"); R <- rbind(cbind(set = "any age", R), cbind(set = "age within 10 years", R2))
fwrite(R, file.path(pkg, "dev/fia/out-fire-budget/library-fire-cells.csv"))
