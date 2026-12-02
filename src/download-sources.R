# =============================================================================
# download-sources.R - the Data Download handlers: where each dataset comes from and how it lands at its place (to-do 12)
# =============================================================================
# One handler per Data Sources column (src/download.R runs them). URLs checked 2026-10-31 (implementation plan, phase 3). Each
# handler's plan lists its files: url, file (the name in the download folder) and fetch (FALSE: read remotely, not downloaded).
# finish writes the files the stages read, with the names they read today, and returns the dataset's place (folder or file).
# Rasters inside zips are read where they sit (GDAL /vsizip//vsicurl/, byte ranges) and only the region is written: a 26 MB
# forest type tile comes out of a 2 GB regional zip without fetching the zip. National copies (no Study Area, or Keep national
# copies) fetch the whole zips instead. Handlers marked national = TRUE always keep the whole files, at the top of the home:
# FIA DataMart (the growth curves fit on every state), PRISM (the growth curves' ecodivision climate covers CONUS), LOCA2 (cut to
# its own regions) and FPA-FOD (fetched whole anyway: a GeoPackage is too slow to read through a remote zip). FSim is read
# remotely and clipped: its 1.6 GB zip is never fetched for a region.
# =============================================================================

# GDAL reading remote archives: Box and some servers answer HEAD with 404, so GDAL asks with ranged GETs
gdal_remote <- function() Sys.setenv(CPL_VSIL_CURL_USE_HEAD = "NO", GDAL_HTTP_MAX_RETRY = "5", GDAL_HTTP_RETRY_DELAY = "10", GDAL_HTTP_TIMEOUT = "600",
                                     CPL_VSIL_CURL_ALLOWED_EXTENSIONS = ".zip,.tif,.dbf,.nc", GDAL_DISABLE_READDIR_ON_OPEN = "EMPTY_DIR")
remote_member <- function(url, member) sprintf("/vsizip//vsicurl/%s/%s", url, member)

# NFCMS v3 forest type group tiles: each FIA region's zip on Box, and each tile's extent (EPSG:5070 metres, xmin ymin xmax ymax;
# read from the tiles 2026-11-10). The tiles overlap: near a region's edge two or three hold forest
NFCMS_BOX <- c(PSW = "w6932ioy4vym4al2e3tr534almkh3dvs", PNW = "7izvs0615i8fovgv2sx1cnvzewmuqg7j", NE = "fw87536re6tj11lxdt04aixw6yrlkzln",
               NLS = "v861gwms9fq68sitl0r3vs2v3moxeu9x", NPS = "1ti822foipef1w9qs05tdo3olv7quin7", RMN = "141vgz2rz2u4mbeqodsu5w9wsejf8uy1",
               RMS = "ari2g6yf4bt4io0gw2nt5qzrb5gxqspp", SC = "w2qwgoq527nkuesv4xu6ppcy5d2bkui5", SE = "qecyblmgdpmovp2g67ze0sx594rtixo2")
NFCMS_EXT <- list(PSW = c(-2364615, 1211805, -1482345, 2460435), PNW = c(-2337285, 2290575, -1504305, 3180555), NE = c(1009965, 1655685, 2266845, 3054285),
                  NLS = c(-102405, 2076885, 1142535, 3004905), NPS = c(-719085, 1438245, 1377075, 2981535), RMN = c(-1733385, 2137545, -594915, 3063525),
                  RMS = c(-2252295, 935595, -475365, 2683845), SC = c(-1075305, 309855, 1447305, 1884105), SE = c(712215, 251175, 2126205, 2021055))
nfcms_member <- function(k) sprintf("Data/%s/%s_ForestType.tif", k, k)

# the tiles a study area needs: those whose extent touches its box and that have forest type cells in it. The cells are counted
# from the tile already at the top of the home, else over the network; where the network read fails the extent decides
nfcms_tiles <- function(ctx) { b <- ctx$region$box
  k <- names(NFCMS_EXT)[vapply(NFCMS_EXT, function(e) b[1] < e[3] && b[3] > e[1] && b[2] < e[4] && b[4] > e[2], TRUE)]
  gdal_remote(); remote_ok <- TRUE
  keep <- vapply(k, function(t) {
    local <- file.path(ctx$place, paste0(t, "_ForestType.tif"))
    if (!file.exists(local) && !remote_ok) return(TRUE)
    v <- tryCatch({ r <- terra::rast(if (file.exists(local)) local else remote_member(sprintf(BOX, NFCMS_BOX[[t]]), nfcms_member(t)))
      bb <- terra::project(terra::vect(sf::st_as_sfc(sf::st_bbox(setNames(b, c("xmin", "ymin", "xmax", "ymax")), crs = sf::st_crs(5070)))), terra::crs(r))
      e <- terra::intersect(terra::ext(bb), terra::ext(r)); if (is.null(e)) 0 else terra::global(terra::crop(r, e), "notNA")[[1]] },
      error = function(e) { ctx$log(sprintf("  USFS forest types: the network read of the %s tile failed (%s); every tile whose extent touches the region is fetched", t, conditionMessage(e)))
        remote_ok <<- FALSE; NA_real_ })
    if (is.na(v)) return(TRUE)
    if (v == 0) ctx$log(sprintf("  USFS forest types: the %s tile has no forest type cells in the region", t)); v > 0 }, TRUE)
  k[keep] }

# a tile saved by hand: <home>/supplied/<REGION>_ForestType.tif, or any zip there that holds the region's tile; "" if none
nfcms_supplied <- function(k, home) { d <- file.path(home, "supplied"); if (!dir.exists(d)) return("")
  tif <- file.path(d, paste0(k, "_ForestType.tif")); if (file.exists(tif)) return(normalizePath(tif, winslash = "/"))
  for (z in list.files(d, "[.]zip$", full.names = TRUE, ignore.case = TRUE)) {
    n <- tryCatch(utils::unzip(z, list = TRUE)$Name, error = function(e) character()); if (nfcms_member(k) %in% n) return(normalizePath(z, winslash = "/")) }
  "" }

# the 48 conterminous states and DC by FIPS (TIGER STATEFP)
CONUS_STATES <- c(`01` = "AL", `04` = "AZ", `05` = "AR", `06` = "CA", `08` = "CO", `09` = "CT", `10` = "DE", `11` = "DC", `12` = "FL", `13` = "GA",
  `16` = "ID", `17` = "IL", `18` = "IN", `19` = "IA", `20` = "KS", `21` = "KY", `22` = "LA", `23` = "ME", `24` = "MD", `25` = "MA", `26` = "MI",
  `27` = "MN", `28` = "MS", `29` = "MO", `30` = "MT", `31` = "NE", `32` = "NV", `33` = "NH", `34` = "NJ", `35` = "NM", `36` = "NY", `37` = "NC",
  `38` = "ND", `39` = "OH", `40` = "OK", `41` = "OR", `42` = "PA", `44` = "RI", `45` = "SC", `46` = "SD", `47` = "TN", `48` = "TX", `49` = "UT",
  `50` = "VT", `51` = "VA", `53` = "WA", `54` = "WV", `55` = "WI", `56` = "WY")

# the states the region touches, from the project's States stratum source; every state for CONUS or when there is no States source
region_states <- function(ctx) {
  if (is.null(ctx$region$poly)) return(unname(CONUS_STATES))
  s <- tryCatch({ rows <- sources_from_sheet(data.table::as.data.table(rsyncrosim::datasheet(ctx$prj, "lucasCore_StratumSource", optional = TRUE, lookupsAsFactors = FALSE)))
    rows[["States"]] }, error = function(e) NULL)
  if (is.null(s)) { ctx$log("  no States stratum source: taking every state"); return(unname(CONUS_STATES)) }
  sp <- sf::st_transform(strata_polygons(s, env$PackageDirectory, bbox = sf::st_bbox(ctx$region$poly)), 5070)
  hit <- sp[lengths(sf::st_intersects(sp, ctx$region$poly)) > 0, ]
  st <- unname(CONUS_STATES[sprintf("%02d", as.integer(hit$StratumId))]); st[!is.na(st)] }

# the years asked of an annual dataset, within what the source has
years_of <- function(ctx, have) { y1 <- if (is.na(ctx$years[2])) max(have) else ctx$years[2]; intersect(have, ctx$years[1]:y1) }

clipping <- function(ctx) !is.null(ctx$region$poly) && !ctx$keep
whole_conus <- function(ctx) is.null(ctx$region$poly)   # all of CONUS (Home layout National): the sources' national files
# National data first (user 2026-12-01: "always use national data if it's available on disk and not refetch things"): the national
# copy of a region's file, at the same place under the top of the home (an all-of-CONUS download, or one saved there), or NA when
# there is none or this download is itself the national one. A handler clips the region from it instead of fetching the year.
national_copy <- function(ctx, out) { if (whole_conus(ctx) || is.null(ctx$home) || is.null(ctx$store)) return(NA_character_)
  f <- file.path(ctx$home, substring(ctx$place, nchar(ctx$store) + 2L), out); mine <- file.path(ctx$place, out)
  ok <- file.exists(f) & normalizePath(f, winslash = "/", mustWork = FALSE) != normalizePath(mine, winslash = "/", mustWork = FALSE)
  ifelse(ok, f, NA_character_) }

# the one GeoTIFF in a downloaded zip, unpacked to dest (sidecars left behind, as the region's files have none). R's unzip may
# refuse a member over 4 GB (LANDFIRE elevation): then Windows' tar, which reads zip64
zip_tif <- function(ctx, zip, dest) {
  m <- utils::unzip(zip, list = TRUE)$Name; t <- m[grepl("[.]tif$", m, ignore.case = TRUE)]
  if (length(t) != 1) stop(sprintf("%s holds %d .tif files (%s); expected one", basename(zip), length(t), paste(head(t, 4), collapse = ", ")), call. = FALSE)
  ex <- file.path(ctx$dl, "unzip"); dir.create(ex, recursive = TRUE, showWarnings = FALSE); x <- file.path(ex, t)
  ok <- tryCatch({ utils::unzip(zip, files = t, exdir = ex); file.exists(x) && file.size(x) > 0 }, error = function(e) FALSE, warning = function(w) FALSE)
  if (!ok) { unlink(x); system2("tar", c("-xf", shQuote(zip), "-C", shQuote(ex), shQuote(t)))
    if (!file.exists(x)) stop(sprintf("could not unpack %s from %s", t, basename(zip)), call. = FALSE) }
  dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
  if (!file.rename(x, dest)) stop(sprintf("could not move %s to its place", basename(t)), call. = FALSE)
  unlink(ex, recursive = TRUE); dest }

# a raster from a zip: the region read remotely, or (national) the whole zip fetched and the member unpacked. A remote read can
# break deep in a large zip (TreeMap's 5.4 GB zip64, 2026-10-31: a deflate error 12,000 rows in): then the whole zip is fetched
# (resumable) and clipped here
zip_raster <- function(ctx, items, i, member, dest) {
  if (clipping(ctx) && !file.exists(items$dest[i])) { gdal_remote()
    ok <- tryCatch({ clip_raster(remote_member(items$url[i], member), dest, ctx$region); TRUE }, error = function(e) { ctx$log(sprintf("  remote read of %s failed (%s): fetching the zip", basename(member), conditionMessage(e))); FALSE })
    if (ok) return(dest)
    gc(); unlink(paste0(dest, c("", ".aux.xml")))   # the broken attempt's partial file
    fetch_files(items$url[i], items$dest[i], ctx$connections, ctx$log)
    x <- unzip_to(items$dest[i], file.path(ctx$dl, "unzip"), member); clip_raster(x, dest, ctx$region); unlink(x); return(dest) }
  x <- unzip_to(items$dest[i], file.path(ctx$dl, "unzip"), member)
  if (clipping(ctx)) { clip_raster(x, dest, ctx$region); unlink(x); return(dest) }
  dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE); file.rename(x, dest); dest }
# a dbf attribute table from a zip, read remotely (OGR) and written back, or unpacked from the fetched zip
zip_dbf <- function(ctx, items, i, member, dest) {
  if (clipping(ctx) && !file.exists(items$dest[i])) { gdal_remote(); x <- sf::st_drop_geometry(sf::read_sf(remote_member(items$url[i], member)))
    foreign::write.dbf(as.data.frame(x), dest); dest } else { x <- unzip_to(items$dest[i], file.path(ctx$dl, "unzip"), member); file.rename(x, dest); dest } }

# a shapefile (the .shp and every sidecar of its name) from a downloaded zip or .tar.gz, unpacked flat into place; returns the .shp
shp_from_archive <- function(ctx, archive, member, place) {
  tar <- grepl("[.]tar[.]gz$|[.]tgz$", archive)
  m <- if (tar) utils::untar(archive, list = TRUE) else utils::unzip(archive, list = TRUE)$Name
  stem <- sub("[.]shp$", "", member, ignore.case = TRUE); want <- m[startsWith(m, paste0(stem, "."))]
  if (!any(tolower(want) == tolower(member))) stop(sprintf("%s lacks %s", basename(archive), member), call. = FALSE)
  ex <- file.path(ctx$dl, "unpack"); unlink(ex, recursive = TRUE); dir.create(ex, recursive = TRUE)
  if (tar) utils::untar(archive, files = want, exdir = ex) else utils::unzip(archive, files = want, exdir = ex)
  dir.create(place, recursive = TRUE, showWarnings = FALSE)
  for (f in want) if (!file.rename(file.path(ex, f), file.path(place, basename(f)))) stop(sprintf("could not move %s to its place", basename(f)), call. = FALSE)
  unlink(ex, recursive = TRUE); file.path(place, basename(member)) }

# vector layers of a downloaded zip (read in place through /vsizip/) copied into one GeoPackage, with only the named fields. The first
# layer of the source when `layers` is NULL, written as `names` (default: the source layer names)
layers_to_gpkg <- function(archive, inner, layers, fields, dest, names = layers) {
  src <- sprintf("/vsizip/%s/%s", normalizePath(archive, winslash = "/"), inner)
  if (is.null(layers)) { layers <- sf::st_layers(src)$name[1]; if (is.null(names)) names <- layers }
  dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE); unlink(dest)
  for (i in seq_along(layers)) sf::gdal_utils("vectortranslate", src, dest, options = c(if (i > 1) "-update", "-nln", names[i], "-select", paste(fields[[i]], collapse = ","),
                                                                                         "-nlt", "CONVERT_TO_LINEAR", "-nlt", "PROMOTE_TO_MULTI", layers[i]), quiet = TRUE)
  dest }

BOX <- "https://usfs-public.box.com/shared/static/%s.zip"
RDS <- "https://www.fs.usda.gov/rds/archive/products/%s/%s"

download_handlers <- function() {
  H <- list()

  # ---- NFCMS v3 forest type groups: one tile per FIA region (1.9-8.8 GB zips on Box), kept whole at the top of the home and
  # fetched only for the regions a study area touches; a second study area in the same region reads the tile already there (user,
  # 2026-11-10). A tile is wanted when it has forest type cells in the study area's box, read over the network; where GDAL cannot
  # read Box remotely (a colleague's network, 2026-11-10) every tile whose extent touches the box. A zip (or the tif) saved by hand
  # into <home>/supplied is used instead of fetching. Regions downloaded before 1.2.2 keep their clipped copy (held_in_region)
  H$ForestTypeGroupFolder <- list(column = "ForestTypeGroupFolder", name = "USFS forest type groups (NFCMS v3)", version = "v3 (RDS-2025-0019)", national = TRUE,
    held_in_region = TRUE,
    note = "v3 tiles, whole; the tiles on the build machine predate v3. No .vat.dbf ships with v3 (stage 5 reads the raw codes)",
    plan = function(ctx) {
      k <- if (whole_conus(ctx)) names(NFCMS_BOX) else nfcms_tiles(ctx)
      it <- data.table::data.table(url = sprintf(BOX, NFCMS_BOX[k]), file = paste0(k, ".zip"), region = k, out = paste0(k, "_ForestType.tif"))
      own <- vapply(k, nfcms_supplied, "", home = ctx$home)
      if (any(nzchar(own))) it[, `:=`(supplied = ifelse(nzchar(own), own, NA_character_), fetch = !nzchar(own))]
      it },
    have = function(ctx, items) recorded(ctx, "ForestTypeGroupFolder", file.path(ctx$place, items$out)),
    finish = function(ctx, items) { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE)
      for (i in seq_len(nrow(items))) { dest <- file.path(ctx$place, items$out[i])
        own <- "supplied" %in% names(items) && !is.na(items$supplied[i]); src <- if (own) items$supplied[i] else items$dest[i]
        if (grepl("[.]tif$", src, ignore.case = TRUE)) { if (!file.copy(src, dest, overwrite = TRUE)) stop(sprintf("could not copy %s", src), call. = FALSE) }
        else { x <- unzip_to(src, file.path(ctx$dl, "unzip"), nfcms_member(items$region[i]))
          if (!file.rename(x, dest) && !(file.copy(x, dest, overwrite = TRUE) && file.remove(x))) stop(sprintf("could not move %s into place", basename(x)), call. = FALSE) }
        if (!own) unlink(src)
        ctx$log(sprintf("  %s (whole%s)", items$out[i], if (own) ", supplied by hand" else "")) }
      ctx$place })

  # ---- TreeMap 2016: the raster and its attribute table (the plots), from one zip ------------------------------------
  H$TreeMapFolder <- list(column = "TreeMapFolder", name = "TreeMap 2016", version = "2016 (RDS-2021-0074)", national = TRUE,
    # fetched whole even for a region: its 4 GB raster is deflated, so a remote read streams nearly all of it, and one broke
    # 12,000 rows in (2026-10-31); the zip comes down in minutes. Kept whole at the top of the home, like FIA (user, 2026-11-09):
    # each region used to fetch the 5.4 GB zip again to keep only its clip; stage 5 crops the national raster to the study area
    plan = function(ctx) data.table::data.table(url = sprintf(BOX, "yz7h8b8v92scoqfwukjyulokaevzo6v6"), file = "TreeMap2016.zip", fetch = TRUE),
    finish = function(ctx, items) { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE)
      zip_raster(ctx, items, 1, "Data/TreeMap2016.tif", file.path(ctx$place, "TreeMap2016.tif"))
      zip_dbf(ctx, items, 1, "Data/TreeMap2016.tif.vat.dbf", file.path(ctx$place, "TreeMap2016.tif.vat.dbf")); ctx$place })

  # ---- RCMAP fractional cover time series: sagebrush and all shrubs, every year 1985-2025 (to-do 57 step 7: how shrub cover comes
  # back after fire) ---------------------------------------------------------------------------------------------------------------
  # MRLC's direct bundles of USGS RCMAP V8 (Rigge, Bunde and Postma 2026, doi 10.5066/P138CYEL; ScienceBase serves the same files only
  # through its JavaScript file manager): one zip per component and decade, each holding rcmap_<component>_<year>.tif (percent cover
  # of the 30 m pixel, western US) and the metadata. National (user, 2026-11-12: kept whole at the top of the home so no Build fetches
  # it again): land-cover/rcmap-cover/<component>/rcmap_<component>_<year>.tif. Non-sagebrush shrub is shrub minus sagebrush
  RCMAP_TS <- "https://www.mrlc.gov/downloads/sciweb1/shared/mrlc/data-bundles"
  RCMAP_COMP <- c(Sagebrush = "sagebrush", Shrub = "shrub"); RCMAP_PER <- list(`1985_1994` = 1985:1994, `1995_2004` = 1995:2004, `2005_2014` = 2005:2014, `2015_2025` = 2015:2025)
  H$RcmapCoverFolder <- list(column = "RcmapCoverFolder", name = "RCMAP fractional cover time series (sagebrush, shrub)", national = TRUE, version = "V8, 1985-2025 (10.5066/P138CYEL)",
    plan = function(ctx) { x <- data.table::CJ(comp = names(RCMAP_COMP), per = names(RCMAP_PER))
      x[, `:=`(url = sprintf("%s/%s_%s.zip", RCMAP_TS, comp, per), file = sprintf("%s_%s.zip", comp, per), fetch = TRUE)][] },
    finish = function(ctx, items) {
      for (i in seq_len(nrow(items))) { k <- RCMAP_COMP[[items$comp[i]]]; d <- file.path(ctx$place, k); dir.create(d, recursive = TRUE, showWarnings = FALSE)
        m <- sprintf("rcmap_%s_%d.tif", k, RCMAP_PER[[items$per[i]]])
        ok <- tryCatch({ utils::unzip(items$dest[i], files = m, exdir = d); all(file.exists(file.path(d, m)) & file.size(file.path(d, m)) > 0) }, error = function(e) FALSE, warning = function(w) FALSE)
        if (!ok) { unlink(file.path(d, m)); system2("tar", c("-xf", shQuote(items$dest[i]), "-C", shQuote(d), shQuote(m)))   # (Windows' tar reads zip64)
          if (!all(file.exists(file.path(d, m)))) stop(sprintf("could not unpack %s from %s", paste(m[!file.exists(file.path(d, m))], collapse = ", "), items$file[i]), call. = FALSE) }
        unlink(items$dest[i]); ctx$log(sprintf("  RCMAP %s %s: %d years", k, sub("_", "-", items$per[i]), length(m))) }
      ctx$place })

  # ---- FIA DataMart: four tables of every state, and the reference tables (national: the growth curves use every state) ---
  H$FiaDataMartFolder <- list(column = "FiaDataMartFolder", name = "FIA DataMart (all states)", national = TRUE, version = "FIADB (replaced in place)",
    note = "All 48 states: PLOT, COND, TREE, COND_DWM_CALC; FIADB_REFERENCE.zip kept zipped",
    plan = function(ctx) { st <- setdiff(unname(CONUS_STATES), "DC"); tb <- c("PLOT", "COND", "TREE", "COND_DWM_CALC")
      x <- data.table::CJ(st = st, tb = tb)[, .(url = sprintf("https://apps.fs.usda.gov/fia/datamart/CSV/%s_%s.zip", st, tb), file = sprintf("%s_%s.zip", st, tb))]
      rbind(x, data.table::data.table(url = "https://apps.fs.usda.gov/fia/datamart/CSV/FIADB_REFERENCE.zip", file = "FIADB_REFERENCE.zip"))[, fetch := TRUE][] },
    finish = function(ctx, items) { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE)
      for (i in seq_len(nrow(items))) { if (items$file[i] == "FIADB_REFERENCE.zip") { file.copy(items$dest[i], file.path(ctx$place, items$file[i]), overwrite = TRUE); next }
        utils::unzip(items$dest[i], exdir = ctx$place) }
      for (f in c("fia-sites.rds", "fia-conditions.rds", "fia-deadwood.rds")) unlink(file.path(ctx$place, f))   # caches of the old tables
      ctx$place })

  # ---- MTBS burn severity mosaics: one ScienceBase item a year (no byte ranges: each zip is fetched whole, 2-10 MB) -------
  H$MtbsSeverityFolder <- list(column = "MtbsSeverityFolder", name = "MTBS burn severity", version = "ScienceBase 5e91dee782ce172707f02cdd",
    plan = function(ctx) { j <- jsonlite::fromJSON("https://www.sciencebase.gov/catalog/items?parentId=5e91dee782ce172707f02cdd&format=json&max=200&fields=title,files", simplifyVector = FALSE)$items
      x <- data.table::rbindlist(lapply(j, function(it) { y <- as.integer(regmatches(it$title, regexpr("(?<=for )[0-9]{4}", it$title, perl = TRUE)))
        if (!length(y)) return(NULL); f <- Filter(function(f) identical(f$name, sprintf("mtbs_CONUS_%d.zip", y)), it$files); if (!length(f)) return(NULL)
        data.table::data.table(year = y, url = sprintf("https://www.sciencebase.gov/catalog/file/get/%s?name=%s", it$id, f[[1]]$name), file = f[[1]]$name) }))
      x[year %in% years_of(ctx, x$year)][order(year)][, fetch := TRUE][] },
    finish = function(ctx, items) { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE)
      for (i in seq_len(nrow(items))) { t <- sprintf("mtbs_CONUS_%d.tif", items$year[i]); x <- unzip_to(items$dest[i], file.path(ctx$dl, "unzip"), t)
        clip_raster(x, file.path(ctx$place, t), if (clipping(ctx)) ctx$region else list(poly = NULL), empty_ok = TRUE); unlink(x) }   # a year's mosaic is only as large as its fires
      ctx$place })

  # ---- LCMS annual change: one zip a year, read remotely ------------------------------------------------------------
  H$LcmsFolder <- list(column = "LcmsFolder", name = "USFS LCMS annual change", version = "v2025-11",
    plan = function(ctx) { y <- years_of(ctx, 1985:2025)
      data.table::data.table(year = y, url = sprintf("https://data.fs.usda.gov/geodata/LCMS/LCMS_CONUS_v2025-11_Change_Annual_%d.zip", y), file = sprintf("LCMS_%d.zip", y), fetch = !clipping(ctx)) },
    finish = function(ctx, items) {
      for (i in seq_len(nrow(items))) { t <- sprintf("LCMS_CONUS_v2025-11_Change_%d.tif", items$year[i])
        zip_raster(ctx, items, i, t, file.path(ctx$place, items$year[i], t)); ctx$log(sprintf("  LCMS %d", items$year[i])) }
      ctx$place })

  # ---- FSim burn probability (CONUS 270 m), read remotely ---------------------------------------------------------------
  H$BurnProbabilityFile <- list(column = "BurnProbabilityFile", name = "FSim burn probability", version = "RDS-2016-0034-3",
    plan = function(ctx) data.table::data.table(url = sprintf(RDS, "RDS-2016-0034-3", "RDS-2016-0034-3.zip"), file = "fsim.zip", fetch = !clipping(ctx)),
    finish = function(ctx, items) zip_raster(ctx, items, 1, "Data/I_FSim_CONUS_LF2020_270m/CONUS_BP.tif", file.path(ctx$place, "CONUS_BP.tif")))

  # ---- FPA-FOD: the GeoPackage (fetched: a database is slow to read through a remote zip), its Fires layer clipped -------
  H$FpaFodFile <- list(column = "FpaFodFile", name = "FPA-FOD fire occurrence", national = TRUE, version = "RDS-2013-0009.7",
    plan = function(ctx) data.table::data.table(url = sprintf(RDS, "RDS-2013-0009.7", "RDS-2013-0009.7_Data_Format3_GPKG.zip"), file = "fpafod.zip", fetch = TRUE),
    finish = function(ctx, items) { x <- unzip_to(items$dest[1], file.path(ctx$dl, "unzip"), "Data/FPA_FOD_20260615.gpkg"); dest <- file.path(ctx$place, "FPA_FOD_20260615.gpkg")
      if (clipping(ctx)) clip_vector(x, dest, ctx$region, layer = "Fires") else { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE); file.rename(x, dest) }
      dest })

  # ---- PRISM: annual and monthly grids and the 1991-2020 normals, national ---------------------------------------------
  # 800 m ("us_30s") since 2026-11-23 (prism_plan below); the 4 km grids ("us_25m") an earlier version fetched stay beside them in
  # their own subfolders, so a version change here adds files and is not a new edition. From PRISM's HTTP mirror (sizes and byte
  # ranges; the web service blocks a file fetched twice in 24 h). A zip already on disk, saved by hand, is unpacked, not fetched
  H$PrismFolder <- list(column = "PrismFolder", name = "PRISM climate and normals", national = TRUE, version = "PRISM AN (us_30s, 800 m)",
    url = "https://data.prism.oregonstate.edu/time_series/us/an https://data.prism.oregonstate.edu/normals/us", same_edition = function(v) grepl("^PRISM AN", v),
    plan = function(ctx) prism_plan(ctx),
    # in place = the tif a zip unpacks to, at its recorded size: a rerun fetches or unpacks only what is new
    have = function(ctx, items) recorded(ctx, "PrismFolder", file.path(ctx$place, prism_dir(items), sub("[.]zip$", ".tif", items$file))),
    finish = function(ctx, items) {
      d <- prism_dir(items); z <- ifelse(is.na(items$supplied), items$dest, items$supplied)
      for (i in seq_len(nrow(items))) { ex <- file.path(ctx$place, d[i]); utils::unzip(z[i], exdir = ex)
        if (!file.exists(file.path(ex, sub("[.]zip$", ".tif", items$file[i])))) stop(sprintf("%s did not unpack to %s", z[i], sub("[.]zip$", ".tif", items$file[i])), call. = FALSE) }
      ctx$place })

  # ---- LOCA2: monthly pr, tasmax, tasmin of each model's historical and SSP runs. The UCSD regional cut when the region
  # lies in one ("west" holds California), else the CONUS files. tasmax and tasmin regional files end ".monthly.west.nc": saved
  # as ".west.monthly.nc" so src/loca2.R's "*.monthly.nc" finds them ------------------------------------------------------
  H$Loca2Folder <- list(column = "Loca2Folder", name = "LOCA2 climate projections", national = TRUE, version = "LOCA2 (UCSD)",
    plan = function(ctx) {
      lst <- function(x, d) { v <- if (nrow(ctx$opts) && x %in% names(ctx$opts)) ctx$opts[[x]][1] else NA; if (is.na(v) || !nzchar(v)) d else trimws(strsplit(v, ",")[[1]]) }
      # the runs UCSD serves (defaults/download/loca2-catalog.csv, tools/loca2-catalog.R): members differ by model (CNRM-ESM2-1 has
      # r1i1p1f2), and three models have no monthly files in the west cut, so those runs come from the CONUS tree. Blank = one run:
      # the project's first Climate Model UCSD serves (else the catalog's first), ssp245, and each model's r1i1p1f1, else its first;
      # asked members a model lacks fall back the same way
      cat2 <- data.table::fread(pkg_file("defaults", "download", "loca2-catalog.csv"))
      pm <- tryCatch(as.character(rsyncrosim::datasheet(ctx$prj, "lucasCore_ClimateModel", optional = TRUE)$Name), error = function(e) character())
      models <- lst("Loca2Models", c(intersect(sort(pm), cat2$Model), sort(unique(cat2$Model)))[1])
      scen <- lst("Loca2Scenarios", "ssp245"); want_mem <- lst("Loca2Member", character())
      ll <- if (is.null(ctx$region$poly)) NULL else region_box_ll(ctx$region)
      west <- !is.null(ll) && ll[1] >= -124.69 && ll[3] <= -113.75 && ll[2] >= 31.94 && ll[4] <= 42.06
      miss <- setdiff(models, cat2$Model); if (length(miss)) ctx$log(sprintf("  LOCA2: not in the UCSD catalog, skipped: %s", paste(miss, collapse = ", ")))
      first <- function(m) if ("r1i1p1f1" %in% m) "r1i1p1f1" else m[1]
      runs <- data.table::rbindlist(lapply(intersect(models, cat2$Model), function(g) { m <- unique(cat2[Model == g, Member])
        mem <- if (length(want_mem)) intersect(want_mem, m) else first(m)
        if (!length(mem)) { mem <- first(m); ctx$log(sprintf("  LOCA2: %s has none of %s; taking %s", g, paste(want_mem, collapse = ", "), mem)) }
        cat2[Model == g & Member %in% mem & Scenario %in% c("historical", scen)] }))
      gone <- unique(runs[, .(Model, Member)])[, .(Scenario = c("historical", scen)), by = .(Model, Member)][!runs, on = .(Model, Member, Scenario)]
      if (nrow(gone)) ctx$log(sprintf("  LOCA2: UCSD has no %s", paste(gone$Model, gone$Member, gone$Scenario, collapse = ", ")))
      runs[, tree := if (west) ifelse(West == "yes", "west", "conus") else "conus"]
      ctx$log(sprintf("  LOCA2: %d runs of %d models (%d west regional, %d CONUS)", nrow(runs), data.table::uniqueN(runs$Model), sum(runs$tree == "west"), sum(runs$tree == "conus")))
      base <- c(west = "https://cirrus.ucsd.edu/~pierce/LOCA2/CONUS_regions_split/%s/west/0p0625deg/%s/%s/%s/", conus = "https://cirrus.ucsd.edu/~pierce/LOCA2/NAmer/%s/0p0625deg/%s/%s/%s/")
      # the monthly files a folder lists, with the server's answer (UCSD closed the regional tree in November 2026: 403 on every
      # folder under CONUS_regions_split). A run whose west folder lists none is taken from the CONUS tree, whose files src/loca2.R
      # crops to the study window: about 9 GB a model and scenario in place of the regional cut
      listed <- function(d, v) { a <- tryCatch(curl::curl_fetch_memory(d), error = function(e) list(status_code = conditionMessage(e), content = raw()))
        h <- if (identical(a$status_code, 200L)) rawToChar(a$content) else ""
        list(f = unique(regmatches(h, gregexpr(sprintf('%s[.][^"]*?[.](west[.]monthly|monthly[.]west|monthly)[.]nc(?=")', v), h, perl = TRUE))[[1]]), status = a$status_code) }
      told <- FALSE
      data.table::rbindlist(lapply(seq_len(nrow(runs)), function(k) data.table::rbindlist(lapply(c("pr", "tasmax", "tasmin"), function(v) {
        g <- runs$Model[k]; mem <- runs$Member[k]; r <- runs$Scenario[k]
        d <- sprintf(base[[runs$tree[k]]], g, mem, r, v); l <- listed(d, v)
        if (!length(l$f) && runs$tree[k] == "west" && runs$Conus[k] == "yes") {
          if (!told) { ctx$log(sprintf("  LOCA2: UCSD's west regional files cannot be read (the server answered %s); taking the CONUS files instead, which are larger (about 9 GB a model and scenario)", l$status)); told <<- TRUE }
          d <- sprintf(base[["conus"]], g, mem, r, v); l <- listed(d, v) }
        if (!length(l$f)) { ctx$log(sprintf("  LOCA2: no %s %s %s %s files (the server answered %s for %s)", g, mem, r, v, l$status, d)); return(NULL) }
        data.table::data.table(url = paste0(d, l$f), file = file.path(g, mem, r, v, sub("[.]monthly[.]west[.]nc$", ".west.monthly.nc", l$f))) }))))[, fetch := TRUE][] },
    # in place = at the size files.csv recorded for it (a file put there by hand, unrecorded, is fetched again)
    have = function(ctx, items) recorded(ctx, "Loca2Folder", file.path(ctx$place, items$file)),
    finish = function(ctx, items) { for (i in seq_len(nrow(items))) { dest <- file.path(ctx$place, items$file[i]); dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
        file.rename(items$dest[i], dest) }
      ctx$place })

  # ---- SILVIS WUI: one geodatabase per state the region touches ---------------------------------------------------------
  H$WuiFolder <- list(column = "WuiFolder", name = "SILVIS WUI v4 (by state)", version = "v4, 1990-2020",
    plan = function(ctx) { st <- region_states(ctx)
      data.table::data.table(url = sprintf("https://geoserver.silvis.forest.wisc.edu/geodata/wui_change_2020_v4/zip/fgdb/%s_wui_block_1990_2020_change_v4_fgdb.zip", st),
                             file = sprintf("%s_wui_block_1990_2020_change_v4_fgdb.zip", st), fetch = TRUE) },
    finish = function(ctx, items) { for (i in seq_len(nrow(items))) utils::unzip(items$dest[i], exdir = ctx$place); ctx$place })

  # ---- RCMAP vegetation state 1985 (USGS, Ecological Potential ver. 2.0): fetched whole (ScienceBase serves no byte ranges) and
  # clipped. It covers the western US rangelands; a region outside it gets no file, and stage 5 takes grassland and shrubland
  # types from NLCD there. Since 2026-11-02 ScienceBase answers 404 for this item's files and its new download page wants a person
  # (a captcha, or a sign-in), so while the address stays gone the zip (or its tif) comes from <home>/supplied, put there by hand; the manifest says so
  # ---------------------------------------------------------------------------------------------------
  H$RcmapFile <- list(column = "RcmapFile", name = "RCMAP vegetation state 1985", version = "ver. 2.0, July 2025 (10.5066/P13OMU52)",
    plan = function(ctx) { b <- ctx$region$box   # the map's extent in EPSG:5070 (checked 2026-11-01): no download for a region east of it
      if (!is.null(ctx$region$poly) && (b[1] > 592484 || b[3] < -2875426 || b[2] > 3290176 || b[4] < 309856))
        stop("the region lies outside RCMAP's western US rangelands: no file is needed (stage 5 takes grassland and shrubland types from NLCD)", call. = FALSE)
      # national data first: the whole map already at the top of the home (unpacked) is clipped from, not unzipped again from supplied/
      own <- c(national_copy(ctx, RCMAP_TIF), file.path(ctx$home, "supplied", c("1985_vegetation_state.zip", RCMAP_TIF))); own <- own[!is.na(own) & file.exists(own)]
      if (length(own)) return(data.table::data.table(url = RCMAP_URL, file = basename(own[1]), fetch = FALSE, supplied = own[1],
        note = if (startsWith(own[1], file.path(ctx$home, "supplied"))) sprintf("Supplied by hand as %s: ScienceBase's download page asks for a captcha", basename(own[1]))
               else "Clipped from the whole map at the top of the home (national data first)"))
      if (url_gone(RCMAP_URL)) stop(sprintf("by hand: ScienceBase no longer serves this file to a script. Open %s in a browser, download 1985_vegetation_state.zip (883 MB; it may ask you to tick a captcha or sign in), put it in %s and run again",
                                            RCMAP_ITEM, file.path(ctx$home, "supplied")), call. = FALSE)
      data.table::data.table(url = RCMAP_URL, file = "1985_vegetation_state.zip", fetch = TRUE) },
    finish = function(ctx, items) { m <- RCMAP_TIF; dest <- file.path(ctx$place, m)
      own <- "supplied" %in% names(items); from <- if (own) items$supplied[1] else items$dest[1]
      x <- if (grepl("[.]tif$", from)) from else unzip_to(from, file.path(ctx$dl, "unzip"), m)
      if (own && any(abs(as.vector(terra::ext(terra::rast(x))) - RCMAP_EXT) > 1)) stop(sprintf("%s is not the RCMAP map: its extent is not RCMAP's", basename(x)), call. = FALSE)
      if (clipping(ctx)) { r <- terra::rast(x); b <- terra::project(terra::vect(sf::st_as_sfc(sf::st_bbox(setNames(ctx$region$box, c("xmin", "ymin", "xmax", "ymax")), crs = sf::st_crs(5070)))), terra::crs(r))
        e <- terra::intersect(terra::ext(b), terra::ext(r))
        if (is.null(e) || !isTRUE(terra::global(terra::crop(r, e) %in% 2:9, "sum", na.rm = TRUE)[[1]] > 0))
          stop("the region lies outside RCMAP's western US rangelands: no file is needed (stage 5 takes grassland and shrubland types from NLCD)", call. = FALSE)
        clip_raster(x, dest, ctx$region) } else { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE); if (x == from) file.copy(x, dest) else file.rename(x, dest) }
      if (x != from) unlink(x); dest })

  # ---- USFS forest ownership circa 2017, read remotely, with its attribute table ---------------------------------------
  H$ForestOwnerFile <- list(column = "ForestOwnerFile", name = "USFS forest ownership 2017", version = "circa 2017 (RDS-2020-0044)",
    plan = function(ctx) data.table::data.table(url = sprintf(RDS, "RDS-2020-0044", "RDS-2020-0044.zip"), file = "owner.zip", fetch = !clipping(ctx)),
    finish = function(ctx, items) { dest <- file.path(ctx$place, "forest_own1.tif")
      zip_raster(ctx, items, 1, "Data/forest_own1/forest_own1.tif", dest)
      zip_dbf(ctx, items, 1, "Data/forest_own1/forest_own1.tif.vat.dbf", paste0(dest, ".vat.dbf")); dest })

  # ---- the Stratum Sources presets' polygons (study areas, secondary and tertiary strata): national, at the top of the home ------
  # Stage 15 runs these before it works out the region (the region is the Study Area units' polygons). Files named as the presets
  # read them; each preset's DataSource (defaults/strata/presets.csv) names its dataset here.
  strata_shp <- function(column, name, version, url, file, member) list(column = column, name = name, national = TRUE, version = version,
    plan = function(ctx) data.table::data.table(url = url, file = file, fetch = TRUE),
    finish = function(ctx, items) shp_from_archive(ctx, items$dest[1], member, ctx$place))
  H$StatesFile <- strata_shp("StatesFile", "TIGER/Line states 2009", "TIGER/Line 2009 (tl_2009_us_state)",
                             "https://www2.census.gov/geo/tiger/TIGER2009/tl_2009_us_state.zip", "tl_2009_us_state.zip", "tl_2009_us_state.shp")
  H$CountiesFile <- strata_shp("CountiesFile", "TIGER/Line counties 2022", "TIGER/Line 2022 redistricting (tl_rd22_us_county)",
                               "https://www2.census.gov/geo/tiger/TIGER_RD18/LAYER/COUNTY/tl_rd22_us_county.zip", "tl_rd22_us_county.zip", "tl_rd22_us_county.shp")
  H$EcoregionsFile <- strata_shp("EcoregionsFile", "EPA Level IV ecoregions", "EPA Level IV (us_eco_l4_no_st, 2024-11)",
                                 "https://dmap-prod-oms-edc.s3.us-east-1.amazonaws.com/ORD/Ecoregions/us/us_eco_l4.zip", "us_eco_l4.zip", "us_eco_l4_no_st.shp")
  H$PyromesFile <- strata_shp("PyromesFile", "Pyromes", "RDS-2020-0020", sprintf(RDS, "RDS-2020-0020", "RDS-2020-0020.zip"), "pyromes.zip",
                              "Data/Pyromes_CONUS_20200206.shp")
  # WBD: the 2.8 GB national zip; its HU6 and HU8 layers go to one GeoPackage (layers WBDHU6, WBDHU8, as the presets name them)
  H$WatershedsFile <- list(column = "WatershedsFile", name = "WBD watersheds (HU6, HU8)", national = TRUE, version = "WBD national GDB (HU6, HU8)",
    note = "The national zip is replaced in place each month; the home keeps the snapshot it fetched",
    plan = function(ctx) data.table::data.table(url = "https://prd-tnm.s3.amazonaws.com/StagedProducts/Hydrography/WBD/National/GDB/WBD_National_GDB.zip",
                                                file = "WBD_National_GDB.zip", fetch = TRUE),
    finish = function(ctx, items) { gdb <- grep("[.]gdb/?$", unique(dirname(utils::unzip(items$dest[1], list = TRUE)$Name)), value = TRUE)[1]
      if (is.na(gdb)) stop("WBD_National_GDB.zip holds no .gdb", call. = FALSE)
      layers_to_gpkg(items$dest[1], gdb, c("WBDHU6", "WBDHU8"), list(c("huc6", "name"), c("huc8", "name")), file.path(ctx$place, "wbd_hu6_hu8.gpkg")) })
  # PAD-US 4.0, for two presets: the state geodatabases (ScienceBase "PAD-US 4.0 State Downloads"; the national files and the
  # flattened GAP analysis file are served only through ScienceBase's web page, 2026-11-02). Each state's combined Fee, Designation,
  # Easement, DOD, tribal and NGP layer goes into one GeoPackage, as two layers:
  #   gap_status    GAP_Sts, without the Proclamation boundaries (not land designations); polygons overlap, and the GAP Status preset
  #                 takes the most protected (Overlap = Min)
  #   federal_fee   Own_Name, the fee land owned by a federal agency or a tribe (Own_Type FED or TRIB): the Federal Lands preset, mapped
  #                 to its managers by federal-lands-crosswalk.csv (TRIB = BIA, the Indian lands of the National Atlas map it replaced)
  PADUS_LAYERS <- list(gap_status = "SELECT GAP_Sts FROM \"%s\" WHERE Category <> 'Proclamation'",
                       federal_fee = "SELECT Own_Name FROM \"%s\" WHERE Category = 'Fee' AND Own_Type IN ('FED', 'TRIB')")
  # one PAD-US dataset: the 49 CONUS state geodatabases, each state's combined layer into one GeoPackage `file`, one -sql query a layer
  padus_dataset <- function(column, name, version, layers, file) list(column = column, name = name, national = TRUE, version = version,
    plan = function(ctx) { st <- unname(CONUS_STATES)
      data.table::data.table(url = sprintf("https://www.sciencebase.gov/catalog/file/get/652d4f80d34e44db0e2ee45c?name=PADUS4_0_State_%s_GDB.zip", st),
                             file = sprintf("PADUS4_0_State_%s_GDB.zip", st), fetch = TRUE) },
    finish = function(ctx, items) { dest <- file.path(ctx$place, file); dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE); unlink(dest)
      for (i in seq_len(nrow(items))) { m <- utils::unzip(items$dest[i], list = TRUE)$Name
        gdb <- unique(sub("([.]gdb)/.*$", "\\1", m[grepl("[.]gdb/", m)]))[1]
        if (is.na(gdb)) stop(sprintf("%s holds no geodatabase", items$file[i]), call. = FALSE)
        src <- sprintf("/vsizip/%s/%s", normalizePath(items$dest[i], winslash = "/"), gdb)
        lay <- grep("^PADUS4_0Comb_", sf::st_layers(src)$name, value = TRUE)[1]
        if (is.na(lay)) stop(sprintf("%s has no PADUS4_0Comb_ layer", items$file[i]), call. = FALSE)
        # (ogr2ogr cannot -select while appending: each layer is an -sql query)
        for (k in names(layers)) sf::gdal_utils("vectortranslate", src, dest, quiet = TRUE,
          options = c(if (file.exists(dest)) "-update", if (i > 1) "-append", "-nln", k, "-sql", sprintf(layers[[k]], lay), "-nlt", "CONVERT_TO_LINEAR", "-nlt", "PROMOTE_TO_MULTI", "-t_srs", "EPSG:5070")) }
      ctx$log(sprintf("  PAD-US 4.0: %d states into %s (layers %s)", nrow(items), basename(dest), paste(names(layers), collapse = ", "))); dest })
  H$PadusFile <- padus_dataset("PadusFile", "PAD-US 4.0 (GAP status, federal and tribal fee land)", "PAD-US 4.0 state geodatabases (gap_status, federal_fee)",
                               PADUS_LAYERS, "padus4.gpkg")
  # PAD-US units by name, for study areas of one managed unit (user 2026-11-12: National Parks first, then refuges, DoD installations).
  # Its own file, so padus4.gpkg (which libraries have read: the home is write-once) stays as it is. A layer per manager:
  #   nps_units     Unit_Nm of the National Park Service's fee land (Mang_Name NPS, Category Fee: the land NPS owns, not its
  #                 Proclamation boundary; its wilderness Designation polygons overlap the fee land): the National Parks preset,
  #                 ids from nps-units-crosswalk.csv (tools/make_nps_units.R)
  # To-do 62, 2026-11-13 (user: "Build your four plus tribal lands and BLM, separate numbers"), one layer per preset; each keeps
  # Unit_Nm plus the fields its unit list (tools/make_unit_lists.R) chooses names by, and a name the list leaves out is not read:
  #   fws_units     FWS fee land (refuges, wetland management districts, waterfowl production areas, hatcheries): FWS Refuges
  #   dod_units     military installation boundaries (Mang_Name DOD, Des_Tp MIL: PAD-US keeps them as Proclamation boundaries;
  #                 DoD fee land and easements are not mapped by installation): DoD Installations
  #   usfs_units    Forest Service fee land (national forests and grasslands): National Forests
  #   wilderness    designated wilderness (Des_Tp WA), any manager; it overlaps the parks, forests and refuges: Wilderness
  #   blm_ncl       BLM designations of the National Conservation Lands (monuments, conservation areas, wilderness study areas...)
  # A new layer changes the file, so the dataset takes a new version and the Data Download adds it as a new edition
  PADUS_UNIT_LAYERS <- list(nps_units = "SELECT Unit_Nm FROM \"%s\" WHERE Mang_Name = 'NPS' AND Category = 'Fee'",
                            fws_units = "SELECT Unit_Nm, Des_Tp FROM \"%s\" WHERE Mang_Name = 'FWS' AND Category = 'Fee'",
                            dod_units = "SELECT Unit_Nm FROM \"%s\" WHERE Mang_Name = 'DOD' AND Des_Tp = 'MIL'",
                            usfs_units = "SELECT Unit_Nm, Des_Tp FROM \"%s\" WHERE Mang_Name = 'USFS' AND Category = 'Fee'",
                            wilderness = "SELECT Unit_Nm, Mang_Name FROM \"%s\" WHERE Des_Tp = 'WA' AND Category <> 'Proclamation'",
                            blm_ncl = "SELECT Unit_Nm, Des_Tp FROM \"%s\" WHERE Mang_Name = 'BLM' AND Category = 'Designation' AND Des_Tp <> 'WA'")
  H$PadusUnitsFile <- padus_dataset("PadusUnitsFile", "PAD-US 4.0 management units (NPS, FWS, DoD, USFS, wilderness, BLM)",
                                    sprintf("PAD-US 4.0 state geodatabases (%s)", paste(names(PADUS_UNIT_LAYERS), collapse = ", ")),
                                    PADUS_UNIT_LAYERS, "padus4-units.gpkg")
  # ---- tribal lands: Census TIGER/Line 2022 American Indian / Alaska Native / Native Hawaiian areas, the land of federally
  # recognized reservations and their off-reservation trust land (CLASSFP D2, D3, D5, D8) and state reservations (D4); not the
  # statistical areas (OTSAs, SDTSAs, Alaska Native village and Hawaiian areas), which are not tribal land holdings. One GeoPackage
  # layer tribal_lands with AIANNHCE as an integer (a reservation and its trust land share it: the Tribal Lands preset dissolves by it)
  TRIBAL_CLASSES <- c("D2", "D3", "D4", "D5", "D8")
  H$TribalLandsFile <- list(column = "TribalLandsFile", name = "Tribal lands (TIGER/Line 2022 AIANNH)", national = TRUE,
    version = "TIGER/Line 2022 (tl_2022_us_aiannh; reservations and trust land)",
    plan = function(ctx) data.table::data.table(url = "https://www2.census.gov/geo/tiger/TIGER2022/AIANNH/tl_2022_us_aiannh.zip", file = "tl_2022_us_aiannh.zip", fetch = TRUE),
    finish = function(ctx, items) { dest <- file.path(ctx$place, "tribal-lands.gpkg"); dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE); unlink(dest)
      src <- sprintf("/vsizip/%s/tl_2022_us_aiannh.shp", normalizePath(items$dest[1], winslash = "/"))
      sf::gdal_utils("vectortranslate", src, dest, quiet = TRUE, options = c("-nln", "tribal_lands", "-sql",
        sprintf("SELECT CAST(AIANNHCE AS integer) AS AIANNHCE, NAME, NAMELSAD, CLASSFP, COMPTYP FROM tl_2022_us_aiannh WHERE CLASSFP IN (%s)",
                paste0("'", TRIBAL_CLASSES, "'", collapse = ", ")), "-nlt", "PROMOTE_TO_MULTI", "-t_srs", "EPSG:5070"))
      ctx$log(sprintf("  Tribal lands: %s", basename(dest))); dest })

  # ==== clipped by the source (phase 4) for a region; for all of CONUS (Home layout National) the sources' national files =====

  # ---- Annual NLCD land cover (Collection 1.2) by WCS 1.0.0, one coverage a year, in tiles on the 30 m grid -----------------
  H$NlcdFolder <- list(column = "NlcdFolder", name = "Annual NLCD land cover", version = "Collection 1.2 (C1V2)", method = "wcs",
    note = "Clipped by MRLC's WCS; C1V2 for every year (the only collection published)",
    plan = function(ctx) {
      have <- as.integer(substr(regmatches(x <- rawToChar(curl::curl_fetch_memory(paste0(NLCD_WCS, "?service=WCS&version=1.0.0&request=DescribeCoverage&coverage=", NLCD_COV))$content),
        gregexpr("(?<=<gml:timePosition>)[0-9]{4}", x, perl = TRUE))[[1]], 1, 4))
      y <- years_of(ctx, sort(unique(have))); out <- sprintf("Annual_NLCD_LndCov_%d_CU_C1V2.tif", y)
      # all of CONUS: MRLC's national zip a year (1.4 GB each), on the national grid the 150 m blocks are anchored to
      if (whole_conus(ctx)) return(data.table::data.table(year = y, url = sprintf(NLCD_BUNDLE, y), file = sub("[.]tif$", ".zip", out), out = out, fetch = TRUE))
      data.table::data.table(year = y, url = NLCD_WCS, file = out, out = out, fetch = FALSE) },
    have = function(ctx, items) recorded(ctx, "NlcdFolder", file.path(ctx$place, items$out)),
    finish = function(ctx, items) {
      if (whole_conus(ctx)) { for (i in seq_len(nrow(items))) { d <- zip_tif(ctx, items$dest[i], file.path(ctx$place, items$out[i]))
          e <- as.vector(terra::ext(terra::rast(d)))
          if (any(abs(e - NLCD_NATIONAL_EXT) > 1)) stop(sprintf("NLCD %d: the national file's extent (%s) is not the national NLCD grid", items$year[i], paste(round(e), collapse = ", ")), call. = FALSE)
          unlink(items$dest[i]); ctx$log(sprintf("  NLCD %d (national)", items$year[i])) }
        return(ctx$place) }
      tl <- grid_tiles(ctx$region$box, c(-2415585, 3314805), 30, 4000)
      # under load the WCS now and then answers a full-size tile with no data (P26 2026-11-01: one tile each in 2001, 2003 and 2009).
      # NLCD's no-data cells are the same every year, so each tile's count of class cells must equal the most seen in any year;
      # a tile short of it is fetched again
      # (a tile the WCS answered with an error page instead of a GeoTIFF counts as short, and is fetched again: Dorchester 2026-12-01)
      classed <- function(p) tryCatch({ v <- terra::values(terra::rast(p), mat = FALSE); sum(!is.na(v) & v >= 11 & v <= 95) }, error = function(e) -1)
      ref <- rep(0, nrow(tl)); got <- matrix(NA_real_, nrow(items), nrow(tl)); zero_ok <- rep(FALSE, nrow(tl))   # zero_ok: blank after 4 tries (outside CONUS)
      # a year whose national file is in the home (the all-of-CONUS download, land-cover/nlcd-annual on the national grid) is clipped
      # from it, not fetched: the same grid and cells as the WCS tiles, with no network (user 2026-12-01)
      nat_of <- function(i) { f <- national_copy(ctx, items$out[i])
        if (is.na(f) || any(abs(as.vector(terra::ext(terra::rast(f))) - NLCD_NATIONAL_EXT) > 1)) return(NA_character_); f }
      from_national <- function(i, f) { dest <- file.path(ctx$place, items$out[i]); dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
        # (the national file labels its CRS as Albers on WGS84; the cells are the WCS's EPSG:5070 ones, checked cell for cell on Dorchester
        # 1999, 2010 and 2025, so the clip takes the WCS's label as a region download always has)
        r <- terra::crop(terra::rast(f), terra::ext(min(tl$xmin), max(tl$xmax), min(tl$ymin), max(tl$ymax)), snap = "near"); terra::crs(r) <- "EPSG:5070"
        terra::writeRaster(r, dest, overwrite = TRUE, datatype = "INT1U", gdal = c("COMPRESS=DEFLATE", "TILED=YES", "BIGTIFF=IF_SAFER"))
        ctx$log(sprintf("  NLCD %d (clipped from the national copy in the home)", items$year[i])) }
      one_year <- function(i) { y <- items$year[i]
        nat <- nat_of(i); if (!is.na(nat)) return(from_national(i, nat))
        u <- sprintf("%s?service=WCS&version=1.0.0&request=GetCoverage&coverage=%s&crs=EPSG:5070&bbox=%.0f,%.0f,%.0f,%.0f&width=%d&height=%d&time=%d-01-01T00:00:00.000Z&format=GeoTIFF",
                     NLCD_WCS, NLCD_COV, tl$xmin, tl$ymin, tl$xmax, tl$ymax, tl$nx, tl$ny, y)
        parts <- file.path(ctx$dl, y, sprintf("tile%02d.tif", seq_len(nrow(tl))))
        fetch_files(u, parts, 1, ctx$log, sizes = rep(NA_real_, length(u)))   # one tile at a time: the WCS answers 404 under parallel load (2026-11-01)
        n <- vapply(parts, classed, 0)
        for (try in 1:4) { bad <- which(n < ref | (n == 0 & !zero_ok)); if (!length(bad)) break
          ctx$log(sprintf("  NLCD %d: tile %s came back with %s class cells (expected %s); fetching again", y, paste(bad, collapse = ", "),
                          paste(n[bad], collapse = ", "), paste(ref[bad], collapse = ", ")))
          Sys.sleep(10 * try); file.remove(parts[bad]); fetch_files(u[bad], parts[bad], 1, ctx$log, sizes = rep(NA_real_, length(bad)))
          n[bad] <- vapply(parts[bad], classed, 0) }
        if (any(n < ref)) stop(sprintf("NLCD %d: tile %s still short of class cells after 4 tries", y, paste(which(n < ref), collapse = ", ")), call. = FALSE)
        ref <<- pmax(ref, n); got[i, ] <<- n; zero_ok <<- zero_ok | n == 0
        mosaic_to(parts, file.path(ctx$place, items$out[i]), "INT1U", c(min(tl$xmin), min(tl$ymin), max(tl$xmax), max(tl$ymax)), tiles = tl); unlink(dirname(parts[1]), recursive = TRUE)
        ctx$log(sprintf("  NLCD %d (%d tiles)", y, nrow(tl))) }
      for (i in seq_len(nrow(items))) one_year(i)
      # a year fetched before a later year raised a tile's count is fetched again
      for (i in which(apply(got, 1, function(n) any(n < ref)))) { ctx$log(sprintf("  NLCD %d: a tile has fewer class cells than in later years; fetching it again", items$year[i])); one_year(i) }
      ctx$place })

  # ---- LANDFIRE layers by LANDFIRE Product Service jobs (the job clips; output on LANDFIRE's own grid) -----------------
  # (all of CONUS: LANDFIRE's full-extent zip of the layer, `zip` under landfire.gov/data-downloads)
  lf_single <- function(column, name, layer, version, out, zip) list(column = column, name = name, version = version, method = "lfps",
    plan = function(ctx) { if (whole_conus(ctx)) return(data.table::data.table(url = sprintf("%s/%s", LF_DL, zip), file = basename(zip), fetch = TRUE))
      lfps_email(ctx); data.table::data.table(url = LFPS, file = out, layer = layer, fetch = FALSE) },
    finish = function(ctx, items) { dest <- file.path(ctx$place, out)
      if (whole_conus(ctx)) { zip_tif(ctx, items$dest[1], dest); unlink(items$dest[1]); return(dest) }
      b <- lfps_job(ctx, items$layer); write_band(b, 1, dest); dest })
  H$Evt2016File <- lf_single("Evt2016File", "LANDFIRE EVT 2016", "LF2016_EVT", "LF 2.0.0 (LF2016_EVT)", "LC16_EVT_200.tif", "CONUS_LF2016/LF2016_EVT_CONUS.zip")
  H$FriFile <- lf_single("FriFile", "LANDFIRE mean fire return interval", "LF2016_FRI", "LF 2016 (LF2016_FRI)", "LC16_FRI_200.tif", "CONUS_LF2016/LF2016_FRI_CONUS.zip")
  H$BpsFile <- lf_single("BpsFile", "LANDFIRE Biophysical Settings 2020", "LF2020_BPS", "LF 2020 (LF2020_BPS)", "LC20_BPS_220.tif", "CONUS_LF2020/LF2020_BPS_CONUS.zip")
  H$ElevationFile <- lf_single("ElevationFile", "LANDFIRE elevation", "LF2020_Elev", "LF 2020 (LF2020_Elev)", "LC20_Elev_220.tif", "CONUS_Topo_LF2020/LF2020_Elev_CONUS.zip")
  H$RoadsFile <- lf_single("RoadsFile", "LANDFIRE roads", "LF2023_Roads", "LF 2023 (LF2023_Roads)", "LF2023_Roads_CONUS.tif", "CONUS_LF2023/LF2023_Roads_CONUS.zip")

  # disturbance: one layer a year (LF2001_Dist99 ... LF2025_Dist25), all the missing years in one job; each year laid out as the
  # stages read it (US_DIST<year>/<name>/Tif and CSV_Data), with the attribute table shipped in defaults/landfire/disturbance
  H$LandfireDisturbanceFolder <- list(column = "LandfireDisturbanceFolder", name = "LANDFIRE annual disturbance", version = "LF2001_Dist99 to LF2025_Dist25", method = "lfps",
    note = "Attribute tables from the package (defaults/landfire/disturbance); the 2023 and 2025 tables are the provisional editions', whose codes match the final rasters (2025's final table is the same text, checked 2026-11-01; LANDFIRE publishes no final 2023 table)",
    plan = function(ctx) { if (!whole_conus(ctx)) lfps_email(ctx)
      p <- jsonlite::fromJSON(paste0(LFPS, "/products"))$products; l <- grep("^LF[0-9]{4}_Dist[0-9]{2}$", p$layerName, value = TRUE)
      yy <- as.integer(sub(".*_Dist", "", l)); yr <- ifelse(yy > 80, 1900L + yy, 2000L + yy)
      x <- data.table::data.table(year = yr, layer = l)[year %in% years_of(ctx, yr)][order(year)]
      x[, out := sprintf("US_DIST%d/LF%d_Dist/Tif/LF%d_Dist.tif", year, year, year)]
      # all of CONUS: LANDFIRE's national zip a year, named as the LFPS layer (LF2001_Dist99_CONUS.zip ... LF2025_Dist25_CONUS.zip)
      if (whole_conus(ctx)) x[, `:=`(url = sprintf("%s/CONUS_Disturbance/%s_CONUS.zip", LF_DL, layer), file = paste0(layer, "_CONUS.zip"), fetch = TRUE)][]
      else x[, `:=`(url = LFPS, file = out, fetch = FALSE)][] },
    have = function(ctx, items) recorded(ctx, "LandfireDisturbanceFolder", file.path(ctx$place, items$out)),
    # (LFPS takes at most 15 layers a job: the years go in jobs of up to 15, each job's zip unpacked into its own folder)
    finish = function(ctx, items) {
      dist_csv <- function(y) { csv <- pkg_file("defaults", "landfire", "disturbance", sprintf("US_DIST%d.csv", y)); cd <- file.path(ctx$place, sprintf("US_DIST%d/LF%d_Dist/CSV_Data", y, y))
        dir.create(cd, recursive = TRUE, showWarnings = FALSE); file.copy(csv, file.path(cd, sprintf("LF%d_Dist.csv", y)), overwrite = TRUE) }
      if (whole_conus(ctx)) { for (i in seq_len(nrow(items))) { zip_tif(ctx, items$dest[i], file.path(ctx$place, items$out[i])); dist_csv(items$year[i]); unlink(items$dest[i])
          ctx$log(sprintf("  LANDFIRE disturbance %d (national)", items$year[i])) }
        return(ctx$place) }
      for (ch in split(seq_len(nrow(items)), ceiling(seq_len(nrow(items)) / 15))) { b <- lfps_job(ctx, items$layer[ch])
        for (k in seq_along(ch)) { i <- ch[k]; y <- items$year[i]; write_band(b, k, file.path(ctx$place, items$out[i])); dist_csv(y) }
        rm(b); gc(); unlink(file.path(ctx$dl, c("lfps.zip", "lfps")), recursive = TRUE) }
      ctx$place })

  # ---- NIFC Interagency Fire Perimeter History by ArcGIS REST, paged (2,000 features a page), to a GeoPackage -----------
  # from the six decade services: the All Years View holds only 342 perimeters from 2020 on (2026-11-01; the 2020s service has
  # 18,484), so it no longer matches the shapefile the build machine downloaded
  H$FirePerimeterHistoryFile <- list(column = "FirePerimeterHistoryFile", name = "Interagency fire perimeter history", version = "InterAgencyFirePerimeterHistory decade services (1979 and prior to 2020s)", method = "rest",
    plan = function(ctx) data.table::data.table(url = NIFC[1], file = "InterAgencyFirePerimeterHistory.gpkg", fetch = FALSE),
    finish = function(ctx, items) {
      geo <- if (is.null(ctx$region$poly)) "" else { b <- region_box_ll(ctx$region)
        sprintf("&geometry=%f,%f,%f,%f&geometryType=esriGeometryEnvelope&inSR=4326&spatialRel=esriSpatialRelIntersects", b[1], b[2], b[3], b[4]) }
      parts <- lapply(NIFC, function(s) {
        q <- function(extra) curl::curl_fetch_memory(sprintf("%s/query?where=1%%3D1%s%s", s, geo, extra))
        n <- jsonlite::fromJSON(rawToChar(q("&returnCountOnly=true&f=json")$content))$count
        if (!n) return(NULL)
        pages <- lapply(seq(0, n - 1, by = 2000), function(o) { for (k in 1:4) { r <- tryCatch(q(sprintf("&outFields=*&orderByFields=OBJECTID&resultOffset=%d&resultRecordCount=2000&outSR=4326&f=geojson", o)), error = function(e) NULL)
            if (!is.null(r) && r$status_code == 200) return(sf::read_sf(rawToChar(r$content), quiet = TRUE)); Sys.sleep(5 * k) }
          stop(sprintf("fire perimeters: %s page at %d failed", basename(dirname(dirname(s))), o), call. = FALSE) })
        x <- do.call(rbind, pages)
        if (nrow(x) != n) stop(sprintf("fire perimeters: %d of %d features came from %s", nrow(x), n, basename(dirname(dirname(s)))), call. = FALSE)
        ctx$log(sprintf("  %s: %d perimeters", sub("_Read_Only$", "", basename(dirname(dirname(s)))), n)); x })
      parts <- Filter(Negate(is.null), parts); keep <- Reduce(intersect, lapply(parts, names))
      x <- sf::st_transform(do.call(rbind, lapply(parts, function(p) p[, keep])), 5070)
      dest <- file.path(ctx$place, items$file[1]); dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE); if (file.exists(dest)) file.remove(dest)
      sf::write_sf(x, dest, layer = "perimeters"); dest })

  # ---- NOAA C-CAP 2001 (cloud-optimized GeoTIFF): the region read where it sits, or the whole file fetched for CONUS ------
  H$CcapFile <- list(column = "CcapFile", name = "C-CAP land cover 2001", version = "C-CAP Regional 2001", method = "cog",
    plan = function(ctx) data.table::data.table(url = CCAP, file = "conus_2001_ccap_landcover.tif", fetch = !clipping(ctx)),
    finish = function(ctx, items) { dest <- file.path(ctx$place, items$file[1])
      clip_raster(if (clipping(ctx)) paste0("/vsicurl/", CCAP) else items$dest[1], dest, if (clipping(ctx)) ctx$region else list(poly = NULL)) })

  # ---- USGS DSWE annual open water (to-do 2: change among water, wetland and barren; src/water-change.R) --------------------------
  # Collection 2 DSWE Proportions, CONUS Annual Proportions (doi 10.5066/P16Q2FUD, CC0): one 5-band cloud-optimized GeoTIFF per Landsat
  # ARD tile and year on the annual NLCD's 30 m grid. Only band 2 is kept (open water: the share of the year's clear looks that read
  # open water, 0-100; 255 no clear look). The WaterMAP catalog lists the tiles of a box with their place in USGS's public bucket
  # (ScienceBase does not serve the files to a script). A region is read where the tiles sit; all of CONUS mosaics every tile into
  # one national file a year. A tile with no file in a year is left as no data and logged
  H$DsweFolder <- list(column = "DsweFolder", name = "USGS DSWE annual open water", version = "Collection 2 Annual Proportions v2.0", method = "cog", clips = TRUE,
    note = "Open water only (band 2 of 5), one file a year: the region read where the tiles sit, or (all of CONUS) every tile into one national file",
    plan = function(ctx) { y <- years_of(ctx, DSWE_YEARS_SOURCE)
      if (!length(y)) stop(sprintf("DSWE annual open water has the years %d-%d: ask for years that include them", min(DSWE_YEARS_SOURCE), max(DSWE_YEARS_SOURCE)), call. = FALSE)
      data.table::data.table(year = y, url = DSWE_STAC, file = sprintf(DSWE_FILE, y), out = sprintf(DSWE_FILE, y), fetch = FALSE) },
    have = function(ctx, items) recorded(ctx, "DsweFolder", file.path(ctx$place, items$out)),
    finish = function(ctx, items) { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE); gdal_remote()
      tiles <- dswe_tiles(if (whole_conus(ctx)) NULL else region_box_ll(ctx$region)); ctx$log(sprintf("  DSWE: %d tiles", length(tiles)))
      # each year is written under a part name and renamed when whole, as for tree canopy cover: a read that breaks off leaves a partial file
      for (i in seq_len(nrow(items))) { dest <- file.path(ctx$place, items$out[i]); part <- paste0(dest, ".part.tif")
        for (k in 1:4) { miss <- tryCatch(dswe_open_water(tiles, items$year[i], part, ctx$region),
            error = function(e) { ctx$log(sprintf("  DSWE open water %d: %s (try %d)", items$year[i], conditionMessage(e), k)); NULL })
          gc(); if (!is.null(miss)) break; unlink(part); Sys.sleep(10 * k) }
        if (is.null(miss)) stop(sprintf("DSWE open water %d could not be read", items$year[i]), call. = FALSE)
        if (file.exists(dest)) file.remove(dest); file.rename(part, dest)
        ctx$log(sprintf("  DSWE open water %d%s", items$year[i], if (miss) sprintf(" (%d of %d tiles have no file this year)", miss, length(tiles)) else "")) }
      ctx$place })

  # ---- NOAA Sea Level Rise Viewer marsh migration maps (to-do 2: sea-level rise in projections; src/sea-level.R, stage 11) --------
  # NOAA Office for Coastal Management (public domain): per coastal state of the lower 48, a cloud-optimized GeoTIFF per half foot of rise
  # above MHHW, 0-10 ft (21 maps), the class each 10 m pixel takes (C-CAP Regional based; developed land fixed). The region is read where
  # it sits from every state whose map reaches it (defaults/sea-level/noaa-marsh-migration-states.csv); a region no map reaches (inland,
  # the Great Lakes, Florida for now) is recorded with a note file and no maps, so a Data Download of every dataset does not fail on it.
  # For a region only: all of CONUS would be 23 states x 21 maps, mostly empty
  H$SeaLevelMarshFolder <- list(column = "SeaLevelMarshFolder", name = "NOAA SLR Viewer marsh migration", version = "Regional (C-CAP 30 m based, 10 m), 0-10 ft by 0.5 ft", method = "cog", clips = TRUE,
    note = "The class each 10 m pixel takes at each half foot of sea-level rise above MHHW, 0-10 ft, per coastal state: the region read where it sits",
    plan = function(ctx) {
      if (whole_conus(ctx)) stop("NOAA's marsh migration maps are read for a region only (21 maps per coastal state): run the Data Download with a Study Area (Home layout By region)", call. = FALSE)
      st <- slr_states_for(ctx$region$box)
      if (!length(st)) return(data.table::data.table(state = NA_character_, step = NA_real_, url = NA_character_, file = SLR_NONE_FILE, out = SLR_NONE_FILE, fetch = FALSE))
      it <- data.table::CJ(state = st, step = seq(0, 10, 0.5))
      it[, `:=`(url = sprintf(SLR_MARSH_COG, state, state, round(step * 10)), file = sprintf(SLR_MARSH_FILE, state, round(step * 10)), fetch = FALSE)][, out := file][] },
    have = function(ctx, items) recorded(ctx, "SeaLevelMarshFolder", file.path(ctx$place, items$out)),
    finish = function(ctx, items) { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE); gdal_remote()
      if (is.na(items$state[1])) { writeLines("No NOAA marsh migration map reaches this region (inland, the Great Lakes, or Florida, whose maps are not yet read): sea-level rise has nothing to change here.",
                                              file.path(ctx$place, SLR_NONE_FILE)); ctx$log("  NOAA marsh migration: no state's map reaches the region (noted, nothing fetched)"); return(ctx$place) }
      for (i in seq_len(nrow(items))) { dest <- file.path(ctx$place, items$out[i]); part <- paste0(dest, ".part.tif")
        for (k in 1:4) { ok <- tryCatch({ clip_raster(paste0("/vsicurl/", items$url[i]), part, ctx$region); TRUE },
            error = function(e) { ctx$log(sprintf("  NOAA marsh migration %s %.1f ft: %s (try %d)", items$state[i], items$step[i], conditionMessage(e), k)); FALSE }); if (ok) break; unlink(part); Sys.sleep(10 * k) }
        if (!ok) stop(sprintf("NOAA marsh migration %s %.1f ft could not be read", items$state[i], items$step[i]), call. = FALSE)
        if (file.exists(dest)) file.remove(dest); file.rename(part, dest) }
      ctx$log(sprintf("  NOAA marsh migration: %s, %d maps each (0-10 ft)", paste(unique(items$state), collapse = ", "), uniqueN(items$step)))
      ctx$place })

  # ---- RAP partitioned NPP v3 (Robinson et al. 2019; CC0): one 4-band 30 m cloud-optimized GeoTIFF a year from 1986 (annual
  # herbaceous, perennial herbaceous, shrub, tree; value / 1000 = Mg C/ha/yr; 65535 no data), each read for the region where it
  # sits. About 75 GB a year for CONUS, so not fetched whole. Grows like NLCD: a rerun asking for more years fetches only those.
  # Stage 8 reads 2014-2023 (Grass and Shrub Productivity); all years kept for a climate response fitted to RAP (to-do 39 step 7)
  H$RapNppFolder <- list(column = "RapNppFolder", name = "RAP vegetation NPP v3", version = "RAP vegetation NPP v3", method = "cog", clips = TRUE,
    note = "Read for the region only from the University of Montana's cloud-optimized GeoTIFFs (bands: annual herbaceous, perennial herbaceous, shrub, tree NPP; value / 1000 = Mg C/ha/yr; 65535 no data)",
    plan = function(ctx) {
      if (whole_conus(ctx)) stop("RAP NPP is about 75 GB a year for all of CONUS and is read for a region only: run the Data Download with a Study Area (Home layout By region)", call. = FALSE)
      last <- as.integer(format(Sys.Date(), "%Y")); cand <- years_of(ctx, 1986:last)
      y <- cand[!vapply(sprintf(RAP_NPP, cand), url_gone, TRUE)]
      if (!length(y)) stop("RAP lists no NPP years for these years", call. = FALSE)
      data.table::data.table(year = y, url = sprintf(RAP_NPP, y), file = sprintf("rap-npp-v3-%d.tif", y), fetch = FALSE) },
    have = function(ctx, items) recorded(ctx, "RapNppFolder", file.path(ctx$place, items$file)),
    finish = function(ctx, items) { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE)
      for (i in seq_len(nrow(items))) { for (k in 1:4) { ok <- tryCatch({ clip_raster(paste0("/vsicurl/", items$url[i]), file.path(ctx$place, items$file[i]), ctx$region); TRUE },
            error = function(e) { ctx$log(sprintf("  RAP NPP %d: %s (try %d)", items$year[i], conditionMessage(e), k)); FALSE }); if (ok) break; Sys.sleep(10 * k) }
        if (!ok) stop(sprintf("RAP NPP %d could not be read", items$year[i]), call. = FALSE)
        ctx$log(sprintf("  RAP NPP %d", items$year[i])) }
      ctx$place })

  # ---- USFS Science Tree Canopy Cover v2025-6: one CONUS 30 m GeoTIFF a year (percent canopy cover 0-100; larger values no data),
  # each in a zip of about 2 GB whose members are stored, so the region is read where it sits. For Forest Cover = tree canopy
  # (the Forest Cover page: stage 5 reads the start year, stage 6 every year, stage 8 the start year and 2016; src/forest-cover.R)
  # All of CONUS (no Study Area; user 2026-11-23, for the drought and insect mortality line fitted by ecodivision): each year's
  # zip is fetched whole (about 6 GB a year, 230 GB for 1985-2023) and its GeoTIFF unpacked to the top of the home under the name
  # a region's file has. A zip already saved by hand in <home>/supplied/ (the source's own file name) is read from there and left
  # where it is, not fetched again. The stages crop the file to their window, so a national copy serves any region
  H$TreeCanopyFolder <- list(column = "TreeCanopyFolder", name = "USFS Science Tree Canopy Cover", version = "v2025-6", method = "zip-window", clips = TRUE,
    note = "From the USFS raster gateway's yearly zips (percent tree canopy cover, 30 m; values over 100 are no data): the region read where it sits, or (all of CONUS) the whole files",
    plan = function(ctx) {
      y <- years_of(ctx, TCC_YEARS_SOURCE); if (!length(y)) stop(sprintf("Tree canopy cover has the years %d-%d: ask for years that include them", min(TCC_YEARS_SOURCE), max(TCC_YEARS_SOURCE)), call. = FALSE)
      it <- data.table::data.table(year = y, url = sprintf(TCC_ZIP, y), member = sprintf(TCC_MEMBER, y, y), out = sprintf("science_tcc_conus_%d.tif", y))
      if (!whole_conus(ctx)) return(it[, `:=`(file = out, fetch = FALSE)][])
      own <- file.path(ctx$home, "supplied", basename(it$url)); own <- ifelse(file.exists(own), normalizePath(own, winslash = "/", mustWork = FALSE), NA_character_)
      it[, `:=`(file = basename(url), supplied = own, fetch = is.na(own))][] },
    have = function(ctx, items) recorded(ctx, "TreeCanopyFolder", file.path(ctx$place, items$out)),
    finish = function(ctx, items) { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE)
      if (whole_conus(ctx)) {
        for (i in seq_len(nrow(items))) { own <- !is.na(items$supplied[i]); zip <- if (own) items$supplied[i] else items$dest[i]
          if (!items$member[i] %in% utils::unzip(zip, list = TRUE)$Name) stop(sprintf("%s does not hold %s", basename(zip), items$member[i]), call. = FALSE)
          zip_tif(ctx, zip, file.path(ctx$place, items$out[i])); if (!own) unlink(zip)   # a zip saved by hand stays where it is
          ctx$log(sprintf("  Tree canopy cover %d (national%s)", items$year[i], if (own) ", from supplied/" else "")) }
        return(ctx$place) }
      gdal_remote()
      # each year is written under a part name and renamed when whole: a read that breaks off (the gateway now and then returns an
      # empty range; P26 1985, 2026-11-18) leaves a partial file that terra still holds, so it is released and removed before the next try
      for (i in seq_len(nrow(items))) { dest <- file.path(ctx$place, items$file[i]); part <- paste0(dest, ".part.tif")
        # national data first: a year already in the top of the home is clipped from it, not read from the gateway's zip
        nat <- national_copy(ctx, items$out[i])
        if (!is.na(nat)) { clip_raster(nat, part, ctx$region); if (file.exists(dest)) file.remove(dest); file.rename(part, dest)
          ctx$log(sprintf("  Tree canopy cover %d (clipped from the national copy in the home)", items$year[i])); next }
        for (k in 1:4) { ok <- tryCatch({ clip_raster(remote_member(items$url[i], items$member[i]), part, ctx$region); TRUE },
            error = function(e) { ctx$log(sprintf("  Tree canopy cover %d: %s (try %d)", items$year[i], conditionMessage(e), k)); FALSE })
          gc(); if (ok) break; unlink(part); Sys.sleep(10 * k) }
        if (!ok) stop(sprintf("Tree canopy cover %d could not be read", items$year[i]), call. = FALSE)
        if (file.exists(dest)) file.remove(dest); file.rename(part, dest)
        ctx$log(sprintf("  Tree canopy cover %d", items$year[i])) }
      ctx$place })

  # ---- USDA NASS Cropland Data Layer: one national 30 m GeoTIFF a year (in a 1.6-2.0 GB zip), kept whole at the top of the home
  # (user 2026-11-07: 2014-2023 nationally, 2026-11-08: to 2025; read remotely a zip this size does not answer, and CropScape's clip service did not).
  # Stage 8 crops its window (Build Options: Cropland Productivity); only CDL_YEARS are fetched
  H$CdlFolder <- list(column = "CdlFolder", name = "USDA NASS Cropland Data Layer", national = TRUE, version = "CDL 30 m national releases",
    note = "National 30 m crop type a year (EPSG:5070; 0 background); the years 2014-2025 that stage 8 reads (2025: NASS's 30 m version of its 10 m layer)",
    plan = function(ctx) { y <- intersect(years_of(ctx, 2008:2025), CDL_YEARS)
      if (!length(y)) stop(sprintf("the Cropland Data Layer years stage 8 reads are %d-%d: ask for years that include them", min(CDL_YEARS), max(CDL_YEARS)), call. = FALSE)
      data.table::data.table(year = y, url = sprintf(CDL_ZIP, y), file = sprintf("%d_30m_cdls.zip", y), out = sprintf("%d_30m_cdls.tif", y), fetch = TRUE) },
    have = function(ctx, items) recorded(ctx, "CdlFolder", file.path(ctx$place, items$out)),
    # unzipped by hand into land-cover/cdl (2026-11-13): a year whose tif is the national 30 m layer is taken as it is
    by_hand = function(ctx, items) vapply(file.path(ctx$place, items$out), function(f) {
      if (!file.exists(f)) return(FALSE)
      r <- tryCatch(terra::rast(f), error = function(e) NULL)
      ok <- !is.null(r) && all(abs(terra::res(r) - 30) < 1e-6) && terra::ncol(r) > 1e5 && terra::nrow(r) > 5e4 && !terra::is.lonlat(r)
      if (!ok) ctx$log(sprintf("  %s is in place but is not the national 30 m CDL (%s): fetched again", basename(f),
                               if (is.null(r)) "not readable" else sprintf("%d x %d cells of %g", terra::ncol(r), terra::nrow(r), terra::res(r)[1])))
      ok }, TRUE, USE.NAMES = FALSE),
    finish = function(ctx, items) { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE)
      for (i in seq_len(nrow(items))) { zip_tif(ctx, items$dest[i], file.path(ctx$place, items$out[i])); unlink(items$dest[i]); ctx$log(sprintf("  CDL %d (national)", items$year[i])) }
      ctx$place })

  # ---- USGS tidal marsh NPP (Woltz et al. 2023, ScienceBase): one 163 MB zip holding a zip per map (all, estuarine, palustrine
  # marsh); the estuarine and palustrine GeoTIFFs are unpacked and kept whole at the top of the home (they are national 30 m maps,
  # mostly empty; stage 8 crops them) -------------------------------------------------------------------------------------------
  H$TidalMarshNppFolder <- list(column = "TidalMarshNppFolder", name = "USGS tidal marsh NPP", national = TRUE, version = "2024 release (10.5066/P9I1PCLS), 2015 map",
    note = "Total NPP (gC/m2/yr) of estuarine and palustrine emergent tidal marsh, 30 m CONUS, for Build Options: Tidal Marsh Productivity (stage 8)",
    plan = function(ctx) data.table::data.table(url = "https://www.sciencebase.gov/catalog/file/get/6419e82ed34eb496d1d29caf?name=NPP_CONUSTidalMarshes.zip",
                                                file = "NPP_CONUSTidalMarshes.zip", fetch = TRUE),
    have = function(ctx, items) recorded(ctx, "TidalMarshNppFolder", file.path(ctx$place, sprintf("NPP_CONUSTidal%s_gCm2.tif", c("EEM", "PEM")))),
    finish = function(ctx, items) { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE); ex <- file.path(ctx$dl, "tidal")
      for (k in c("EEM", "PEM")) { inner <- unzip_to(items$dest[1], ex, sprintf("NPP_CONUSTidal%s_gCm2.tif.zip", k))
        zip_tif(ctx, inner, file.path(ctx$place, sprintf("NPP_CONUSTidal%s_gCm2.tif", k))); unlink(inner) }
      unlink(ex, recursive = TRUE); unlink(items$dest[1]); ctx$place })

  # ---- gNATSGO (Planetary Computer): soil organic carbon and crop productivity, the region's 10 m tiles cropped; for all of
  # CONUS every tile (357, about 10 GB a layer) fetched and written as one 10 m GeoTIFF ---------------------------------------
  gnatsgo <- function(column, name, asset, out, note) list(column = column, name = name, version = "gNATSGO July 2020 (gnatsgo-rasters)", method = "stac", note = note,
    plan = function(ctx) { if (whole_conus(ctx)) return(gnatsgo_tiles(asset)); data.table::data.table(url = PC_STAC, file = out, fetch = FALSE) },
    finish = function(ctx, items) { dest <- file.path(ctx$place, out); if (whole_conus(ctx)) gnatsgo_national(ctx, items, dest) else gnatsgo_region(ctx, asset, dest); dest })
  H$SoilCarbonFile <- gnatsgo("SoilCarbonFile", "gNATSGO soil organic carbon", "soc0_999", "gnatsgo_soc0_999.tif", "gNATSGO soc0_999 (gSSURGO with its gaps filled), not the gSSURGO file of the build machine")
  H$NccpiFile <- gnatsgo("NccpiFile", "gNATSGO crop productivity (NCCPI)", "nccpi3all", "gnatsgo_nccpi3all.tif", "nccpi3all at 10 m; stage 10 reads it onto its 30 m grid")
  # ---- gNATSGO Histosol share (to-do 53: peat fire and drained organic soils): each 10 m map unit's percent of Histosol
  # components (component table: taxorder, comppct_r), from the map unit key raster (mukey) over the region and the national
  # component table (46 MB parquet). Region only: a national 10 m map unit raster is not needed by any stage.
  H$HistosolFile <- list(column = "HistosolFile", name = "gNATSGO Histosol share", version = "gNATSGO July 2020 (gnatsgo-rasters mukey, gnatsgo-tables component)", method = "stac",
    note = "percent of each 10 m map unit in Histosol components (organic soils), for peat fire and drained organic soils (stages 3, 5, 8)",
    plan = function(ctx) { if (whole_conus(ctx)) stop("the Histosol share is fetched for a region only", call. = FALSE)
      data.table::data.table(url = PC_STAC, file = "gnatsgo_histosol_pct.tif", fetch = FALSE) },
    finish = function(ctx, items) { dest <- file.path(ctx$place, "gnatsgo_histosol_pct.tif"); dir.create(ctx$dl, recursive = TRUE, showWarnings = FALSE)
      mk <- file.path(ctx$dl, "mukey.tif"); gnatsgo_region(ctx, "mukey", mk)
      pq <- file.path(ctx$dl, "component.parquet")
      utils::download.file(sprintf("https://soils.blob.core.windows.net/gnatsgo/july2020/parquet/component.parquet/part.0.parquet?%s", pc_token()), pq, mode = "wb", quiet = TRUE)
      co <- data.table::as.data.table(arrow::read_parquet(pq, col_select = c("mukey", "comppct_r", "taxorder")))
      h <- co[, .(pct = sum(comppct_r[taxorder %in% "Histosols"], na.rm = TRUE)), by = mukey]
      r <- terra::rast(mk); u <- terra::unique(r)[[1]]; u <- u[!is.na(u)]
      v <- h$pct[match(as.character(u), as.character(h$mukey))]; v[is.na(v)] <- 0
      dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
      terra::classify(r, cbind(u, pmin(100, v)), others = NA, filename = dest, datatype = "INT1U", overwrite = TRUE, gdal = "COMPRESS=DEFLATE")
      ctx$log(sprintf("  Histosols: %d map units, %d with Histosol components", length(u), sum(v > 0))); unlink(c(mk, pq)); dest })

  # ==== behind a login (phase 5) ==========================================================================================

  # ---- NASA CMS forest age 1990 (ORNL DAAC 1829): the FIA-region tiles touching the region (boxes from NASA's CMR), fetched
  # with an Earthdata token, checked against the DAAC's public sha256 files, clipped and mosaicked into one raster -------------
  H$StandAgeFile <- list(column = "StandAgeFile", name = "NASA CMS forest age 1990", version = "ORNL DAAC 1829 (10.3334/ORNLDAAC/1829)", method = "login",
    plan = function(ctx) {
      g <- jsonlite::fromJSON(sprintf("https://cmr.earthdata.nasa.gov/search/granules.json?collection_concept_id=%s&page_size=200&readable_granule_name=*_age_1990.tif&options%%5Breadable_granule_name%%5D%%5Bpattern%%5D=true", CMS_AGE), simplifyVector = FALSE)$feed$entry
      t <- data.table::rbindlist(lapply(g, function(e) { b <- as.numeric(strsplit(e$boxes[[1]], " ")[[1]])   # south west north east
        u <- Filter(function(l) grepl("/protected/.*_age_1990[.]tif$", l$href), e$links)
        if (!length(u)) NULL else data.table::data.table(src = u[[1]]$href, s = b[1], w = b[2], n = b[3], e = b[4]) }))
      if (!nrow(t)) stop("NASA CMR lists no 1990 forest age tiles", call. = FALSE)
      if (!is.null(ctx$region$poly)) { ll <- region_box_ll(ctx$region); t <- t[w < ll[3] & e > ll[1] & s < ll[4] & n > ll[2]] }
      tok <- edl_token(ctx)
      t[, `:=`(url = vapply(src, edl_signed, "", token = tok), file = basename(src), fetch = TRUE)][] },
    finish = function(ctx, items) {
      for (i in seq_len(nrow(items))) { h <- tryCatch(strsplit(rawToChar(curl::curl_fetch_memory(sub("/protected/", "/public/", paste0(items$src[i], ".sha256")))$content), "\\s+")[[1]][1], error = function(e) NA)
        if (!is.na(h) && !identical(tolower(h), digest::digest(file = items$dest[i], algo = "sha256"))) { unlink(items$dest[i]); stop(sprintf("%s: sha256 does not match the DAAC's; rerun to fetch it again", items$file[i]), call. = FALSE) } }
      # (CMR's lon/lat boxes overlap: a tile can touch the region's box yet hold no age there; those are left out of the mosaic)
      parts <- unlist(lapply(seq_len(nrow(items)), function(i) { p <- tryCatch(clip_raster(items$dest[i], file.path(ctx$dl, "clip", items$file[i]), if (clipping(ctx)) ctx$region else list(poly = NULL)), error = function(e) NA_character_)
        if (is.na(p) || !isTRUE(terra::global(terra::rast(p), "notNA")[[1]] > 0)) NULL else p }))
      if (!length(parts)) stop("no forest age tile holds cells in the region", call. = FALSE)
      dest <- file.path(ctx$place, "cms_age_1990.tif"); r <- terra::rast(parts[1])
      if (length(parts) == 1) { dir.create(ctx$place, recursive = TRUE, showWarnings = FALSE); file.copy(parts, dest, overwrite = TRUE) } else mosaic_to(parts, dest, terra::datatype(r))
      ctx$log(sprintf("  forest age 1990: %d regional tiles (%s)", nrow(items), paste(sub("_age_1990.tif", "", items$file), collapse = ", "))); dest })
  H }

# ---- service helpers (phase 4) ----------------------------------------------------------------------------------------------
RCMAP_ITEM <- "https://www.sciencebase.gov/catalog/item/6849f4f6d4be026f96d9dcca"
RCMAP_URL <- "https://www.sciencebase.gov/catalog/file/get/6849f4f6d4be026f96d9dcca?name=1985_vegetation_state.zip"
RCMAP_TIF <- "1985_vegetation_state_20250608.tif"
RCMAP_EXT <- c(-2875426, 592484, 309856, 3290176)   # xmin, xmax, ymin, ymax in EPSG:5070
NLCD_WCS <- "https://dmsdata.cr.usgs.gov/geoserver/mrlc_Land-Cover-Native_conus_year_data/wcs"
NLCD_COV <- "mrlc_Land-Cover-Native_conus_year_data:Land-Cover-Native_conus_year_data"
LFPS <- "https://lfps.usgs.gov/api"
NIFC <- sprintf("https://services3.arcgis.com/T4QMspbfLg3qTGWY/arcgis/rest/services/%s/FeatureServer/0", c("InterAgencyFirePerimeterHistory_1979_And_Prior_Read_Only",
  "InteragencyFirePerimeterHistory_1980s_Read_Only", "InteragencyFirePerimeterHistory_1990s_Read_Only", "InteragencyFirePerimeterHistor_2000s_Read_Only",
  "InteragencyFirePerimeterHistory_2010s_Read_Only", "InterAgencyFirePerimeterHistory_2020s_Read_Only"))
# ---- PRISM ---------------------------------------------------------------------------------------------------------------
# the two grids PRISM serves: the token in its file names and the folder of its directory tree. 800 m is the one fetched; 4 km
# stays readable and can be asked for (a Data Download option PrismGrid, when the sheet has one)
PRISM_RES <- list(`800 m` = c(tok = "30s", dir = "800m"), `4 km` = c(tok = "25m", dir = "4km"))
PRISM_VARS <- c("ppt", "tmean", "tmax", "tmin", "vpdmax")   # the national copy; the stages read tmean and ppt
PRISM_SUPPLIED <- c("climate/prism-800m-source", "supplied/prism-800m")   # under the home: 800 m zips saved by hand, in any subfolders
prism_resolution <- function(ctx) { v <- if (!is.null(ctx$opts) && nrow(ctx$opts) && "PrismGrid" %in% names(ctx$opts)) ctx$opts$PrismGrid[1] else NA
  if (!is.na(v) && (identical(suppressWarnings(as.integer(v)), 2L) || grepl("4 ?km", as.character(v), ignore.case = TRUE))) "4 km" else "800 m" }
# the items of a set of grids: var, year (NA for a normal), mon (NA for an annual grid), normal, res, the zip's name and its address
prism_items <- function(res, var, year = NA_integer_, mon = NA_integer_, normal = FALSE) {
  if (!length(var)) return(data.table::data.table(var = character(), year = integer(), mon = integer(), normal = logical(), res = character(), file = character(), url = character()))
  r <- PRISM_RES[[res]]; x <- data.table::data.table(var = var, year = as.integer(year), mon = as.integer(mon), normal = normal, res = res)
  x[, stamp := paste0(ifelse(normal, "2020", as.character(year)), ifelse(is.na(mon), "", sprintf("%02d", mon)))]
  x[, file := sprintf("prism_%s_us_%s_%s%s.zip", var, r[["tok"]], stamp, ifelse(normal, "_avg_30y", ""))]
  x[, url := ifelse(normal, sprintf("https://data.prism.oregonstate.edu/normals/us/%s/%s/monthly/%s", r[["dir"]], var, file),
                    sprintf("https://data.prism.oregonstate.edu/time_series/us/an/%s/%s/monthly/%d/%s", r[["dir"]], var, year, file))]
  x[, stamp := NULL][] }
# a PRISM zip's name read back into an item (no rows for a name that is not one)
prism_parse <- function(file) { rx <- "^prism_([a-z]+)_us_(30s|25m)_([0-9]{4})([0-9]{2})?(_avg_30y)?[.]zip$"; file <- file[grepl(rx, file)]
  if (!length(file)) return(prism_items("800 m", character()))
  tok <- sub(rx, "\\2", file); nrm <- nzchar(sub(rx, "\\5", file)); mon <- suppressWarnings(as.integer(sub(rx, "\\4", file)))
  data.table::rbindlist(lapply(unique(tok), function(k) { i <- tok == k
    prism_items(names(PRISM_RES)[vapply(PRISM_RES, function(r) r[["tok"]] == k, TRUE)], sub(rx, "\\1", file[i]), ifelse(nrm[i], NA_integer_, as.integer(sub(rx, "\\3", file[i]))), mon[i], nrm[i]) })) }
# what a run asks of PRISM. A region: annual tmean and ppt for its years, the year before the first (stage 7's lagged rain) and
# 1991-2020 (the normal of the same files), their 30-year normals, and monthly ppt (the RAP fit's October-September water year:
# from October two years before the first year, and 1990-2020). All of CONUS at 800 m, the national copy: the same for all five
# variables with the monthly normals, and every 800 m zip saved by hand, whatever its year
prism_plan <- function(ctx) { res <- prism_resolution(ctx)
  last <- as.integer(format(Sys.Date(), "%Y")) - 1L; ya <- years_of(ctx, 1895:last); y0 <- min(ya)
  full <- whole_conus(ctx) && res == "800 m"; vars <- if (full) PRISM_VARS else c("tmean", "ppt"); mvars <- if (full) PRISM_VARS else "ppt"
  y <- sort(unique(c(ya, 1991:2020, y0 - 1L))); ym <- sort(unique(c(max(y0 - 2L, if (res == "4 km") 1981L else 1895L):last, 1990:2020)))
  a <- data.table::CJ(var = vars, year = y); m <- data.table::CJ(var = mvars, year = ym, mon = 1:12)
  items <- rbind(prism_items(res, a$var, a$year), prism_items(res, vars, normal = TRUE), prism_items(res, m$var, m$year, m$mon),
                 if (full) { n <- data.table::CJ(var = vars, mon = 1:12); prism_items(res, n$var, mon = n$mon, normal = TRUE) })
  sup <- if (res == "800 m") prism_supplied(ctx$home) else character()
  if (full && length(sup)) { more <- prism_parse(setdiff(names(sup), items$file)); items <- rbind(items, more[res == "800 m" & var %in% PRISM_VARS]) }
  items[, supplied := unname(sup[file])][, fetch := is.na(supplied)]
  if (res == "800 m" && !is.null(ctx$place) && dir.exists(file.path(ctx$place, "annual-us25m")))
    items[, note := "The 4 km grids (us_25m) of an earlier download are kept beside the 800 m ones, in annual-us25m, monthly-us25m and normals"]
  items[] }
# 800 m zips saved by hand under the home, by file name (the first found of a name)
prism_supplied <- function(home) { f <- unlist(lapply(file.path(home, PRISM_SUPPLIED), function(d) if (dir.exists(d)) list.files(d, "^prism_.*_us_30s_.*[.]zip$", recursive = TRUE, full.names = TRUE) else character()))
  if (!length(f)) return(character())
  f <- f[!duplicated(basename(f))]; stats::setNames(normalizePath(f, winslash = "/"), basename(f)) }
# where a PRISM item unpacks. 4 km, as that version laid it out: normals, monthly-us25m/ppt, annual-us25m/<var>. 800 m:
# normals-us30s/<var>, monthly-us30s/<var>, annual-us30s/<var>
prism_dir <- function(items) { k <- paste0("us", vapply(items$res, function(r) PRISM_RES[[r]][["tok"]], ""))
  ifelse(items$res == "4 km", ifelse(items$normal, "normals", ifelse(!is.na(items$mon), file.path("monthly-us25m", items$var), file.path("annual-us25m", items$var))),
         file.path(paste0(ifelse(items$normal, "normals-", ifelse(!is.na(items$mon), "monthly-", "annual-")), k), items$var)) }
RAP_NPP <- "https://rangeland.ntsg.umt.edu/data/rap/rap-vegetation-npp/v3/vegetation-npp-v3-%d.tif"
# USFS Science Tree Canopy Cover v2025-6 (read 2026-11-18): the year's zip and the GeoTIFF in it
TCC_ZIP <- "https://data.fs.usda.gov/geodata/rastergateway/treecanopycover/docs/v2025-6/science_tcc_conus_%d_v2025-6_wgs84.zip"
TCC_MEMBER <- "science_tcc_conus_wgs84_v2025-6_%d0101_%d1231.tif"; TCC_YEARS_SOURCE <- 1985:2023
CDL_ZIP <- "https://www.nass.usda.gov/sites/default/files/Research_and_Science/Cropland/Release/datasets/%d_30m_cdls.zip"
CDL_YEARS <- 2014:2025   # the years stage 8's Cropland Productivity reads
# USGS DSWE annual proportions through the WaterMAP catalog (read 2026-11-25: 422 tiles, one item per tile and year; the catalog's own
# time range stops at 2024 while the bucket holds 2025). A tile's files differ only in the year, so one year's listing gives every year's
DSWE_STAC <- "https://apps.usgs.gov/watermap/api/v1/stac/collections/dswe-proportions/items"
# NOAA marsh migration maps (H$SeaLevelMarshFolder): the source, the home's file names (state, half feet x 10), the note of a region no map
# reaches, and the states whose map reaches a box (EPSG:5070 xmin, ymin, xmax, ymax), from the extents table the package ships
SLR_MARSH_COG <- "https://chs.coast.noaa.gov/htdata/Inundation/SLR/BulkDownload/Marsh_Migration/Regional/%s/%s_MarshMigration_%02d.tif"
SLR_MARSH_FILE <- "%s_MarshMigration_%02d.tif"; SLR_NONE_FILE <- "no-marsh-migration-map.txt"
slr_states_for <- function(box) { e <- data.table::fread(pkg_file("defaults", "sea-level", "noaa-marsh-migration-states.csv"))
  e[Xmax > box[1] & Xmin < box[3] & Ymax > box[2] & Ymin < box[4], State] }
DSWE_YEARS_SOURCE <- 1984:2025; DSWE_LIST_YEAR <- 2021L; DSWE_FILE <- "DSWE_open_water_%d.tif"
CCAP <- "https://ocmgeodatastor1.blob.core.windows.net/ccap/bulk_download/C-CAP_Regional_30-meter_Data/C-CAP_Regional_Land_Cover_Classification/CONUS/conus_2001_ccap_landcover.tif"
PC_STAC <- "https://planetarycomputer.microsoft.com/api/stac/v1"
# national files (Home layout National; checked 2026-11-02)
NLCD_BUNDLE <- "https://www.mrlc.gov/downloads/sciweb1/shared/mrlc/data-bundles/Annual_NLCD_LndCov_%d_CU_C1V2.zip"
NLCD_NATIONAL_EXT <- c(-2415585, 2384415, 164805, 3314805)   # xmin, xmax, ymin, ymax: the national grid (shared.R, grid_blocks)
LF_DL <- "https://landfire.gov/data-downloads"

CMS_AGE <- "C2389890387-ORNL_CLOUD"   # NASA CMR collection of ORNL DAAC 1829

# the Earthdata token: EARTHDATA_TOKEN in the environment, else the home folder's settings.csv (the Data Download page writes it).
# A token is made at urs.earthdata.nasa.gov (Generate Token) and lasts 60 days
edl_token <- function(ctx) { t <- Sys.getenv("EARTHDATA_TOKEN"); if (!nzchar(t)) t <- home_setting(ctx$home, "EarthdataToken")
  if (is.na(t) || !nzchar(t)) stop("NASA CMS forest age needs an Earthdata login: make a token at urs.earthdata.nasa.gov (Generate Token) and enter it on the Data Download page, or set EARTHDATA_TOKEN", call. = FALSE)
  t }

# a protected DAAC url to the signed url it redirects to: the token goes with this first request only (the signed url takes no
# header, and some storage refuses one), so the fetch after it is the ordinary resumable one
edl_signed <- function(url, token) {
  h <- curl::new_handle(followlocation = FALSE, range = "0-0", timeout = 60); curl::handle_setheaders(h, Authorization = paste("Bearer", token))
  r <- curl::curl_fetch_memory(url, handle = h); loc <- curl::parse_headers_list(r$headers)[["location"]]
  if (r$status_code %in% c(401, 403) || (!is.null(loc) && grepl("urs[.]earthdata", loc)))
    stop("Earthdata refused the token (tokens last 60 days): make a new one at urs.earthdata.nasa.gov and enter it on the Data Download page", call. = FALSE)
  if (r$status_code < 300 || r$status_code >= 400 || is.null(loc)) stop(sprintf("%s: the DAAC answered %d, not a redirect", basename(url), r$status_code), call. = FALSE)
  loc }


# the planned files already recorded in files.csv at their recorded size (a hand-placed, unrecorded file is fetched again)
recorded <- function(ctx, column, paths) { st <- if (is.null(ctx$store)) ctx$home else ctx$store; f <- read_files(st)[Column == column]
  rel <- substring(normalizePath(paths, winslash = "/", mustWork = FALSE), nchar(normalizePath(st, winslash = "/")) + 2)
  b <- f$Bytes[match(rel, f$Path)]; !is.na(b) & file.exists(paths) & file.size(paths) == as.numeric(b) }

# the DSWE tiles of a lon/lat box (NULL: all of CONUS), as the addresses of their DSWE_LIST_YEAR files
dswe_tiles <- function(box_ll) { bb <- if (is.null(box_ll)) c(-130, 22, -60, 52) else box_ll
  j <- jsonlite::fromJSON(sprintf("%s?limit=500&bbox=%s&datetime=%d-01-01T00:00:00Z/%d-12-31T23:59:59Z", DSWE_STAC, paste(sprintf("%.5f", bb), collapse = ","), DSWE_LIST_YEAR, DSWE_LIST_YEAR), simplifyVector = FALSE)
  h <- vapply(j$features, function(f) f$assets$dswe_proportion$href, "")
  if (!length(h)) stop("the WaterMAP catalog lists no DSWE tile for the region", call. = FALSE)
  if (length(h) >= 500) stop("the WaterMAP catalog returned a full page of DSWE tiles: more may exist than were listed", call. = FALSE)
  if (!all(grepl(sprintf("_%d_Props[.]tif$", DSWE_LIST_YEAR), h))) stop("the DSWE tile addresses no longer end in _<year>_Props.tif", call. = FALSE)
  sort(h) }
dswe_year <- function(tiles, year) sub(sprintf("_%d_Props.tif", DSWE_LIST_YEAR), sprintf("_%d_Props.tif", year), tiles, fixed = TRUE)
# a year's open water (band 2) of the tiles, cut to the region or (no region) written whole; returns how many tiles had no file that year
dswe_open_water <- function(tiles, year, dest, region) { src <- paste0("/vsicurl/", dswe_year(tiles, year))
  ok <- vapply(src, function(s) !inherits(try(suppressWarnings(terra::rast(s)), silent = TRUE), "try-error"), TRUE)
  if (!any(ok)) stop(sprintf("no DSWE tile has a file for %d", year), call. = FALSE)
  v <- tempfile(fileext = ".vrt"); sf::gdal_utils("buildvrt", src[ok], v, options = c("-b", "2"))
  if (is.null(region$poly)) terra::writeRaster(terra::rast(v), dest, overwrite = TRUE, datatype = "INT1U", NAflag = 255, gdal = c("COMPRESS=DEFLATE", "TILED=YES", "BIGTIFF=IF_SAFER"))
  else clip_raster(v, dest, region)
  sum(!ok) }

# the region's box snapped outward to a grid (origin = the grid's top-left corner), cut into tiles of at most `px` cells a side
grid_tiles <- function(box, origin, cell, px) {
  x0 <- origin[1] + floor((box[1] - origin[1]) / cell) * cell; x1 <- origin[1] + ceiling((box[3] - origin[1]) / cell) * cell
  y1 <- origin[2] - floor((origin[2] - box[4]) / cell) * cell; y0 <- origin[2] - ceiling((origin[2] - box[2]) / cell) * cell
  xs <- seq(x0, x1, by = px * cell); if (tail(xs, 1) < x1) xs <- c(xs, x1); ys <- seq(y1, y0, by = -px * cell); if (tail(ys, 1) > y0) ys <- c(ys, y0)
  t <- data.table::CJ(i = seq_len(length(xs) - 1), j = seq_len(length(ys) - 1))
  t[, `:=`(xmin = xs[i], xmax = xs[i + 1], ymax = ys[j], ymin = ys[j + 1])][, `:=`(nx = as.integer(round((xmax - xmin) / cell)), ny = as.integer(round((ymax - ymin) / cell)))][] }

# tiles on one grid into one compressed GeoTIFF. tiles (grid_tiles rows, one per part): each part is given the corners it was asked
# with, after its size is checked, instead of the ones its server wrote: the NLCD WCS rounds them, and a thin last row of tiles (6 rows
# in P26) landed a row high, its first row over the row above (P26 2026-11-02: 508 cells of the region's row 12000 were national row 12001)
mosaic_to <- function(parts, dest, datatype, box = NULL, tiles = NULL) { dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
  if (!is.null(tiles)) { stopifnot(nrow(tiles) == length(parts))
    parts <- vapply(seq_along(parts), function(i) { r <- terra::rast(parts[i])
      if (terra::nrow(r) != tiles$ny[i] || terra::ncol(r) != tiles$nx[i]) stop(sprintf("tile %d came back %d x %d cells, not the %d x %d asked for", i, terra::ncol(r), terra::nrow(r), tiles$nx[i], tiles$ny[i]), call. = FALSE)
      v1 <- tempfile(fileext = ".vrt"); sf::gdal_utils("translate", parts[i], v1, options = c("-of", "VRT", "-a_ullr", tiles$xmin[i], tiles$ymax[i], tiles$xmax[i], tiles$ymin[i])); v1 }, "") }
  v <- terra::vrt(parts, filename = tempfile(fileext = ".vrt"))
  # box (xmin, ymin, xmax, ymax): the grid the tiles were asked on. The NLCD WCS writes tile corners with too few digits, which
  # left the mosaic 0.2 m off the 30 m grid (res 30.000003) and moved 150 m blocks by a pixel (P26 2026-11-01: 6.6% of cells)
  if (!is.null(box)) { stopifnot(abs(terra::xmin(v) - box[1]) < 1, abs(terra::ymax(v) - box[4]) < 1); terra::set.ext(v, terra::ext(box[1], box[3], box[2], box[4])) }   # set.ext keeps the cell values (ext<- drops them)
  terra::writeRaster(v, dest, overwrite = TRUE, datatype = datatype, gdal = c("COMPRESS=DEFLATE", "TILED=YES", "BIGTIFF=IF_SAFER")); dest }

# a band of a multi-band job output written as its own file
write_band <- function(b, i, dest) { dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
  terra::writeRaster(b[[i]], dest, overwrite = TRUE, datatype = terra::datatype(b)[i], gdal = c("COMPRESS=DEFLATE", "TILED=YES", "BIGTIFF=IF_SAFER")); dest }

# the LFPS email: the Data Download page keeps it in the home folder's settings.csv
lfps_email <- function(ctx) { e <- home_setting(ctx$home, "LfpsEmail")
  if (is.na(e) || !grepl("@", e)) stop("LANDFIRE: enter an email address on the Data Download page (LANDFIRE Product Service jobs need one)", call. = FALSE)
  e }

# one LANDFIRE Product Service job: the layers over the region's lon/lat box in EPSG:5070 at 30 m, which is LANDFIRE's own CONUS grid
# (cells on the national files' 15 m offset, no resampling; without it LFPS reprojects to an Albers centred on the box);
# waits for it (polling every 15 s, up to 3 hours), fetches its zip and returns the multi-band raster, one band per layer in order
lfps_job <- function(ctx, layers) {
  b <- region_box_ll(ctx$region); j <- function(u) jsonlite::fromJSON(rawToChar(curl::curl_fetch_memory(u)$content), simplifyVector = TRUE)
  s <- j(sprintf("%s/job/submit?Email=%s&Layer_List=%s&Area_of_Interest=%s&Output_Projection=5070&Resample_Resolution=30", LFPS, curl::curl_escape(lfps_email(ctx)), curl::curl_escape(paste(layers, collapse = ";")),
                 curl::curl_escape(sprintf("%.5f %.5f %.5f %.5f", b[1], b[2], b[3], b[4]))))
  if (is.null(s$jobId)) stop(sprintf("LFPS refused the job: %s", paste(unlist(s$message), collapse = "; ")), call. = FALSE)
  ctx$log(sprintf("  LFPS job %s: %d layers", s$jobId, length(layers))); t0 <- Sys.time(); last <- ""
  repeat { Sys.sleep(15); st <- tryCatch(j(sprintf("%s/job/status?JobId=%s", LFPS, s$jobId)), error = function(e) list(status = "unreachable"))
    if (!identical(st$status, last)) { ctx$log(sprintf("  LFPS job: %s", st$status)); last <- st$status }
    if (grepl("Succeeded", st$status)) break
    if (grepl("Failed|Cancel", st$status)) stop(sprintf("LFPS job %s failed: %s", s$jobId, paste(grep("ERROR", unlist(st$messages), value = TRUE), collapse = "; ")), call. = FALSE)
    if (difftime(Sys.time(), t0, units = "hours") > 3) stop(sprintf("LFPS job %s still %s after 3 hours", s$jobId, st$status), call. = FALSE) }
  z <- file.path(ctx$dl, "lfps.zip"); fetch_files(st$outputFile, z, 1, ctx$log, sizes = NA_real_)
  x <- unzip_to(z, file.path(ctx$dl, "lfps")); r <- terra::rast(grep("[.]tif$", x, value = TRUE)[1])
  if (terra::nlyr(r) != length(layers)) stop(sprintf("LFPS job returned %d bands for %d layers", terra::nlyr(r), length(layers)), call. = FALSE)
  r }

# a gNATSGO asset over the region: the STAC items (10 m tiles in EPSG:5070) touching its box, each cropped, then mosaicked
# the gNATSGO tiles (STAC items) over a lon/lat box, and a read token for them
pc_tiles <- function(b) { feats <- list(); u <- sprintf("%s/search?collections=gnatsgo-rasters&bbox=%f,%f,%f,%f&limit=100", PC_STAC, b[1], b[2], b[3], b[4])
  while (!is.null(u)) { p <- jsonlite::fromJSON(u, simplifyVector = FALSE); feats <- c(feats, p$features)
    nx <- Filter(function(l) identical(l$rel, "next"), p$links); u <- if (length(nx)) nx[[1]]$href else NULL }
  feats }
pc_token <- function() jsonlite::fromJSON("https://planetarycomputer.microsoft.com/api/sas/v1/token/soils/gnatsgo")$token
# all of CONUS: every tile of the asset, fetched whole (signed urls)
gnatsgo_tiles <- function(asset) { feats <- pc_tiles(c(-125, 24, -66, 50)); tok <- pc_token()
  h <- vapply(feats, function(f) if (is.null(f$assets[[asset]])) NA_character_ else f$assets[[asset]]$href, "")
  data.table::data.table(url = paste0(h, "?", tok), file = paste0(vapply(feats, function(f) f$id, ""), ".tif"), fetch = TRUE)[!is.na(h)] }
# the tiles joined (a VRT) and written as one compressed 10 m GeoTIFF by GDAL itself (BigTIFF: about 1.3e11 cells)
gnatsgo_national <- function(ctx, items, dest) {
  v <- file.path(ctx$dl, "national.vrt"); sf::gdal_utils("buildvrt", items$dest, v)
  dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
  sf::gdal_utils("translate", v, dest, options = c("-co", "COMPRESS=DEFLATE", "-co", "TILED=YES", "-co", "BIGTIFF=YES", "-co", "NUM_THREADS=ALL_CPUS"))
  ctx$log(sprintf("  %s: %d tiles joined (national)", basename(dest), nrow(items))); dest }

gnatsgo_region <- function(ctx, asset, dest) {
  feats <- pc_tiles(region_box_ll(ctx$region))
  if (!length(feats)) stop("no gNATSGO tiles over the region", call. = FALSE)
  dir.create(ctx$dl, recursive = TRUE, showWarnings = FALSE)
  tok <- pc_token()
  box <- terra::vect(sf::st_as_sfc(sf::st_bbox(setNames(ctx$region$box, c("xmin", "ymin", "xmax", "ymax")), crs = sf::st_crs(5070))))
  parts <- Filter(Negate(is.null), lapply(feats, function(f) { h <- f$assets[[asset]]$href; if (is.null(h)) return(NULL)
    r <- terra::rast(sprintf("/vsicurl/%s?%s", h, tok)); e <- terra::intersect(terra::ext(terra::project(box, terra::crs(r))), terra::ext(r)); if (is.null(e)) return(NULL)
    terra::crop(r, e, snap = "out", filename = tempfile(tmpdir = ctx$dl, fileext = ".tif"), gdal = "COMPRESS=DEFLATE") }))
  ctx$log(sprintf("  %s: %d tiles", asset, length(parts)))
  mosaic_to(vapply(parts, terra::sources, ""), dest, terra::datatype(parts[[1]])) }
