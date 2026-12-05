# =============================================================================
# unit-stage-columns.R - a Build stage that reads Build Options, or the starting maps' row, by column names exactly the columns it
#                        uses (src/resume.R: a read with cols = counts by those columns alone, so a stage is copied from another
#                        Build's result when the setting or map that Build changed is not one of them)
# =============================================================================
# Plain R, no SyncroSim: the stage scripts are read as text. A column used but not named would read as NULL in the stage; a column
# named but not used would run the stage again for nothing. A stage that hands the whole row on (to a function, or back to the
# sheet) must read it whole, so a row read by column is checked for that too.
# Usage: Rscript tests/unit-stage-columns.R
# =============================================================================
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
ok <- 0; bad <- 0
expect <- function(what, cond) { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, "\n") } }
stages <- list.files(file.path(pkg, "src"), pattern = "^[0-8]-.*[.]R$", full.names = TRUE)
expect("the nine Build stages are found", length(stages) == 9)
B <- "[^A-Za-z0-9_.$]"   # what may stand before or after a variable's name
found <- 0
for (f in stages) { x <- readLines(f, warn = FALSE); x <- sub("[[:space:]]+# .*$", "", x[!grepl("^[[:space:]]*#", x)]); txt <- paste(x, collapse = "\n"); nm <- basename(f)
  expect(sprintf("%s: Build Options is read by column", nm), !grepl('read_ds("BuildOptions")', txt, fixed = TRUE) && !grepl('ds("BuildOptions")', gsub('read_ds("BuildOptions"', "", txt, fixed = TRUE), fixed = TRUE))
  rx <- '([A-Za-z0-9_.]+) <- (?:as\\.data\\.table\\()?(?:read_ds\\("BuildOptions"|datasheet\\(scn, "stsim_InitialConditionsSpatial")[^\n]*?cols = (c\\([^)]*\\)|"[^"]*")'
  for (m in regmatches(txt, gregexpr(rx, txt, perl = TRUE))[[1]]) { found <- found + 1
    v <- sub(" <- .*$", "", m); cols <- eval(parse(text = sub("^.*cols = ", "", m))); vq <- gsub(".", "\\.", v, fixed = TRUE)
    used <- unique(sub(sprintf("^.*%s\\$", vq), "", regmatches(txt, gregexpr(sprintf("(^|%s)%s\\$[A-Za-z0-9_]+", B, vq), txt, perl = TRUE))[[1]]))
    expect(sprintf("%s: %s names every column it uses (%s)", nm, v, paste(setdiff(used, cols), collapse = ", ")), !length(setdiff(used, cols)))
    expect(sprintf("%s: %s names no column it does not use (%s)", nm, v, paste(setdiff(cols, used), collapse = ", ")), !length(setdiff(cols, used)))
    # the row is not handed on whole: only its columns, names() and nrow() are used (keep_ic_properties reads the row again itself)
    rest <- gsub(sprintf("(names|nrow)\\(%s\\)|keep_ic_properties\\(scn, %s,|%s <- ", vq, vq, vq), "", txt, perl = TRUE)
    whole <- regmatches(rest, gregexpr(sprintf("(^|%s)%s(?=%s|$)(?!\\$)", B, vq, "[^A-Za-z0-9_.$]"), rest, perl = TRUE))[[1]]
    expect(sprintf("%s: %s is used by its columns only, never whole", nm, v), !length(whole)) } }
expect("the reads by column are found (six of Build Options, one of the starting maps in stage 7)", found == 7)
s <- paste(readLines(file.path(pkg, "src", "shared.R"), warn = FALSE), collapse = "\n")
expect("shared.R: the study area's box and ecodivisions read the strata map alone", length(gregexpr('"stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE, cols = "StratumFileName"', s, fixed = TRUE)[[1]]) == 2)
cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
