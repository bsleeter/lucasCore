# =============================================================================
# datahome.R - the Data Sources Home folder (to-do 12): each dataset's standard place in it, and the manifest
# =============================================================================
# Data Sources: Data Sources Home names one folder. defaults/library/data-sources.csv (HomePath) gives every Data Sources column its
# place under it: a folder column's subfolder ("land-cover/nlcd-annual"), or a file column's subfolder and file pattern, alternatives
# split by "|" ("disturbance/fire-perimeters/*.shp|*.gpkg"). A pattern must match exactly one file. A blank Data Sources path reads
# its home place (src/shared.R, read_data_sources). The Data Download stage writes this layout, and two tables at the top:
#   manifest.csv  one row per dataset: what it is, where it came from, the region it covers (EPSG:5070) and its status
#   files.csv     one row per file: path under the home folder, bytes, sha256, modified time (a rerun skips finished files)
# The Build's coverage checks and the metadata generator (to-do 14) read the manifest. No rsyncrosim here: tools and tests source it.
# =============================================================================

MANIFEST_COLS <- c("Column", "Dataset", "Source", "Version", "Url", "Doi", "Method", "Copy", "Units", "BufferKm",
                   "Xmin", "Ymin", "Xmax", "Ymax", "Files", "Bytes", "Downloaded", "Status", "Note")
FILES_COLS <- c("Column", "Path", "Bytes", "Sha256", "Modified")
MANIFEST_STATUS <- c("done", "partial", "manual", "failed")

# the package's data sources table: Column, HomePath and the descriptive columns
home_layout <- function(pkgdir) data.table::fread(file.path(pkgdir, "defaults", "library", "data-sources.csv"), sep = ",",
                                                   colClasses = "character", na.strings = "", encoding = "UTF-8")

# the home place of one HomePath: the folder or the one matching file, else NA with attribute "found" (files matched, 0 or 2+)
home_path <- function(home, homepath) {
  if (is.null(home) || is.na(home) || !nzchar(home) || is.na(homepath)) return(structure(NA_character_, found = 0L))
  parts <- strsplit(homepath, "|", fixed = TRUE)[[1]]
  # a folder counts only when it holds something: Make folders / home_create leave every place empty
  if (!grepl("*", parts[1], fixed = TRUE)) { p <- file.path(home, parts[1]); return(if (dir.exists(p) && length(list.files(p))) p else structure(NA_character_, found = 0L)) }
  dir <- dirname(file.path(home, parts[1])); pats <- c(basename(parts[1]), parts[-1])
  f <- unique(unlist(lapply(pats, function(p) Sys.glob(file.path(dir, p))))); f <- f[!dir.exists(f)]
  if (length(f) == 1) f else structure(NA_character_, found = length(f)) }

# every dataset's home place, and whether it is there: Column, Place (the HomePath), Path (NA if missing), Found (files matched)
home_status <- function(home, pkgdir) {
  d <- home_layout(pkgdir)[!is.na(HomePath)]
  r <- lapply(d$HomePath, function(h) home_path(home, h))
  data.table::data.table(Column = d$Column, Place = d$HomePath, Path = vapply(r, function(x) x[1], ""),
                         Found = vapply(r, function(x) if (is.na(x[1])) attr(x, "found") else 1L, 1L)) }

# make the empty layout (folders only; nothing is moved or deleted). Returns the folders it made
home_create <- function(home, pkgdir) {
  d <- home_layout(pkgdir)[!is.na(HomePath)]
  dirs <- file.path(home, unique(c(vapply(d$HomePath, function(h) { p <- strsplit(h, "|", fixed = TRUE)[[1]][1]
    if (grepl("*", p, fixed = TRUE)) dirname(p) else p }, ""), "logs")))
  made <- dirs[!dir.exists(dirs)]; for (x in made) dir.create(x, recursive = TRUE)
  invisible(made) }

# ---- manifest.csv and files.csv ------------------------------------------------------------------------------------------
.home_table <- function(home, name, cols) {
  f <- file.path(home, name)
  if (!file.exists(f)) return(data.table::as.data.table(setNames(rep(list(character(0)), length(cols)), cols)))
  x <- data.table::fread(f, sep = ",", colClasses = "character", na.strings = "", encoding = "UTF-8")
  for (k in setdiff(cols, names(x))) x[, (k) := rep(NA_character_, nrow(x))]
  x[, cols, with = FALSE] }
read_manifest <- function(home) .home_table(home, "manifest.csv", MANIFEST_COLS)
# files a Build writes beside a dataset (FIA's derived tables, rebuilt when the CSVs change) are not part of it: never recorded,
# and rows an earlier version recorded are dropped on reading, so a rebuilt cache does not make the dataset look out of date
# (2026-11-09: E:/lucasData's FIA DataMart counted as changed after a Build rewrote fia-conditions.rds, and 3.2 GB was fetched again)
# A GIS tool's overview pyramid beside a raster (.ovr) is the same: no source ships one (2026-11-09: a 2023_30m_cdls.tif.ovr in the CDL)
BUILD_CACHES <- "(^|/)fia-(sites|conditions|deadwood)[.]rds$|[.]ovr$"
not_cache <- function(x) if (nrow(x)) x[!grepl(BUILD_CACHES, Path)] else x
read_files <- function(home) not_cache(.home_table(home, "files.csv", FILES_COLS))

# settings.csv: Key,Value pairs that belong to the person filling the home folder rather than to a scenario (LfpsEmail: the address
# LANDFIRE Product Service jobs are submitted with; the Data Download page writes it)
home_setting <- function(home, key) { f <- file.path(home, "settings.csv"); if (!file.exists(f)) return(NA_character_)
  x <- data.table::fread(f, colClasses = "character", na.strings = ""); v <- x$Value[x$Key == key]; if (length(v)) v[1] else NA_character_ }

# replace the rows of the given columns (manifest: one row per Column; files: every row of those Columns), keep the rest. Written
# through a temporary file and renamed, so a stopped run never leaves half a table
.write_home_table <- function(home, name, cols, old, rows) {
  rows <- data.table::as.data.table(rows); for (k in setdiff(cols, names(rows))) rows[, (k) := rep(NA_character_, nrow(rows))]
  rows <- rows[, cols, with = FALSE][, (cols) := lapply(.SD, as.character)]
  out <- rbind(old[!Column %in% rows$Column], rows); data.table::setorder(out, Column)
  f <- file.path(home, name); tmp <- paste0(f, ".tmp"); data.table::fwrite(out, tmp); file.rename(tmp, f)
  invisible(out) }
write_manifest <- function(home, rows) {
  rows <- data.table::as.data.table(rows)
  if (anyDuplicated(rows$Column)) stop("manifest: one row per dataset (", paste(unique(rows$Column[duplicated(rows$Column)]), collapse = ", "), ")", call. = FALSE)
  bad <- setdiff(rows$Status, MANIFEST_STATUS); if (length(bad)) stop("manifest: unknown status ", paste(bad, collapse = ", "), call. = FALSE)
  .write_home_table(home, "manifest.csv", MANIFEST_COLS, read_manifest(home), rows) }
write_files <- function(home, rows) .write_home_table(home, "files.csv", FILES_COLS, read_files(home), rows)

# ---- records/: a copy of each dataset's rows (to-do 52) -----------------------------------------------------------------
# manifest.csv and files.csv are the only record that a dataset is in place, and they sit loose at the top of a folder: on
# 2026-11-04 the home was copied to E:/lucasData folders only, the top-level tables were left behind, and the next Data Download
# fetched about 9 GB already there. So each done dataset's rows are also kept in <folder>/records/<Column>-manifest.csv and
# <Column>-files.csv, a folder that a folder copy takes along, and restored from there when the tables lack them.
record_files <- function(home, column) file.path(home, "records", paste0(column, c("-manifest.csv", "-files.csv")))
write_record <- function(home, column) {
  m <- read_manifest(home)[Column == column & Status == "done"]; f <- read_files(home)[Column == column]
  if (!nrow(m) || !nrow(f)) return(invisible(FALSE))
  dir.create(file.path(home, "records"), showWarnings = FALSE); p <- record_files(home, column)
  for (i in 1:2) { tmp <- paste0(p[i], ".tmp"); data.table::fwrite(if (i == 1) m else f, tmp); file.rename(tmp, p[i]) }
  invisible(TRUE) }

# restore the rows of every dataset whose record is in records/ while the tables lack them (no done manifest row, or no files.csv
# rows), when every recorded file is on disk at its recorded size; a done dataset with no record yet gets one. Returns the
# restored columns; `log` says what was restored and what could not be (a file missing or of another size)
home_restore_records <- function(home, log = message, label = home) {
  if (is.null(home) || !dir.exists(home)) return(invisible(character()))
  m <- read_manifest(home); f <- read_files(home)
  for (k in m[Status == "done" & Column %in% f$Column, Column]) if (!all(file.exists(record_files(home, k)))) write_record(home, k)
  recs <- sub("-manifest\\.csv$", "", list.files(file.path(home, "records"), pattern = "-manifest\\.csv$"))
  done <- character()
  for (k in recs) { if (nrow(m[Column == k & Status == "done"]) && nrow(f[Column == k])) next
    p <- record_files(home, k); if (!file.exists(p[2])) next
    rm <- .home_table(file.path(home, "records"), basename(p[1]), MANIFEST_COLS); rf <- not_cache(.home_table(file.path(home, "records"), basename(p[2]), FILES_COLS))
    on <- file.path(home, rf$Path); bad <- !file.exists(on) | file.size(on) != as.numeric(rf$Bytes)
    if (!nrow(rm) || !nrow(rf) || any(bad)) { log(sprintf("%s: records/%s holds its rows, but %d of %d files are missing or another size: not restored", k, basename(p[1]), sum(bad), nrow(rf))); next }
    write_files(home, rf); write_manifest(home, rm); done <- c(done, k) }
  if (length(done)) log(sprintf("%s: restored the manifest.csv and files.csv rows of %d datasets from records/ (every file in place at its recorded size): %s",
                                label, length(done), paste(done, collapse = ", ")))
  invisible(done) }

# the file rows of one dataset as on disk now: every file under its home place, path relative to the home folder. sha256 only
# when asked (it reads every byte)
files_rows <- function(home, column, path, sha = FALSE, known = NULL) {   # known: files.csv rows whose checksum stands for a file still at its recorded size and time (a dataset that grows: PRISM's 156 GB took 41 minutes to checksum again)
  # a file column: the file and its sidecars (a shapefile's .dbf, .shx, .prj; a raster's .aux.xml)
  f <- if (dir.exists(path)) list.files(path, recursive = TRUE, full.names = TRUE) else {
    a <- list.files(dirname(path), full.names = TRUE); a[startsWith(basename(a), paste0(tools::file_path_sans_ext(basename(path)), "."))] }
  f <- f[!grepl(BUILD_CACHES, f)]
  if (!length(f)) return(data.table::data.table())
  i <- file.info(f, extra_cols = FALSE); rel <- substring(normalizePath(f, winslash = "/"), nchar(normalizePath(home, winslash = "/")) + 2)
  out <- data.table::data.table(Column = column, Path = rel, Bytes = sprintf("%.0f", i$size), Sha256 = NA_character_, Modified = format(i$mtime, "%Y-%m-%dT%H:%M:%S"))
  if (sha) { if (!is.null(known) && nrow(known)) { k <- match(paste(out$Path, out$Bytes, out$Modified), paste(known$Path, known$Bytes, known$Modified)); ok <- !is.na(k) & !is.na(known$Sha256[k]) & nchar(known$Sha256[k]) == 64
      out$Sha256[ok] <- known$Sha256[k[ok]] }
    todo <- which(is.na(out$Sha256)); out$Sha256[todo] <- vapply(f[todo], function(x) digest::digest(file = x, algo = "sha256"), "") }
  out }

# does the manifest show a dataset done for a box (EPSG:5070: xmin, ymin, xmax, ymax)? TRUE / FALSE, or NA when the manifest has no
# row for it (a path set by hand, or a home folder laid out by hand: nothing to check against). National copies cover everything
manifest_covers <- function(home, column, box) {
  m <- read_manifest(home)[Column == column]
  if (!nrow(m)) return(NA)
  if (m$Status != "done") return(FALSE)
  if (identical(m$Copy, "national")) return(TRUE)
  e <- suppressWarnings(as.numeric(unlist(m[, .(Xmin, Ymin, Xmax, Ymax)])))
  if (anyNA(e)) return(FALSE)
  # within a metre: the box goes through text in manifest.csv (15 significant digits)
  box[1] >= e[1] - 1 && box[2] >= e[2] - 1 && box[3] <= e[3] + 1 && box[4] <= e[4] + 1 }

# a Build grid's box in EPSG:5070 (xmin, ymin, xmax, ymax), less one cell on every side: the grid is snapped outward to its cell
# size, so its outer cells reach up to a cell past the study area a Data Download was run for (El Dorado County at 1,000 m: 471 m
# past its region's box). The same box chooses among region folders (home_pick) and is checked in each stage (home_coverage)
grid_box <- function(r) { e <- terra::ext(r) - terra::res(r)[1]
  as.vector(terra::ext(terra::project(terra::as.polygons(e, crs = terra::crs(r)), "EPSG:5070")))[c(1, 3, 2, 4)] }

# ---- regions (Home layout: By region; plan, "Second study areas: home layout") ---------------------------------------------
# A home folder keeps national copies at its top and one folder per region under regions/<name>/, each laid out like a home
# (its own manifest.csv and files.csv). A Data Download writes only into its own region folder (or the top, for national
# copies), and never replaces a file already there (src/download.R, write-once), so one region's download cannot change the
# data another library read. A Build takes each blank dataset from the smallest folder whose manifest covers its study area.
home_regions <- function(home) {
  d <- file.path(home, "regions"); if (is.null(home) || is.na(home) || !dir.exists(d)) return(character())
  normalizePath(list.dirs(d, recursive = FALSE), winslash = "/") }

# a region's folder name from its Study Area unit names (or the name typed on the page), and an edition's from its version:
# letters, digits, - and _ only
region_name <- function(x) {
  n <- gsub("^-+|-+$", "", gsub("[^A-Za-z0-9_]+", "-", paste(x, collapse = "+")))
  if (!nzchar(n)) stop("the region needs a name of letters or digits", call. = FALSE)
  if (nchar(n) > 60) n <- paste0(substr(n, 1, 51), "-", substr(digest::digest(n, algo = "md5"), 1, 8))
  n }

edition_tag <- function(version) region_name(version)

# a folder's label in messages: "regions/P26", "regions/P26/editions/LF2025-final", or "the top of the home"
home_label <- function(home, dir) { d <- normalizePath(dir, winslash = "/", mustWork = FALSE); h <- normalizePath(home, winslash = "/", mustWork = FALSE)
  if (identical(d, h)) "the top of the home" else if (startsWith(d, paste0(h, "/"))) substring(d, nchar(h) + 2) else d }

# ---- editions (plan, "Design: editions") ------------------------------------------------------------------------------------
# A new edition of a dataset a folder already holds goes to <folder>/editions/<tag>/, laid out like a home (own manifest.csv and
# files.csv); the dataset's first place stays as it is. A library reads the first edition until its Data Source Editions sheet
# (set on the Data Sources page) names another. Every edition of a dataset in the home: Folder (the top or a region), Edition
# (blank = the first), Dir, Version, Downloaded
home_editions <- function(home, column) {
  base <- c(normalizePath(home, winslash = "/", mustWork = FALSE), home_regions(home))
  data.table::rbindlist(lapply(base, function(b) { m <- read_manifest(b)[Column == column & Status == "done"]
    eds <- if (dir.exists(file.path(b, "editions"))) list.dirs(file.path(b, "editions"), recursive = FALSE) else character()
    x <- data.table::rbindlist(lapply(eds, function(e) { r <- read_manifest(e)[Column == column & Status == "done"]
      if (nrow(r)) data.table::data.table(Folder = home_label(home, b), Edition = basename(e), Dir = normalizePath(e, winslash = "/"), Version = r$Version, Downloaded = r$Downloaded) }))
    rbind(if (nrow(m)) data.table::data.table(Folder = home_label(home, b), Edition = "", Dir = b, Version = m$Version, Downloaded = m$Downloaded), x) })) }

# where a blank dataset is read from: the folders holding its place (the top and every region), best first. A folder whose
# manifest covers the box comes first, smallest box first (a national copy last); then folders with no manifest row (laid out
# by hand: the top before regions); folders whose manifest does not cover the box last, so the coverage check names what to do.
# box NULL (no study area known): the top first. Returns list(dir, path), or NULL when no folder has it; stops when a folder
# matches 2+ files
# edition: the library's chosen edition (blank = the first: each folder itself; else each folder's editions/<edition>)
home_pick <- function(home, column, homepath, box = NULL, edition = NULL) {
  dirs <- c(normalizePath(home, winslash = "/", mustWork = FALSE), home_regions(home)); best <- NULL; rank <- Inf
  if (!is.null(edition) && !is.na(edition) && nzchar(edition)) { dirs <- file.path(dirs, "editions", edition); dirs <- dirs[dir.exists(dirs)] }
  for (i in seq_along(dirs)) { p <- home_path(dirs[i], homepath)
    if (is.na(p)) { if (attr(p, "found") > 1) stop(sprintf("Data Sources: %s is blank and %d files match its place in %s (%s); keep one, or set the path",
                                                           column, attr(p, "found"), home_label(home, dirs[i]), file.path(dirs[i], homepath)), call. = FALSE)
                    next }
    cov <- if (is.null(box)) NA else manifest_covers(dirs[i], column, box)
    r <- if (isTRUE(cov)) { m <- read_manifest(dirs[i])[Column == column]; e <- as.numeric(unlist(m[, .(Xmin, Ymin, Xmax, Ymax)]))
           if (identical(m$Copy, "national")) 1e30 else (e[3] - e[1]) * (e[4] - e[2]) }
         else if (is.na(cov)) 1e31 else 1e32   # ties keep the earlier folder: the top first
    if (r < rank) { rank <- r; best <- list(dir = dirs[i], path = p) } }
  best }

# move a home laid out before regions (one clip per dataset at the top) into regions/<name>: every dataset whose manifest says
# clipped moves with its files.csv and manifest rows; national copies, settings.csv and logs stay at the top. A folder place moves
# whole; a file place moves its recorded files and their sidecars. Nothing is rewritten: each file is renamed, and its size checked
# against files.csv after. dry = TRUE lists what would move. Returns the moved columns
home_to_region <- function(home, name, pkgdir, dry = FALSE, log = message) {
  name <- region_name(name); dest <- file.path(home, "regions", name)
  m <- read_manifest(home); f <- read_files(home); lay <- home_layout(pkgdir)
  cols <- m[Copy %in% "clipped", Column]
  if (!length(cols)) { log("nothing to move: no clipped datasets at the top of the home"); return(invisible(character())) }
  dm <- read_manifest(dest); clash <- intersect(cols, dm$Column)
  if (length(clash)) stop(sprintf("regions/%s already holds %s", name, paste(clash, collapse = ", ")), call. = FALSE)
  moves <- rbindlist(lapply(cols, function(k) { hp <- strsplit(lay[Column == k, HomePath], "|", fixed = TRUE)[[1]][1]
    if (!grepl("*", hp, fixed = TRUE) && dir.exists(file.path(home, hp))) return(data.table(Column = k, Rel = hp, Folder = TRUE))
    rel <- f[Column == k, Path]
    side <- unlist(lapply(unique(rel), function(r) { a <- list.files(file.path(home, dirname(r)))
      file.path(dirname(r), a[startsWith(a, paste0(tools::file_path_sans_ext(basename(r)), "."))]) }))
    data.table(Column = k, Rel = unique(c(rel, side)), Folder = FALSE) }))
  for (i in seq_len(nrow(moves))) log(sprintf("%s %s: %s%s", if (dry) "would move" else "moving", moves$Column[i], moves$Rel[i], if (moves$Folder[i]) "/ (folder)" else ""))
  if (dry) return(invisible(cols))
  for (i in seq_len(nrow(moves))) { from <- file.path(home, moves$Rel[i]); to <- file.path(dest, moves$Rel[i])
    if (file.exists(to)) stop(sprintf("regions/%s/%s already exists; nothing more was moved", name, moves$Rel[i]), call. = FALSE)
    dir.create(dirname(to), recursive = TRUE, showWarnings = FALSE)
    if (!file.rename(from, to)) stop(sprintf("could not move %s (is it open?); nothing more was moved", moves$Rel[i]), call. = FALSE) }
  # the tables: rows move with their files (written region first, so a stop leaves the rows where the files are)
  .write_home_table(dest, "files.csv", FILES_COLS, read_files(dest), f[Column %in% cols])
  .write_home_table(dest, "manifest.csv", MANIFEST_COLS, read_manifest(dest), m[Column %in% cols])
  for (k in cols) { write_record(dest, k); old <- record_files(home, k); file.remove(old[file.exists(old)]) }
  for (nm in c("files.csv", "manifest.csv")) { x <- if (nm == "files.csv") f[!Column %in% cols] else m[!Column %in% cols]
    tmp <- file.path(home, paste0(nm, ".tmp")); data.table::fwrite(x, tmp); file.rename(tmp, file.path(home, nm)) }
  fr <- read_files(dest)[Column %in% cols]; p <- file.path(dest, fr$Path)
  badf <- fr$Path[!file.exists(p) | file.size(p) != as.numeric(fr$Bytes)]
  if (length(badf)) stop(sprintf("after the move %d files differ from files.csv: %s", length(badf), paste(head(badf, 5), collapse = ", ")), call. = FALSE)
  log(sprintf("moved %d datasets (%d files) into regions/%s; every file at its files.csv size", length(cols), nrow(fr), name))
  invisible(cols) }
