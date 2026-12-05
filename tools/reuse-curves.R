# =============================================================================
# reuse-curves.R - point a Build at growth curves another library already fitted, instead of fitting them again in stage 2
# =============================================================================
# User 2026-12-01: "We should use already completed growth curves from another library when possible." Stage 2 fits the same national
# set every time (589 curves: 19 FIA ecodivisions x 31 forest classes, the whole country whatever the study area), about 19 minutes,
# the longest Build stage. Growth Curve Options can copy them from another library's result instead (CurveSource 2, src/growth-copy.R).
# This finds such a library and sets the Build to copy from it. A library's curves are reused only when they were fitted (or copied)
# with what stage 2 would fit here:
#   - the same Growth Curve Options fitting settings (lag, penalty, plots, ages, inventory years, volume cap, FIA data, down dead; a
#     blank is the package default),
#   - the same PRISM grid (Climate Options),
#   - the same FIA DataMart folder (the source result's Data Sources Used, stage 2).
# Fit new curves instead (--fit, or no match) after a new FIA edition in the same folder or a change to the growth method on a branch:
# neither shows in the options. The libraries searched: dev/libs of the main checkout (a worktree has none; LUCAS_LIBS overrides).
# Usage, as a tool: Rscript tools/reuse-curves.R <library.ssim> [--scenario=Build] [--from=<library.ssim>] [--fit]
#   sets that scenario's Growth Curve Options (copy, or --fit: fit new curves) and prints what it chose.
# From another script: source("tools/reuse-curves.R"); reuse_curves(<library>, <scenario>, defaults_of) (the Dorchester and Sabine test-library script does).
# =============================================================================
suppressPackageStartupMessages({ library(rsyncrosim); library(data.table) })

CURVE_FIT_COLS <- c("LagYears", "MinPlotsLag", "MaximumLag", "Penalty", "MinPlotsEcodivision", "MaximumAge", "MinInventoryYear", "VolumeCapQuantile",
                    "FiaSource", "DownDeadCarbon")
# The FIA plot resampling seed (src/resample.R) is matched apart from these: a result is reused when its own curves were fitted with the
# Build's seed (both blank = the plots as sampled), or when it is a national growth library's result holding that draw (FIA Draws).
seed_of <- function(go) { v <- suppressWarnings(as.integer(if (is.null(go[["FiaResampleSeed"]]) || !length(go[["FiaResampleSeed"]])) NA else go[["FiaResampleSeed"]][1])); if (is.na(v)) NA_integer_ else v }

# the package defaults of a sheet's columns (package.xml defaultValue), as one row
curve_defaults <- function(pkg, sheet) {
  xml <- paste(readLines(file.path(pkg, "package.xml"), warn = FALSE), collapse = "\n")
  blk <- regmatches(xml, regexpr(sprintf('(?s)<dataSheet name="%s"[^>]*(?<!/)>.*?</dataSheet>', sheet), xml, perl = TRUE))
  cols <- regmatches(blk, gregexpr('<column [^>]*>', blk))[[1]]
  att <- function(tag, a) { m <- regmatches(tag, regexpr(sprintf('%s="[^"]*"', a), tag)); if (length(m)) sub('^[^"]*"(.*)"$', "\\1", m) else NA }
  v <- setNames(lapply(cols, function(tg) att(tg, "defaultValue")), vapply(cols, att, "", a = "name")); v[!is.na(v)] }

# the libraries to search: LUCAS_LIBS, else dev/libs of the main checkout (from git's common directory, so a worktree finds them)
curve_lib_dir <- function(pkg) {
  e <- Sys.getenv("LUCAS_LIBS", ""); if (nzchar(e)) return(e)
  g <- tryCatch(system2("git", c("-C", shQuote(pkg), "rev-parse", "--path-format=absolute", "--git-common-dir"), stdout = TRUE, stderr = FALSE), error = function(e) character())
  root <- if (length(g) && nzchar(g[1])) dirname(g[1]) else pkg
  file.path(root, "dev", "libs") }

# the fitting settings as text, blanks filled with the package defaults, for comparing two Builds
curve_key <- function(go, prism, fia, dflt) {
  v <- vapply(CURVE_FIT_COLS, function(k) { x <- if (!is.null(go[[k]]) && length(go[[k]]) && !is.na(go[[k]][1])) go[[k]][1] else dflt[[k]]
    if (is.null(x) || is.na(x)) "" else format(as.numeric(x), digits = 10) }, "")
  c(v, PrismGrid = if (is.null(prism) || is.na(prism)) as.character(dflt$PrismGrid %||% "") else as.character(prism), Fia = tolower(normalizePath(fia %||% "", winslash = "/", mustWork = FALSE))) }
`%||%` <- function(a, b) if (is.null(a) || !length(a) || is.na(a[1])) b else a

# the newest result in another library whose curves match `want` (curve_key); NULL when none. Reads each library's SQLite read-only.
find_curves <- function(want, dir, exclude = character(), dflt, seed = NA_integer_) {
  libs <- list.files(dir, "[.]ssim$", full.names = TRUE); libs <- libs[!tolower(normalizePath(libs, winslash = "/")) %in% tolower(normalizePath(exclude, winslash = "/", mustWork = FALSE))]
  libs <- libs[order(file.mtime(libs), decreasing = TRUE)]
  for (lp in libs) {
    hit <- tryCatch(local({ con <- DBI::dbConnect(RSQLite::SQLite(), lp, flags = RSQLite::SQLITE_RO); on.exit(DBI::dbDisconnect(con))
      q <- function(s) as.data.table(DBI::dbGetQuery(con, s)); tb <- DBI::dbListTables(con)
      if (!all(c("lucasCore_OutputGrowthParameter", "lucasCore_GrowthOptions", "lucasCore_OutputDataSources") %in% tb)) NULL else {
        ids <- sort(q("SELECT DISTINCT ScenarioId FROM lucasCore_OutputGrowthParameter")$ScenarioId, decreasing = TRUE); out <- NULL
        for (id in ids) {
          go <- q(sprintf("SELECT * FROM lucasCore_GrowthOptions WHERE ScenarioId = %d", id))
          co <- if ("lucasCore_ClimateOptions" %in% tb) q(sprintf("SELECT * FROM lucasCore_ClimateOptions WHERE ScenarioId = %d", id)) else data.table()
          fia <- q(sprintf("SELECT Path FROM lucasCore_OutputDataSources WHERE ScenarioId = %d AND DataSource = 'FiaDataMartFolder' AND Stage LIKE '2%%'", id))$Path
          if (!length(fia)) next   # (a result with no FIA folder recorded for stage 2 cannot be checked: skipped)
          k <- curve_key(as.list(go), if (nrow(co) && "PrismGrid" %in% names(co)) co$PrismGrid[1] else NA, fia[1], dflt)
          s2 <- seed_of(as.list(go)); same_draw <- (is.na(seed) && is.na(s2)) || identical(s2, as.integer(seed)) ||
            (!is.na(seed) && "lucasCore_DrawGrowthParameter" %in% tb && nrow(q(sprintf("SELECT 1 FROM lucasCore_DrawGrowthParameter WHERE ScenarioId = %d AND Draw = %d LIMIT 1", id, as.integer(seed)))) > 0)
          if (identical(unname(k), unname(want)) && same_draw) { out <- list(library = normalizePath(lp, winslash = "/"), scenario = as.integer(id)); break } }
        out } }), error = function(e) NULL)
    if (!is.null(hit)) return(hit) }
  NULL }

# set scenario `sc` (rsyncrosim) to copy matching curves; returns what it chose. fit = TRUE: fit new curves (CurveSource 1).
reuse_curves <- function(sc, pkg, lib_path, from = NA_character_, fit = FALSE, fia = NA_character_) {
  dflt <- c(curve_defaults(pkg, "GrowthOptions"), curve_defaults(pkg, "ClimateOptions"))
  go <- as.list(datasheet(sc, "lucasCore_GrowthOptions", optional = TRUE, lookupsAsFactors = FALSE)); if (!length(go$CurveSource)) go <- as.list(as.data.frame(dflt[intersect(names(dflt), c("CurveSource", CURVE_FIT_COLS))]))
  set <- function(src, lib = NA_character_, id = NA_integer_) { g <- as.data.frame(lapply(go, function(x) if (length(x)) x[1] else NA)); g$CurveSource <- src; g$CurveLibrary <- lib; g$CurveScenarioId <- id
    saveDatasheet(sc, g, "lucasCore_GrowthOptions") }
  if (fit) { set(1L); return(list(fit = TRUE, why = "--fit: new curves")) }
  if (!is.na(from)) { if (!file.exists(from)) stop("no library ", from); set(2L, normalizePath(from, winslash = "/")); return(list(fit = FALSE, library = from, why = "--from")) }
  co <- datasheet(sc, "lucasCore_ClimateOptions", optional = TRUE, lookupsAsFactors = FALSE)
  if (is.na(fia)) { home <- tryCatch(datasheet(rsyncrosim::project(sc), "lucasCore_DataSource", optional = TRUE)$DataSourcesHome[1], error = function(e) NA)
    fia <- if (!is.null(home) && !is.na(home)) file.path(home, "forest", "fia-datamart") else NA }
  want <- curve_key(go, if (nrow(co) && "PrismGrid" %in% names(co)) co$PrismGrid[1] else NA, fia, dflt)
  hit <- find_curves(want, curve_lib_dir(pkg), exclude = lib_path, dflt = dflt, seed = seed_of(go))
  if (is.null(hit)) { set(1L); return(list(fit = TRUE, why = sprintf("no library in %s has curves fitted with these options and FIA folder %s", curve_lib_dir(pkg), fia))) }
  set(2L, hit$library, hit$scenario); c(list(fit = FALSE, why = "matching options and FIA folder"), hit) }

if (sys.nframe() == 0L) {
  a <- commandArgs(TRUE); pos <- a[!grepl("^--", a)]; opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), a, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
  if (!length(pos)) stop("Usage: Rscript tools/reuse-curves.R <library.ssim> [--scenario=Build] [--from=<library.ssim>] [--fit]")
  here <- tryCatch(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE)))), error = function(e) "tools")
  pkg <- normalizePath(file.path(here, ".."), winslash = "/"); lp <- normalizePath(pos[1], winslash = "/")
  L <- ssimLibrary(lp); s <- as.data.table(scenario(L, summary = TRUE)); nm <- opt("scenario", "Build")
  id <- s[Name == nm & IsResult == "No", ScenarioId]; if (length(id) != 1) stop(sprintf("expected one scenario named '%s', found %d", nm, length(id)))
  r <- reuse_curves(rsyncrosim::scenario(L, id), pkg, lp, from = opt("from", NA_character_), fit = "--fit" %in% a)
  cat(if (r$fit) sprintf("scenario %d '%s': fits new curves (%s)\n", id, nm, r$why) else
      sprintf("scenario %d '%s': copies the growth curves of %s%s (%s)\n", id, nm, r$library, if (!is.null(r$scenario)) sprintf(", result %d", r$scenario) else "", r$why)) }
