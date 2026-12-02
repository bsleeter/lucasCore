# Fast test of the NOAA marsh migration Data Source and the Sweet 2022 scenarios (no SyncroSim, no network). Run: Rscript tests/unit-sea-level-source.R (from the package root)
# The download itself reads NOAA's maps: dev/sea-level/ runs it on Sabine NWR.
suppressPackageStartupMessages({ library(data.table); library(terra) })
pkg_file <- function(...) file.path(...)   # (shared.R's, for the extents table)
for (f in c("datahome.R", "download.R", "download-sources.R")) source(file.path("src", f))
fails <- 0L; n <- 0L
check <- function(what, ok) { n <<- n + 1L; if (!isTRUE(ok)) fails <<- fails + 1L; cat(if (isTRUE(ok)) "PASS " else "FAIL ", what, "\n", sep = "") }
h <- download_handlers()$SeaLevelMarshFolder
check("there is a SeaLevelMarshFolder handler that clips at its source", !is.null(h) && h$column == "SeaLevelMarshFolder" && isTRUE(h$clips) && h$method == "cog")
ctx <- function(box, poly = "polygon") list(region = list(box = box, poly = poly), keep = FALSE)
sab <- c(203638, 743750, 320220, 789093)   # Lacassine and Sabine NWRs + 10 km (EPSG:5070)
p <- h$plan(ctx(sab))
check("a Louisiana coastal region: Louisiana and Texas maps (Texas's extent reaches it), 21 steps each", setequal(unique(p$state), c("LA", "TX")) && all(p[, .N, by = state]$N == 21) && identical(range(p$step), c(0, 10)))
check("file names: state and half feet x 10", "LA_MarshMigration_25.tif" %in% p$out && "LA_MarshMigration_100.tif" %in% p$out && !any(p$fetch))
check("the source address of a map", p[state == "LA" & step == 2.5, url] == "https://chs.coast.noaa.gov/htdata/Inundation/SLR/BulkDownload/Marsh_Migration/Regional/LA/LA_MarshMigration_25.tif")
inland <- h$plan(ctx(c(-1500000, 1800000, -1450000, 1850000)))   # Nevada
check("an inland region: one note item and no map", nrow(inland) == 1 && is.na(inland$state) && inland$out == SLR_NONE_FILE)
check("all of CONUS is refused (a region only)", inherits(try(h$plan(ctx(sab, NULL)), silent = TRUE), "try-error"))
# the inland note is written and nothing is fetched
d <- file.path(tempdir(), "slr-unit"); unlink(d, recursive = TRUE)
fin <- h$finish(list(place = d, log = function(...) invisible(), region = list(box = sab, poly = "polygon")), inland)
check("an inland region's folder holds the note file only", identical(list.files(d), SLR_NONE_FILE))
# a map clipped to the region keeps its own grid
src <- file.path(tempdir(), "slr-src.tif"); r <- rast(nrows = 100, ncols = 100, xmin = 400000, xmax = 401000, ymin = 3300000, ymax = 3301000, crs = "EPSG:26915"); values(r) <- 18L
writeRaster(r, src, datatype = "INT1U", overwrite = TRUE)
bx <- as.vector(ext(project(as.polygons(ext(400200, 400700, 3300200, 3300800), crs = "EPSG:26915"), "EPSG:5070")))
out <- clip_raster(src, file.path(tempdir(), "slr-out.tif"), list(box = bx[c(1, 3, 2, 4)], poly = "polygon")); o <- rast(out)
check("a map is cut to the region on its own 10 m cells and CRS", all(res(o) == 10) && crs(o, describe = TRUE)$code == "26915" && ncell(o) < ncell(r))
# ---- registered everywhere a Data Source is ----
ds <- fread("defaults/library/data-sources.csv", colClasses = "character")
check("data-sources.csv: the maps' home place, and the scenarios as a package copy", ds[Column == "SeaLevelMarshFolder", HomePath] == "wetlands/noaa-marsh-migration" &&
      ds[Column == "SeaLevelScenarioFile", Access] == "package" && !nzchar(ds[Column == "SeaLevelScenarioFile", HomePath]))
ep <- fread("defaults/download/endpoints.csv", colClasses = "character")
check("endpoints.csv: the maps clipped at the source, the scenarios shipped", ep[Column == "SeaLevelMarshFolder", Method] == "cog" && ep[Column == "SeaLevelMarshFolder", Clip] == "source" &&
      ep[Column == "SeaLevelScenarioFile", Method] == "package")
ci <- fread("defaults/metadata/citations.csv", colClasses = "character")
check("citations.csv has both citations", all(c("SeaLevelMarshFolder", "SeaLevelScenarioFile") %in% ci$Column))
check("the scenarios file the package ships exists", file.exists(file.path("defaults", "sea-level", "sweet-2022-rsl.csv")))
x <- paste(readLines("package.xml", warn = FALSE), collapse = "\n")
check("package.xml: both are Data Sources columns", grepl('<column name="SeaLevelMarshFolder" [^>]*isOptional="True"/>', x) && grepl('<column name="SeaLevelScenarioFile" [^>]*isOptional="True"/>', x))
u <- paste(readLines("ui/LucasCoreUpdates.cs", warn = FALSE), collapse = "\n")
check("the library update adds both columns", grepl('AddColumn(store, "lucasCore_DataSource", "SeaLevelMarshFolder", "TEXT")', u, fixed = TRUE) &&
      grepl('AddColumn(store, "lucasCore_DataSource", "SeaLevelScenarioFile", "TEXT")', u, fixed = TRUE))
check("the update description has no apostrophe", !grepl("'", regmatches(u, regexpr('\\[Update\\(2\\.4, "[^"]*"', u))))
# marsh migration (2.5): the page's Migration column and the four output columns, in package.xml and in update 2.5
oc <- c("MigrationLagMm", "ToSalt", "ToFresh", "PlacedSalt", "PlacedFresh")
check("package.xml: the Sea Level page has Migration and Sea Level by Year the five migration columns", grepl('<column name="Migration" [^>]*dataType="Boolean" isOptional="True"/>', x) &&
      all(vapply(oc, function(k) grepl(sprintf('<column name="%s" [^>]*dataType="Double"', k), x), TRUE)))
check("update 2.5 adds them, with no apostrophe in its description", grepl('AddColumn(store, "lucasCore_SeaLevel", "Migration", "INTEGER")', u, fixed = TRUE) &&
      all(vapply(oc, function(k) grepl(sprintf('"%s"', k), u, fixed = TRUE), TRUE)) && grepl('"lucasCore_OutputSeaLevel", c, "DOUBLE"', u, fixed = TRUE) &&
      !grepl("'", regmatches(u, regexpr('\\[Update\\(2\\.5, "[^"]*"', u))))
# migration lag (user 2026-12-02): fitted to the record's migration as accretion is, and migration read at the rise less it
sp <- paste(readLines(file.path("src", "11-projection-climate.R"), warn = FALSE), collapse = "\n")
check("stage 11 fits the migration lag to the record's migration (slr_record_migration, slr_hindcast on the le and lp steps)",
      grepl("slr_record_migration(nlcd, land, cell_km2, SLR$epoch, y1)", sp, fixed = TRUE) && grepl("slr_hindcast(c(rd$px$le, rd$px$lp), rise_h, hy, mrec / rd$px_km2, steps)", sp, fixed = TRUE))
check("stage 11 reads migration at the rise less its lag, not at the drowning's net rise",
      grepl("slr_cell_share(rd$px$le, rd$px$cell, mlo[j], mnet[j]", sp, fixed = TRUE) && grepl("slr_cell_share(rd$px$lp, rd$px$cell, mlo[j], mnet[j]", sp, fixed = TRUE) &&
      grepl("MigrationLagMm = ", sp, fixed = TRUE))
check("stage 11 fits accretion to the record's drowning loss, not the net change in emergent wetland",
      grepl("lost <- slr_record_drowning(nlcd, land, cell_km2, SLR$epoch, y1)", sp, fixed = TRUE) && grepl("slr_hindcast(rd$px$lm, rise_h, hy, lost / rd$px_km2, steps)", sp, fixed = TRUE))
cat(sprintf("%d checks, %d failed\n", n, fails)); if (fails) quit(status = 1)
