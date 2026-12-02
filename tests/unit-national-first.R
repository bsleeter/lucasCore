# Fast test of national data first in the Data Download (src/download-sources.R national_copy; no network). Run: Rscript tests/unit-national-first.R
# (from the package root). User 2026-12-01: "always use national data if it's available on disk and not refetch things". A region's year
# whose national file is in the home is clipped from it: annual NLCD (H$NlcdFolder; not fetched from MRLC's WCS, on the same 30 m grid
# and labelled EPSG:5070 as a WCS tile is) and USFS tree canopy (H$TreeCanopyFolder; not read from the gateway's zip). Also: an NLCD
# tile the WCS answered with an error page counts as short (fetched again) instead of stopping the dataset. The clips need national
# files in LUCAS_DATA_HOME (default E:/lucasData): without them those checks are skipped.
suppressPackageStartupMessages({ library(data.table); library(terra) })
pkg_file <- function(...) file.path(...)
for (f in c("datahome.R", "download.R", "download-sources.R")) source(file.path("src", f))
fails <- 0L; n <- 0L
check <- function(what, ok) { n <<- n + 1L; if (!isTRUE(ok)) fails <<- fails + 1L; cat(if (isTRUE(ok)) "PASS " else "FAIL ", what, "\n", sep = "") }
src <- paste(readLines(file.path("src", "download-sources.R"), warn = FALSE), collapse = "\n")
check("an unreadable tile counts as short (-1), so it is fetched again", grepl("error = function(e) -1)", src, fixed = TRUE))

home <- Sys.getenv("LUCAS_DATA_HOME", "E:/lucasData"); nat <- file.path(home, "land-cover", "nlcd-annual", "Annual_NLCD_LndCov_2010_CU_C1V2.tif")
if (!file.exists(nat)) cat("SKIP the national clip: no national NLCD 2010 in", home, "\n") else {
  h <- download_handlers()$NlcdFolder; st <- file.path(tempfile("store")); box <- c(1700000, 1850000, 1710000, 1860000)   # 10 x 10 km on the Chesapeake shore
  ctx <- list(home = home, store = st, place = file.path(st, "land-cover", "nlcd-annual"), dl = file.path(st, ".downloads", "NlcdFolder"),
              region = list(box = box, poly = "polygon"), log = function(...) invisible())
  items <- data.table(year = 2010L, out = basename(nat))
  h$finish(ctx, items); o <- rast(file.path(ctx$place, items$out))
  r <- crop(rast(nat), ext(o), snap = "near")
  check("the national clip: nothing fetched (no download folder)", !dir.exists(ctx$dl))
  check("the national clip: on the national 30 m grid, covering the region", all(res(o) == 30) && (xmin(o) - NLCD_NATIONAL_EXT[1]) %% 30 == 0 && (ymax(o) - NLCD_NATIONAL_EXT[4]) %% 30 == 0 &&
        xmin(o) <= box[1] && ymin(o) <= box[2] && xmax(o) >= box[3] && ymax(o) >= box[4])
  check("the national clip: the national file's cells, labelled EPSG:5070", identical(values(o, mat = FALSE), values(r, mat = FALSE)) && same.crs(o, "EPSG:5070"))
  unlink(st, recursive = TRUE) }

# national_copy: none for an all-of-CONUS download (it is the national one), none when the file is absent
check("national_copy: NA for all of CONUS and for a file the home lacks", is.na(national_copy(list(region = list(box = 1:4), home = home, store = "x", place = "x/y"), "a.tif")) &&
      is.na(national_copy(list(region = list(box = 1:4, poly = "p"), home = home, store = tempdir(), place = file.path(tempdir(), "land-cover", "nlcd-annual")), "no-such-file.tif")))

tnat <- file.path(home, "land-cover", "tree-canopy", "science_tcc_conus_2010.tif")
treg <- file.path(home, "regions", "County-Dorchester-Maryland", "land-cover", "tree-canopy", "science_tcc_conus_2010.tif")   # read from the gateway's zip, 2026-12-01
if (!file.exists(tnat)) cat("SKIP the tree canopy clip: no national 2010 file in", home, "\n") else {
  h <- download_handlers()$TreeCanopyFolder; st <- file.path(tempfile("store")); box <- c(1700000, 1850000, 1710000, 1860000)
  ctx <- list(home = home, store = st, place = file.path(st, "land-cover", "tree-canopy"), dl = file.path(st, ".downloads", "TreeCanopyFolder"),
              region = list(box = box, poly = "polygon"), log = function(...) invisible(), years = c(2010L, 2010L))
  items <- h$plan(ctx); h$finish(ctx, items); o <- rast(file.path(ctx$place, items$out))
  check("tree canopy: the region's year clipped from the national copy, covering the region", file.exists(file.path(ctx$place, items$out)) && !file.exists(paste0(file.path(ctx$place, items$out), ".part.tif")) &&
        relate(ext(o), ext(project(vect(ext(box[1], box[3], box[2], box[4]), crs = "EPSG:5070"), crs(o))), "covers"))
  if (file.exists(treg)) { r <- crop(rast(treg), ext(o), snap = "near"); o2 <- crop(o, ext(r), snap = "near")
    check("tree canopy: the national clip has the cells the gateway's zip gave the region", identical(values(o2, mat = FALSE), values(r, mat = FALSE))) }
  unlink(st, recursive = TRUE) }
# RCMAP 1985: a western region is clipped from the whole map at the top of the home, not unzipped again from supplied/
rnat <- file.path(home, "land-cover", "rcmap", RCMAP_TIF)
if (!file.exists(rnat)) cat("SKIP RCMAP: no whole map in", home, "\n") else {
  h <- download_handlers()$RcmapFile; st <- tempfile("store"); box <- c(-1600000, 2300000, -1590000, 2310000)   # Oregon's high desert
  ctx <- list(home = home, store = st, place = file.path(st, "land-cover", "rcmap"), dl = file.path(st, ".downloads", "RcmapFile"), region = list(box = box, poly = "p"), keep = FALSE, log = function(...) invisible())
  it <- h$plan(ctx); d <- h$finish(ctx, it); o <- rast(d); r <- crop(rast(rnat), ext(o))
  check("RCMAP: clipped from the whole map, nothing unzipped, the map left in place", identical(it$supplied, rnat) && !dir.exists(file.path(ctx$dl, "unzip")) && file.exists(rnat) &&
        identical(values(o, mat = FALSE), values(r, mat = FALSE)))
  unlink(st, recursive = TRUE) }

# the general rule (src/download.R run_dataset): a region with nothing held of a dataset whose national copy covers it and holds
# every asked file is skipped, held at the top of the home, with nothing fetched or written (it was fetched again for Dorchester)
mf <- file.path(home, "manifest.csv")
if (!file.exists(mf)) cat("SKIP the national hold: no manifest in", home, "\n") else {
  H <- download_handlers(); layout <- home_layout("."); rh <- file.path(tempfile("home"), "regions", "Test"); dir.create(rh, recursive = TRUE); home_create(rh, ".")
  ctx <- list(home = home, region_home = rh, region = list(box = c(1690000, 1880000, 1740000, 1930000), poly = "polygon", units = "Test", buffer_km = 0),
              years = c(1985L, NA_integer_), keep = FALSE, new_editions = FALSE, connections = 1L, log = function(x) invisible())
  for (k in c("NlcdFolder", "TreeCanopyFolder")) if (k %in% read_manifest(home)$Column) {
    r <- run_dataset(H[[k]], ctx, layout, check_only = FALSE)
    check(sprintf("%s: a new region is held at the top of the home, nothing fetched", k), r$Status == "skipped" && grepl("top of the home", r$Next) && !length(list.files(rh, "[.]tif$", recursive = TRUE))) }
  unlink(dirname(dirname(rh)), recursive = TRUE) }
cat(sprintf("%d checks, %d failed\n", n, fails)); if (fails) quit(status = 1)
