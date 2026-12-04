# =============================================================================
# unit-fill-primary.R - NLCD cells outside the ecodivision polygons take the nearest ecodivision (src/strata.R: fill_primary), no SyncroSim
# =============================================================================
# The ecodivision polygons follow a generalized coastline, so stage 1 gives the coast and near-shore water the nearest ecodivision
# instead of leaving them out of every study area (user 2026-12-04, Alligator River, NC). Made-up polygons on a 1 km grid: two
# ecodivisions side by side and "water" (NLCD cells no polygon covers) along the east, plus a lake farther than the search window.
# Usage: Rscript tests/unit-fill-primary.R
# =============================================================================
suppressPackageStartupMessages({ library(sf); library(terra) })
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
source(file.path(pkg, "src", "strata.R"))
ok <- 0; bad <- 0
expect <- function(what, cond, detail = "") { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, detail, "\n") } }
box <- function(xa, xb, ya, yb) st_polygon(list(rbind(c(xa, ya), c(xb, ya), c(xb, yb), c(xa, yb), c(xa, ya)) * 1000))
eco <- st_sf(StrtmId = c(210L, 230L), geometry = st_sfc(box(0, 20, 0, 10), box(0, 20, 10, 20), crs = 5070))
R <- rast(xmin = 0, xmax = 40000, ymin = 0, ymax = 20000, resolution = 1000, crs = "EPSG:5070")
n <- setValues(R, 11L); n[1, 40] <- NA                    # NLCD everywhere but one cell (beyond its map: no data)
P <- mask(rasterize(vect(eco), R, "StrtmId"), n)
F <- fill_primary(P, n, eco, pad = 5000)                  # (a 5 km window, so the east of the grid is "far")
at <- function(r, xkm, ykm) values(r)[cellFromXY(r, cbind(xkm * 1000 + 500, ykm * 1000 + 500)), 1]
expect("a cell inside a polygon keeps its ecodivision", at(F, 5, 5) == 210 && at(F, 5, 15) == 230)
expect("water beside one ecodivision takes it", at(F, 22, 3) == 210 && at(F, 22, 17) == 230)
expect("water beyond the window takes the nearest polygon by search", at(F, 38, 2) == 210 && at(F, 38, 18) == 230)
expect("every NLCD cell has an ecodivision, a cell NLCD does not map has none", sum(is.na(values(F))) == 1 && is.na(F[1, 40][[1]]))
expect("the cells filled are counted", attr(F, "filled") == 20 * 20 - 1)
gap <- which(is.na(values(P)[, 1]) & !is.na(values(n)[, 1]))
ref <- eco$StrtmId[st_nearest_feature(st_as_sf(as.data.frame(xyFromCell(R, gap)), coords = c("x", "y"), crs = 5070), eco)]
tie <- abs(yFromCell(R, gap) - 10000) < 1                 # (a cell centre on the line between them is a tie)
expect("same as an exact search of the polygons", all(values(F)[gap, 1][!tie] == ref[!tie]))
expect("nothing to fill leaves P as it was", attr(fill_primary(mask(P, P), mask(n, P), eco), "filled") == 0)
cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
