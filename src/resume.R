# =============================================================================
# resume.R - a Build stage that would give the same result again is not run again (user 2026-11-19, after a stage 6 failure on Olympic
#            cost 40 minutes of stages 0-5 a second time: "a failed build picks back up from where it errored")
# =============================================================================
# SyncroSim has no resume: a rerun of a Build starts at its first stage. Each Build stage therefore keeps a record of its run
# (Build Results > Build Stages, sheet OutputBuildStage, one .rds file a stage):
#   - every datasheet it read, with a checksum of the rows (a file a row names counts by its content, not its path). A read that
#     asks for some columns (datasheet(..., cols =), read_ds(name, cols =)) is given those columns only and counts by them alone:
#     Build Options and the starting maps' row are read this way, so a member of a Build ensemble that changes one setting or one
#     map runs only the stages that use it (user 2026-12-04; tests/unit-stage-columns.R checks each stage names what it uses);
#   - the Data Sources it read: what the Data Sources page sets for them, and the size and date of their files;
#   - the package files it used (its script, the scripts it sourced, the defaults it read), by content, and the package defaults
#     of the options and data source paths it read (rs_note_defaults), not of the ones it did not;
#   - every datasheet it wrote, as written, and the lines it logged.
# The next run of the same scenario looks at its newest earlier results, failed ones included (a failed result keeps the sheets
# of the stages that finished), and then at the results of the project's other Build scenarios (rs_candidates): a copy of a
# Build with one setting changed does not run the stages that setting does not reach. When a stage's record matches - the same rows in every sheet it read, the same data source files,
# the same code - the stage writes that record's sheets into the new result, logs its lines again, and ends. Anything else and the
# stage runs. Because a sheet counts by its content, a stage after one that ran again is still reused when that one wrote what
# it wrote before. Build Options > Rebuild every stage (sheet BuildReuse) turns the reuse off.
# What a record cannot see: a file read without the Data Sources page (none in stages 0-8), and a change to R or its packages.
# shared.R holds the hooks (datasheet, saveDatasheet, updateRunLog, pkg_file); a stage calls stage_begin() after STAGE and
# stage_done() at its end.
# =============================================================================
RS_VERSION <- 5L; RS_SHEET <- "OutputBuildStage"; RS_FILE <- "\001file|"
# sheets whose files a later stage replaces (stage 6 writes the stand age map again where a cut or fire dates a stand, and SyncroSim
# then drops stage 5's file from the result): a record keeps these files itself, so the stage can still be copied
RS_KEEP <- "stsim_InitialConditionsSpatial"

# the result being written, by its id in the library the user opened (in a multiprocessing job, not the job copy's 1: shared.R)
rs_me <- function() if (exists("run_scenario_id", mode = "function")) run_scenario_id() else rsyncrosim::scenarioId(scn)
# the scenario object being run is scenario 1 of a multiprocessing job's copy: a call on it is a call on this result
rs_me_local <- function() tryCatch(rsyncrosim::scenarioId(scn), error = function(e) rs_me())
rs_off <- function(why) { if (.rs$ok) .rs$why <- why; .rs$ok <- FALSE; invisible() }
rs_md5 <- function(p) vapply(p, function(f) { i <- file.info(f); k <- paste(f, i$size, as.numeric(i$mtime)); v <- .rs$md5[[k]]
  if (is.null(v)) { v <- unname(tools::md5sum(f)); assign(k, v, envir = .rs$md5) }; v }, "", USE.NAMES = FALSE)
rs_is_file <- function(v) !is.na(v) & nzchar(v) & grepl("[/\\\\]", v) & file.exists(v) & !dir.exists(v)
# the columns of x that hold files SyncroSim keeps with the result: named ...FileName (every external file column of lucasCore and
# stsim is, and no other column). A path in any other column is text: Data Sources Used > Path names a file of the data home.
rs_file_cols <- function(x) names(x)[endsWith(names(x), "FileName") & vapply(x, function(v) is.character(v) || is.factor(v), TRUE)]

# the checksum of a sheet's rows: no keys of its own, files by content (a missing file by its name), rows in a fixed order
# cols: the columns the read asked for (datasheet(..., cols =)); NULL = the whole sheet
rs_pick <- function(x, cols) if (is.null(cols)) x else x[, sort(intersect(names(x), cols)), drop = FALSE]
rs_hash <- function(x, name, cols = NULL) { x <- as.data.frame(x, stringsAsFactors = FALSE)
  x <- rs_pick(x[, setdiff(names(x), c("ScenarioId", "ProjectId", paste0(sub("^[^_]*_", "", name), "Id"))), drop = FALSE], cols)
  fc <- rs_file_cols(x)
  for (k in names(x)) { v <- x[[k]]; if (is.factor(v)) v <- as.character(v)
    if (k %in% fc) { e <- rs_is_file(v); o <- !is.na(v) & nzchar(v) & !e; v[e] <- rs_md5(v[e]); v[o] <- basename(v[o]) }
    x[[k]] <- v }
  if (nrow(x) > 1 && ncol(x)) x <- x[do.call(order, unname(as.list(x))), , drop = FALSE]
  rownames(x) <- NULL; digest::digest(x, algo = "md5") }

rs_scope <- function(obj) { cl <- class(obj)[1]
  if (cl == "Scenario") { id <- rsyncrosim::scenarioId(obj); if (id == rs_me_local()) "scn" else sprintf("scenario:%d", id) }
  else if (cl == "Project") "prj" else if (cl == "SsimLibrary") "lib" else NA_character_ }
rs_object <- function(scope) if (scope == "scn") scn else if (scope == "prj") prj else if (scope == "lib") lib else
  rsyncrosim::scenario(rsyncrosim::ssimLibrary(main_library()), as.integer(sub("scenario:", "", scope)))
# the object and sheet of a datasheet()/saveDatasheet() call, however its arguments were given
rs_call <- function(a, first = c("ssimObject", "name")) { nm <- names(a); if (is.null(nm)) nm <- rep("", length(a)); pos <- a[!nzchar(nm)]; out <- list()
  for (k in first) { if (k %in% nm) out[[k]] <- a[[k]] else if (length(pos)) { out[[k]] <- pos[[1]]; pos <- pos[-1] } }
  out$extra <- c(pos, a[nzchar(nm) & !nm %in% first]); out }

# ---- the library file read directly ---------------------------------------------------------------------------------------
# A read through rsyncrosim starts a SyncroSim process: about 4 seconds a sheet, and the nine stages read 127 sheets between
# them, so checking a Build that changed nothing took 13 minutes (Great Dismal Swamp, 2026-11-20). The library is a SQLite
# file. A read is therefore noted twice: the checksum of the rows as rsyncrosim gave them, and the checksum of the same rows
# as the file holds them (lookups as ids, a file as its name). The later check reads the file, in milliseconds; a sheet whose
# rows in the file differ is read through rsyncrosim before it counts as changed, and any sheet the file cannot answer for (no
# table, another row count, no RSQLite) is checked through rsyncrosim as before. The file holds a lookup as an id, so the names
# behind the ids are checked apart (rs_defs).
rs_sql <- function(q) { if (!requireNamespace("RSQLite", quietly = TRUE)) stop("RSQLite is not installed")
  con <- DBI::dbConnect(RSQLite::SQLite(), main_library(), flags = RSQLite::SQLITE_RO); on.exit(DBI::dbDisconnect(con)); DBI::dbGetQuery(con, q) }
rs_table <- function(name) { if (!grepl("^[A-Za-z0-9_]+$", name)) stop("not a table name: ", name); name }
rs_cols <- function(name) { k <- paste("cols", name); if (is.null(.rs$meta[[k]])) .rs$meta[[k]] <- rs_sql(sprintf("pragma table_info(\"%s\")", rs_table(name)))$name; .rs$meta[[k]] }
rs_project <- function() { if (is.null(.rs$meta$project)) .rs$meta$project <- as.integer(rs_sql(sprintf("select ProjectId from core_Scenario where ScenarioId = %d", as.integer(rs_me())))$ProjectId[1]); .rs$meta$project }
# the rows of a sheet as the file holds them, for the scope a read had: list(hash, n)
rs_raw <- function(scope, name, pick = NULL) { cols <- rs_cols(name); if (!length(cols)) stop("no table ", name)
  id <- if (scope == "scn") as.integer(rs_me()) else if (startsWith(scope, "scenario:")) as.integer(sub("scenario:", "", scope)) else NA_integer_
  where <- if (!is.na(id) && "ScenarioId" %in% cols) sprintf(" where ScenarioId = %d", id) else if (scope != "lib" && "ProjectId" %in% cols) sprintf(" where ProjectId = %d", rs_project())
           else if ("ScenarioId" %in% cols) stop("a scenario sheet read without a scenario") else ""
  x <- rs_sql(sprintf("select * from \"%s\"%s", rs_table(name), where)); n <- nrow(x)
  x <- rs_pick(x[, setdiff(names(x), c("ScenarioId", "ProjectId", paste0(sub("^[^_]*_", "", name), "Id"))), drop = FALSE], pick)
  for (k in rs_file_cols(x)) { v <- as.character(x[[k]]); p <- if (is.na(id)) v else file.path(rs_data_dir(id, name), basename(v))
    e <- !is.na(v) & nzchar(v) & file.exists(p) & !dir.exists(p); v[e] <- rs_md5(p[e]); x[[k]] <- v }
  if (nrow(x) > 1 && ncol(x)) x <- x[do.call(order, unname(as.list(x))), , drop = FALSE]
  rownames(x) <- NULL; list(hash = digest::digest(x, algo = "md5"), n = n) }
# the names behind every lookup id: the project's definition tables of stsim and lucasCore (not People, which no stage reads)
rs_defs <- function() { tb <- rs_sql("select name from sqlite_master where type = 'table'")$name; tb <- sort(tb[grepl("^(stsim|lucasCore)_[A-Za-z0-9]+$", tb) & !tb %in% c("lucasCore_Person", "stsim_TertiaryStratum")])   # (stage 1 adds tertiary strata as Builds need them: a stage that reads the list has it among its reads)
  digest::digest(lapply(tb, function(t) { cols <- rs_cols(t); if (!all(c("Name", "ProjectId") %in% cols) || "ScenarioId" %in% cols) return(NULL)
    key <- paste0(sub("^[^_]*_", "", t), "Id"); if (!key %in% cols) return(NULL)
    rs_sql(sprintf("select \"%s\", Name from \"%s\" where ProjectId = %d order by 1", key, t, rs_project())) }), algo = "md5") }

# shared.R's datasheet() calls this with each read: the first read of a sheet counts, and none after the stage wrote it itself
rs_note_read <- function(a, r, cols = NULL) { cl <- rs_call(a); name <- cl$name; if (!is.null(cols)) cols <- sort(unique(as.character(cols)))
  if (is.null(name) || !is.character(name) || length(name) != 1 || is.na(name)) return(invisible())   # (a list of sheets, not a sheet's rows)
  if (!is.data.frame(r)) return(rs_off(sprintf("%s was not read as a table", name)))
  scope <- rs_scope(cl$ssimObject); if (is.na(scope)) return(rs_off(sprintf("%s was read from an unknown object", name)))
  if (scope == "scn" && name %in% .rs$written) return(invisible())
  key <- paste(scope, name, digest::digest(cl$extra, algo = "md5"), paste(cols, collapse = ",")); if (!is.null(.rs$reads[[key]])) return(invisible())
  raw <- tryCatch(rs_raw(scope, name, cols), error = function(e) NULL)   # (kept only when the file shows the rows rsyncrosim gave)
  .rs$reads[[key]] <- list(scope = scope, name = name, args = cl$extra, cols = cols, hash = rs_hash(r, name, cols), raw = if (!is.null(raw) && raw$n == nrow(r)) raw$hash); invisible() }

# shared.R's read_data_sources() calls this: of the Data Sources page, a stage depends on the home and on the columns it asked for
# (a path set or corrected for a dataset another stage reads does not run this one again)
rs_set_value <- function(d, k) if (nrow(d) && k %in% names(d) && !is.na(d[[k]][1])) as.character(d[[k]][1]) else ""
rs_note_sources <- function(d, cols) { if (!isTRUE(.rs$on)) return(invisible())
  for (k in setdiff(c("DataSourcesHome", cols), names(.rs$set))) .rs$set[[k]] <- rs_set_value(d, k); invisible() }

# shared.R's saveDatasheet() calls this before each write: the rows as given, a file by its checksum, size and name
rs_note_write <- function(obj, data, name, args) {
  if (!identical(rs_scope(obj), "scn")) stop(sprintf("%s was written outside the scenario", name))
  x <- as.data.frame(data, stringsAsFactors = FALSE)
  for (k in rs_file_cols(x)) { v <- as.character(x[[k]]); e <- rs_is_file(v)
    if (name %in% RS_KEEP) for (p in v[e]) { m <- rs_md5(p); if (is.null(.rs$keep[[m]])) .rs$keep[[m]] <- readBin(p, "raw", file.size(p)) }
    v[e] <- paste0(RS_FILE, rs_md5(v[e]), "|", file.size(v[e]), "|", basename(v[e])); x[[k]] <- v }
  list(name = name, data = x, args = args) }

# ---- what a record is compared with -----------------------------------------------------------------------------------
rs_path_sig <- function(p) { if (is.na(p) || !file.exists(p)) return("missing")
  f <- if (dir.exists(p)) list.files(p, recursive = TRUE, full.names = TRUE) else {   # a file with its companions (.shp: .dbf, .shx, ...)
    stem <- sub("[.][^.]*$", "", basename(p)); a <- list.files(dirname(p), full.names = TRUE); a[startsWith(basename(a), paste0(stem, ".")) | a == p] }
  i <- file.info(f); digest::digest(paste(basename(f), i$size, as.numeric(i$mtime))[order(f)], algo = "md5") }
# A folder whose files the stage was given by name (src/prism.R: src_note) is signed by those files alone, each by its path in the
# folder, size and date: the record lists them (files), and a later Build looks at the same ones. Any other source is signed whole,
# as is every source of a record written before 8 December 2026 (no files in it), so such a record still holds.
rs_slash <- function(p) sub("/+$", "", gsub("\\", "/", p, fixed = TRUE))
rs_used_in <- function(p) { if (is.na(p) || !dir.exists(p) || !exists(".src_files")) return(character()); f <- rs_slash(ls(.src_files, all.names = TRUE)); root <- paste0(rs_slash(p), "/")
  sort(unique(substring(f, nchar(root) + 1)[startsWith(tolower(f), tolower(root))])) }
rs_files_sig <- function(p, rel) { i <- file.info(file.path(p, rel)); digest::digest(paste(rel, i$size, as.numeric(i$mtime)), algo = "md5") }
rs_source <- function(column, path) { rel <- rs_used_in(path)
  if (length(rel)) list(column = column, path = path, files = rel, sig = rs_files_sig(path, rel)) else list(column = column, path = path, sig = rs_path_sig(path)) }
rs_source_sig <- function(s) if (length(s$files)) rs_files_sig(s$path, s$files) else rs_path_sig(s$path)
rs_rel <- function(p) { root <- paste0(normalizePath(env$PackageDirectory, winslash = "/", mustWork = FALSE), "/"); p <- normalizePath(p, winslash = "/", mustWork = FALSE)
  ifelse(startsWith(tolower(p), tolower(root)), substring(p, nchar(root) + 1), NA_character_) }
rs_code_sig <- function(rel) vapply(rel, function(r) { p <- file.path(env$PackageDirectory, r)
  if (!file.exists(p)) "missing" else if (dir.exists(p)) rs_path_sig(p) else unname(tools::md5sum(p)) }, "")
# The package defaults (package.xml defaultValue) a stage used: read_ds() fills a blank option from them and read_data_sources() a
# blank path, each for the columns the stage asked for. A record keeps one checksum for each sheet and set of columns, so a default
# added or changed for an option runs again only the stages that read that option. (Until 5 December 2026 a record held one checksum
# of every default of every option sheet: a new option on one page ran every stage of every Build again.)
rs_default_vals <- function(name, cols = NULL) { d <- sheet_defaults(name, quiet = TRUE); if (is.null(d)) return(NULL)
  d <- as.list(d); if (!is.null(cols)) d <- d[intersect(names(d), cols)]
  d <- d[!vapply(d, function(v) length(v) != 1 || is.na(v), TRUE)]   # a column with no default fills nothing in: a new option without one leaves every record as it was
  d[order(names(d))] }
rs_default_sig <- function(name, cols = NULL) { d <- rs_default_vals(name, cols); if (is.null(d)) "none" else digest::digest(d, algo = "md5") }
# the record keeps the defaults themselves beside their checksum, so the log can name the option whose default changed
rs_note_defaults <- function(name, cols = NULL) { if (!isTRUE(.rs$on)) return(invisible()); if (!is.null(cols)) cols <- sort(unique(as.character(cols)))
  key <- paste(name, paste(cols, collapse = ",")); if (is.null(.rs$defaults[[key]])) .rs$defaults[[key]] <- list(name = name, cols = cols, sig = rs_default_sig(name, cols), vals = rs_default_vals(name, cols)); invisible() }
rs_default_diff <- function(d) { now <- rs_default_vals(d$name, d$cols); if (is.null(d$vals) && !identical(d$sig, "none")) return(NULL); was <- as.list(d$vals)
  k <- union(names(was), names(now)); k[!vapply(k, function(x) identical(was[[x]], now[[x]]), TRUE)] }
rs_script <- function() { f <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)); if (length(f)) f[1] else character() }

# why a record no longer holds (the first reason found), or NULL when the stage would read what it read then
rs_changed <- function(rec) {
  for (d in rec$defaults) if (!identical(rs_default_sig(d$name, d$cols), d$sig))
    return({ k <- rs_default_diff(d); sprintf("the package's default for %s%s changed", d$name, if (length(k)) sprintf(" (%s)", paste(k, collapse = ", ")) else if (is.null(d$cols)) " (a column of the sheet)" else sprintf(" (one of %s)", paste(d$cols, collapse = ", "))) })
  cur <- rs_code_sig(names(rec$files)); d <- names(rec$files)[cur != unlist(rec$files)]
  if (length(d)) return(sprintf("the package's %s changed", paste(utils::head(d, 3), collapse = ", ")))
  if (length(rec$set)) {   # (paths are text in the file as in the sheet, so the file's row serves; else the sheet)
    d <- tryCatch(rs_sql(sprintf("select * from \"%s\" where ProjectId = %d", rs_table(ds("DataSource")), rs_project())), error = function(e) NULL)
    if (is.null(d)) d <- tryCatch(as.data.frame(rs_datasheet(prj, ds("DataSource"), lookupsAsFactors = FALSE, optional = TRUE)), error = function(e) NULL)
    if (is.null(d)) return("Data Sources could not be read")
    for (k in names(rec$set)) if (!identical(rs_set_value(d, k), rec$set[[k]])) return(sprintf("Data Sources > %s changed", k)) }
  for (s in rec$sources) if (!identical(rs_source_sig(s), s$sig)) return(sprintf("the data source %s changed (%s)", s$column, s$path))
  # the file answers for a sheet when the record holds its rows as the file had them and the names behind the ids are the same
  fast <- !is.null(rec$defs) && identical(rec$defs, tryCatch(rs_defs(), error = function(e) NULL)); .rs$nfast <- 0L; .rs$nslow <- 0L
  for (r in rec$reads) {
    if (fast && !is.null(r$raw) && identical(tryCatch(rs_raw(r$scope, r$name, r$cols)$hash, error = function(e) NULL), r$raw)) { .rs$nfast <- .rs$nfast + 1L; next }
    .rs$nslow <- .rs$nslow + 1L; x <- tryCatch(do.call(rs_datasheet, c(list(rs_object(r$scope), r$name), r$args)), error = function(e) NULL)
    if (is.null(x) || !is.data.frame(x) || !identical(rs_hash(x, r$name, r$cols), r$hash))
      return(sprintf("%s%s changed%s", r$name, if (r$scope == "prj") " (a project table)" else "", if (is.null(r$cols)) "" else sprintf(" (%s)", paste(r$cols, collapse = ", ")))) }
  NULL }

# ---- reuse ------------------------------------------------------------------------------------------------------------
rs_enabled <- function() {
  x <- tryCatch(rs_sql(sprintf("select Rebuild from \"%s\" where ScenarioId = %d", rs_table(ds("BuildReuse")), as.integer(rs_me()))), error = function(e) NULL)
  if (is.null(x)) x <- tryCatch(rs_datasheet(scn, ds("BuildReuse"), optional = TRUE, lookupsAsFactors = FALSE), error = function(e) NULL)
  if (is.null(x) || !nrow(x) || !"Rebuild" %in% names(x)) return(TRUE)
  v <- as.character(x$Rebuild[1]); !(!is.na(v) && (v %in% c("2", "TRUE", "-1") || startsWith(v, "Yes"))) }
rs_data_dir <- function(id, sheet) file.path(paste0(main_library(), ".data"), sprintf("Scenario-%d", id), sheet)
rs_read_record <- function(L, id) {
  x <- tryCatch(rs_sql(sprintf("select Stage, RecordFileName from \"%s\" where ScenarioId = %d order by 1", rs_table(ds(RS_SHEET)), as.integer(id))), error = function(e) NULL)
  if (is.null(x)) { if (is.null(L)) L <- rsyncrosim::ssimLibrary(main_library())
    x <- tryCatch(as.data.frame(rs_datasheet(rsyncrosim::scenario(L, id), ds(RS_SHEET), optional = TRUE, lookupsAsFactors = FALSE)), error = function(e) NULL) }
  if (is.null(x) || !nrow(x) || !all(c("Stage", "RecordFileName") %in% names(x))) return(NULL)
  f <- as.character(x$RecordFileName[x$Stage %in% STAGE]); if (!length(f)) return(NULL); f <- f[length(f)]; if (is.na(f)) return(NULL)
  if (!file.exists(f)) f <- file.path(rs_data_dir(id, ds(RS_SHEET)), basename(f)); if (!file.exists(f)) return(NULL)
  rec <- tryCatch(readRDS(f), error = function(e) NULL)
  if (is.null(rec) || !identical(rec$version, RS_VERSION) || !identical(rec$stage, STAGE)) NULL else rec }

# the files a record's sheets name, found again by content in the earlier result's folders (or this result's); NULL when one is gone
rs_find_files <- function(rec, id) { seen <- list(); out <- list()
  for (i in seq_along(rec$writes)) { w <- rec$writes[[i]]
    for (k in names(w$data)) { v <- w$data[[k]]; if (!is.character(v)) next; tk <- which(!is.na(v) & startsWith(v, RS_FILE)); if (!length(tk)) next
      dirs <- c(rs_data_dir(id, w$name), rs_data_dir(rs_me(), w$name))
      for (j in tk) { p <- strsplit(substring(v[j], nchar(RS_FILE) + 1), "|", fixed = TRUE)[[1]]; md5 <- p[1]; size <- as.numeric(p[2]); base <- paste(p[-(1:2)], collapse = "|")
        cand <- file.path(dirs, base); cand <- cand[file.exists(cand)]
        hit <- cand[file.size(cand) == size]; hit <- hit[vapply(hit, rs_md5, "") == md5]
        if (!length(hit)) { key <- paste(dirs, collapse = "|"); if (is.null(seen[[key]])) seen[[key]] <- list.files(dirs, full.names = TRUE)   # (SyncroSim renames a second file of a name: StandAge(2).tif)
          a <- seen[[key]]; a <- a[file.size(a) == size]; hit <- a[vapply(a, rs_md5, "") == md5] }
        if (!length(hit) && !is.null(rec$kept[[md5]])) { hit <- file.path(TD(), "reuse", "kept", md5, base); dir.create(dirname(hit), recursive = TRUE, showWarnings = FALSE); writeBin(rec$kept[[md5]], hit) }
        if (!length(hit)) return(list(missing = sprintf("%s (%s)", base, w$name)))
        out[[length(out) + 1]] <- list(write = i, column = k, row = j, from = hit[1], base = base) } } }
  list(files = out) }

# write a record's sheets into this result and log its lines; NULL when done, else why not
rs_replay <- function(rec, id) { tr <- Sys.time(); on.exit(.tm$copy <- .tm$copy + tm_secs(tr))   # (the copy is not part of the looking: stage_begin)
  ff <-rs_find_files(rec, id); if (!is.null(ff$missing)) return(sprintf("its file %s is no longer there", ff$missing))
  W <- rec$writes
  for (f in ff$files) { d <- file.path(TD(), "reuse", f$write); dir.create(d, recursive = TRUE, showWarnings = FALSE); to <- file.path(d, f$base)
    if (!file.exists(to) && !file.copy(f$from, to, copy.date = TRUE)) return(sprintf("its file %s could not be copied", f$base))
    W[[f$write]]$data[[f$column]][f$row] <- to }
  rsyncrosim::updateRunLog(sprintf("%s: not run again. Result %d ran it%s with the same settings and tables, the same data source files and the same code, so its %d table%s are copied into this result. Build Options > Rebuild every stage turns this off. Its log from that run:",
    STAGE, id, if (is.null(rec$ran)) "" else sprintf(" on %s", rec$ran), length(W), if (length(W) == 1) "" else "s"))
  for (l in rec$log) rsyncrosim::updateRunLog(l)
  .rs$replaying <- TRUE
  for (w in W) { t <- Sys.time(); do.call(rsyncrosim::saveDatasheet, c(list(scn, w$data, w$name), w$args)); tm_call("save", list(scn, w$name), t) }
  m <-as.numeric(difftime(Sys.time(), .rs$t0, units = "mins")); rs_write_record(rec, sprintf("Reused from result %d", id), m)
  rsyncrosim::updateRunLog(sprintf("%s: copied in %.1f min (%.1f of them checking that nothing changed: %d tables read from the library file, %d through SyncroSim)",
                                   STAGE, m, .rs$tcheck, .rs$nfast, .rs$nslow))
  NULL }

# the results a stage may be copied from, newest first: the other results of the scenario this result was run from (own), then
# the results of the project's other Build scenarios that hold a record of this stage (other). A record holds only when this
# result's own rows are what the stage read then (rs_changed), so it does not matter which scenario ran the stage: a Build that
# is a copy of another with one setting changed takes every stage that setting does not reach from the other Build's result
# (an ensemble of Builds, user 2026-12-04). own is NULL when the library file could not be read.
rs_candidates <- function(me) {
  own <- tryCatch(rs_sql(sprintf("select ResultId from core_ScenarioResult where ScenarioId in (select ScenarioId from core_ScenarioResult where ResultId = %d) and ResultId <> %d", me, me))$ResultId, error = function(e) NULL)
  other <- tryCatch(rs_sql(sprintf("select distinct b.ScenarioId from \"%s\" b join core_Scenario s on s.ScenarioId = b.ScenarioId where b.Stage = '%s' and s.ProjectId = %d and b.ScenarioId <> %d",
                                   rs_table(ds(RS_SHEET)), gsub("'", "''", STAGE, fixed = TRUE), rs_project(), me))$ScenarioId, error = function(e) integer())
  srt <- function(v) sort(unique(as.integer(v)), decreasing = TRUE)
  list(own = if (is.null(own)) NULL else srt(own), other = setdiff(srt(other), as.integer(own))) }

# the records of a list of results, each checked once: TRUE when one was copied. A result that copied the stage holds the record
# of the result that ran it (rec$result), so the fifteen members of an ensemble that all copied stage 1 are one check, not fifteen.
rs_look <- function(L, ids, most, stop_at, other, st) { n <- 0L
  for (id in ids) { if (n >= most || length(st$why) >= stop_at) break; rec <- rs_read_record(L, id); if (is.null(rec)) next
    src <- suppressWarnings(as.integer(rec$result)[1]); if (length(src) == 1 && !is.na(src)) { if (src %in% st$seen) next; st$seen <- c(st$seen, src) }
    n <- n + 1L; w <- rs_changed(rec); .rs$tcheck <- as.numeric(difftime(Sys.time(), .rs$t0, units = "mins")); if (is.null(w)) w <- rs_replay(rec, id)
    if (is.null(w)) return(TRUE)
    st$why <- c(st$why, sprintf("since result %d%s, %s", id, if (other) " (another Build scenario)" else "", w)) }
  FALSE }

rs_reuse <- function() {
  if (!rs_enabled()) { rsyncrosim::updateRunLog(sprintf("%s: Build Options > Rebuild every stage is on, so no earlier result is looked at", STAGE)); return(FALSE) }
  me <- as.integer(rs_me()); L <- NULL
  # the other results of the scenario this result was run from: the file's own list, else rsyncrosim's
  cand <- rs_candidates(me); ids <- cand$own
  if (is.null(ids)) { L <- rsyncrosim::ssimLibrary(main_library()); s <- data.table::as.data.table(rsyncrosim::scenario(L, summary = TRUE))
    p <- if ("ParentId" %in% names(s)) s[ScenarioId == me, ParentId] else NA
    if (length(p) != 1 || is.na(p)) return(FALSE)
    ids <- sort(as.integer(s[ParentId %in% p & ScenarioId != me, ScenarioId]), decreasing = TRUE) }
  st <- new.env(); st$why <- character(); st$seen <- integer()
  # the scenario's own results first (as before: the newest 8, until 3 differ), then the other Builds' (12 records, until 6 differ in all)
  if (rs_look(L, utils::head(ids, 8), 8L, 3L, FALSE, st)) return(TRUE)
  if (rs_look(L, cand$other, 12L, 6L, TRUE, st)) return(TRUE)
  if (length(st$why)) rsyncrosim::updateRunLog(sprintf("%s runs: %s", STAGE, paste(utils::head(st$why, 4), collapse = "; ")))
  FALSE }

rs_write_record <- function(rec, status, minutes) { f <- file.path(TD(), sprintf("build-stage-%s.rds", gsub("[^A-Za-z0-9]+", "-", STAGE))); saveRDS(rec, f)
  tryCatch(rsyncrosim::saveDatasheet(scn, data.frame(Stage = STAGE, Status = status, Minutes = round(minutes, 1), RecordFileName = f, stringsAsFactors = FALSE), ds(RS_SHEET), append = TRUE),
           error = function(e) rsyncrosim::updateRunLog(sprintf("%s: its record for a later Build was not written (%s)", STAGE, conditionMessage(e)))) }

# ---- the two calls a stage makes ----------------------------------------------------------------------------------------
stage_begin <- function() {
  .rs$t0 <- Sys.time(); .rs$replaying <- FALSE
  done <- tryCatch(rs_reuse(), error = function(e) {
    if (isTRUE(.rs$replaying)) fail("%s: copying the stage from an earlier result stopped part way (%s). Tick Build Options > Rebuild every stage and run again", STAGE, conditionMessage(e))
    rsyncrosim::updateRunLog(sprintf("%s runs: no earlier result could be looked at (%s)", STAGE, conditionMessage(e))); FALSE })
  .tm$look <- max(0, tm_secs(.rs$t0) - .tm$copy)
  if (isTRUE(done)) { tm_report(); quit(save = "no", status = 0) }
  .rs$reads <- list(); .rs$defaults <- list(); .rs$set <- list(); .rs$keep <- list(); .rs$writes <- list(); .rs$written <- character(); .rs$log <- character(); .rs$ok <- TRUE; .rs$on <- TRUE; invisible() }

stage_done <- function() { on.exit(tm_report()); if (!isTRUE(.rs$on)) return(invisible()); .rs$on <- FALSE
  if (!.rs$ok) { rsyncrosim::updateRunLog(sprintf("%s: no record for a later Build to reuse (%s)", STAGE, .rs$why)); return(invisible()) }
  tryCatch({
    rel <- rs_rel(unique(c(rs_script(), file.path(env$PackageDirectory, "src", c("shared.R", "resume.R", "datahome.R", "sheet-read.R")), .rs$files))); rel <- sort(unique(rel[!is.na(rel)]))
    tk <- function(what, x) { t <- Sys.time(); force(x); .tm$close[[what]] <- tm_secs(t); x }   # the parts of closing the record, each timed for the "time:" lines
    rec <- list(version = RS_VERSION, stage = STAGE, ran = format(Sys.time(), "%d %b %Y"), result = rs_me(), defaults = unname(.rs$defaults), defs = tk("definitions", tryCatch(rs_defs(), error = function(e) NULL)),
                files = tk("package files", as.list(rs_code_sig(rel))),
                sources = tk("data sources", lapply(.home_cov$read, function(x) rs_source(x$DataSource, x$Path))),
                set = .rs$set, reads = unname(.rs$reads), writes = .rs$writes, kept = .rs$keep, log = .rs$log)
    tk("writing it", rs_write_record(rec, "Ran", as.numeric(difftime(Sys.time(), .rs$t0, units = "mins")))) },
    error = function(e) rsyncrosim::updateRunLog(sprintf("%s: no record for a later Build to reuse (%s)", STAGE, conditionMessage(e))))
  invisible() }
