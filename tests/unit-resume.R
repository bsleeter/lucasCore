# =============================================================================
# unit-resume.R - the record a Build stage keeps so a later Build need not run it again (src/resume.R)
# =============================================================================
# Plain R, made-up sheets and files, no SyncroSim: the SyncroSim objects resume.R asks about are stood in for here. Checks the
# checksum of a sheet (keys and row order do not count, a file counts by its content), what a read and a write note, the signature of
# a data source, and that a record's files are found again by content after SyncroSim renamed one. The whole of it - a stage skipped
# in a real Build - is tests/phaseZ33-build-resume.R.
# Usage: Rscript tests/unit-resume.R
# =============================================================================
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
.rs <- new.env(); .rs$on <- TRUE; .rs$ok <- TRUE; .rs$files <- character(); .rs$md5 <- new.env(); .rs$written <- character(); .rs$reads <- list()
source(file.path(pkg, "src", "resume.R"))
ok <- 0; bad <- 0
expect <- function(what, cond) { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, "\n") } }
tmp <- file.path(tempdir(), "unit-resume"); unlink(tmp, recursive = TRUE); dir.create(tmp)
put <- function(dir, name, text) { d <- file.path(tmp, dir); dir.create(d, recursive = TRUE, showWarnings = FALSE); f <- file.path(d, name); writeLines(text, f); normalizePath(f, winslash = "/") }

# ---- the checksum of a sheet ----
a <- data.frame(StratumId = c("A", "B"), Value = c(1.5, 2), stringsAsFactors = FALSE)
expect("checksum: the same rows give the same checksum", rs_hash(a, "lucasCore_X") == rs_hash(a, "lucasCore_X"))
expect("checksum: row order does not count", rs_hash(a, "lucasCore_X") == rs_hash(a[2:1, ], "lucasCore_X"))
expect("checksum: a changed value counts", rs_hash(a, "lucasCore_X") != rs_hash(transform(a, Value = c(1.5, 2.1)), "lucasCore_X"))
expect("checksum: the sheet's own key and the scenario id do not count", rs_hash(a, "lucasCore_X") == rs_hash(cbind(XId = 7:8, ScenarioId = 14L, a), "lucasCore_X"))
expect("checksum: another sheet's id column counts", rs_hash(a, "lucasCore_X") != rs_hash(cbind(YId = 7:8, a), "lucasCore_X"))
expect("checksum: a factor reads as its labels", rs_hash(a, "lucasCore_X") == rs_hash(transform(a, StratumId = factor(StratumId)), "lucasCore_X"))
expect("checksum: an empty sheet has one", is.character(rs_hash(a[0, ], "lucasCore_X")) && rs_hash(a[0, ], "lucasCore_X") != rs_hash(a, "lucasCore_X"))
f1 <- put("Scenario-1/s", "Age.tif", "old forest"); f2 <- put("Scenario-2/s", "Age.tif", "old forest"); f3 <- put("Scenario-3/s", "Age.tif", "young forest")
sh <- function(f) data.frame(AgeFileName = f, stringsAsFactors = FALSE)
expect("checksum: a file counts by its content, not its folder", rs_hash(sh(f1), "s") == rs_hash(sh(f2), "s"))
expect("checksum: a file of the same name and other content counts", rs_hash(sh(f1), "s") != rs_hash(sh(f3), "s"))
expect("checksum: a file that is not there counts by its name", rs_hash(sh(file.path(tmp, "a", "Gone.tif")), "s") == rs_hash(sh(file.path(tmp, "b", "Gone.tif")), "s"))

# ---- what a call names ----
cl <- rs_call(list("obj", "lucasCore_X", optional = TRUE))
expect("a call by position: object, sheet, the rest", cl$ssimObject == "obj" && cl$name == "lucasCore_X" && isTRUE(cl$extra$optional))
cl <- rs_call(list(name = "lucasCore_X", ssimObject = "obj", lookupsAsFactors = FALSE))
expect("a call by name", cl$ssimObject == "obj" && cl$name == "lucasCore_X" && identical(names(cl$extra), "lookupsAsFactors"))

# ---- reads and writes (the scenario stood in for) ----
rs_scope <- function(obj) obj
rs_note_read(list("scn", "lucasCore_X", optional = TRUE), a); h1 <- .rs$reads[[1]]$hash
rs_note_read(list("scn", "lucasCore_X", optional = TRUE), transform(a, Value = 9))
expect("a read: the first read of a sheet is the one kept", length(.rs$reads) == 1 && .rs$reads[[1]]$hash == h1 && h1 == rs_hash(a, "lucasCore_X"))
rs_note_read(list("prj", "lucasCore_X", optional = TRUE), a)
expect("a read: the project's sheet of the same name is another read", length(.rs$reads) == 2 && .rs$reads[[2]]$scope == "prj")
.rs$written <- "lucasCore_W"; rs_note_read(list("scn", "lucasCore_W"), a)
expect("a read: a sheet the stage wrote itself is not a read", length(.rs$reads) == 2)
# a read that asks for some columns (datasheet(..., cols =)) counts by those columns alone
b <- data.frame(StartYear = 1985L, StandAgeSource = 1L, ForestTypeMap = 1L, AgeFileName = f1, stringsAsFactors = FALSE)
expect("columns: a change to a column not asked for does not count", rs_hash(b, "lucasCore_B", c("StartYear", "ForestTypeMap")) == rs_hash(transform(b, StandAgeSource = 2L), "lucasCore_B", c("StartYear", "ForestTypeMap")))
expect("columns: a change to a column asked for counts", rs_hash(b, "lucasCore_B", "StandAgeSource") != rs_hash(transform(b, StandAgeSource = 2L), "lucasCore_B", "StandAgeSource"))
expect("columns: their order in the sheet or in the call does not count", rs_hash(b, "lucasCore_B", c("ForestTypeMap", "StartYear")) == rs_hash(b[, 4:1], "lucasCore_B", c("StartYear", "ForestTypeMap")))
expect("columns: a file asked for counts by its content, one not asked for not at all",
       rs_hash(b, "lucasCore_B", "AgeFileName") == rs_hash(transform(b, AgeFileName = f2), "lucasCore_B", "AgeFileName") && rs_hash(b, "lucasCore_B", "AgeFileName") != rs_hash(transform(b, AgeFileName = f3), "lucasCore_B", "AgeFileName") &&
       rs_hash(b, "lucasCore_B", "StartYear") == rs_hash(transform(b, AgeFileName = f3), "lucasCore_B", "StartYear"))
expect("columns: a column the sheet does not have is passed over", rs_hash(b, "lucasCore_B", c("StartYear", "NotThere")) == rs_hash(b, "lucasCore_B", "StartYear"))
n0 <- length(.rs$reads); rs_note_read(list("scn", "lucasCore_B", optional = TRUE), b[, "StartYear", drop = FALSE], "StartYear"); rs_note_read(list("scn", "lucasCore_B", optional = TRUE), b[, "StandAgeSource", drop = FALSE], "StandAgeSource")
rs_note_read(list("scn", "lucasCore_B", optional = TRUE), b[, "StartYear", drop = FALSE], "StartYear")
expect("columns: reads of other columns of one sheet are each kept, with their columns", length(.rs$reads) == n0 + 2 && identical(.rs$reads[[n0 + 1]]$cols, "StartYear") && identical(.rs$reads[[n0 + 2]]$cols, "StandAgeSource") &&
       .rs$reads[[n0 + 1]]$hash == rs_hash(b, "lucasCore_B", "StartYear"))
.rs$reads <- .rs$reads[seq_len(n0)]
rs_note_read(list("scn"), list(a)); expect("a read: a list of sheets is not a read", length(.rs$reads) == 2 && .rs$ok)
w <- rs_note_write("scn", data.frame(Name = "x", AgeFileName = f1, stringsAsFactors = FALSE), "s", list(append = TRUE))
expect("a write: a file is kept as its checksum, size and name", startsWith(w$data$AgeFileName, RS_FILE) && endsWith(w$data$AgeFileName, "|Age.tif") && w$data$Name == "x" && isTRUE(w$args$append))
expect("a write: outside the scenario is refused", inherits(try(rs_note_write("prj", a, "s", list()), silent = TRUE), "try-error"))

# ---- the files of a record, found again ----
rs_data_dir <- function(id, sheet) file.path(tmp, sprintf("Scenario-%d", id), sheet)
rs_me <- function() 9L
rec <- list(writes = list(w))
r <- rs_find_files(rec, 1L); expect("files: found in the earlier result's folder", is.null(r$missing) && length(r$files) == 1 && normalizePath(r$files[[1]]$from, winslash = "/") == f1 && r$files[[1]]$base == "Age.tif")
invisible(file.rename(f1, file.path(dirname(f1), "Age(2).tif"))); writeLines("something else", f1)
r <- rs_find_files(rec, 1L); expect("files: found by content after SyncroSim renamed it", is.null(r$missing) && basename(r$files[[1]]$from) == "Age(2).tif")
r <- rs_find_files(rec, 3L); expect("files: a result that no longer has the file says so", !is.null(r$missing) && grepl("Age.tif", r$missing))

# ---- the signature of a data source ----
d1 <- put("src", "a.shp", "shape"); invisible(put("src", "a.dbf", "table")); s0 <- rs_path_sig(d1)
expect("data source: the same file gives the same signature", s0 == rs_path_sig(d1))
writeLines("another table, longer", file.path(dirname(d1), "a.dbf")); expect("data source: a file's companion counts", s0 != rs_path_sig(d1))
g0 <- rs_path_sig(dirname(d1)); invisible(put("src", "b.tif", "new year")); expect("data source: a file added to a folder counts", g0 != rs_path_sig(dirname(d1)))
expect("data source: a path that is not there", rs_path_sig(file.path(tmp, "none")) == "missing" && rs_path_sig(NA_character_) == "missing")
# a folder the stage was given files of by name (src/prism.R) is signed by those files alone
source(file.path(pkg, "src", "prism.R")); pz <- dirname(dirname(dirname(put("prism/annual-us30s/tmean", "prism_tmean_us_30s_1990.tif", "1990")))); invisible(put("prism/annual-us30s/tmean", "prism_tmean_us_30s_1991.tif", "1991"))
r0 <- rs_source("PrismFolder", pz); expect("data source: a folder with no file asked for by name is signed whole", is.null(r0$files) && identical(r0$sig, rs_path_sig(pz)) && identical(rs_source_sig(r0), r0$sig))
invisible(prism_annual(pz, "800 m", "tmean", 1990)); r1 <- rs_source("PrismFolder", pz)
expect("data source: a folder is signed by the files the stage was given", identical(r1$files, "annual-us30s/tmean/prism_tmean_us_30s_1990.tif") && identical(rs_source_sig(r1), r1$sig) && r1$sig != r0$sig)
invisible(put("prism/annual-us30s/tmean", "prism_tmean_us_30s_1992.tif", "a new year")); writeLines("1991, written again and longer", file.path(pz, "annual-us30s", "tmean", "prism_tmean_us_30s_1991.tif"))
expect("data source: a file added or changed that the stage did not use leaves its record holding", identical(rs_source_sig(r1), r1$sig) && !identical(rs_source_sig(r0), r0$sig))
writeLines("1990, written again and longer", file.path(pz, "annual-us30s", "tmean", "prism_tmean_us_30s_1990.tif")); expect("data source: a change to a file the stage used counts", !identical(rs_source_sig(r1), r1$sig))
r2 <- rs_source("PrismFolder", pz); invisible(file.remove(file.path(pz, "annual-us30s", "tmean", "prism_tmean_us_30s_1990.tif"))); expect("data source: a used file that is gone counts", !identical(rs_source_sig(r2), r2$sig))
expect("data source: a file source is signed as before, whatever was noted", is.null(rs_source("EcodivisionFile", d1)$files) && identical(rs_source("EcodivisionFile", d1)$sig, rs_path_sig(d1)))
expect("data source: the record and the check use the new signature", grepl("function(x) rs_source(x$DataSource, x$Path)", paste(readLines(file.path(pkg, "src", "resume.R"), warn = FALSE), collapse = "\n"), fixed = TRUE) &&
       grepl("if (!identical(rs_source_sig(s), s$sig))", paste(readLines(file.path(pkg, "src", "resume.R"), warn = FALSE), collapse = "\n"), fixed = TRUE))

# ---- the library file read directly (a made-up SQLite library) ----
if (requireNamespace("RSQLite", quietly = TRUE)) {
  db <- file.path(tmp, "lib.ssim"); main_library <- function() db; rs_me <- function() 9L; .rs$meta <- NULL
  rs_data_dir <- function(id, sheet) file.path(paste0(db, ".data"), sprintf("Scenario-%d", id), sheet)
  con <- DBI::dbConnect(RSQLite::SQLite(), db)
  DBI::dbWriteTable(con, "core_Scenario", data.frame(ScenarioId = c(8L, 9L), ProjectId = 1L))
  DBI::dbWriteTable(con, "lucasCore_X", data.frame(XId = 1:4, ScenarioId = c(8L, 8L, 9L, 9L), StratumId = c(5L, 6L, 6L, 5L), Value = c(1, 2, 2, 1)))
  DBI::dbWriteTable(con, "stsim_Stratum", data.frame(StratumId = 5:6, ProjectId = 1L, Name = c("A", "B")))
  DBI::dbWriteTable(con, "lucasCore_Person", data.frame(PersonId = 1L, ProjectId = 1L, Name = "someone"))
  DBI::dbWriteTable(con, "lucasCore_M", data.frame(MId = 1:2, ScenarioId = 8:9, AgeFileName = "Age.tif"))
  DBI::dbDisconnect(con); sqlx <- function(q) { con <- DBI::dbConnect(RSQLite::SQLite(), db); on.exit(DBI::dbDisconnect(con)); invisible(DBI::dbExecute(con, q)) }
  r9 <- rs_raw("scn", "lucasCore_X"); r8 <- rs_raw("scenario:8", "lucasCore_X")
  expect("file: a scenario's rows only, and how many", r9$n == 2 && r8$n == 2)
  expect("file: two scenarios with the same rows in another order give the same checksum (keys do not count)", r9$hash == r8$hash)
  sqlx("update lucasCore_X set Value = 3 where XId = 4"); expect("file: a changed value counts", rs_raw("scn", "lucasCore_X")$hash != r9$hash && rs_raw("scenario:8", "lucasCore_X")$hash == r8$hash)
  expect("file: a read of some columns counts by them alone", rs_raw("scn", "lucasCore_X", "StratumId")$hash == rs_raw("scenario:8", "lucasCore_X", "StratumId")$hash &&
         rs_raw("scn", "lucasCore_X", "Value")$hash != rs_raw("scenario:8", "lucasCore_X", "Value")$hash && rs_raw("scn", "lucasCore_X", "StratumId")$n == 2)
  p0 <- rs_raw("prj", "stsim_Stratum"); expect("file: a project table by its project", p0$n == 2 && rs_raw("scn", "stsim_Stratum")$hash == p0$hash)
  expect("file: a table that is not there is an error, not a checksum", inherits(try(rs_raw("scn", "lucasCore_None"), silent = TRUE), "try-error"))
  d0 <- rs_defs(); sqlx("update lucasCore_Person set Name = 'another'"); expect("names behind the ids: People do not count", rs_defs() == d0)
  sqlx("update stsim_Stratum set Name = 'C' where StratumId = 6"); expect("names behind the ids: a renamed stratum counts", rs_defs() != d0)
  invisible(put("lib.ssim.data/Scenario-8/lucasCore_M", "Age.tif", "old forest")); invisible(put("lib.ssim.data/Scenario-9/lucasCore_M", "Age.tif", "old forest")); m9 <- rs_raw("scn", "lucasCore_M")$hash
  expect("file: a file counts by its content in the result's folder", m9 == rs_raw("scenario:8", "lucasCore_M")$hash)
  invisible(put("lib.ssim.data/Scenario-9/lucasCore_M", "Age.tif", "young forest")); expect("file: the same name with other content counts", rs_raw("scn", "lucasCore_M")$hash != m9)
  # a read notes the file's checksum only when the file shows the rows rsyncrosim gave
  .rs$reads <- list(); .rs$written <- character(); rs_scope <- function(obj) obj
  rs_note_read(list("scn", "lucasCore_X"), data.frame(StratumId = c("B", "A"), Value = c(2, 3))); rs_note_read(list("scn", "lucasCore_M"), data.frame(AgeFileName = character()))
  expect("a read: the file's checksum is kept when the row counts agree, and not otherwise", !is.null(.rs$reads[[1]]$raw) && is.null(.rs$reads[[2]]$raw))
  # ---- the results a stage may be copied from: the scenario's own, then the other Build scenarios' ----
  # scenario 1 has results 8 (older) and 9 (this one); scenario 2 (a copy with one setting changed) has results 12 and 14; scenario 3
  # is in another project (result 20). Stage "5 - x" has a record in 8, 12, 14 and 20; result 12 has none of stage "6 - y".
  ds <- function(n) paste0("lucasCore_", n); STAGE <- "5 - x"; .rs$meta <- NULL
  con <- DBI::dbConnect(RSQLite::SQLite(), db); DBI::dbRemoveTable(con, "core_Scenario")
  DBI::dbWriteTable(con, "core_Scenario", data.frame(ScenarioId = c(1L, 2L, 3L, 8L, 9L, 12L, 14L, 20L), ProjectId = c(1L, 1L, 2L, 1L, 1L, 1L, 1L, 2L)))
  DBI::dbWriteTable(con, "core_ScenarioResult", data.frame(ScenarioId = c(1L, 1L, 2L, 2L, 3L), ResultId = c(8L, 9L, 12L, 14L, 20L)))
  DBI::dbWriteTable(con, "lucasCore_OutputBuildStage", data.frame(ScenarioId = c(8L, 12L, 14L, 20L, 8L, 14L), Stage = c(rep("5 - x", 4), "6 - y", "6 - y"), RecordFileName = "r.rds"))
  DBI::dbDisconnect(con)
  cd <- rs_candidates(9L)
  expect("candidates: the scenario's own other results", identical(cd$own, 8L))
  expect("candidates: then the other Build scenarios of the project, newest first, not another project's", identical(cd$other, c(14L, 12L)))
  STAGE <- "6 - y"; expect("candidates: only results that hold a record of this stage", identical(rs_candidates(9L)$other, 14L))
  STAGE <- "it's"; expect("candidates: a quote in a stage name is not an error", length(rs_candidates(9L)$other) == 0 && identical(rs_candidates(9L)$own, 8L))
  expect("candidates: a first run of a copied Build has no results of its own and still finds the other Build's", { STAGE <- "5 - x"; x <- rs_candidates(14L); identical(x$own, 12L) && identical(x$other, 8L) })
  # which records are checked: each once, the copy of a record counts as the record (rec$result), and the looking stops when enough differ
  .rs$t0 <- Sys.time(); tried <- integer(); recs <- list(`14` = list(result = 8L), `12` = list(result = 8L), `8` = list(result = 8L), `30` = list(result = 30L), `31` = list(result = 31L))
  rs_read_record <- function(L, id) recs[[as.character(id)]]
  rs_changed <- function(rec) { tried <<- c(tried, rec$result); if (identical(rec$result, good)) NULL else "a table changed" }
  rs_replay <- function(rec, id) { copied <<- id; NULL }
  st <- new.env(); st$why <- character(); st$seen <- integer(); good <- 0L; copied <- NA
  expect("looking: three results that hold one record are one check", !rs_look(NULL, c(14L, 12L, 8L), 12L, 6L, TRUE, st) && identical(tried, 8L) && length(st$why) == 1 && grepl("another Build scenario", st$why))
  good <- 30L; tried <- integer()
  expect("looking: a record seen before is not checked again, and a matching one is copied", rs_look(NULL, c(8L, 30L, 31L), 12L, 6L, TRUE, st) && identical(tried, 30L) && identical(copied, 30L))
  st$why <- c("a", "b", "c"); tried <- integer(); expect("looking: stops once enough results differ", !rs_look(NULL, 31L, 12L, 3L, FALSE, st) && !length(tried))
  st$why <- character(); expect("looking: a result with no record is passed over", !rs_look(NULL, c(99L, 31L), 12L, 6L, FALSE, st) && identical(tried, 31L) && !grepl("another", st$why))
# ---- the package defaults a stage read (package.xml stood in for) ----
pkgdef <- list(GrowthOptions = list(Penalty = 0.01, MaximumAge = 300L, FiaDraws = NA_integer_), BuildOptions = list(SiteProductivity = 1L, Resolution = 30L), DataSource = list(PrismFolder = NA_character_, FiaDataMartFolder = "fia"))
sheet_defaults <- function(name, quiet = FALSE) pkgdef[[name]]
.rs$defaults <- list(); rs_note_defaults("GrowthOptions"); rs_note_defaults("BuildOptions", "SiteProductivity"); rs_note_defaults("BuildOptions", "SiteProductivity"); rs_note_defaults("DataSource", c("PrismFolder", "FiaDataMartFolder"))
noted <- unname(.rs$defaults); same <- function() all(vapply(noted, function(d) identical(rs_default_sig(d$name, d$cols), d$sig), TRUE))
expect("defaults: a sheet and its columns are noted once", length(noted) == 3 && same())
keep <- pkgdef; pkgdef$BuildOptions$Resolution <- 90L; pkgdef$ClimateOptions <- list(PrismGrid = 1L); pkgdef$DataSource$Loca2Folder <- "x"
expect("defaults: a default the stage did not read does not count (another column, another sheet, a new data source)", same())
pkgdef <- keep; pkgdef$BuildOptions$SiteProductivity <- 2L; expect("defaults: a changed default of a column read counts", !same())
pkgdef <- keep; pkgdef$GrowthOptions$Penalty <- 0.02; expect("defaults: a changed default of a sheet read whole counts", !same())
pkgdef <- keep; pkgdef$GrowthOptions$RunDraws <- NA_integer_; expect("defaults: a column with no default added to a sheet read whole does not count", same())
pkgdef <- keep; pkgdef$GrowthOptions$RunDraws <- 5L; expect("defaults: a column with a default added to a sheet read whole counts", !same())
pkgdef <- keep; pkgdef$BuildOptions$SiteProductivity <- 2L; pkgdef$GrowthOptions$Penalty <- 0.02; pkgdef$GrowthOptions$RunDraws <- 5L; pkgdef$DataSource$FiaDataMartFolder <- NA_character_
expect("defaults: the option whose default changed is named, and only it", identical(lapply(noted, rs_default_diff), list(c("Penalty", "RunDraws"), "SiteProductivity", "FiaDataMartFolder")))
pkgdef <- keep; pkgdef$GrowthOptions <- rev(pkgdef$GrowthOptions); expect("defaults: the order of the columns does not count", same())
pkgdef <- keep; pkgdef$DataSource$FiaDataMartFolder <- NA_character_; expect("defaults: a default path taken away counts", !same())
pkgdef <- keep; .rs$on <- FALSE; .rs$defaults <- list(); rs_note_defaults("GrowthOptions"); expect("defaults: nothing is noted with the record off", !length(.rs$defaults)); .rs$on <- TRUE
expect("defaults: a sheet the package does not have", rs_default_sig("NoSuchSheet") == "none")

} else cat("skipped: the library file checks (RSQLite is not installed)\n")

unlink(tmp, recursive = TRUE)
cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
