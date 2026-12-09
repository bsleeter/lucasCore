# =============================================================================
# sheet-read.R - a sheet's rows read from the library file, as rsyncrosim's datasheet() would give them
# =============================================================================
# rsyncrosim reads a sheet by having the SyncroSim console export it to a CSV file: a start of the console, some 5 seconds a sheet
# whatever its size, and reads were two thirds of a Build stage's time (branch build-speed, 2026-12-08: stage 3 of a Kitsap test
# Build, 36 reads, 202 of its 314 seconds). The library is a SQLite file, and the export is its rows with three changes, which
# sheet_read() makes itself: a lookup id becomes the name behind it, a file name becomes the file's path in the library's data
# folder, and a Yes/No column becomes TRUE/FALSE. The values then pass through what R's read.csv() does to a CSV column (text that
# reads as numbers is written back as a number: "1.50" comes back "1.5"), so a caller is given what it was given before.
#
# Only the plain read the stages make is answered: one sheet, of one scenario, project or library, with lookups as text
# (lookupsAsFactors = FALSE) and no other argument than optional. Anything else, and any sheet with a column kind not handled
# here, returns NULL and the caller reads through rsyncrosim as before (src/shared.R: rs_datasheet). What SyncroSim says of a
# sheet's columns is asked of the console once and kept in a file beside the R session's temporary folder for the package versions
# in use (sheet_meta), so a stage's first read of a sheet starts no console either.
# No rsyncrosim calls here but through the two functions given to sheet_meta(): tests run it on a made-up library.
# =============================================================================

# what R's read.csv() makes of a CSV column, then as.character(): numbers and TRUE/FALSE are rewritten, "" and "NA" are missing
sheet_csv_text <- function(v) { v <- as.character(v); v[!is.na(v) & !nzchar(v)] <- NA_character_
  if (all(is.na(v))) return(v)
  as.character(utils::type.convert(v, as.is = TRUE, na.strings = "NA")) }

# list(cols = <a sheet's columns as SyncroSim lists them>, sheets = <every datasheet: scope, valueMember, displayMember>)
# ask_cols(name) and ask_sheets() ask the console; key names the library's packages and their versions, so a new version asks again
.sheet_meta <- new.env()
sheet_meta_file <- function(key) file.path(dirname(tempdir()), sprintf("lucasCore-sheet-columns-%s.rds", digest::digest(key, algo = "md5")))
sheet_meta <- function(name, key, ask_cols, ask_sheets) {
  if (is.null(.sheet_meta$key) || !identical(.sheet_meta$key, key)) { f <- sheet_meta_file(key); x <- if (file.exists(f)) tryCatch(readRDS(f), error = function(e) NULL)
    .sheet_meta$key <- key; .sheet_meta$cols <- if (is.list(x$cols)) x$cols else list(); .sheet_meta$sheets <- x$sheets; .sheet_meta$dirty <- FALSE }
  if (is.null(.sheet_meta$sheets)) { .sheet_meta$sheets <- as.data.frame(ask_sheets(), stringsAsFactors = FALSE); .sheet_meta$dirty <- TRUE }
  if (is.null(.sheet_meta$cols[[name]])) { .sheet_meta$cols[[name]] <- as.data.frame(ask_cols(name), stringsAsFactors = FALSE); .sheet_meta$dirty <- TRUE }
  list(cols = .sheet_meta$cols[[name]], sheets = .sheet_meta$sheets) }
# written once at the end of a stage (several stages may run at once: written to a file of its own, then renamed)
sheet_meta_save <- function() { if (!isTRUE(.sheet_meta$dirty)) return(invisible()); f <- sheet_meta_file(.sheet_meta$key)
  tryCatch({ old <- if (file.exists(f)) tryCatch(readRDS(f), error = function(e) NULL); cols <- if (is.list(old$cols)) utils::modifyList(old$cols, .sheet_meta$cols) else .sheet_meta$cols
    t <- paste0(f, ".", Sys.getpid()); saveRDS(list(cols = cols, sheets = .sheet_meta$sheets), t); if (!file.rename(t, f)) unlink(t); .sheet_meta$dirty <- FALSE }, error = function(e) NULL); invisible() }

# the rows of sheet `name` in library file `file`, for scenario sid of project pid (NA where the object has none); NULL = not answered
sheet_read <- function(file, name, sid, pid, meta, optional = TRUE) {
  ci <- meta$cols; sh <- meta$sheets; me <- sh[sh$name == name, , drop = FALSE]; if (nrow(me) != 1 || !nrow(ci)) return(NULL)
  if (!grepl("^[A-Za-z0-9_]+$", name)) return(NULL)
  con <- DBI::dbConnect(RSQLite::SQLite(), file, flags = RSQLite::SQLITE_RO); on.exit(DBI::dbDisconnect(con))
  q <- function(s) DBI::dbGetQuery(con, s)
  tc <- q(sprintf("pragma table_info(\"%s\")", name)); if (!nrow(tc)) return(NULL)
  scope <- tolower(me$scope); pk <- paste0(sub("^[^_]*_", "", name), "Id"); if (!pk %in% tc$name) pk <- tc$name[tc$pk == 1][1]
  where <- if (scope == "scenario") { if (is.na(sid) || !"ScenarioId" %in% tc$name) return(NULL); sprintf(" where ScenarioId = %d", as.integer(sid)) }
           else if (scope == "project") { if (is.na(pid) || !"ProjectId" %in% tc$name) return(NULL); sprintf(" where ProjectId = %d", as.integer(pid)) }
           else if (scope == "library") "" else return(NULL)
  x <- q(sprintf("select * from \"%s\"%s%s", name, where, if (!is.na(pk)) sprintf(" order by \"%s\"", pk) else ""))
  ci <- ci[ci$visible == "Yes" & !ci$name %in% c(pk, "ScenarioId", "ProjectId"), , drop = FALSE]
  kind <- ifelse(ci$valType == "DataSheet", "lookup", ifelse(ci$valType == "List", "list", ifelse(ci$type == "Boolean", "yesno", ifelse(ci$type %in% c("Integer", "Double", "Single"), "number", ifelse(ci$type == "String", "text", "other")))))
  if (any(kind == "other") || any(!ci$name %in% tc$name)) return(NULL)
  n <- nrow(x); out <- vector("list", nrow(ci)); names(out) <- ci$name; has <- logical(nrow(ci)); key <- out
  for (i in seq_len(nrow(ci))) { k <- ci$name[i]; v <- x[[k]]; has[i] <- any(!is.na(v) & nzchar(as.character(v)))
    out[[i]] <- if (kind[i] == "number") { if (!is.numeric(v) && !all(is.na(v))) return(NULL); v <- as.numeric(v)
        if (is.double(x[[k]]) && any(!is.na(v))) { key[[i]] <- v; v <- as.numeric(sprintf("%.15g", v)) }; v }   # (the export writes a number to 15 significant digits)
      else if (kind[i] == "yesno") { if (!is.numeric(v) && !all(is.na(v))) return(NULL); key[[i]] <- as.numeric(v); if (all(is.na(v))) rep(NA, n) else as.logical(abs(as.numeric(v))) }
      else if (kind[i] == "list") { if (!is.numeric(v) && !all(is.na(v))) return(NULL)   # a choice: "1:First label|2:Second label"; the label is given, as read.csv() would type it
        o <- strsplit(ci$formula1[i], "|", fixed = TRUE)[[1]]; id <- suppressWarnings(as.numeric(sub(":.*$", "", o))); lab <- sub("^[^:]*:", "", o); m <- match(v, id)
        if (any(is.na(id)) || any(is.na(m) & !is.na(v))) return(NULL); l <- lab[m]; if (all(is.na(l))) rep(NA, n) else utils::type.convert(l, as.is = TRUE, na.strings = "NA") }
      else if (kind[i] == "lookup") { lk <- sh[sh$name == ci$formula1[i], , drop = FALSE]; if (nrow(lk) != 1 || !grepl("^[A-Za-z0-9_]+$", lk$name)) return(NULL)
        if (all(is.na(v))) rep(NA_character_, n) else { if (!is.numeric(v)) return(NULL)
          lt <- q(sprintf("select * from \"%s\"", lk$name)); idc <- if (lk$valueMember %in% names(lt)) lk$valueMember else paste0(sub("^[^_]*_", "", lk$name), "Id")
          if (!all(c(idc, lk$displayMember) %in% names(lt))) return(NULL); m <- match(v, lt[[idc]]); if (any(is.na(m) & !is.na(v))) return(NULL)   # (an id with no row: let SyncroSim say what it is)
          sheet_csv_text(lt[[lk$displayMember]][m]) } }
      else if (identical(ci$isExternalFile[i], "Yes")) { v <- as.character(v); e <- !is.na(v) & nzchar(v)
        if (any(e)) { if (scope != "scenario") return(NULL); key[[i]] <- v
          v[e] <- paste(gsub("/", "\\", paste0(normalizePath(file, winslash = "/", mustWork = FALSE), ".data"), fixed = TRUE), sprintf("Scenario-%d", as.integer(sid)), name, v[e], sep = "\\") }; v[!e] <- NA_character_; v }
      else sheet_csv_text(v)
    if (is.null(key[[i]])) key[[i]] <- out[[i]] }
  out <- as.data.frame(out, stringsAsFactors = FALSE, check.names = FALSE, optional = TRUE)
  # The export's rows are sorted on every column, left to right, a missing value first, text as Windows sorts words: a hyphen and an
  # apostrophe (and the dashes and curled apostrophe) count only between names otherwise the same ("Miami Ohio" before "Miami-Dade
  # Florida"). Checked against the export on the 67 sheets the Build stages read of a Kitsap test library (10,235 unit names)
  if (n > 1 && ncol(out)) { ks <- list(); for (v in key) ks <- c(ks, if (is.character(v)) list(gsub("[-'­‐-―’]", "", v), v) else list(v)); out <- out[do.call(order, c(unname(ks), list(na.last = FALSE))), , drop = FALSE] }
  if (!isTRUE(optional)) out <- out[, ci$optional != "Yes" | has, drop = FALSE]   # (as the export with its "columns with data" switch)
  if (n && ncol(out)) { keep <- rowSums(is.na(out)) != ncol(out); out <- out[keep, , drop = FALSE] }
  rownames(out) <- NULL; out }
