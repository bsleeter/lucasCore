# =============================================================================
# shared.R - helpers used by every lucasCore transformer
# =============================================================================
suppressPackageStartupMessages({ library(rsyncrosim); library(data.table) })

# SyncroSim Studio points PROJ at its own bundled database, which terra's newer PROJ cannot read (every projection then fails
# with "Cannot find coordinate operations"). The console does not set it. Same fix as lucasFireC2F.
# (the path may be the 8.3 short form, C:/PROGRA~1/SYNCRO~1, so match case-insensitively on "syncro"). Parallel workers call it too.
clear_syncrosim_proj <- function() { for (v in c("PROJ_LIB", "PROJ_DATA", "GDAL_DATA")) if (grepl("syncro", tolower(Sys.getenv(v)), fixed = TRUE)) Sys.unsetenv(v)
  # and no datum grids from the internet: on a colleague's machine (2026-11-10) PROJ reached for cdn.proj.org, could not, and stage 7's
  # reprojection to lon/lat came back empty ("[ext] invalid extent"). PROJ then uses the grids installed with it, or its standard
  # shift (about a metre between NAD83 and WGS84), the same on every machine
  Sys.setenv(PROJ_NETWORK = "OFF"); if (requireNamespace("terra", quietly = TRUE)) invisible(utils::capture.output(try(terra::projNetwork(FALSE), silent = TRUE)))
  if ("sf" %in% loadedNamespaces()) invisible(try(sf::sf_proj_network(FALSE), silent = TRUE)) }
clear_syncrosim_proj()

PKG <- "lucasCore"
ds  <- function(name) paste0(PKG, "_", name)

# datasheet reads retry: the console occasionally fails a read with "Object reference not set to an instance of an object"
# (rs_datasheet is the read itself; datasheet() also notes it for the Build's reuse of stages, src/resume.R)
.rs <- new.env(); .rs$on <- FALSE; .rs$ok <- TRUE; .rs$files <- character(); .rs$md5 <- new.env(); .rs$written <- character()
# ---- where a stage's time goes (branch build-speed, 2026-12-08) -----------------------------------------------------------------
# Every stage logs one "time:" entry at its end (tm_report): the seconds R took to start and load its packages, to open the SyncroSim
# session, to look for an earlier result to copy, in sheet reads and saves through rsyncrosim (each starts the SyncroSim console,
# seconds a call whatever the sheet's size), in keeping the record for a later Build, and between the stage's progress steps. A read
# counts as a repeat when the stage had read that sheet of that object before. The lines are not part of the stage's record, so a
# copied stage logs its own time, not the time of the run it was copied from.
.tm <- new.env(); .tm$t0 <- Sys.time(); .tm$start <- proc.time()[["elapsed"]]; .tm$calls <- list(); .tm$steps <- numeric(); .tm$note <- 0; .tm$look <- 0; .tm$copy <- 0; .tm$session <- 0; .tm$done <- FALSE; .tm$kept <- new.env(); .tm$hits <- 0L
tm_secs <- function(t) as.numeric(difftime(Sys.time(), t, units = "secs"))
# For the developer: with the environment variable LUCAS_PROFILE set to a folder, a stage writes R's sampling profile of itself there
# (<script>-<process id>.out, read with summaryRprof()), to see where the stage's own time goes
if (nzchar(Sys.getenv("LUCAS_PROFILE"))) tryCatch({ options(keep.source = TRUE); dir.create(Sys.getenv("LUCAS_PROFILE"), showWarnings = FALSE, recursive = TRUE)
  Rprof(file.path(Sys.getenv("LUCAS_PROFILE"), sprintf("%s-%d.out", sub("[.]R$", "", basename(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))), Sys.getpid())), interval = 0.05, line.profiling = TRUE)
  .tm$prof <- TRUE }, error = function(e) NULL)
tm_call <- function(kind, a, t) { s <- tm_secs(t)
  cl <- tryCatch(rs_call(a), error = function(e) list()); nm <- cl$name; nm <- if (is.character(nm) && length(nm) == 1 && !is.na(nm)) nm else "(several sheets)"
  sc <- tryCatch(rs_scope(cl$ssimObject), error = function(e) NA_character_); if (length(sc) != 1 || is.na(sc)) sc <- "?"
  .tm$calls[[length(.tm$calls) + 1]] <- list(kind = kind, name = nm, scope = sc, secs = s); invisible() }
tm_lines <- function(stage, calls, steps, start, session, look, note, total, hits = 0L) {
  cl <- if (length(calls)) data.table::rbindlist(calls) else data.table::data.table(kind = character(), name = character(), scope = character(), secs = numeric())
  rd <- cl[kind == "read"]; sv <- cl[kind == "save"]; rp <- duplicated(rd[, .(scope, name)])
  out <- sprintf("%s time: %.0f s in R (start and packages %.0f, SyncroSim session %.0f, looking for an earlier result %.0f); %d sheet reads %.0f s, %d of them repeats %.0f s; %d more reads answered from a sheet already read; %d saves %.0f s; record keeping %.0f s",
                 stage, total, start, session, look, nrow(rd), sum(rd$secs), sum(rp), sum(rd$secs[rp]), hits, nrow(sv), sum(sv$secs), note)
  if (length(steps)) out <- c(out, sprintf("%s time: seconds to each progress step %s", stage, paste(sprintf("%.0f", steps), collapse = ", ")))
  if (nrow(cl)) { top <- cl[, .(n = .N, secs = sum(secs)), by = .(kind, name)][order(-secs)][seq_len(min(.N, 8))]
    out <- c(out, sprintf("%s time: most seconds in %s", stage, paste(sprintf("%s %s %.0f s (%d)", top$kind, sub("^(stsim|lucasCore)_", "", top$name), top$secs, top$n), collapse = "; "))) }
  out }
tm_report <- function() { if (isTRUE(.tm$done)) return(invisible()); .tm$done <- TRUE; if (isTRUE(.tm$prof)) Rprof(NULL)
  tryCatch({ st <- if (exists("STAGE")) STAGE else "stage"
    tm_part(); for (l in c(tm_parts_line(st, .tm$parts), tm_lines(st, .tm$calls, .tm$steps, .tm$start, .tm$session, .tm$look, .tm$note, .tm$start + tm_secs(.tm$t0), .tm$hits))) rsyncrosim::updateRunLog(l)
    if (exists("sheet_meta_save", mode = "function")) sheet_meta_save(); rs_meta_save()
    if (length(.tm$cmds)) { cm <- do.call(rbind, .tm$cmds); cm <- cm[order(-cm[, "secs"]), , drop = FALSE]
      rsyncrosim::updateRunLog(sprintf("%s time: the SyncroSim console was started %d times, %.0f s: %s", st, sum(cm[, "n"]), sum(cm[, "secs"]), paste(sprintf("%s %d (%.0f s)", rownames(cm), cm[, "n"], cm[, "secs"]), collapse = "; "))) }
    rsyncrosim::updateRunLog(sprintf("%s time: %d of the sheet reads were from the library file; %d column lists answered from one already asked%s", st, .tm$direct, .tm$meta_hits,
                                     if (length(.tm$close)) sprintf("; closing its record for a later Build: %s", paste(sprintf("%s %.0f s", names(.tm$close), unlist(.tm$close)), collapse = ", ")) else "")) },
           error = function(e) NULL); invisible() }
# a progress step marks the time (the stages call progressBar() between their parts)
progressBar <- function(...) { a <- list(...); if (!length(a) || identical(a$type, "step")) .tm$steps <- c(.tm$steps, .tm$start + tm_secs(.tm$t0)); rsyncrosim::progressBar(...) }
# a part of a stage, timed: tm_part("name") starts one and ends the one before; the log gets the seconds in each (2026-12-08)
.tm$parts <- list(); .tm$part <- NULL
tm_part <- function(name = NULL) { now <- proc.time()[["elapsed"]]; if (!is.null(.tm$part)) .tm$parts[[.tm$part$name]] <- sum(.tm$parts[[.tm$part$name]], now - .tm$part$t)
  .tm$part <- if (is.null(name)) NULL else list(name = name, t = now); invisible() }
tm_parts_line <- function(stage, parts) if (length(parts)) sprintf("%s time: seconds in each part: %s", stage, paste(sprintf("%s %.0f", names(parts), unlist(parts)), collapse = "; "))
# cols: the columns the caller uses. It is given those columns only, and a Build stage then depends on them alone (src/resume.R):
# a change to another column of the sheet does not run the stage again
datasheet <- function(..., cols = NULL) { r <- rs_datasheet(...)
  if (!is.null(cols) && is.data.frame(r)) r <- r[, intersect(names(r), cols), drop = FALSE]
  if (isTRUE(.rs$on)) { t <- Sys.time(); tryCatch(rs_note_read(list(...), r, cols), error = function(e) rs_off(conditionMessage(e))); .tm$note <- .tm$note + tm_secs(t) }; r }
# Read once (branch build-speed, 2026-12-08): a read through rsyncrosim starts the SyncroSim console several times, about 8 seconds
# a sheet whatever its size (stage 3 on a Kitsap test library: 44 reads, 339 of its 737 seconds, 12 of them of a sheet it had read).
# A sheet read once is therefore kept for the life of the stage's process, by the object it was read from, its name and the other
# arguments of the read (cols is not one: the whole sheet is kept, and each caller is given its columns). A save of a sheet through
# saveDatasheet() below drops what was kept of it, so a read after a write is a read again.
rs_key <- function(a) tryCatch({ cl <- rs_call(a); nm <- cl$name; if (!is.character(nm) || length(nm) != 1 || is.na(nm)) return(NULL)
  sc <- rs_scope(cl$ssimObject); if (length(sc) != 1 || is.na(sc)) return(NULL); ex <- cl$extra; if (length(ex) && !is.null(names(ex))) ex <- ex[order(names(ex))]
  paste(sc, nm, digest::digest(ex, algo = "md5"), sep = "|") }, error = function(e) NULL)
rs_forget <- function(name) { k <- ls(.tm$kept, all.names = TRUE); if (length(k) && is.character(name)) rm(list = k[vapply(strsplit(k, "|", fixed = TRUE), `[`, "", 2) %in% name], envir = .tm$kept); invisible() }
rs_datasheet <- function(...) { a <- list(...); key <- rs_key(a)
  if (!is.null(key) && exists(key, envir = .tm$kept, inherits = FALSE)) { .tm$hits <- .tm$hits + 1L; return(get(key, envir = .tm$kept, inherits = FALSE)) }
  t <- Sys.time()
  r <- rs_direct(a)   # (from the library file when it is a plain read: below)
  if (!is.null(r)) { .tm$direct <- .tm$direct + 1L; tm_call("read", a, t); if (!is.null(key)) assign(key, r, envir = .tm$kept); return(r) }
  for (k in 1:3) { r <- tryCatch(rsyncrosim::datasheet(...), error = function(e) e)
    if (!inherits(r, "error")) { tm_call("read", a, t); if (!is.null(key) && is.data.frame(r)) assign(key, r, envir = .tm$kept); return(r) }
    if (k < 3) { message("datasheet read failed (", conditionMessage(r), "); retrying"); Sys.sleep(3 * k) } }
  stop(r) }
# Read from the library file (2026-12-08, src/sheet-read.R): the plain read every stage makes - one sheet of a scenario, project or
# library, lookupsAsFactors = FALSE, no argument but optional - is answered from the SQLite file as rsyncrosim would answer it, with
# no start of the console. NULL (any other read, a sheet the file cannot answer for, an error) reads through rsyncrosim as before.
# The environment variable LUCAS_DIRECT_READS=0 turns it off; =check reads both ways, gives rsyncrosim's and logs a sheet that differs.
.tm$direct <- 0L
rs_direct <- function(a) { mode <- Sys.getenv("LUCAS_DIRECT_READS", "1"); if (identical(mode, "0")) return(NULL)
  r <- tryCatch({ cl <- rs_call(a); nm <- cl$name; ex <- cl$extra; obj <- cl$ssimObject
    if (!is.character(nm) || length(nm) != 1 || is.na(nm) || is.null(names(ex)) && length(ex) || !all(names(ex) %in% c("optional", "lookupsAsFactors")) || !identical(ex$lookupsAsFactors, FALSE)) return(NULL)
    k <- class(obj)[1]; if (!k %in% c("Scenario", "Project", "SsimLibrary")) return(NULL)
    if (!exists("sheet_read", mode = "function")) source(file.path(env$PackageDirectory, "src", "sheet-read.R"))
    f <- rsyncrosim::filepath(obj); ss <- rsyncrosim::session(obj); ns <- asNamespace("rsyncrosim"); cmd <- get("command", envir = ns); dfs <- get(".dataframeFromSSim", envir = ns)
    if (is.null(.tm$meta_key)) { con <- DBI::dbConnect(RSQLite::SQLite(), f, flags = RSQLite::SQLITE_RO); pk <- tryCatch(DBI::dbGetQuery(con, "select * from core_Package"), finally = DBI::dbDisconnect(con))
      sig <- function(p) { i <- file.info(p); paste(i$size, as.numeric(i$mtime)) }   # the packages of the library and their versions, this package's sheets, and the console
      .tm$meta_key <- list(pk, sig(file.path(env$PackageDirectory, "package.xml")), sig(file.path(rsyncrosim::filepath(ss), "SyncroSim.Console.exe"))) }
    meta <- sheet_meta(nm, .tm$meta_key, function(n) dfs(cmd(c("list", "columns", "csv", paste0("lib=", f), paste0("sheet=", n)), ss)), function() dfs(cmd(c("list", "datasheets", "csv", "includesys", paste0("lib=", f)), ss)))
    sheet_read(f, nm, if (k == "Scenario") rsyncrosim::scenarioId(obj) else NA, if (k == "SsimLibrary") NA else rsyncrosim::projectId(obj), meta, optional = isTRUE(ex$optional)) },
    error = function(e) { if (is.null(.tm$direct_err)) { .tm$direct_err <- TRUE; message("a sheet was not read from the library file (", conditionMessage(e), "); read through SyncroSim") }; NULL })
  if (is.null(r) || !identical(mode, "check")) return(r)
  x <- tryCatch(do.call(rsyncrosim::datasheet, a), error = function(e) NULL); if (is.data.frame(x)) { y <- x; rownames(y) <- NULL
    if (!identical(y, r)) tryCatch(rsyncrosim::updateRunLog(sprintf("read check: %s read from the library file differs from SyncroSim's (%s)", rs_call(a)$name, paste(utils::head(as.character(all.equal(y, r)), 3), collapse = "; "))), error = function(e) NULL) }
  NULL }
# Column lists asked once (2026-12-08): around the one export of a read, rsyncrosim asks the SyncroSim console for the sheet's column
# list three more times (and for the list of datasheets, per lookup column, when lookups are factors), each a start of the console.
# Those lists are the package's structure, which does not change while a stage runs, so the answer to each such question is kept for
# the life of the stage's process and rsyncrosim's own command() is given it back. Only "list columns" and "list datasheets" of a
# library are kept: nothing that names a scenario or project, and no export, import or run.
rs_meta_tokens <- function(args) if (is.list(args) && !is.null(names(args))) names(args) else sub("=.*$", "", sub("^--", "", as.character(unlist(args))))
rs_meta_keep <- function(args) { k <- rs_meta_tokens(args); "list" %in% k && any(c("columns", "datasheets") %in% k) && !any(c("sid", "pid", "export", "import", "run") %in% k) }
rs_meta_once <- function(args) { k <- rs_meta_tokens(args); k1 <- setdiff(k, "csv"); (identical(k1, "version") || identical(k1, "installed") || ("list" %in% k && "packages" %in% k)) && !any(c("sid", "pid", "export", "import", "run", "add", "remove", "create", "delete", "install", "uninstall") %in% k) }
.tm$meta <- new.env(); .tm$meta_hits <- 0L; .tm$once <- list()
# The kept answers also go to a file beside the R session's temporary folder, read by the next stage, so only the first Build after
# a new version asks at all. The file is for the library's packages and their versions, this package's package.xml and the console
# program; an answer is kept by the question without the library's path (the lists are the packages', not the library's).
rs_meta_key <- function(args) digest::digest(if (is.list(args) && !is.null(names(args))) args[names(args) != "lib"] else { a <- as.character(unlist(args)); a[!grepl("^(--)?lib=", a)] }, algo = "md5")
rs_meta_file <- function() { e <- rsyncrosim::ssimEnvironment(); sig <- function(p) { i <- file.info(p); paste(i$size, as.numeric(i$mtime)) }
  con <- DBI::dbConnect(RSQLite::SQLite(), e$LibraryFilePath, flags = RSQLite::SQLITE_RO); pk <- tryCatch(DBI::dbGetQuery(con, "select * from core_Package"), finally = DBI::dbDisconnect(con))
  file.path(dirname(tempdir()), sprintf("lucasCore-console-lists-%s.rds", digest::digest(list(pk, sig(file.path(e$PackageDirectory, "package.xml")), sig(file.path(e$ProgramDirectory, "SyncroSim.Console.exe"))), algo = "md5"))) }
rs_meta_load <- function() { if (!is.null(.tm$meta_file)) return(invisible()); .tm$meta_file <- tryCatch(rs_meta_file(), error = function(e) NA_character_); .tm$meta_new <- FALSE
  x <- if (!is.na(.tm$meta_file) && file.exists(.tm$meta_file)) tryCatch(readRDS(.tm$meta_file), error = function(e) NULL)
  for (k in names(x)) if (is.character(x[[k]]) && !exists(k, envir = .tm$meta, inherits = FALSE)) assign(k, x[[k]], envir = .tm$meta); invisible() }
rs_meta_save <- function() { if (!isTRUE(.tm$meta_new) || is.null(.tm$meta_file) || is.na(.tm$meta_file)) return(invisible())
  tryCatch({ t <- paste0(.tm$meta_file, ".", Sys.getpid()); old <- if (file.exists(.tm$meta_file)) tryCatch(readRDS(.tm$meta_file), error = function(e) NULL)   # (another stage may have written since)
    saveRDS(utils::modifyList(if (is.list(old)) old else list(), as.list(.tm$meta, all.names = TRUE)), t); if (!file.rename(t, .tm$meta_file)) unlink(t); .tm$meta_new <- FALSE }, error = function(e) NULL); invisible() }
tryCatch(local({ ns <- asNamespace("rsyncrosim"); cmd0 <- get("command", envir = ns)
  cmd <- function(args, session = NULL, program = "SyncroSim.Console.exe", wait = TRUE, progName = NULL) {
    key <- if (isTRUE(wait) && identical(program, "SyncroSim.Console.exe") && isTRUE(tryCatch(rs_meta_keep(args), error = function(e) FALSE))) tryCatch({ rs_meta_load(); rs_meta_key(args) }, error = function(e) NULL)
    if (!is.null(key) && exists(key, envir = .tm$meta, inherits = FALSE)) { .tm$meta_hits <- .tm$meta_hits + 1L; return(get(key, envir = .tm$meta, inherits = FALSE)) }
    # SyncroSim's version and the installed packages are asked three to six times as a stage opens its session: once is kept, for
    # this process only (a stage installs nothing)
    once <- if (is.null(key) && isTRUE(wait) && program %in% c("SyncroSim.Console.exe", "SyncroSim.PackageManager.exe") && isTRUE(   # (the installed packages are asked of the package manager)
tryCatch(rs_meta_once(args), error = function(e) FALSE))) digest::digest(list(args, program, if (!is.null(session)) tryCatch(rsyncrosim::filepath(session), error = function(e) NULL)), algo = "md5")
    if (!is.null(once) && !is.null(.tm$once[[once]])) { .tm$meta_hits <- .tm$meta_hits + 1L; return(.tm$once[[once]]) }
    t <- Sys.time(); out <- cmd0(args, session = session, program = program, wait = wait, progName = progName); if (!is.null(once) && is.character(out)) .tm$once[[once]] <- out
    tryCatch({ k <- rs_meta_tokens(args); k <- paste(utils::head(k[!k %in% c("lib", "csv", "force", "sheet", "file", "sid", "pid", "includepk", "valsheets", "extfilepaths", "colswithdata", "allprops", "includesys")], 2), collapse = " ")
      .tm$cmds[[k]] <- c(n = 1, secs = tm_secs(t)) + if (is.null(.tm$cmds[[k]])) c(n = 0, secs = 0) else .tm$cmds[[k]] }, error = function(e) NULL)   # (every start of the console, by what was asked, for the "time:" lines)
    if (!is.null(key) && is.character(out) && length(out) > 1) { assign(key, out, envir = .tm$meta); .tm$meta_new <- TRUE }   # a header and rows: an answer, not a message
    out }
  unlockBinding("command", ns); assign("command", cmd, envir = ns); lockBinding("command", ns) }), error = function(e) message("column lists are not kept: ", conditionMessage(e)))

# the running scenario and environment (namespaced: terra also exports project())
.tm$t <- Sys.time()
env <- rsyncrosim::ssimEnvironment()
lib <- suppressWarnings(rsyncrosim::ssimLibrary())
scn <- rsyncrosim::scenario()
prj <- rsyncrosim::project()
.tm$session <- tm_secs(.tm$t)

# stop with a message SyncroSim shows in the run log; log a line
fail <- function(...) stop(sprintf(...), call. = FALSE)
# a forest class: the upland forest type groups and their forested wetland twins (Wetland: Spruce/Fir Group etc., to-do 53)
is_forest_class <- function(x) !is.na(x) & grepl("^(Forest: |Wetland: .+ Group$)", x)
is_wetland_forest <- function(x) !is.na(x) & grepl("^Wetland: .+ Group$", x)   # the three forested wetland classes (to-do 53)
# (a Build stage keeps the lines it logs and the sheets it writes: a later Build that reuses the stage repeats them, src/resume.R)
updateRunLog <- function(...) { if (isTRUE(.rs$on)) .rs$log <- c(.rs$log, paste0(...)); rsyncrosim::updateRunLog(...) }
saveDatasheet <- function(ssimObject, data, name = NULL, ...) {
  t <- Sys.time(); w <- if (isTRUE(.rs$on)) tryCatch(rs_note_write(ssimObject, data, name, list(...)), error = function(e) { rs_off(conditionMessage(e)); NULL }) else NULL
  .tm$note <- .tm$note + tm_secs(t); rs_forget(name); t <- Sys.time(); r <- rsyncrosim::saveDatasheet(ssimObject, data, name, ...); tm_call("save", list(ssimObject, name), t)
  if (!is.null(w)) { .rs$writes[[length(.rs$writes) + 1]] <- w; .rs$written <- union(.rs$written, name) }; invisible(r) }
say  <- function(...) updateRunLog(sprintf(...))

# the R version and, in a git checkout of the package, its commit: a Build logs this line and the model record reads it from the log
software_line <- function() {
  git <- function(...) tryCatch(suppressWarnings(system2("git", c("-C", shQuote(env$PackageDirectory), ...), stdout = TRUE, stderr = FALSE)), error = function(e) character())
  head <- if (dir.exists(file.path(env$PackageDirectory, ".git"))) git("rev-parse", "--short", "HEAD") else character()
  sprintf("Software: R %s%s", getRversion(), if (length(head) == 1) sprintf("; lucasCore commit %s%s", head, if (length(git("status", "--porcelain", "--untracked-files=no"))) " with uncommitted changes" else "") else "") }

# a datasheet of this package as a data.table; an empty option sheet comes back as one row of the package defaults
DEFAULTED_SHEETS <- c("BuildOptions", "GrowthOptions", "ClimateOptions", "CarbonOptions", "ProjectionOptions", "SuitabilityOptions")
read_ds <- function(name, ..., cols = NULL) { x <- as.data.table(datasheet(scn, ds(name), optional = TRUE, lookupsAsFactors = FALSE, ..., cols = cols))
  if (name %in% DEFAULTED_SHEETS && exists("rs_note_defaults", mode = "function")) rs_note_defaults(name, cols)   # (resume.R: the defaults of the columns asked for count)
  if (!nrow(x) && name %in% DEFAULTED_SHEETS) { d <- sheet_defaults(name); if (!is.null(d)) x <- if (is.null(cols)) d else d[, intersect(names(d), cols), with = FALSE] }
  # a single-row sheet saved with some columns blank takes the default for those columns
  if (nrow(x) == 1 && name %in% DEFAULTED_SHEETS) { d <- sheet_defaults(name, quiet = TRUE)
    for (k in names(d)) if (k %in% names(x) && is.na(x[[k]][1]) && !is.na(d[[k]][1])) x[[k]] <- d[[k]] }
  x }

# the Wetland Methane page's sheets and options (src/wetland-params.R): a library made before them has no such sheet, which reads as
# nothing set; a list column (Region, Zone) reads as its label
read_wetland <- function(name) tryCatch({ x <- read_ds(name); if (nrow(x)) x else NULL }, error = function(e) NULL)
wetland_settings <- function() { if (!exists("wetland_options", mode = "function")) source(pkg_file("src", "wetland-params.R")); wetland_options(read_wetland("WetlandOptions")) }

# the last projection year: Projection Options (Run Settings), else Build Options' legacy column (libraries made before 2026-10-24),
# else 2100
projection_end <- function() {
  po <- as.data.table(datasheet(scn, ds("ProjectionOptions"), optional = TRUE, lookupsAsFactors = FALSE))
  v <- if (nrow(po) && "ProjectionEndYear" %in% names(po)) po$ProjectionEndYear[1] else NA
  if (is.na(v)) { b <- as.data.table(datasheet(scn, ds("BuildOptions"), optional = TRUE, lookupsAsFactors = FALSE))
    v <- if (nrow(b) && "ProjectionEndYear" %in% names(b)) b$ProjectionEndYear[1] else NA }
  if (is.na(v)) 2100L else as.integer(v) }

# the defaultValue of each column of a sheet in package.xml, as one row
.defaults_said <- new.env()
sheet_defaults <- function(name, quiet = FALSE) {
  xml <- paste(readLines(file.path(env$PackageDirectory, "package.xml"), warn = FALSE), collapse = "\n")
  blk <- regmatches(xml, regexpr(sprintf('(?s)<dataSheet name="%s"[^>]*(?<!/)>.*?</dataSheet>', name), xml, perl = TRUE))
  if (!length(blk)) return(NULL)
  cols <- regmatches(blk, gregexpr('<column [^>]*>', blk))[[1]]
  att <- function(tag, a) { m <- regmatches(tag, regexpr(sprintf('%s="[^"]*"', a), tag)); if (length(m)) sub('^[^"]*"(.*)"$', "\\1", m) else NA_character_ }
  out <- list()
  for (tg in cols) { k <- att(tg, "name"); v <- att(tg, "defaultValue"); ty <- att(tg, "dataType")
    out[[k]] <- switch(ty, Integer = as.integer(v), Double = as.numeric(v), Boolean = if (is.na(v)) NA else v != "0", v) }
  if (all(vapply(out, is.na, TRUE))) return(NULL)
  if (!quiet && is.null(.defaults_said[[name]])) { .defaults_said[[name]] <- TRUE
    shown <- out[!vapply(out, is.na, TRUE)]
    say("%s is empty: using the package defaults (%s)", name, paste(names(shown), unlist(lapply(shown, as.character)), sep = " = ", collapse = ", ")) }
  as.data.table(out) }

# the project's Data Sources: a blank cell (or an empty sheet) takes the package default path; required columns must exist on disk.
# Files the package ships: the dissolved FIA ecodivisions (ECOMAP 2007 divisions; ECOMAP 2025 renumbers them, so a fresh download
# would not match the package's strata tables)
PACKAGE_SOURCES <- list(EcodivisionFile = c("defaults", "strata", "ecodivisions", "EcoDivisions_Dissolve.shp"),
  # Sweet et al. 2022 sea-level scenarios on the coastal grid (to-do 2; tools/make_sea_level.R)
  SeaLevelScenarioFile = c("defaults", "sea-level", "sweet-2022-rsl.csv"),
  # Land Use Demand's tables (user 2026-11-15: shipped, not downloaded; made by tools/make_land_use_demand_tables.R from the published files)
  RpaLandUseFile = c("defaults", "land-use-demand", "rpa-county-urbanization.csv"), RpaForestProductsFolder = c("defaults", "land-use-demand", "rpa-timber-harvest.csv"),
  IclusCountyFile = c("defaults", "land-use-demand", "iclus-county-new-developed.csv"), PopulationProjectionFile = c("defaults", "land-use-demand", "hauer-county-population.csv"),
  CensusPopulationFile = c("defaults", "land-use-demand", "census-county-population.csv"))
# A blank path reads, in order: its place under Data Sources Home (src/datahome.R), the package's own copy (package.xml has no default paths:
# the build machine's were removed 2026-11-02, so a dataset missing from the home stops with what to do)
source(file.path(env$PackageDirectory, "src", "datahome.R"))
# optional = TRUE: a column with nothing set, at home or by default, gives NA instead of stopping (NCCPI, fetched when blank)
read_data_sources <- function(cols, optional = FALSE) {
  d <- as.data.table(rs_datasheet(prj, ds("DataSource"), lookupsAsFactors = FALSE, optional = TRUE)); rs_note_sources(d, cols)   # (resume.R: only the columns asked for count)
  def <- sheet_defaults("DataSource", quiet = TRUE); if (exists("rs_note_defaults", mode = "function")) rs_note_defaults("DataSource", cols)
  home <- if (nrow(d) && "DataSourcesHome" %in% names(d)) d$DataSourcesHome[1] else NA_character_
  hl <- if (!is.na(home) && nzchar(home)) home_layout(env$PackageDirectory) else NULL
  out <- list(); regions <- !is.null(hl) && length(home_regions(home)) > 0
  # the editions this library reads (Data Source Editions, set on the Data Sources page; no row = the first edition)
  ed <- tryCatch(as.data.table(datasheet(prj, ds("DataSourceEdition"), optional = TRUE, lookupsAsFactors = FALSE)), error = function(e) data.table())
  ed <- if (nrow(ed) && all(c("DataSource", "Edition") %in% names(ed))) setNames(as.character(ed$Edition), ed$DataSource) else character()
  for (k in cols) { v <- if (nrow(d) && k %in% names(d)) d[[k]][1] else NA_character_; how <- "set"; dir <- NA_character_
    if ((is.na(v) || !nzchar(v)) && !is.null(hl) && k %in% hl[!is.na(HomePath), Column]) {   # (no home place: a table the package ships)
      # with region folders, the folder is chosen by the study area: the smallest region whose manifest covers it (datahome.R)
      want_ed <- if (k %in% names(ed) && !is.na(ed[[k]]) && nzchar(ed[[k]])) ed[[k]] else NULL
      pk <- tryCatch(home_pick(home, k, hl[Column == k, HomePath], if (regions || !is.null(want_ed)) study_box() else NULL, want_ed), error = function(e) fail("%s", conditionMessage(e)))
      if (is.null(pk) && !is.null(want_ed)) fail("Data Sources: %s: edition %s, which this library reads (Data Sources page), is not in Data Sources Home %s", k, want_ed, home)
      if (!is.null(pk) && is.null(.home_cov$said_ed[[k]])) { .home_cov$said_ed[[k]] <- TRUE
        others <- tryCatch(home_editions(home, k), error = function(e) data.table())
        # (the other editions in the folder read from: another region's copy is not an edition)
        pd <- normalizePath(pk$dir, winslash = "/", mustWork = FALSE); base <- home_label(home, sub("/editions/[^/]+$", "", pd))
        others <- if (nrow(others)) others[Dir != pd & Folder == base] else others
        if (nrow(others)) say("Data Sources: %s: the home also holds %s; this library reads %s. A change of edition is made on the Data Sources page", k,
                             paste(sprintf("%s (%s, %s)", ifelse(nzchar(others$Edition), others$Edition, "the first edition"), others$Version, others$Folder), collapse = ", "),
                             if (is.null(want_ed)) "the first edition" else sprintf("edition %s", want_ed)) }
      if (!is.null(pk)) { v <- pk$path; how <- "home"; dir <- pk$dir; .home_cov$home <- home; .home_cov$dirs[[k]] <- pk$dir; .home_cov$used <- union(.home_cov$used, k)
        if ((regions || !is.null(want_ed)) && is.null(.home_cov$said[[k]])) { .home_cov$said[[k]] <- TRUE; say("Data Sources: %s from %s", k, home_label(home, pk$dir)) }
        if (!is.null(.home_cov$box)) home_covers(k, .home_cov$box, .home_cov$what) } }
    if (is.na(v) || !nzchar(v)) { v <- def[[k]][1]; how <- "default" }
    if ((is.null(v) || is.na(v) || !nzchar(v)) && !is.null(PACKAGE_SOURCES[[k]])) { v <- do.call(pkg_file, as.list(PACKAGE_SOURCES[[k]])); how <- "package" }
    if (is.null(v) || is.na(v) || !nzchar(v)) { if (optional) { out[k] <- list(NA_character_); next }
      fail("Data Sources: %s is not set and is not in Data Sources Home%s: run a Data Download scenario for this study area, or set its path on the Data Sources page", k,
           if (is.null(hl)) " (Data Sources Home is not set)" else "") }
    if (!file.exists(v)) fail("Data Sources: %s not found (%s)", k, v)
    .home_cov$read[[k]] <- list(DataSource = k, Origin = how, Dir = dir, Path = v)
    out[[k]] <- v }
  out }

# a strata preset with no File on this machine reads its polygons from Data Sources Home (src/strata.R strata_path): the national
# copy a Data Download scenario puts at the top of the home (looked up with no study area box: study_box() reads strata polygons
# itself). Recorded in Data Sources Used like the Data Sources the stage read.
strata_from_home <- function(col, layer = NA_character_) {
  d <- as.data.table(rs_datasheet(prj, ds("DataSource"), lookupsAsFactors = FALSE, optional = TRUE)); rs_note_sources(d, character())
  home <- if (nrow(d) && "DataSourcesHome" %in% names(d)) d$DataSourcesHome[1] else NA_character_
  if (is.na(home) || !nzchar(home)) return(NA_character_)
  hp <- home_layout(env$PackageDirectory)[Column == col, HomePath]; if (length(hp) != 1) return(NA_character_)
  pk <- home_pick(home, col, hp)
  if (is.null(pk)) return(NA_character_)
  pk <- strata_edition_with_layer(home, col, hp, pk, layer)
  if (is.null(.home_cov$home)) .home_cov$home <- home
  if (is.null(.home_cov$read[[col]])) .home_cov$read[[col]] <- list(DataSource = col, Origin = "home", Dir = pk$dir, Path = pk$path)
  pk$path }
options(lucas.strata.home = strata_from_home)
# a preset's layer may exist only in a newer edition of its dataset (to-do 62, 2026-11-13: PadusUnitsFile's first edition holds only
# nps_units; the refuge, DoD, forest, wilderness and BLM layers came with the second). The shipped unit lists follow the package,
# so a layer missing from the edition picked is read from the newest edition that has it
strata_edition_with_layer <- function(home, col, hp, pk, layer) {
  has <- function(p) tryCatch(layer %in% sf::st_layers(p)$name, error = function(e) FALSE)
  if (is.na(layer) || !nzchar(layer) || has(pk$path)) return(pk)
  ed <- home_editions(home, col)[nzchar(Edition)][order(-as.numeric(as.POSIXct(Downloaded, tz = "UTC")))]
  for (i in seq_len(nrow(ed))) { p <- home_path(ed$Dir[i], hp); if (!is.na(p) && has(p)) return(list(dir = ed$Dir[i], path = p)) }
  pk }

# the study area's own boundary file, when the Study Area page names one (it then replaces the named units; user 2026-11-21):
# list(name, file, poly = its outline in EPSG:5070), or NULL. Read once a stage. src/strata.R: boundary_polygon. Stage 1 keeps the
# outline with the Build result (Study Area Boundary, OutputStudyBoundary), and every later stage reads that copy, so a result
# does not need the user's file to be where it was; original = TRUE (stage 1, the Data Download) reads the user's file itself
.study_bd <- new.env()
study_boundary <- function(original = FALSE) { if (!is.null(.study_bd$done)) return(.study_bd$b)
  if (!original) { o <- tryCatch(as.data.table(datasheet(scn, ds("OutputStudyBoundary"), optional = TRUE, lookupsAsFactors = FALSE)), error = function(e) data.table())
    f <- if (nrow(o) && "BoundaryFileName" %in% names(o)) dependency_file(as.character(o$BoundaryFileName[1]), ds("OutputStudyBoundary")) else NA_character_
    if (!is.na(f) && file.exists(f)) { out <- list(name = as.character(o$Name[1]), file = as.character(o$SourceFile[1]), copy = f,
                                                   poly = sf::st_union(sf::st_transform(sf::st_geometry(sf::read_sf(f, quiet = TRUE)), 5070)))
      .study_bd$b <- out; .study_bd$done <- TRUE; return(out) } }
  b <- tryCatch(as.data.table(datasheet(scn, ds("StudyAreaBoundary"), optional = TRUE, lookupsAsFactors = FALSE)), error = function(e) data.table())
  f <- if (nrow(b) && "BoundaryFileName" %in% names(b)) trimws(as.character(b$BoundaryFileName[1])) else NA_character_
  out <- if (is.na(f) || !nzchar(f)) NULL else { if (!exists("boundary_polygon", mode = "function")) source(pkg_file("src", "strata.R"))
    list(name = boundary_name(if ("Name" %in% names(b)) b$Name[1] else NA, f), file = f, poly = boundary_polygon(f)) }
  .study_bd$b <- out; .study_bd$done <- TRUE; out }
# the study area's name for a figure or a table: the boundary's name, else the units' names without their kind, else `none`
study_label <- function(sa, none = "CONUS") { bd <- tryCatch(study_boundary(), error = function(e) NULL)
  if (!is.null(bd)) bd$name else if (nrow(sa)) paste(sub("^[^:]*: ", "", sa$UnitId), collapse = ", ") else none }

# the study area's box (EPSG:5070, xmin, ymin, xmax, ymax), for choosing among region folders: stage 1's primary strata raster
# when the scenario has one, else the Study Area units' polygons; all of CONUS with no Study Area
study_box <- function() {
  if (!is.null(.home_cov$study_box)) return(.home_cov$study_box)
  b <- tryCatch({
    ic <- as.data.table(datasheet(scn, "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE, cols = "StratumFileName"))
    sa <- read_ds("StudyArea"); want <- if (nrow(sa)) unique(as.character(sa$UnitId)) else character()
    if (nrow(ic) && "StratumFileName" %in% names(ic) && !is.na(ic$StratumFileName[1]) && file.exists(ic$StratumFileName[1])) {
      grid_box(terra::rast(ic$StratumFileName[1]))   # less one cell, as home_coverage checks it: or a coarse grid turns down its own region folder
    } else if (!is.null(bd <- study_boundary())) as.numeric(sf::st_bbox(bd$poly)) else if (!length(want)) c(-2400000, 200000, 2300000, 3200000) else {
      if (!exists("strata_polygons", mode = "function")) source(pkg_file("src", "strata.R"))
      ul <- stsim_list("SecondaryStratum"); uid <- as.integer(ul$Id)[match(want, ul$Name)]
      if (anyNA(uid)) stop("Study Area units not in the unit list: ", paste(want[is.na(uid)], collapse = ", "))
      rows <- sources_from_sheet(as.data.table(datasheet(prj, ds("StratumSource"), optional = TRUE, lookupsAsFactors = FALSE)))
      by_num <- setNames(rows, vapply(rows, function(s) as.character(s$Number), ""))
      parts <- split(unit_native(uid), unit_source(uid))
      # stage 1 widens the study area by a modal source's fill distance (States, Counties: 29 km), and a Data Download buffers its
      # region by at least that: the box is widened the same way, or the bare units fit inside a smaller region that the grid does not
      bb <- do.call(rbind, lapply(names(parts), function(k) { s <- by_num[[k]]; sp <- strata_polygons(s, env$PackageDirectory)
        fd <- if (identical(tolower(s$Fill), "modal")) suppressWarnings(as.numeric(s$FillDistance)) else 0; if (!length(fd) || is.na(fd)) fd <- 0
        as.numeric(sf::st_bbox(sf::st_transform(sp[sp$StratumId %in% parts[[k]], ], 5070))) + c(-fd, -fd, fd, fd) }))
      c(min(bb[, 1]), min(bb[, 2]), max(bb[, 3]), max(bb[, 4])) } },
    error = function(e) { say("Data Sources Home: the study area is not known yet (%s); reading the top of the home first", conditionMessage(e)); NULL })
  .home_cov$study_box <- b; b }

# a note on a Data Source a stage read, shown in Data Sources Used and the Model Record (the PRISM grid read: src/prism.R)
source_note <- function(col, text) { if (!is.null(.home_cov$read[[col]])) .home_cov$read[[col]]$Note <- text; invisible() }
# the Data Sources a stage read, for Data Sources Used (written by finish_checks): where each came from, and its files' sizes and
# checksum (from the home's files.csv: one file's sha256, or the sha256 of the sorted path and sha256 list of a folder). A path set
# by hand has no checksum. A home dataset whose files no longer match files.csv is noted: the write-once rule was broken
data_sources_used <- function() {
  if (!length(.home_cov$read)) return(NULL)
  stage <- if (exists("STAGE")) STAGE else NA_character_
  rbindlist(lapply(.home_cov$read, function(x) {
    f <- if (identical(x$Origin, "home")) read_files(x$Dir)[Column == x$DataSource] else data.table()
    if (nrow(f)) { fp <- file.path(x$Dir, f$Path); ok <- all(file.exists(fp)) && all(file.size(fp) == as.numeric(f$Bytes))
      sh <- if (nrow(f) == 1) f$Sha256 else digest::digest(paste(sort(paste(f$Path, f$Sha256)), collapse = "\n"), algo = "sha256", serialize = FALSE)
      return(data.table(Stage = stage, DataSource = x$DataSource, Origin = home_label(.home_cov$home, x$Dir), Path = x$Path,
                        Files = nrow(f), Bytes = sum(as.numeric(f$Bytes)), Sha256 = sh, Note = if (!ok) "files on disk differ from files.csv" else if (is.null(x$Note)) NA_character_ else x$Note)) }
    fl <- if (dir.exists(x$Path)) list.files(x$Path, recursive = TRUE, full.names = TRUE) else x$Path
    data.table(Stage = stage, DataSource = x$DataSource, Origin = x$Origin, Path = x$Path, Files = length(fl),
               Bytes = sum(as.numeric(file.size(fl)), na.rm = TRUE), Sha256 = NA_character_,
               Note = if (identical(x$Origin, "home")) "no files.csv rows (laid out by hand)" else paste(c("not from Data Sources Home: no checksum", x$Note), collapse = "; ")) })) }

# ---- Data Sources Home coverage (to-do 12, phase 5) -------------------------------------------------------------------------
# A dataset read from the home folder holds only the region its Data Download was run for (manifest.csv). Each Build stage calls
# home_coverage(<its grid>) once: every home dataset read so far, and every one read after, must cover that grid (less one cell of
# tolerance, the grid being snapped outward), or the stage stops naming the dataset, the region it holds and what to do. A home
# file with no manifest row (put there by hand) is not checked; a set path is never checked. home_coverage(x, cols, what) checks
# the named columns against a wider extent (a fitting region, a kernel's reach) without changing the stage's own.
.home_cov <- new.env(); .home_cov$used <- character(); .home_cov$box <- NULL; .home_cov$what <- "the study area"; .home_cov$dirs <- list(); .home_cov$read <- list()
home_coverage <- function(x, cols = NULL, what = "the study area", warn_only = FALSE) {
  box <- if (inherits(x, "SpatRaster")) grid_box(x) else { e <- if (inherits(x, "SpatVector")) terra::as.polygons(terra::ext(x), crs = terra::crs(x)) else terra::vect(sf::st_as_sfc(sf::st_bbox(x)))
    as.vector(terra::ext(terra::project(e, "EPSG:5070")))[c(1, 3, 2, 4)] }
  if (is.null(cols)) { .home_cov$box <- box; .home_cov$what <- what; cols <- .home_cov$used } else cols <- intersect(cols, .home_cov$used)
  for (k in cols) if (warn_only) tryCatch(home_covers(k, box, what), error = function(e) say("Warning: %s", sub("^.*?Data Sources: ", "", conditionMessage(e)))) else home_covers(k, box, what)
  invisible(box) }
home_covers <- function(k, box, what) {
  dir <- .home_cov$dirs[[k]]; if (is.null(dir)) dir <- .home_cov$home; at <- home_label(.home_cov$home, dir)
  ok <- manifest_covers(dir, k, box); if (!isFALSE(ok)) return(invisible(TRUE))
  m <- read_manifest(dir)[Column == k]
  if (!identical(m$Status, "done")) fail("Data Sources: %s in Data Sources Home (%s) is marked %s by its last Data Download (%s); run the Data Download again, or set its path",
                                         k, at, m$Status, if (is.na(m$Note)) "no note" else m$Note)
  fail("Data Sources: %s in Data Sources Home (%s, %s) was downloaded for %s%s and does not cover %s; run a Data Download for this study area (or one holding it) into %s, or set its path",
       k, at, m$Dataset, m$Units, if (is.na(m$BufferKm) || !nzchar(m$BufferKm)) "" else sprintf(" + %s km", m$BufferKm), what, .home_cov$home) }

# saveDatasheet goes through text: whole-number doubles go as integers and nothing is written in scientific notation
options(scipen = 999)
int_cols <- function(x) { x <- as.data.frame(x)
  for (k in names(x)) if (is.double(x[[k]]) && all(is.na(x[[k]]) | (x[[k]] == round(x[[k]]) & abs(x[[k]]) < .Machine$integer.max))) x[[k]] <- as.integer(x[[k]])
  x }
write_ds   <- function(x, name, ...) saveDatasheet(scn, int_cols(x), ds(name), ...)
write_stsim <- function(x, name, target = scn, ...) saveDatasheet(target, int_cols(x), paste0("stsim_", name), ...)

# the library the user opened. With multiprocessing on, SyncroSim runs a stage in a copy of it
# (<library>.temp/MultiProc/Scenario-N/tK/Job-1.ssim), whose .data folder holds no other scenario's files (found 2026-10-23:
# Projection Start could not find the historical run's maps)
main_library <- function() sub("\\.temp[/\\\\]MultiProc[/\\\\].*$", "", normalizePath(env$LibraryFilePath, winslash = "/", mustWork = FALSE))
# the id of the result being written, in the library the user opened (main_library()). In a multiprocessing job the scenario is 1 of the
# job's copy, and the result's own id is the job folder's (<library>.temp/MultiProc/Scenario-<id>/...). Found 2026-12-02: Projection
# Climate results run side by side looked up scenario 1's parent, found no dependencies and stopped ("CO2 fertilization: no dependency
# has flow multipliers", or Sea Level's missing Projection Setup). path: the library file the run writes to
job_scenario_id <- function(path) { m <- regmatches(path, regexec("\\.temp[/\\\\]MultiProc[/\\\\]Scenario-([0-9]+)[/\\\\]", path))[[1]]
  if (length(m) == 2) as.integer(m[2]) else NA_integer_ }
run_scenario_id <- function() { id <- job_scenario_id(normalizePath(env$LibraryFilePath, winslash = "/", mustWork = FALSE))
  if (is.na(id)) rsyncrosim::scenarioId(scn) else id }

# the dependency ids of the scenario being run, in priority order. A run writes into a result scenario that lists no dependencies of its
# own (found 2026-10-30: dependency(scn) was empty inside stage 11), so they are read from its parent, the scenario the user ran
# Asked once a stage (2026-12-08): each lookup is two to four starts of the SyncroSim console (the scenario list, the dependencies) and
# stage 11 asked for the same list eight times, with a new library and scenario object each time (70 starts, 83 seconds of a Kitsap
# test run). The dependencies of the scenario being run do not change while its stage runs, so the answer, the main library's object
# (main_lib) and each dependency's scenario object (dep_scenario) are kept for the stage's process.
.tm$dep <- new.env()
main_lib <- function() { if (is.null(.tm$dep$L)) .tm$dep$L <- ssimLibrary(main_library()); .tm$dep$L }
dep_scenario <- function(id) { k <- as.character(as.integer(id)); if (is.null(.tm$dep$scn[[k]])) .tm$dep$scn[[k]] <- rsyncrosim::scenario(main_lib(), as.integer(id)); .tm$dep$scn[[k]] }
run_dependencies <- function() { if (is.null(.tm$dep$ids)) .tm$dep$ids <- run_dependencies_ask(); .tm$dep$ids }
run_dependencies_ask <- function() {
  d <- suppressWarnings(as.integer(rsyncrosim::dependency(scn)$ScenarioId)); if (length(d)) return(structure(d, from = "the result"))
  me <- run_scenario_id(); L <- main_lib(); s <- as.data.table(rsyncrosim::scenario(L, summary = TRUE))
  p <- if ("ParentId" %in% names(s)) s[ScenarioId == me, ParentId] else NA
  if (length(p) != 1 || is.na(p)) return(structure(integer(0), from = sprintf("no parent found for result %d%s", me, if ("ParentId" %in% names(s)) "" else " (SyncroSim's scenario list has no ParentId)")))
  d <- as.data.table(rsyncrosim::dependency(rsyncrosim::scenario(L, p)))
  structure(if (nrow(d)) as.integer(d[order(Priority), ScenarioId]) else integer(0), from = sprintf("scenario %d, the one run", p)) }
# the dependencies run_dependencies() found, for a message: where they came from and each one's id and name
dependency_note <- function() { d <- tryCatch(run_dependencies(), error = function(e) structure(integer(0), from = conditionMessage(e)))
  if (!length(d)) return(sprintf("dependencies found: none (%s)", attr(d, "from")))
  s <- tryCatch(as.data.table(rsyncrosim::scenario(ssimLibrary(main_library()), summary = TRUE)), error = function(e) data.table(ScenarioId = integer(), Name = character()))
  sprintf("dependencies found (from %s): %s", attr(d, "from"), paste(sprintf("%d %s", d, s$Name[match(d, s$ScenarioId)]), collapse = "; ")) }

# a file a sheet names (fn), where it is: as given, else under this scenario's or one of its dependencies' folders for the sheet in
# the library's data folder (a stage rerun on its own reads a dependency's sheet, whose file stays in the dependency's folder); NA
# when it is in none
dependency_file <- function(fn, sheet) { if (is.null(fn) || !length(fn) || is.na(fn[1])) return(NA_character_); fn <- fn[1]; if (file.exists(fn)) return(fn)
  p <- file.path(paste0(main_library(), ".data"), sprintf("Scenario-%d", c(run_scenario_id(), run_dependencies())), sheet, basename(fn))
  if (any(file.exists(p))) p[file.exists(p)][1] else NA_character_ }
# the Build's Carbon Capacity Maps row with each file where it is (src/capacity.R; stages 13 and 14 read it from the Build result they
# depend on); no rows when the Build has none
read_capacity_maps <- function() { x <- tryCatch(read_ds("OutputCarbonCapacityMap"), error = function(e) data.table()); if (!nrow(x)) return(x)
  for (k in grep("FileName$", names(x), value = TRUE)) x[[k]] <- dependency_file(x[[k]], ds("OutputCarbonCapacityMap")); x }

# the flow spatial multiplier rows of one Flow Multiplier Type in this scenario's dependencies (the first that has any), with each file's
# full path: a scenario that writes its own rows hides its dependencies' (stage 11's climate rows would hide the Build's Site
# Productivity row), so it carries these over
dependency_multipliers <- function(type) {
  for (id in run_dependencies()) {
    x <- as.data.table(datasheet(dep_scenario(id), "stsim_FlowSpatialMultiplier", optional = TRUE, lookupsAsFactors = FALSE))
    if (nrow(x) && "FlowMultiplierTypeId" %in% names(x)) { x <- x[FlowMultiplierTypeId %in% type]
      if (nrow(x)) return(x[, MultiplierFileName := file.path(paste0(main_library(), ".data"), sprintf("Scenario-%d", id), "stsim_FlowSpatialMultiplier", basename(MultiplierFileName))][]) } }
  NULL }

# A stage rerun on its own (tools/quick-test.R) takes a copy of the Build's Initial Conditions Spatial maps but not their Properties
# sheet; the two are one feed, which a dependency supplies whole, so a run on the result found the maps without their grid ("Object
# reference not set", 2026-11-07). Saving the maps' row again makes SyncroSim write their Properties, as stages 1 and 5 do
# (Properties cannot be saved directly: its negative Albers corner fails validation). In a Build they are already there.
keep_ic_properties <- function(scn, ic, stage) {
  if (!nrow(ic)) return(invisible())
  icp <- as.data.table(datasheet(scn, "stsim_InitialConditionsSpatialProperties", optional = TRUE))
  if (nrow(icp)) return(invisible())
  ic <- as.data.table(datasheet(scn, "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE))   # (the whole row: the caller may hold only the columns it uses)
  saveDatasheet(scn, as.data.frame(ic[1, intersect(names(ic), c("StratumFileName", "SecondaryStratumFileName", "TertiaryStratumFileName", "StateClassFileName", "AgeFileName")), with = FALSE]), "stsim_InitialConditionsSpatial")
  say("Initial Conditions Spatial: saved again in this result so SyncroSim writes its Properties (stage %s rerun on its own)", stage) }

# the rows of one sheet in this scenario's first dependency that has any (lookups as names), or NULL: stage 11's CO2 flow multipliers
# carry the Build's stsim_FlowMultiplier rows over, as its climate rows carry the Site Productivity row
dependency_rows <- function(sheet) {
  for (id in run_dependencies()) {
    x <- as.data.table(datasheet(dep_scenario(id), sheet, optional = TRUE, lookupsAsFactors = FALSE))
    if (nrow(x)) return(x) }
  NULL }

# Transition Size Distribution / Size Prioritization rows for some groups, keeping every other group's rows (stages 9 and 10 each write
# their own groups'; a later stage, or stage 9 rerun in a projection, must not drop the others). Rows carry Timestep = the historical
# end + 1 so a continuous run's historical years keep their exact maps (found 2026-10-23).
write_size_dist <- function(sd, pri, groups, ts) {
  had <- c(); keep <- function(name) { x <- as.data.table(datasheet(scn, paste0("stsim_", name), optional = TRUE, lookupsAsFactors = FALSE)); had[name] <<- nrow(x) > 0
    if (nrow(x)) x <- x[!TransitionGroupId %in% groups]; x[, setdiff(names(x), c(paste0(name, "Id"), "ScenarioId")), with = FALSE] }
  if (nrow(sd)) sd[, Timestep := as.integer(ts)]; if (nrow(pri)) pri[, Timestep := as.integer(ts)]
  a <- rbind(keep("TransitionSizeDistribution"), sd, fill = TRUE); b <- rbind(keep("TransitionSizePrioritization"), pri, fill = TRUE)
  # an emptied sheet is written empty too, or the result would keep the dependency's rows
  if (nrow(a) || had[["TransitionSizeDistribution"]]) write_stsim(a, "TransitionSizeDistribution")
  if (nrow(b) || had[["TransitionSizePrioritization"]]) write_stsim(b, "TransitionSizePrioritization")
  invisible(nrow(a)) }

# a package file (defaults/...) as a data.table, every column as read
pkg_file <- function(...) { p <- file.path(env$PackageDirectory, ...); if (exists(".rs")) .rs$files <- c(.rs$files, p); p }   # (noted: the package files a stage used)
read_default <- function(...) { f <- pkg_file("defaults", ...); if (!file.exists(f)) fail("package default %s is missing", f)
  fread(f, sep = ",", colClasses = "character", na.strings = "", encoding = "UTF-8") }

# the Annual NLCD land cover file of each year: Collection 1.0 (C1V0) or 1.2 (C1V2, the only one MRLC publishes since June 2026).
# C1V0 first, so a folder holding both keeps the collection earlier Builds used; a year with neither gives the C1V2 name
nlcd_file <- function(folder, y) vapply(y, function(yy) { f <- file.path(folder, sprintf("Annual_NLCD_LndCov_%d_CU_C1V%d.tif", yy, c(0L, 2L)))
  if (file.exists(f[1])) f[1] else f[2] }, "")

# interagency fire perimeters of the years y0-y1, with the year as integer column yr. The NIFC feature service (and its GeoPackage)
# names the year FIRE_YEAR_INT; the shapefile cuts it to FIRE_YEAR_. Perimeters of unknown year carry 9999
read_fire_perimeters <- function(file, y0, y1, fields = character(0)) {
  lay <- sf::st_layers(file)$name[1]
  have <- names(sf::st_read(file, query = sprintf('SELECT * FROM "%s" WHERE FID = 0', lay), quiet = TRUE))
  yf <- intersect(c("FIRE_YEAR_INT", "FIRE_YEAR_"), have)[1]
  if (is.na(yf)) fail("Fire perimeters: %s has no FIRE_YEAR_INT or FIRE_YEAR_ field", basename(file))
  # SELECT * keeps the geometry: a field list drops it from a GeoPackage (the Data Download's copy), though not from a shapefile
  fp <- sf::st_read(file, query = sprintf('SELECT * FROM "%s" WHERE %s >= %d AND %s <= %d AND %s <> 9999', lay, yf, as.integer(y0), yf, as.integer(y1), yf), quiet = TRUE)
  # a shapefile cuts field names to 10 characters (FEATURE_CA); a GeoPackage keeps them whole (FEATURE_CATEGORY): either answers to the short name
  for (k in setdiff(fields, names(fp))) { m <- grep(paste0("^", k), names(fp), value = TRUE)[1]; if (!is.na(m)) names(fp)[names(fp) == m] <- k }
  fp <- fp[, unique(c(yf, intersect(fields, names(fp))))]; fp$yr <- as.integer(fp[[yf]]); fp }

# Carbon Assumptions - Dead Organic Matter Parameters (to-do 21): the scenario's rows (from its Carbon Assumptions dependency), else the
# package default (defaults/cbm/dom-parameters.csv); logs every row that differs from the default. Columns as the sheet, Pool as its label.
read_dom_parameters <- function() {
  def <- read_default("cbm", "dom-parameters.csv")[, .(StratumId = NA_character_, Pool, BaseDecayRate = as.numeric(BaseDecayRate),
          ReferenceTemperature = as.numeric(ReferenceTemperature), Q10 = as.numeric(Q10), ShareEmitted = as.numeric(ShareEmitted), TransferToBGSlow = as.numeric(TransferToBGSlow))]
  x <- as.data.table(datasheet(scn, ds("DomParameter"), optional = TRUE, lookupsAsFactors = FALSE))
  # Climate Options: the Q10 base values, which replace the table's for their pools in every ecodivision (blank = the table)
  qo <- tryCatch(as.list(read_ds("ClimateOptions", cols = names(DOM_Q10_SETTINGS))), error = function(e) NULL)   # (a library from before them: none)
  qo <- tryCatch(dom_q10_override(qo), error = function(e) fail("%s", conditionMessage(e)))
  put_q10 <- function(t) { for (k in names(qo)) { p <- DOM_Q10_SETTINGS[[k]]$pools
      say("Climate Options: %s Q10 %s for %s (the table has %s)", DOM_Q10_SETTINGS[[k]]$what, format(qo[[k]]), paste(p, collapse = ", "), paste(unique(format(t[Pool %in% p, Q10])), collapse = " and "))
      t[Pool %in% p, Q10 := qo[[k]]] }; t }
  if (!nrow(x)) { say("Dead Organic Matter Parameters: none in this scenario (no Carbon Assumptions dependency) - the package default (CBM-CFS3)"); return(put_q10(def)) }
  pl <- def$Pool; if (is.numeric(x$Pool)) x[, Pool := pl[Pool]]
  x <- x[, .(StratumId = as.character(StratumId), Pool = as.character(Pool), BaseDecayRate = as.numeric(BaseDecayRate), ReferenceTemperature = as.numeric(ReferenceTemperature),
             Q10 = as.numeric(Q10), ShareEmitted = as.numeric(ShareEmitted), TransferToBGSlow = as.numeric(TransferToBGSlow))]
  bad <- setdiff(pl, x[is.na(StratumId), Pool]); if (length(bad)) fail("Dead Organic Matter Parameters: no all-ecodivisions row for %s", paste(bad, collapse = ", "))
  m <- merge(x, def[, -"StratumId"], by = "Pool", suffixes = c("", "_def"))
  d <- m[!is.na(StratumId) | abs(BaseDecayRate - BaseDecayRate_def) > 1e-9 | abs(ReferenceTemperature - ReferenceTemperature_def) > 1e-9 | abs(Q10 - Q10_def) > 1e-9 |
         abs(ShareEmitted - ShareEmitted_def) > 1e-9 | (Pool == "AG Slow" & !isTRUE(all.equal(TransferToBGSlow, TransferToBGSlow_def)))]
  say("Dead Organic Matter Parameters: %d rows from Carbon Assumptions; %s", nrow(x), if (nrow(d)) paste0("differing from the package default: ",
      paste(sprintf("%s%s (rate %.4g, ref %.1f C, Q10 %.3g, emitted %.3g)", ifelse(is.na(d$StratumId), "", paste0(d$StratumId, " / ")), d$Pool, d$BaseDecayRate,
                    d$ReferenceTemperature, d$Q10, d$ShareEmitted), collapse = "; ")) else "the package default")
  put_q10(x) }
# the Q10 base values of Climate Options (uncertainty plan, work package 5: a member of an ensemble can change them): each replaces
# the Q10 of its pools, the pools of one climate flow group (defaults/climate/flow-multipliers.csv), so a group keeps one Q10
DOM_Q10_SETTINGS <- list(LitterQ10 = list(what = "litter and duff", pools = c("AG Very Fast", "AG Slow")),
                         DeadWoodQ10 = list(what = "dead wood and roots", pools = c("BG Very Fast", "AG Fast", "BG Fast", "AG Medium", "Snag Stem", "Snag Branch")),
                         SoilQ10 = list(what = "soil", pools = "BG Slow"))
# the settings given (a named list of numbers; none = an empty list); stops outside 1 to 5
dom_q10_override <- function(co) { out <- list()
  for (k in names(DOM_Q10_SETTINGS)) { v <- if (is.null(co) || is.null(co[[k]]) || !length(co[[k]])) NA_real_ else suppressWarnings(as.numeric(co[[k]][1])); if (is.na(v)) next
    if (v < 1 || v > 5) stop(sprintf("Climate Options: the Q10 of %s is %s; give a number from 1 to 5, or leave it blank", DOM_Q10_SETTINGS[[k]]$what, format(v)), call. = FALSE)
    out[[k]] <- v }
  out }

# Carbon Assumptions - Growth Inputs (to-do 29): the package's forest type crosswalk and merchantable carbon density with the scenario's
# rows (from its Carbon Assumptions dependency) laid over them (src/growth.R growth_inputs); logs what differs from the package
read_growth_inputs <- function(scl = stsim_list("StateClass")) {
  u <- as.data.table(datasheet(scn, ds("GrowthInput"), optional = TRUE, lookupsAsFactors = FALSE))
  g <- tryCatch(growth_inputs(read_default("growth", "forest-type-crosswalk.csv"), read_default("growth", "merch-carbon-density.csv"), u, scl),
                error = function(e) fail(conditionMessage(e)))
  say("Growth Inputs: %s", if (!nrow(u)) "none in this scenario - the package defaults" else if (!length(g$changed)) sprintf("%d rows from Carbon Assumptions, all the package defaults", nrow(u))
      else sprintf("%d rows from Carbon Assumptions; differing from the package: %s", nrow(u), paste(g$changed, collapse = "; ")))
  g }

# a project-scope stsim list (Name, Id) as a data.table
stsim_list <- function(name) as.data.table(datasheet(prj, paste0("stsim_", name), lookupsAsFactors = FALSE, optional = TRUE))

# ---- the model lattice ----------------------------------------------------------------------------------------------
# Every lucasCore grid sits on one EPSG:5070 lattice anchored at the lower-left corner of the FIA ecodivision bounding box
# (xmin -2355030.67, ymin 269687.90). That is the grid the CONUS 1km model was built on (rast(vect(ecodivisions), res = 1000)),
# so a state or regional build lands on the same cells as a CONUS build and can be compared or merged cell for cell.
MODEL_CRS <- "EPSG:5070"
model_lattice <- function(ecodiv, res) {
  # rast(SpatVector, res) keeps the cell size exact and grows xmax/ymax; rast(ext, resolution) would keep the extent and stretch
  # the cells (999.9 m), which moves every boundary cell
  r <- terra::rast(terra::vect(ecodiv), res = res); terra::crs(r) <- MODEL_CRS; r
}
# the lattice for a parallel worker: what defines it, and the same raster made from that (wrap() of a raster with no values still
# carries a value for every cell)
lattice_spec <- function(L) list(nrows = terra::nrow(L), ncols = terra::ncol(L), ext = as.vector(terra::ext(L)), crs = terra::crs(L))
lattice_from <- function(s) terra::rast(nrows = s$nrows, ncols = s$ncols, xmin = s$ext[["xmin"]], xmax = s$ext[["xmax"]], ymin = s$ext[["ymin"]], ymax = s$ext[["ymax"]], crs = s$crs)

# write a raster to the transfer folder (its path goes into a file column) and return the path
TD <- function() env$TransferDirectory
write_raster <- function(r, file, datatype = "INT4S", NAflag = NA) write_raster_at(r, file.path(TD(), file), datatype, NAflag)
# the same file at a full path (a parallel worker has no TD() of its own: it is given the path)
write_raster_at <- function(r, p, datatype = "INT4S", NAflag = NA) {
  args <- list(r, p, overwrite = TRUE, datatype = datatype, gdal = c("COMPRESS=DEFLATE", "TILED=YES", if (startsWith(datatype, "FLT")) "PREDICTOR=3"))
  if (!is.na(NAflag)) args$NAflag <- NAflag
  do.call(terra::writeRaster, args)
  p }

# Spatial multiprocessing tiles: whole units of one strata level packed into n tiles of about equal land area (largest unit first, each
# into the emptiest tile), so no unit - and no target on that level - is split between tiles. u: each cell's unit, land: the study area's
# cells. Stage 1 writes the Build's tiles from Build Options; stage 9 writes a projection's when Run Settings sets its own.
TILE_LEVELS <- c("Primary", "Secondary", "Tertiary")
tile_level <- function(v) { v <- as.character(v[1]); if (!length(v) || is.na(v) || !nzchar(v)) return("Secondary")
  TILE_LEVELS[if (grepl("^[123]$", v)) as.integer(v) else { k <- match(sub("[: ].*", "", v), TILE_LEVELS); if (is.na(k)) 2L else k }] }
pack_tiles <- function(u, land, n) {
  ua <- sort(table(u[land]), decreasing = TRUE); load <- numeric(n); tile_of <- integer(length(ua))
  for (j in seq_along(ua)) { k <- which.min(load); tile_of[j] <- k; load[k] <- load[k] + ua[[j]] }
  tv <- rep(NA_integer_, length(u)); tv[land] <- tile_of[match(as.character(u[land]), names(ua))]
  list(values = tv, load = load, units = length(ua)) }
tile_summary <- function(tl, n, lvl) sprintf("%d tiles of whole %s units (%d units; largest tile %.0f%%, smallest %.0f%% of the land)",
                                              n, lvl, tl$units, 100 * max(tl$load) / sum(tl$load), 100 * min(tl$load) / sum(tl$load))
# Automatic tiles (Spatial Tiles = 0, to-do 22): a tile holds whole units, so a tiled run cannot finish before its largest unit, and
# more than ceiling(1 / that unit's share) tiles cannot help. Pack the units into 1 to that many tiles (as pack_tiles does) and take
# the fewest tiles whose largest tile is within 5% of the best, capped by the units and the cores (P26: Plumas 19.8% -> 5, the number
# found by trial; Placer's tertiary units, one 52% -> 2, where floor(1 / share) would say 1). Peak memory of one ST-Sim job, measured
# on P26 on 2026-10-24: about 1.5 GB plus 10 KB per cell.
TILE_JOB_GB <- 1.5; TILE_CELL_KB <- 10
auto_tiles <- function(u, land, cores = parallel::detectCores()) {
  ua <- table(u[land]); s <- max(ua) / sum(ua); x <- sort(as.numeric(ua), decreasing = TRUE)
  hi <- max(1L, min(as.integer(ceiling(1 / s - 1e-9)), length(ua), as.integer(cores)))
  mk <- vapply(seq_len(hi), function(n) { load <- numeric(n); for (v in x) { k <- which.min(load); load[k] <- load[k] + v }; max(load) }, 0)
  list(n = which(mk <= 1.05 * min(mk))[1], share = s, unit = names(ua)[which.max(ua)], units = length(ua), cores = as.integer(cores)) }
# Grid tiles (Spatial Tiles Strata = Grid; user 2026-11-21): n rectangles that each hold about the same number of land cells, whatever
# the strata, so a run's time does not hang on its largest unit (Olympic by Land Manager: the park is 59% of the land, so 2 tiles at
# best). The land is cut in two across its longer side, at the row or column that leaves each part its share of the cells, and each part
# is cut again until there are n: the cuts are whole rows and columns, so a tile is a rectangle of the grid and tiles differ in area
# where land is sparse (water, the study area's edge), not in cells. Sized in cells, not km, since a job's time and memory follow its
# cells: the same n suits a 30 m and a 150 m model of the same cell count. A tile's units are split between tiles, so this is for runs
# with no target above zero (the historical run, whose change comes from maps); a projection with targets keeps whole-unit tiles
# (stage 9). land: the study area's cells in raster order; nr, nc: the raster's rows and columns. Returns values (tile by cell), load
# (land cells by tile) and box (rows and columns of each tile).
is_grid_level <- function(v) { v <- as.character(v[1]); length(v) == 1 && !is.na(v) && grepl("^4$|^Grid", v) }
grid_tiles <- function(land, nr, nc, n) {
  stopifnot(length(land) == nr * nc); i <- which(land); n <- max(1L, min(as.integer(n), length(i)))
  rw <- (i - 1L) %/% nc + 1L; cl <- (i - 1L) %% nc + 1L; tile <- integer(length(i)); nxt <- 0L
  cut2 <- function(k, m) {   # k: positions in i; m: tiles to make of them
    if (m == 1L || length(k) < 2L) { nxt <<- nxt + 1L; tile[k] <<- nxt; return(invisible()) }
    m1 <- m %/% 2L; r <- rw[k]; cc <- cl[k]
    for (v in if (diff(range(r)) >= diff(range(cc))) list(r, cc) else list(cc, r)) {   # (the longer side first; the other if that side is one line)
      tb <- cumsum(tabulate(v - min(v) + 1L)); if (length(tb) < 2L) next
      at <- which.min(abs(tb[-length(tb)] - length(k) * m1 / m)); left <- v - min(v) + 1L <= at
      cut2(k[left], m1); cut2(k[!left], m - m1); return(invisible()) }
    nxt <<- nxt + 1L; tile[k] <<- nxt }
  cut2(seq_along(i), n)
  tv <- rep(NA_integer_, length(land)); tv[i] <- tile
  box <- data.table::data.table(tile = tile, r = rw, c = cl)[, .(cells = .N, rows = max(r) - min(r) + 1L, cols = max(c) - min(c) + 1L), keyby = tile]
  list(values = tv, load = as.numeric(box$cells), n = nxt, box = box) }
# Automatic grid tiles: the square root of the land cells in thousands, capped by the cores; one job under GRID_MIN_CELLS. Timed on
# 2026-11-22 (Olympic park and forest, 150 m, 275,745 land cells, the first 5 years of the historical run, 112 cores; User Guide 5.3),
# in a library of version 1.8 (short Tertiary Stratum list): a job costs about 17 s a simulated year whatever its cells, plus about
# 0.6 s per 1,000 cells, and merging costs about 0.6 s a tile a year. More tiles shorten each job's cells and lengthen the merge,
# and the two balance at sqrt(cells / 1000) tiles whatever the job's fixed cost is:
#   tiles  1      2     4     8     16    32    60    100
#   total  15:32  8:32  5:46  3:52  3:01  3:27  5:36  8:39     (run 2:02 and merge 0:46 at 16; run 3:34 and merge 3:56 at 100)
# The same rule fitted the timings of 2026-11-21, made with 10,235 tertiary strata defined, when a job cost a minute a year (totals
# 18:47, 12:02, 9:25, 7:24, 7:09, 8:03 and 10:35 for 1 to 60 tiles): only the gain changed, from 2.6 times to 5.1. From those runs:
# rectangles of equal cells against squares, 16 tiles, 7:09 and 8:59; 48 squares on 16 jobs 18:56 (a waiting job pays its fixed
# cost again). So equal cells, not squares (user 2026-11-21, after the timings), and no more tiles than this: 17 here, 32 for a
# million cells. The full 39 years on 17 tiles: 21:30 (run 13:52, merge 7:24); 57:49 before 1.8.
GRID_MIN_CELLS <- 20000L; GRID_JOB_S <- 17; GRID_CELL_S <- 0.6; GRID_MERGE_S <- 0.6
auto_grid <- function(land_cells, cores = parallel::detectCores(), min_cells = GRID_MIN_CELLS)
  if (land_cells < min_cells) 1L else as.integer(max(1, min(cores, round(sqrt(land_cells / 1000)))))
grid_summary <- function(g, res_m) sprintf("%d grid tiles of about %s land cells each (largest %s, smallest %s; a tile of that many cells is about %.0f km2 of land at %d m)", g$n,
  format(round(mean(g$load)), big.mark = ","), format(max(g$load), big.mark = ","), format(min(g$load), big.mark = ","), mean(g$load) * res_m^2 / 1e6, as.integer(res_m))
grid_notes <- function(g, cores = parallel::detectCores()) {
  job <- TILE_JOB_GB + TILE_CELL_KB * max(g$load) / 2^20; all <- g$n * TILE_JOB_GB + TILE_CELL_KB * sum(g$load) / 2^20
  # the gain expected from the costs timed on 2026-11-22 (seconds a simulated year: a job, 1,000 cells of it, a tile merged), not
  # the share of the cells in the largest tile: Olympic's 16 tiles hold 1/16 of the cells each and ran 5.1 times faster, not 16
  one <- GRID_JOB_S + GRID_CELL_S * sum(g$load) / 1000; many <- GRID_JOB_S + GRID_CELL_S * max(g$load) / 1000 + GRID_MERGE_S * g$n * max(1, g$n / cores)
  c(sprintf("Spatial tiles: %d grid tiles, about %.1fx faster than one job on the timings of November 2026 (a job has a fixed cost each simulated year whatever its cells, and every tile adds to the merge, so the gain is less than the number of tiles); estimated peak memory %.1f GB for the largest tile's job, %.0f GB for all %d at once (Library > Properties > Multiprocessing sets how many run at once)",
            g$n, one / many, job, all, g$n),
    if (g$n > cores) sprintf("Spatial tiles: %d tiles is more than this machine's %d cores, so the extra jobs wait their turn, and each pays a job's fixed cost again: fewer tiles would be faster", g$n, as.integer(cores)),
    if (g$n >= 16) "Spatial tiles: merging the tiles is quicker with more merge threads (library properties, System > Multiprocessing > Spatial, Number of threads to use when merging tiles). A new library starts with 8; SyncroSim's own default is 2. 17 tiles over 10 years merged in 1:49 on 2 threads, 0:57 on 8 and 0:50 on 16",
    "Spatial tiles: grid tiles split strata units, so they are for runs with no targets (the historical run). A projection with targets on this Build uses whole Secondary units instead, or the tiles set in its Run Settings") }
tile_unit_name <- function(lvl, id) { l <- stsim_list(c(Primary = "Stratum", Secondary = "SecondaryStratum", Tertiary = "TertiaryStratum")[[lvl]])
  nm <- l$Name[match(as.character(id), as.character(l$Id))]; if (length(nm) && !is.na(nm)) nm else as.character(id) }
# log lines on the tiles: the largest unit and the best count, the speed-up and peak memory of the tiles used (tl = pack_tiles' result,
# NULL for one job), and plain warnings when more tiles cannot help or one unit dominates
tile_notes <- function(a, tl, n, lvl, unit_name) {
  out <- sprintf("Spatial tiles: the largest %s unit (%s) holds %.1f%% of the land, so a tiled run takes at least that share of a one-job run; the most tiles that help is %d (%d units, %d cores)",
                 lvl, unit_name, 100 * a$share, a$n, a$units, a$cores)
  if (!is.null(tl)) {
    job <- TILE_JOB_GB + TILE_CELL_KB * max(tl$load) / 2^20; all <- n * TILE_JOB_GB + TILE_CELL_KB * sum(tl$load) / 2^20
    out <- c(out, sprintf("Spatial tiles: %d tiles, at best %.1fx faster than one job; estimated peak memory %.1f GB for the largest tile's job, %.0f GB for all %d at once (a 32 GB machine holds about %d such jobs, 64 GB about %d; Library > Properties > Multiprocessing sets how many run at once)",
                          n, sum(tl$load) / max(tl$load), job, all, n, floor(32 / job), floor(64 / job)))
    if (n > a$n) out <- c(out, sprintf("Spatial tiles: %d tiles is more than %d, so the extra jobs cannot make the run finish sooner", n, a$n)) }
  if (a$share > 0.5) out <- c(out, sprintf("Spatial tiles: one %s unit holds %.0f%% of the land, so tiles of this level make a run at most %.1fx faster; a finer Spatial Tiles Strata level would split it",
                                           lvl, 100 * a$share, 1 / a$share))
  out }

# workers for a parallel raster step: at most n and cap, the cores less one, and gb_each GB of free memory a worker. Free memory
# from Windows (terra::free_RAM() stops at 16 GB on the build machine, which has 1 TB). Each worker should then get
# terraOptions(memfrac = 0.6 / workers), set after library(terra), which resets it: left at terra's 0.6, every worker plans on most of the free memory, and on a colleague's
# machine stage 5's NLCD workers failed with std::bad_alloc (2026-11-10)
# The result carries the free memory read (attribute free_gb, NA when neither Windows nor terra answered: then at most 4 workers).
par_workers <- function(n, cap = 20, gb_each = 2) {
  kb <- if (.Platform$OS.type == "windows") suppressWarnings(as.numeric(tryCatch(system2("powershell", c("-NoProfile", "-Command",
          "(Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory"), stdout = TRUE), error = function(e) NA)[1])) else NA_real_
  if (is.na(kb)) kb <- tryCatch(terra::free_RAM(), error = function(e) NA_real_)
  m <- if (is.na(kb)) 4 else max(1, floor(kb / 1024^2 / gb_each))
  structure(as.integer(max(1, min(n, cap, parallel::detectCores() - 1, m))), free_gb = kb / 1024^2) }

# parLapply(X, fun) on par_workers(length(X), cap) workers, init(cl, workers) run on each new cluster first (exports, terra's
# memory share), args(workers) the further arguments of fun. When a worker runs out of memory (std::bad_alloc, cannot allocate)
# the cluster is stopped and the step runs again on half as many workers, down to one: on a colleague's machine 1.2.3's free
# memory sizing still started 20 NLCD workers and 3 failed (2026-11-10), so the count from par_workers is only where it starts.
par_lapply_mem <- function(X, fun, label, cap = 20, init = function(cl, nw) NULL, args = function(nw) list()) {
  nw <- par_workers(length(X), cap); fg <- attr(nw, "free_gb"); nw <- as.integer(nw)
  say("%s: %d parallel workers (%s)", label, nw, if (is.na(fg)) "free memory unknown" else sprintf("%.1f GB free memory", fg))
  repeat {
    t0 <- Sys.time(); cl <- parallel::makeCluster(nw); t1 <- Sys.time(); t2 <- t1
    r <- tryCatch({ init(cl, nw); t2 <- Sys.time(); do.call(parallel::parLapply, c(list(cl, X, fun), args(nw))) }, error = function(e) e, finally = parallel::stopCluster(cl))
    if (!inherits(r, "error")) { sc <- function(a, b) as.numeric(difftime(b, a, units = "secs")); say("%s: workers started in %.0f s, set up in %.0f s, ran in %.0f s", label, sc(t0, t1), sc(t1, t2), sc(t2, Sys.time())); return(r) }
    if (nw <= 1L || !grepl("bad_alloc|cannot allocate|out of memory|memory exhausted", conditionMessage(r), ignore.case = TRUE)) stop(r)
    nw2 <- max(1L, nw %/% 2L); say("%s: out of memory on %d workers (%s); running again on %d", label, nw, conditionMessage(r), nw2); nw <- nw2 } }

# Annual NLCD on the model grid R (a crop of lattice L): modal aggregation of the 30 m classes. The aggregation blocks are fixed to the
# CONUS crop the CONUS 1km build used (lattice extent + one block, snapped to the NLCD 30 m grid), so a regional build aggregates the
# same 30 m pixels into each cell as a CONUS build. NLCD's Albers WKT differs from EPSG:5070 only in naming, so extents are used as is.
nlcd_on_grid <- function(nf, L, R) {
  n30 <- terra::rast(nf); b <- grid_blocks(n30, L, R)
  n <- terra::aggregate(terra::crop(n30, b$ext), fact = b$fact, fun = "modal", na.rm = TRUE)
  terra::project(n, R, method = "near") }
# the 30 m extent of those aggregation blocks and the aggregation factor (MTBS and LANDFIRE disturbance sit on the same 30 m grid,
# so stage 6 aggregates them over the same blocks)
# The anchor is the national Annual NLCD file's extent (NLCD_CONUS_EXT), not the file's own: a regional clip from the Data Download
# has a smaller extent, and anchoring on it moved every block by up to 4 pixels (P26 2026-11-01: 7.7% of 150 m cells changed class)
# (an argument, not a global: stages 5 and 6 send grid_blocks to parallel workers on its own)
grid_blocks <- function(n30, L, R, NLCD_CONUS_EXT = c(-2415585, 2384415, 164805, 3314805)) {   # xmin, xmax, ymin, ymax of Annual_NLCD_LndCov_*_CU (EPSG:5070, 30 m)
  res_m <- terra::res(R)[1]; fact <- round(res_m / terra::res(n30)[1]); blk <- fact * terra::res(n30)[1]
  nat <- terra::rast(terra::ext(NLCD_CONUS_EXT), resolution = terra::res(n30), crs = terra::crs(n30))
  conus <- terra::ext(terra::crop(nat, terra::ext(L) + blk)); want <- terra::ext(R) + blk
  x0 <- terra::xmin(conus) + floor((terra::xmin(want) - terra::xmin(conus)) / blk) * blk
  y0 <- terra::ymin(conus) + floor((terra::ymin(want) - terra::ymin(conus)) / blk) * blk
  x1 <- min(terra::xmax(conus), terra::xmin(conus) + ceiling((terra::xmax(want) - terra::xmin(conus)) / blk) * blk)
  y1 <- min(terra::ymax(conus), terra::ymin(conus) + ceiling((terra::ymax(want) - terra::ymin(conus)) / blk) * blk)
  list(ext = terra::ext(max(x0, terra::xmin(conus)), x1, max(y0, terra::ymin(conus)), y1), fact = fact) }

# fill NA cells of r (inside mask m) with the modal value of their neighbours, repeating until none is left (the CONUS 1km build's
# iterative focal fill, run at twice the cell size for speed); `default` everywhere when r has no values at all
fill_modal <- function(r, m, default) {
  if (all(is.na(terra::values(r, mat = FALSE)))) return(terra::mask(terra::init(m, default), m))
  ra <- terra::aggregate(r, 2, "modal", na.rm = TRUE)
  while (terra::global(is.na(ra), "sum")[[1]] > 0) ra <- terra::focal(ra, 9, "modal", na.policy = "only", na.rm = TRUE)
  terra::mask(terra::cover(r, terra::project(ra, r, method = "near")), m) }

# ---- validation -----------------------------------------------------------------------------------------------------
# Checks never pass silently on NA: a check that cannot be computed is a failure (see memory: checks must not return NA).
.checks <- list()
check <- function(stage, what, ok, detail = "") {
  if (length(ok) != 1 || is.na(ok)) { ok <- FALSE; detail <- paste("could not be computed;", detail) }
  .checks[[length(.checks) + 1]] <<- data.table(Stage = stage, Check = what, Status = if (ok) "Pass" else "FAIL", Detail = detail)
  say("%s - %s: %s %s", stage, what, if (ok) "pass" else "FAIL", detail)
  invisible(ok) }
# save the checks to Validation and stop the stage when any failed
finish_checks <- function() {
  # Data Sources Used: what this stage read (a library made before 2026-11-02 lacks the sheet until tools/sync-library.R adds it)
  u <- data_sources_used()
  if (!is.null(u) && nrow(u)) { bad <- u[!is.na(Note) & Note == "files on disk differ from files.csv"]
    if (nrow(bad)) say("Warning: %s in Data Sources Home differ from their files.csv record (a file was replaced or removed)", paste(bad$DataSource, collapse = ", "))
    tryCatch(write_ds(u, "OutputDataSources", append = TRUE), error = function(e) say("Data Sources Used not written (%s): run tools/sync-library.R on this library", conditionMessage(e))) }
  if (!length(.checks)) return(invisible())
  x <- rbindlist(.checks); write_ds(x, "OutputValidation", append = TRUE)
  bad <- x[Status != "Pass"]
  # the error names what failed, not only which check, so the Studio failure box is enough to act on (2026-11-09)
  if (nrow(bad)) fail("%d validation check(s) failed: %s", nrow(bad), paste(sprintf("%s%s", bad$Check,
    ifelse(nzchar(trimws(bad$Detail)), paste0(" (", substr(trimws(bad$Detail), 1, 400), ")"), "")), collapse = "; "))
  invisible() }

# the primary strata (ecodivision) names of the study area: the values of stage 1's primary strata raster, or NULL when no stage 1
# result is in the scenario (then a stage works on all of CONUS)
study_ecodivisions <- function() {
  ic <- as.data.table(datasheet(scn, "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE, cols = "StratumFileName"))
  if (!nrow(ic) || is.na(ic$StratumFileName[1])) return(NULL)
  v <- terra::unique(terra::rast(ic$StratumFileName[1]))[[1]]; l <- stsim_list("Stratum")
  l$Name[match(v[!is.na(v)], as.integer(l$Id))] }

# every value of a raster must be an Id in the stsim list (NA cells excluded); returns the values not in the list
raster_ids_in_list <- function(r, list_name) {
  v <- terra::unique(r)[[1]]; v <- v[!is.na(v)]
  ids <- as.integer(stsim_list(list_name)$Id)
  setdiff(as.integer(v), ids) }

# ---- a Build stage that would give the same result again is not run again ---------------------------------------------
source(file.path(env$PackageDirectory, "src", "resume.R"))
