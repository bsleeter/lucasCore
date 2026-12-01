# =============================================================================
# make_sea_level_extents.R - defaults/sea-level/noaa-marsh-migration-states.csv: each state's NOAA marsh migration map, its CRS and
# extent in the model's Albers (EPSG:5070), so stage 11 knows which states' maps cover a study area without opening every one
# =============================================================================
# Source: NOAA Office for Coastal Management, Sea Level Rise Viewer data, Marsh_Migration/Regional (https://coast.noaa.gov/slrdata/),
# the 0 ft map of each state (src/sea-level.R SLR$url). Rerun when NOAA adds states.
# Usage: Rscript tools/make_sea_level_extents.R
# =============================================================================
suppressPackageStartupMessages({ library(terra); library(data.table) })
source(file.path("src", "sea-level.R"))
out <- rbindlist(lapply(SLR$states, function(s) { r <- tryCatch(rast(sprintf(SLR$url, s, s, 0)), error = function(e) NULL)
  if (is.null(r)) { cat("no map for", s, "\n"); return(NULL) }
  e <- as.vector(ext(project(as.polygons(ext(r), crs = crs(r)), "EPSG:5070")))
  data.table(State = s, Epsg = crs(r, describe = TRUE)$code, Res = res(r)[1], Xmin = round(e[1]), Xmax = round(e[2]), Ymin = round(e[3]), Ymax = round(e[4])) }))
o <- file.path("defaults", "sea-level", "noaa-marsh-migration-states.csv"); fwrite(out, o); print(out)
