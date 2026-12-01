# sabine-maps-compare.R - two sea-level scenarios side by side on Sabine NWR (to-do 2, 2026-12-01): for each, land cover in 2053
# (the projection) and the year each cell drowns through 2100 (the Projection Climate result's placed maps), with a table by year.
# Usage: Rscript dev/sea-level/sabine-maps-compare.R [library] [proj A,climate A] [proj B,climate B]   (default 26,24 = 0.5 m; 30,28 = 1.0 m)
suppressPackageStartupMessages({ library(terra); library(DBI); library(data.table) })
a <- commandArgs(TRUE); lib <- if (length(a) >= 1) a[1] else "dev/libs/Sabine SLR.ssim"
pairs <- lapply(if (length(a) >= 3) a[2:3] else c("26,24", "30,28"), function(s) as.integer(strsplit(s, ",")[[1]]))
dd <- paste0(lib, ".data"); out <- file.path("dev", "sea-level", "figures"); dir.create(out, showWarnings = FALSE, recursive = TRUE)
d <- dbConnect(RSQLite::SQLite(), lib, flags = RSQLite::SQLITE_RO); scl <- as.data.table(dbGetQuery(d, "SELECT Id, Name FROM stsim_StateClass"))
SL <- as.data.table(dbGetQuery(d, sprintf("SELECT * FROM lucasCore_OutputSeaLevel WHERE ScenarioId IN (%s)", paste(vapply(pairs, `[`, 0L, 2), collapse = ","))))
TC <- as.data.table(dbGetQuery(d, sprintf("SELECT o.ScenarioId, o.Timestep, SUM(o.Amount) tot FROM stsim_OutputStock o JOIN stsim_StockGroup g ON g.StockGroupId = o.StockGroupId WHERE g.Name LIKE 'Total Ecosystem%%' AND o.ScenarioId IN (%s, 22) GROUP BY o.ScenarioId, o.Timestep", paste(vapply(pairs, `[`, 0L, 1), collapse = ","))))
dbDisconnect(d)
grp <- function(n) fifelse(n == "Water: All", "Open water", fifelse(n == "Wetland: Estuarine Emergent", "Salt and brackish marsh", fifelse(n == "Wetland: Palustrine Emergent", "Fresh marsh",
       fifelse(n == "Barren: All", "Barren and shore", fifelse(grepl("^(Developed|Agriculture)", n), "Developed and farmland", "Other land")))))
lv <- c("Open water", "Salt and brackish marsh", "Fresh marsh", "Barren and shore", "Developed and farmland", "Other land")
col <- c("#2f6fb3", "#3a9a8c", "#9cc46a", "#d9b26a", "#8c8c8c", "#e3ded3"); grey <- c("#d4d4d4", "#ececec", "#ececec", "#ececec", "#bdbdbd", "#f4f4f4")
recl <- function(f) { r <- rast(f); setValues(r, match(grp(scl$Name[match(values(r, mat = FALSE), scl$Id)]), lv)) }
cy <- colorRampPalette(c("#6baed6", "#08306b"))(8); brk <- seq(2023.5, 2103.5, 10)
drown <- function(cl, base) { tf <- list.files(file.path(dd, sprintf("Scenario-%d", cl), "stsim_TransitionSpatialMultiplier"), "^SeaLevel-.*_[0-9]{4}[.]tif$", full.names = TRUE)
  yw <- init(base, NA); ys <- init(base, NA); vw <- values(yw, mat = FALSE); vs <- vw
  for (f in tf[order(as.integer(sub(".*_([0-9]{4})[.]tif$", "\\1", tf)))]) { y <- as.integer(sub(".*_([0-9]{4})[.]tif$", "\\1", f)); v <- values(rast(f), mat = FALSE) %in% 1L
    if (grepl("to-Water", f)) vw[v & is.na(vw)] <- y else vs[v & is.na(vs)] <- y }
  list(w = setValues(yw, vw), s = setValues(ys, vs)) }
R <- lapply(pairs, function(p) { s <- file.path(dd, sprintf("Scenario-%d", p[1]), "stsim_OutputSpatialState")
  list(r23 = recl(file.path(s, "sc.it1.ts2023.tif")), r53 = recl(file.path(s, "sc.it1.ts2053.tif")), dr = drown(p[2], rast(file.path(s, "sc.it1.ts2023.tif"))), cl = p[2], pr = p[1]) })
km2 <- prod(res(R[[1]]$r23)) / 1e6
lab <- vapply(R, function(z) sub(" - MED", " m by 2100 (median)", SL[ScenarioId == z$cl, Scenario][1]), "")
png(file.path(out, "sabine-sea-level-0.5-vs-1.0.png"), width = 3000, height = 2500, res = 200)
layout(matrix(c(1, 2, 3, 4, 5, 5), 3, byrow = TRUE), heights = c(1, 1, 0.75)); par(bg = "white")
for (i in seq_along(R)) { z <- R[[i]]
  plot(z$r53, col = col, breaks = 0:6 + 0.5, legend = FALSE, axes = FALSE, box = FALSE, mar = c(0.5, 0.5, 3, 0.5))
  a53 <- tabulate(values(z$r53, mat = FALSE), 6) * km2
  title(sprintf("%s. %s: land cover in 2053 (salt marsh %.0f km2, water %.0f)", letters[i], lab[i], a53[2], a53[1]), adj = 0, cex.main = 1.05, font.main = 1) }
for (i in seq_along(R)) { z <- R[[i]]
  plot(z$r23, col = grey, breaks = 0:6 + 0.5, legend = FALSE, axes = FALSE, box = FALSE, mar = c(0.5, 0.5, 3, 0.5))
  plot(z$dr$w, col = cy, breaks = brk, add = TRUE, legend = FALSE); plot(z$dr$s, col = "#c2662d", add = TRUE, legend = FALSE)
  title(sprintf("%s. %s: year each cell drowns to 2100 (%.1f km2 to water, %.1f to shore)", letters[i + 2], lab[i], sum(!is.na(values(z$dr$w))) * km2, sum(!is.na(values(z$dr$s))) * km2),
        adj = 0, cex.main = 1.05, font.main = 1) }
par(mar = c(1, 1, 1, 1)); plot.new()
legend(0, 1, legend = lv, fill = col, border = NA, bty = "n", title = "Land cover (a, b)", title.adj = 0, cex = 1.0)
legend(0.27, 1, legend = c(sprintf("%d-%d", seq(2024, 2094, 10), pmin(seq(2033, 2103, 10), 2100)), "To shore (any year)"), fill = c(cy, "#c2662d"), border = NA, bty = "n",
       title = "Drowns to water (c, d)", title.adj = 0, cex = 1.0, ncol = 2)
s <- function(cl, y) SL[ScenarioId == cl & Timestep <= y]
row <- function(z) { a <- s(z$cl, 2053); b <- s(z$cl, 2100); tc <- TC[ScenarioId == z$pr]; t0 <- TC[ScenarioId == 22 & Timestep == 2053, tot]
  sprintf("%-22s %6.0f %6.0f %8.1f %8.1f %8.1f  %+7.2f", sub(" by 2100 \\(median\\)", "", lab[which(vapply(R, `[[`, 0L, "cl") == z$cl)]), a[Timestep == 2053, RiseCm], b[Timestep == 2100, RiseCm], sum(a$PlacedWater), sum(b$PlacedWater), sum(b$PlacedBarren),
          (tc[Timestep == 2053, tot] - t0) / 1e6) }
txt <- paste(c(sprintf("%-22s %6s %6s %8s %8s %8s  %7s", "Scenario", "rise", "rise", "water", "water", "shore", "carbon"),
               sprintf("%-22s %6s %6s %8s %8s %8s  %7s", "", "2053", "2100", "to 2053", "to 2100", "to 2100", "2053"),
               sprintf("%-22s %6s %6s %8s %8s %8s  %7s", "", "cm", "cm", "km2", "km2", "km2", "Tg C"),
               vapply(R, row, "")), collapse = "\n")
text(0.62, 0.62, txt, adj = c(0, 0.5), family = "mono", cex = 0.95)
text(0.62, 0.08, sprintf("Sabine NWR, 150 m cells, SSP2-4.5 climate. Accretion %.1f mm a year from the 1992-2023 record (both).\nCarbon: total ecosystem carbon in 2053 against the run with no sea-level rise. Rise: since 2023.", SL$AccretionMm[1]),
     adj = c(0, 0), cex = 0.85, col = "#555555")
dev.off(); cat("wrote", file.path(out, "sabine-sea-level-0.5-vs-1.0.png"), "\n"); cat(txt, "\n")
