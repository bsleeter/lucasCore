# =============================================================================
# loca2-register.R - record LOCA2 runs put in a data home by hand (copied from another disk) in its manifest, so the Data Download
# sees them in place and does not fetch them again
# =============================================================================
# The Data Download's LOCA2 handler fetches only the monthly files files.csv does not record at their size (src/download-sources.R,
# `recorded`). This adds every *.monthly.nc under the home's LOCA2 place (climate/loca2) to files.csv with its sha256 (files already
# recorded at the same size and time keep theirs), updates the Loca2Folder manifest row (Files, Bytes, Downloaded, Method, and a
# Note listing the runs held) and its copy in records/. Files of another kind there (the old .tif normals) are left out of the record.
# A run is listed only when its historical and SSP folders both hold pr, tasmax and tasmin.
# Usage: Rscript tools/loca2-register.R <home folder> [--dry]
# =============================================================================
suppressPackageStartupMessages(library(data.table))
a <- commandArgs(TRUE); pos <- a[!grepl("^--", a)]; if (!length(pos)) stop("usage: Rscript tools/loca2-register.R <home folder> [--dry]")
here <- tryCatch(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE)))), error = function(e) "tools")
pkg <- normalizePath(file.path(here, ".."), winslash = "/"); source(file.path(pkg, "src", "datahome.R")); source(file.path(pkg, "src", "loca2.R"))
home <- normalizePath(pos[1], winslash = "/"); COL <- "Loca2Folder"
place <- file.path(home, home_layout(pkg)[Column == COL, HomePath]); if (!dir.exists(place)) stop("no LOCA2 folder at ", place)

old <- read_files(home)[Column == COL]
fr <- files_rows(home, COL, place, sha = FALSE)[grepl("[.]monthly[.]nc$", Path)]
new <- fr[!paste(Path, Bytes) %in% paste(old$Path, old$Bytes)]
cat(sprintf("%s: %d monthly files under %s, %d recorded, %d to record (%.0f GB)\n", COL, nrow(fr), substring(place, nchar(home) + 2), nrow(old), nrow(new),
  sum(as.numeric(new$Bytes)) / 1e9))
# the runs held: model, member, scenario
runs <- rbindlist(lapply(list.dirs(place, recursive = FALSE, full.names = FALSE), function(g) rbindlist(lapply(list.dirs(file.path(place, g), recursive = FALSE, full.names = FALSE),
  function(m) { s <- Filter(function(s) loca2_has_run(place, g, m, s), c("ssp245", "ssp370", "ssp585")); if (length(s)) data.table(gcm = g, member = m, ssp = s) }))))
note <- sprintf("%d runs of %d models: %s", nrow(runs), uniqueN(runs$gcm), paste(runs[, .(x = sprintf("%s %s (%s)", gcm, member, paste(ssp, collapse = ", "))), by = .(gcm, member)]$x, collapse = "; "))
cat(note, "\n")
if ("--dry" %in% a) quit(save = "no")

t0 <- Sys.time(); fr <- files_rows(home, COL, place, sha = TRUE, known = old)[grepl("[.]monthly[.]nc$", Path)]
cat(sprintf("checksums in %.0f min\n", as.numeric(difftime(Sys.time(), t0, units = "mins"))))
write_files(home, fr)
m <- read_manifest(home)[Column == COL]
if (!nrow(m)) m <- data.table(Column = COL, Dataset = "LOCA2 climate projections", Source = "LOCA2 downscaled CMIP6 projections", Version = "LOCA2 (UCSD)",
  Url = "https://cirrus.ucsd.edu/~pierce/LOCA2/", Copy = "national")
m[, `:=`(Method = if (nrow(new) && nrow(old)) "direct, part copied by hand" else if (nrow(new)) "copied by hand" else Method,
  Files = nrow(fr), Bytes = sprintf("%.0f", sum(as.numeric(fr$Bytes))), Downloaded = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), Status = "done", Note = note)]
write_manifest(home, m); write_record(home, COL)
cat(sprintf("%s: manifest and records/ updated, %d files, %.0f GB\n", COL, nrow(fr), sum(as.numeric(fr$Bytes)) / 1e9))
