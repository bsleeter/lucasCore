# =============================================================================
# unit-stage-time.R - the "time:" lines a Build stage logs at its end (src/shared.R: tm_lines, tm_report; src/resume.R)
# =============================================================================
# Plain R, no SyncroSim: the definitions are evaluated alone (shared.R needs a running scenario). Checks that reads, repeats and
# saves are counted as the stage made them, and that every way a stage ends logs its time.
# Usage: Rscript tests/unit-stage-time.R
# =============================================================================
suppressPackageStartupMessages(library(data.table))
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
ok <- 0; bad <- 0
expect <- function(what, cond, detail = "") { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, detail, "\n") } }
ex <- parse(file.path(pkg, "src", "shared.R"), keep.source = FALSE)
for (e in ex) { s <- deparse(e, width.cutoff = 500L)[1]; if (any(startsWith(s, paste0(c("tm_secs", "tm_call", "tm_lines", ".tm"), " <-")))) eval(e, globalenv()) }
sh <- paste(readLines(file.path(pkg, "src", "shared.R"), warn = FALSE), collapse = "\n"); rs <- paste(readLines(file.path(pkg, "src", "resume.R"), warn = FALSE), collapse = "\n")

calls <- list(list(kind = "read", name = "lucasCore_DataSource", scope = "prj", secs = 5), list(kind = "read", name = "lucasCore_DataSource", scope = "prj", secs = 4),
              list(kind = "read", name = "lucasCore_BuildOptions", scope = "scn", secs = 6), list(kind = "read", name = "lucasCore_BuildOptions", scope = "scenario:7", secs = 3),
              list(kind = "save", name = "stsim_FlowPathway", scope = "scn", secs = 7))
l <- tm_lines("3 Carbon Flows", calls, c(20, 95), 8, 12, 30, 2, 140)
expect("the first line gives the total and its parts", grepl("^3 Carbon Flows time: 140 s in R \\(start and packages 8, SyncroSim session 12, looking for an earlier result 30\\)", l[1]))
expect("reads are counted, and a repeat is the same sheet of the same object read again", grepl("4 sheet reads 18 s, 1 of them repeats 4 s; 0 more reads answered from a sheet already read; 1 saves 7 s; record keeping 2 s", l[1], fixed = TRUE), l[1])
expect("reads answered from a sheet already read are counted", grepl("; 6 more reads answered from a sheet already read;", tm_lines("3 Carbon Flows", calls, c(20, 95), 8, 12, 30, 2, 140, 6L)[1], fixed = TRUE))
expect("the progress steps are listed in order", identical(l[2], "3 Carbon Flows time: seconds to each progress step 20, 95"))
expect("the sheets that took most are named without their package prefix, slowest first", grepl("most seconds in read DataSource 9 s (2); read BuildOptions 9 s (2); save FlowPathway 7 s (1)", l[3], fixed = TRUE) ||
       grepl("most seconds in read BuildOptions 9 s (2); read DataSource 9 s (2); save FlowPathway 7 s (1)", l[3], fixed = TRUE), l[3])
l0 <- tm_lines("0 Stock-Flow Definitions", list(), numeric(), 5, 10, 1, 0, 16)
expect("a stage with no reads, saves or steps logs one line", length(l0) == 1 && grepl("0 sheet reads 0 s, 0 of them repeats 0 s; 0 more reads", l0, fixed = TRUE) && grepl("0 saves 0 s", l0, fixed = TRUE))

expect("a read and a save through the wrappers are timed", grepl('tm_call("read", a, t)', sh, fixed = TRUE) && grepl('tm_call("save", list(ssimObject, name), t)', sh, fixed = TRUE))

# ---- read once: a sheet is read through rsyncrosim a single time in a stage's process (rs_datasheet) ----------------------------
for (e in ex) { s <- deparse(e, width.cutoff = 500L)[1]; if (any(startsWith(s, paste0(c("rs_key", "rs_forget", "rs_datasheet"), " <-")))) eval(e, globalenv()) }
.tm$kept <- new.env(); .tm$hits <- 0L; .tm$calls <- list(); .tm$direct <- 0L
rs_direct <- function(a) NULL   # (the read from the library file has its own test, tests/unit-sheet-read.R: here every read goes through rsyncrosim)
.rs <- new.env(); .rs$md5 <- new.env(); source(file.path(pkg, "src", "resume.R"))   # rs_call, rs_scope
rs_scope <- function(obj) { cl <- class(obj)[1]; if (cl == "Scenario") { if (obj$id == 1) "scn" else sprintf("scenario:%d", obj$id) } else if (cl == "Project") "prj" else NA_character_ }   # (stand-ins for the SyncroSim objects)
n_read <- 0; sheets <- list(A = data.frame(x = 1:2, y = c("a", "b")), B = data.frame(z = 3))
fake <- function(ssimObject, name, ...) { n_read <<- n_read + 1; if (is.null(name)) return(names(sheets)); sheets[[name]] }
unlockBinding("datasheet", asNamespace("rsyncrosim")); assign("datasheet", fake, envir = asNamespace("rsyncrosim"))
S <- structure(list(id = 1), class = "Scenario"); S2 <- structure(list(id = 7), class = "Scenario"); P <- structure(list(id = 1), class = "Project")
r1 <- rs_datasheet(S, "A", optional = TRUE, lookupsAsFactors = FALSE); r2 <- rs_datasheet(S, "A", lookupsAsFactors = FALSE, optional = TRUE); r3 <- rs_datasheet(S, name = "A", optional = TRUE, lookupsAsFactors = FALSE)
expect("the same sheet of the same object is read once, however the arguments are ordered or named", n_read == 1 && identical(r1, r2) && identical(r1, r3) && .tm$hits == 2L)
rs_datasheet(S, "A"); rs_datasheet(S2, "A", optional = TRUE, lookupsAsFactors = FALSE); rs_datasheet(P, "A", optional = TRUE, lookupsAsFactors = FALSE); rs_datasheet(S, "B", optional = TRUE, lookupsAsFactors = FALSE)
expect("other arguments, another scenario, the project and another sheet are each a read of their own", n_read == 5)
sheets$A <- data.frame(x = 9L, y = "z"); r4 <- rs_datasheet(S, "A", optional = TRUE, lookupsAsFactors = FALSE)
expect("a kept sheet is given as it was read", identical(r4, r1) && n_read == 5)
rs_forget("A"); r5 <- rs_datasheet(S, "A", optional = TRUE, lookupsAsFactors = FALSE); rs_datasheet(S, "B", optional = TRUE, lookupsAsFactors = FALSE)
expect("after the sheet is saved it is read again, and other sheets stay kept", identical(r5$x, 9L) && n_read == 6)
x <- data.table::as.data.table(rs_datasheet(S, "A", optional = TRUE, lookupsAsFactors = FALSE)); x[, x := 0L]
expect("a caller that changes its table does not change the kept sheet", identical(rs_datasheet(S, "A", optional = TRUE, lookupsAsFactors = FALSE)$x, 9L))
rs_datasheet(S, NULL); rs_datasheet(S, NULL)
expect("a call that names no single sheet is not kept", n_read == 8)
# ---- column lists asked once: which console questions are kept (rs_meta_keep) ---------------------------------------------------
for (e in ex) { s <- deparse(e, width.cutoff = 500L)[1]; if (any(startsWith(s, paste0(c("rs_meta_tokens", "rs_meta_keep", "rs_meta_once", "rs_meta_key"), " <-")))) eval(e, globalenv()) }
expect("the version, the installed packages and a library's packages are asked once in a stage", rs_meta_once(list(version = NULL)) && rs_meta_once("--installed") && rs_meta_once(c("installed", "csv")) && rs_meta_once(c("list", "packages", "csv", "lib=a.ssim")) &&
       !rs_meta_once(c("list", "scenarios", "csv", "lib=a.ssim")) && !rs_meta_once(list(install = "x.ssimpkg")) && !rs_meta_once(list(list = NULL, columns = NULL, lib = "a", sheet = "x_y")))
expect("a kept column list is kept by the question without the library's path", identical(rs_meta_key(list(list = NULL, columns = NULL, lib = "a.ssim", sheet = "x_y")), rs_meta_key(list(list = NULL, columns = NULL, lib = "b/job-1.ssim", sheet = "x_y"))) &&
       identical(rs_meta_key(c("list", "columns", "csv", "lib=a.ssim", "sheet=x_y")), rs_meta_key(c("list", "columns", "csv", "lib=c.ssim", "sheet=x_y"))) && !identical(rs_meta_key(c("list", "columns", "csv", "lib=a.ssim", "sheet=x_y")), rs_meta_key(c("list", "columns", "csv", "lib=a.ssim", "sheet=x_z"))))
expect("a sheet's column list is kept, in both forms rsyncrosim asks it", rs_meta_keep(list(list = NULL, columns = NULL, allprops = NULL, csv = NULL, lib = "a b.ssim", sheet = "stsim_Stratum")) &&
       rs_meta_keep(c("list", "columns", "csv", "lib=a b.ssim", "sheet=stsim_Stratum")))
expect("the list of datasheets is kept", rs_meta_keep(c("list", "datasheets", "csv", "includesys", "lib=a.ssim")) && rs_meta_keep(list(lib = "a.ssim", list = NULL, datasheets = NULL, includesys = NULL)))
expect("an export, a scenario's data sources and a scenario list are asked every time", !rs_meta_keep(list(export = NULL, lib = "a.ssim", sheet = "stsim_Stratum", file = "x.csv", sid = 5)) &&
       !rs_meta_keep(list(list = NULL, datasources = NULL, lib = "a.ssim", sid = 5)) && !rs_meta_keep(c("list", "scenarios", "csv", "lib=a.ssim")) && !rs_meta_keep(list(list = NULL, columns = NULL, lib = "a.ssim", sheet = "x_y", sid = 3)))
expect("saveDatasheet drops what was kept of the sheet before it writes", grepl("rs_forget(name); t <- Sys.time(); r <- rsyncrosim::saveDatasheet(", sh, fixed = TRUE))
expect("read_data_sources and the reuse check read through rs_datasheet too", grepl("rs_datasheet(prj, ds(\"DataSource\")", sh, fixed = TRUE) && grepl("do.call(rs_datasheet,", rs, fixed = TRUE))
expect("a stage that ran logs its time when it ends", grepl("stage_done <- function() { on.exit(tm_report())", rs, fixed = TRUE))
expect("a copied stage logs its time before it quits, and its saves are timed", grepl("if (isTRUE(done)) { tm_report(); quit(", rs, fixed = TRUE) && grepl('tm_call("save", list(scn, w$name), t)', rs, fixed = TRUE))
expect("the time lines are not kept in the stage's record", grepl("rsyncrosim::updateRunLog(l)", sh, fixed = TRUE))
# ---- the lattice sent to parallel workers as what defines it (lattice_spec, lattice_from) ----------------------------------------
if (requireNamespace("terra", quietly = TRUE)) {
  for (e in ex) { s <- deparse(e, width.cutoff = 500L)[1]; if (any(startsWith(s, paste0(c("lattice_spec", "lattice_from"), " <-")))) eval(e, globalenv()) }
  for (res in c(900, 150, 30)) { L <- terra::rast(terra::ext(-2355030.67, -2355030.67 + 1234567, 269687.9, 269687.9 + 987654), resolution = 1); L <- terra::rast(terra::vect(terra::ext(L), crs = "EPSG:5070"), res = res); terra::crs(L) <- "EPSG:5070"
    s <- lattice_spec(L); M <- lattice_from(s)
    expect(sprintf("the lattice a worker makes is the lattice it was made from (%d m)", res), terra::compareGeom(L, M, stopOnError = FALSE) && identical(as.vector(terra::ext(L)), as.vector(terra::ext(M))) && identical(terra::res(L), terra::res(M)) && identical(dim(L), dim(M)) && !terra::hasValues(M))
    expect(sprintf("and what is sent is small (%d m)", res), as.numeric(object.size(s)) < 1e5) }
  expect("stage 5's workers are sent the lattice's definition, and send nothing back from their set-up", { s5 <- paste(readLines(file.path(pkg, "src", "5-initial-conditions.R"), warn = FALSE), collapse = "\n")
    !grepl("wrap(L)", s5, fixed = TRUE) && grepl("terraOptions(memfrac = f, progress = 0); NULL }", s5, fixed = TRUE) })
}
cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
