# =============================================================================
# unit-sheet-read.R - a sheet read from the library file as rsyncrosim's datasheet() gives it (src/sheet-read.R)
# =============================================================================
# Plain R, no SyncroSim: a made-up SQLite library, and the column lists SyncroSim would give for its sheets. The rules checked here
# (names for lookup ids, labels for choices, TRUE/FALSE, 15 significant digits, file paths, the export's row order, what read.csv
# does to text) were each found by comparing with rsyncrosim on a Kitsap test library, where all 67 sheets the Build stages read
# came out identical (branch build-speed, 2026-12-08).
# Usage: Rscript tests/unit-sheet-read.R
# =============================================================================
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
ok <- 0; bad <- 0
expect <- function(what, cond, detail = "") { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, detail, "\n") } }
if (!requireNamespace("RSQLite", quietly = TRUE)) { cat("RSQLite is not installed: nothing checked\n"); quit(status = 0) }
source(file.path(pkg, "src", "sheet-read.R"))
tmp <- file.path(tempdir(), "unit-sheet-read"); unlink(tmp, recursive = TRUE); dir.create(tmp); lib <- file.path(tmp, "a library.ssim")
con <- DBI::dbConnect(RSQLite::SQLite(), lib)
DBI::dbExecute(con, "create table x_Class (ClassId integer primary key, ProjectId integer, Name text)")
DBI::dbExecute(con, "insert into x_Class values (5, 1, 'Miami-Dade'), (6, 1, 'Miami Ohio'), (7, 1, 'alder'), (8, 2, 'Other project')")
DBI::dbExecute(con, "create table x_Rate (RateId integer primary key, ScenarioId integer, ClassId integer, Code text, Value double, Keep integer, Method integer, MapFileName text, Hidden integer)")
DBI::dbExecute(con, "insert into x_Rate values (1, 3, 5, '007', 0.60165246000000006, -1, 2, 'b.tif', 1), (2, 3, 6, '1.50', 2, 0, 1, NULL, 1), (3, 3, NULL, '12', NULL, -1, NULL, 'a.tif', 1), (4, 3, 7, '3', 1, NULL, 1, '', 1), (5, 9, 5, 'x', 9, 0, 1, NULL, 1)")
DBI::dbExecute(con, "create table x_Opt (OptId integer primary key, ScenarioId integer, Label text, Extra double)")
DBI::dbExecute(con, "insert into x_Opt values (1, 3, 'TRUE', NULL), (2, 3, 'T', NULL)")
DBI::dbDisconnect(con)
col <- function(name, type, valType = "AnyValue", formula1 = "N/A", optional = "No", visible = "Yes", ext = "No") data.frame(name = name, type = type, optional = optional, visible = visible, valType = valType, valCond = "N/A", formula1 = formula1, formula2 = "N/A", isExternalFile = ext, stringsAsFactors = FALSE)
sheets <- data.frame(scope = c("Project", "Scenario", "Scenario"), package = "x", name = c("x_Class", "x_Rate", "x_Opt"), displayName = c("Class", "Rate", "Opt"), isSingle = "No", valueMember = c("ClassId", "", ""), displayMember = c("Name", "", ""), stringsAsFactors = FALSE)
rate <- rbind(col("RateId", "Integer"), col("ClassId", "Integer", "DataSheet", "x_Class"), col("Code", "String"), col("Value", "Double", "Decimal", optional = "Yes"), col("Keep", "Boolean"),
              col("Method", "Integer", "List", "1:First way|2:Second way"), col("MapFileName", "String", ext = "Yes"), col("Hidden", "Integer", visible = "No"))
M <- list(cols = rate, sheets = sheets)
r <- sheet_read(lib, "x_Rate", 3, 1, M)
expect("only the scenario's rows, without the key, the scenario and columns not shown", is.data.frame(r) && nrow(r) == 4 && identical(names(r), c("ClassId", "Code", "Value", "Keep", "Method", "MapFileName")))
expect("rows are sorted on every column, a missing value first, a hyphen counting last", identical(r$ClassId, c(NA, "alder", "Miami Ohio", "Miami-Dade")), paste(r$ClassId, collapse = " | "))
expect("a lookup id is the name behind it, as text", is.character(r$ClassId))
expect("text that reads as numbers comes back as read.csv would give it", identical(r$Code, c("12", "3", "1.5", "7")), paste(r$Code, collapse = " | "))
expect("a number is given to 15 significant digits, as the export writes it", is.double(r$Value) && identical(r$Value, c(NA, 1, 2, 0.60165245999999994)))
expect("a Yes/No column is TRUE/FALSE", identical(r$Keep, c(TRUE, NA, FALSE, TRUE)))
expect("a choice is its label", identical(r$Method, c(NA, "First way", "First way", "Second way")))
want <- paste(gsub("/", "\\", paste0(normalizePath(lib, winslash = "/"), ".data"), fixed = TRUE), "Scenario-3", "x_Rate", c("a.tif", "b.tif"), sep = "\\")
expect("a file is its path in the library's data folder, and no file is missing", identical(r$MapFileName, c(want[1], NA, NA, want[2])), paste(r$MapFileName, collapse = " | "))
p <- sheet_read(lib, "x_Class", NA, 1, list(cols = rbind(col("ClassId", "Integer"), col("Name", "String")), sheets = sheets))
expect("a project sheet gives that project's rows", identical(p$Name, c("alder", "Miami Ohio", "Miami-Dade")) && identical(names(p), "Name"))
e <- sheet_read(lib, "x_Rate", 4, 1, M)
expect("a scenario with no rows gives no rows, with every column of its kind", nrow(e) == 0 && identical(names(e), names(r)) && is.numeric(e$Value) && is.character(e$Code))
o <- sheet_read(lib, "x_Rate", 9, 1, M, optional = FALSE)
expect("without optional, an optional column with no data is kept only when it has data", "Value" %in% names(o) && !"Value" %in% names(sheet_read(lib, "x_Rate", 3, 1, list(cols = rate, sheets = sheets), optional = FALSE)[0, c("ClassId"), drop = FALSE]))
t1 <- sheet_read(lib, "x_Opt", 3, 1, list(cols = rbind(col("OptId", "Integer"), col("Label", "String"), col("Extra", "Double", "Decimal", optional = "Yes")), sheets = sheets))
expect("text that reads as TRUE/FALSE comes back as read.csv would give it", identical(t1$Label, c("TRUE", "TRUE")) && all(is.na(t1$Extra)))
expect("without optional, a column with no data at all is left out", identical(names(sheet_read(lib, "x_Opt", 3, 1, list(cols = rbind(col("OptId", "Integer"), col("Label", "String"), col("Extra", "Double", "Decimal", optional = "Yes")), sheets = sheets), optional = FALSE)), "Label"))
# not answered: the caller reads through rsyncrosim
expect("a scenario sheet asked of a project is not answered", is.null(sheet_read(lib, "x_Rate", NA, 1, M)))
expect("a sheet SyncroSim does not list is not answered", is.null(sheet_read(lib, "x_None", 3, 1, M)))
M2 <- M; M2$cols$type[M2$cols$name == "Code"] <- "Date"; expect("a column of a kind not handled is not answered", is.null(sheet_read(lib, "x_Rate", 3, 1, M2)))
M3 <- M; M3$cols$formula1[M3$cols$name == "Method"] <- "1:First way"; expect("a choice with no label is not answered", is.null(sheet_read(lib, "x_Rate", 3, 1, M3)))
con <- DBI::dbConnect(RSQLite::SQLite(), lib); DBI::dbExecute(con, "insert into x_Rate values (6, 11, 99, 'y', 1, 0, 1, NULL, 1)"); DBI::dbDisconnect(con)
expect("a lookup id with no row is not answered", is.null(sheet_read(lib, "x_Rate", 11, 1, M)))
# what SyncroSim says of the columns is asked once and kept in a file
asked <- 0; key <- list("unit-sheet-read", Sys.getpid(), as.numeric(Sys.time())); unlink(sheet_meta_file(key))
m1 <- sheet_meta("x_Rate", key, function(n) { asked <<- asked + 1; rate }, function() { asked <<- asked + 1; sheets }); m2 <- sheet_meta("x_Rate", key, function(n) stop("asked again"), function() stop("asked again"))
expect("a sheet's columns are asked once in a stage", asked == 2 && identical(m1, m2))
sheet_meta_save(); .sheet_meta$key <- NULL; m3 <- sheet_meta("x_Rate", key, function(n) stop("asked again"), function() stop("asked again"))
expect("and not at all by the next stage, which reads the kept file", identical(m3$cols, rate) && identical(m3$sheets, sheets))
expect("another version of the packages asks again", { n0 <- asked; sheet_meta("x_Rate", c(key, "new"), function(n) { asked <<- asked + 1; rate }, function() { asked <<- asked + 1; sheets }); asked == n0 + 2 })
unlink(sheet_meta_file(key))
sh <- paste(readLines(file.path(pkg, "src", "shared.R"), warn = FALSE), collapse = "\n")
expect("a stage's read tries the library file first, and only for lookupsAsFactors = FALSE", grepl("r <- rs_direct(a)", sh, fixed = TRUE) && grepl("!identical(ex$lookupsAsFactors, FALSE)", sh, fixed = TRUE))
expect("a change to sheet-read.R runs every stage again", grepl('"datahome.R", "sheet-read.R"', paste(readLines(file.path(pkg, "src", "resume.R"), warn = FALSE), collapse = "\n"), fixed = TRUE))
cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
