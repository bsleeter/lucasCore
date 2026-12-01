# sabine-maps.R - maps of the first sea-level projection on Sabine NWR (to-do 2, 2026-12-01)
# a: land cover at the start (2023, the hand-over from the historical run); b: 2053 with sea level (projection 26); c: the year each
# cell went to water or to shore, 2024-2100, from the Projection Climate result's placed maps (result 24; the projection ran to 2053,
# so its later years are what a longer run would place).
# Usage: Rscript dev/sea-level/sabine-maps.R [library] [projection=26] [climate=24]
suppressPackageStartupMessages({ library(terra); library(DBI); library(data.table) })
a <- commandArgs(TRUE); lib <- if (length(a) >= 1) a[1] else "dev/libs/Sabine SLR.ssim"
PR <- if (length(a) >= 2) as.integer(a[2]) else 26L; CL <- if (length(a) >= 3) as.integer(a[3]) else 24L
dd <- paste0(lib, ".data"); out <- file.path("dev", "sea-level", "figures"); dir.create(out, showWarnings = FALSE, recursive = TRUE)
d <- dbConnect(RSQLite::SQLite(), lib, flags = RSQLite::SQLITE_RO); scl <- as.data.table(dbGetQuery(d, "SELECT Id, Name FROM stsim_StateClass")); dbDisconnect(d)
grp <- function(n) fifelse(n == "Water: All", "Open water", fifelse(n == "Wetland: Estuarine Emergent", "Salt and brackish marsh", fifelse(n == "Wetland: Palustrine Emergent", "Fresh marsh",
       fifelse(n == "Barren: All", "Barren and shore", fifelse(grepl("^(Developed|Agriculture)", n), "Developed and farmland", "Other land")))))
lv <- c("Open water", "Salt and brackish marsh", "Fresh marsh", "Barren and shore", "Developed and farmland", "Other land")
col <- c("#2f6fb3", "#3a9a8c", "#9cc46a", "#d9b26a", "#8c8c8c", "#e3ded3")
recl <- function(f) { r <- rast(f); k <- match(grp(scl$Name[match(values(r, mat = FALSE), scl$Id)]), lv); setValues(r, k) }
r23 <- recl(file.path(dd, sprintf("Scenario-%d", PR), "stsim_OutputSpatialState", "sc.it1.ts2023.tif"))
r53 <- recl(file.path(dd, sprintf("Scenario-%d", PR), "stsim_OutputSpatialState", "sc.it1.ts2053.tif"))
km2 <- prod(res(r23)) / 1e6
# year of change, from the placed maps
tf <- list.files(file.path(dd, sprintf("Scenario-%d", CL), "stsim_TransitionSpatialMultiplier"), "^SeaLevel-.*_[0-9]{4}[.]tif$", full.names = TRUE)
yw <- init(r23, NA); ys <- init(r23, NA)
for (f in tf) { y <- as.integer(sub(".*_([0-9]{4})[.]tif$", "\\1", f)); v <- values(rast(f), mat = FALSE) %in% 1L
  if (grepl("to-Water", f)) { cur <- values(yw, mat = FALSE); cur[v & is.na(cur)] <- y; values(yw) <- cur } else { cur <- values(ys, mat = FALSE); cur[v & is.na(cur)] <- y; values(ys) <- cur } }
area <- function(r) tabulate(values(r, mat = FALSE), length(lv)) * km2
A <- rbind(`2023` = area(r23), `2053` = area(r53)); colnames(A) <- lv
print(round(A, 1))
nw <- sum(!is.na(values(yw))); ns <- sum(!is.na(values(ys)))
png(file.path(out, "sabine-sea-level-maps.png"), width = 2600, height = 2600, res = 200)
layout(matrix(c(1, 4, 2, 4, 3, 4), 3, byrow = TRUE), widths = c(3.2, 1)); par(mar = c(1, 1, 3, 1), bg = "white")
plot(r23, col = col, breaks = 0:6 + 0.5, legend = FALSE, axes = FALSE, box = FALSE, mar = c(1, 1, 3, 1)); title("a. Land cover, 2023 (start of the projection)", adj = 0, cex.main = 1.1, font.main = 1)
plot(r53, col = col, breaks = 0:6 + 0.5, legend = FALSE, axes = FALSE, box = FALSE, mar = c(1, 1, 3, 1)); title("b. 2053, SSP2-4.5 with sea-level rise", adj = 0, cex.main = 1.1, font.main = 1)
base <- r23; base[base %in% c(1)] <- 7; bc <- c(col[1:6], "#c9dcef")
cy <- colorRampPalette(c("#6baed6", "#08306b"))(8); brk <- seq(2023.5, 2103.5, 10)
plot(r23, col = c("#d4d4d4", "#ececec", "#ececec", "#ececec", "#bdbdbd", "#f4f4f4"), breaks = 0:6 + 0.5, legend = FALSE, axes = FALSE, box = FALSE, mar = c(1, 1, 3, 1))
plot(yw, col = cy, breaks = brk, add = TRUE, legend = FALSE); plot(ys, col = "#c2662d", add = TRUE, legend = FALSE)
title(sprintf("c. Year each cell drowns, 2024-2100: %.1f km2 to water, %.1f km2 to shore (grey: water and land at the start)", nw * km2, ns * km2), adj = 0, cex.main = 1.1, font.main = 1)
par(mar = c(1, 2, 2, 1)); plot.new()
legend("top", legend = lv, fill = col, border = NA, bty = "n", title = "Land cover (a, b)", title.adj = 0, cex = 1.05)
legend("center", legend = c(sprintf("%d-%d", seq(2024, 2094, 10), seq(2033, 2103, 10) - c(rep(0, 7), 3)), "To shore (any year)"), fill = c(cy, "#c2662d"), border = NA, bty = "n",
       title = "Drowns to water (c)", title.adj = 0, cex = 1.05)
txt <- sprintf("km2        2023    2053\nSalt/brackish marsh  %6.1f  %6.1f\nFresh marsh          %6.1f  %6.1f\nOpen water           %6.1f  %6.1f\nBarren and shore     %6.1f  %6.1f",
               A[1, 2], A[2, 2], A[1, 3], A[2, 3], A[1, 1], A[2, 1], A[1, 4], A[2, 4])
text(0, 0.17, txt, adj = c(0, 0.5), family = "mono", cex = 1.0)
text(0, 0.0, "Sabine NWR, 150 m cells.
0.5 m by 2100 (Sweet 2022, median).
Accretion 7.7 mm a year,
from the 1992-2023 record.", adj = c(0, 0), cex = 0.85, col = "#555555")
dev.off(); cat("wrote", file.path(out, "sabine-sea-level-maps.png"), "\n")
