# =============================================================================
# growth-copy.R - stage 2's "Copy from another library": the growth and carbon curves of a result scenario in another lucasCore library
# =============================================================================
# Reads the five sheets stage 2 writes - Merchantable Volume Curves, Live-Tree Carbon Curves, Growth and Carbon Parameters and the
# Growth Curve Report - from the source scenario (Growth Curve Options: Source Library, Source Result Scenario Id; blank = the latest
# result scenario with curves) and writes them as this stage's outputs, so stages 3 and 4 use them as if they had been fitted here.
# The source is read straight from its SQLite file, not opened through SyncroSim: a library made with an earlier lucasCore has an older
# schema, and SyncroSim refuses to open it with this one (found 2026-10-22 when new Data Source columns were added). Ecodivision and
# state class ids are turned into names through the source's own lists. The source must use this library's definitions: every
# ecodivision x forest state class needs a curve, and every name must be in this library's lists. Copied curves do not follow later
# changes to the source.
# =============================================================================
COPY_SHEETS <- c("MerchantableVolumeCurve", "CarbonCurve", "OutputGrowthParameter", "OutputCarbonParameter")

# the Draw sheets of a national growth library (src/growth-draws.R), and the sheet of this stage each one fills
DRAW_SHEETS <- c(MerchantableVolumeCurve = "DrawVolumeCurve", CarbonCurve = "DrawCarbonCurve", OutputGrowthParameter = "DrawGrowthParameter", OutputCarbonParameter = "DrawCarbonParameter")

# The results of a source library that hold curves, newest first: ScenarioId, Seed (the FIA plot resampling seed its own curves were
# fitted with, NA = the plots as sampled) and Draws (the draws it holds in the Draw sheets, a list column). con: its SQLite, read-only.
copy_results <- function(con) {
  tb <- DBI::dbListTables(con); q <- function(s) data.table::as.data.table(DBI::dbGetQuery(con, s))
  r <- q("SELECT DISTINCT ScenarioId FROM lucasCore_OutputGrowthParameter")[order(-ScenarioId)]
  seeds <- if ("lucasCore_GrowthOptions" %in% tb && "FiaResampleSeed" %in% DBI::dbListFields(con, "lucasCore_GrowthOptions")) q("SELECT ScenarioId, FiaResampleSeed FROM lucasCore_GrowthOptions") else data.table::data.table(ScenarioId = integer(), FiaResampleSeed = integer())
  dr <- if ("lucasCore_DrawGrowthParameter" %in% tb) q("SELECT DISTINCT ScenarioId, Draw FROM lucasCore_DrawGrowthParameter") else data.table::data.table(ScenarioId = integer(), Draw = integer())
  r[, Seed := as.integer(seeds$FiaResampleSeed[match(ScenarioId, seeds$ScenarioId)])]
  r[, Draws := lapply(ScenarioId, function(i) as.integer(dr$Draw[dr$ScenarioId == i]))]; r[] }

# Which result of the source to copy for this Build's seed (NA = the plots as sampled), from copy_results(): the newest result whose own
# curves were fitted with that seed, or which holds that draw; sid: Growth Curve Options' Source Result Scenario Id (NA = any).
# Returns list(sid, from = "own" | "draw") or list(sid = NA, why).
copy_choose <- function(res, seed, sid = NA) {
  if (!is.null(sid) && !is.na(sid)) { res <- res[ScenarioId == sid]; if (!nrow(res)) return(list(sid = NA_integer_, why = sprintf("source scenario %d has no growth curves", sid))) }
  for (i in seq_len(nrow(res))) {
    if (identical(res$Seed[i], as.integer(seed)) || (is.na(seed) && is.na(res$Seed[i]))) return(list(sid = res$ScenarioId[i], from = "own"))
    if (!is.na(seed) && seed %in% res$Draws[[i]]) return(list(sid = res$ScenarioId[i], from = "draw")) }
  list(sid = NA_integer_, why = if (is.na(seed)) "no result there was fitted to the plots as sampled (each has a resampling seed of its own)" else
    sprintf("no result there was fitted with seed %d or holds draw %d%s", seed, seed, if (nrow(res) && length(unlist(res$Draws))) sprintf(" (it holds draws %d to %d)", min(unlist(res$Draws)), max(unlist(res$Draws))) else "")) }

# the plan for this Build: copy_choose() on the source library. A source that cannot be read gives list(sid = NA, unread = TRUE), and
# copy_curves() then says why.
copy_plan <- function(opt, seed) tryCatch({
  lp <- normalizePath(opt$CurveLibrary, winslash = "/", mustWork = TRUE)
  con <- DBI::dbConnect(RSQLite::SQLite(), lp, flags = RSQLite::SQLITE_RO); on.exit(DBI::dbDisconnect(con), add = TRUE)
  copy_choose(copy_results(con), seed, opt$CurveScenarioId) }, error = function(e) list(sid = NA_integer_, unread = TRUE))

# What identifies a source result: the day it ran and the lucasCore version, from its run log ("unknown" when the log has neither),
# and the number of draws it holds. con: the source's SQLite, read-only.
copy_edition <- function(con, sid) {
  lg <- tryCatch(DBI::dbGetQuery(con, sprintf("SELECT RunLog FROM core_Scenario WHERE ScenarioId = %d", as.integer(sid)))$RunLog[1], error = function(e) NA_character_)
  l <- if (is.na(lg)) character() else trimws(strsplit(lg, "\r?\n")[[1]])
  st <- grep("^STARTING SIMULATION: ", l, value = TRUE)[1]; d <- if (is.na(st)) NA else as.Date(sub("^STARTING SIMULATION: ([0-9/]+).*", "\\1", st), "%m/%d/%Y")
  v <- sub("^lucasCore -> ", "", grep("^lucasCore -> ", l, value = TRUE)[1])
  n <- if ("lucasCore_DrawGrowthParameter" %in% DBI::dbListTables(con)) DBI::dbGetQuery(con, sprintf("SELECT COUNT(DISTINCT Draw) n FROM lucasCore_DrawGrowthParameter WHERE ScenarioId = %d", as.integer(sid)))$n[1] else 0L
  list(date = if (is.na(d)) "unknown" else format(d, "%Y-%m-%d"), version = if (is.na(v)) "unknown" else v, draws = as.integer(n)) }

# Growth Curve Options: FIA Draws in the Run - the live-tree carbon curves of draws 1 to n of the source result sid (the one this Build's
# own curves were copied from), as rows of this library's FIA Draws: Live-Tree Carbon Curves (names for ecodivision and state class).
# strata: the ecodivision names to keep (the study area's; NULL = all). Stops in plain words when the result does not hold the draws.
copy_run_draws <- function(opt, sid, n, strata = NULL) {
  con <- DBI::dbConnect(RSQLite::SQLite(), normalizePath(opt$CurveLibrary, winslash = "/", mustWork = TRUE), flags = RSQLite::SQLITE_RO); on.exit(DBI::dbDisconnect(con), add = TRUE)
  q <- function(sql) as.data.table(DBI::dbGetQuery(con, sql))
  have <- if ("lucasCore_DrawCarbonCurve" %in% DBI::dbListTables(con)) q(sprintf("SELECT DISTINCT Draw FROM lucasCore_DrawCarbonCurve WHERE ScenarioId = %d", sid))$Draw else integer()
  miss <- setdiff(seq_len(n), have)
  if (length(miss)) fail("Growth Curve Options: FIA draws in the run is %d, but result scenario %d of the source library holds %s. Lower the number, or fit more draws there (Growth Curve Options: FIA Draws)",
                         n, sid, if (length(have)) sprintf("draws %d to %d", min(have), max(have)) else "no draws")
  str2 <- q("SELECT StratumId, Name FROM stsim_Stratum"); scl2 <- q("SELECT StateClassId, Name FROM stsim_StateClass")
  x <- q(sprintf("SELECT * FROM lucasCore_DrawCarbonCurve WHERE ScenarioId = %d AND Draw <= %d", sid, n))
  x[, StratumId := str2$Name[match(StratumId, str2$StratumId)]][, StateClassId := scl2$Name[match(StateClassId, scl2$StateClassId)]]
  if (!is.null(strata)) x <- x[StratumId %in% strata]
  keep <- names(as.data.table(datasheet(scn, ds("DrawCarbonCurve"), optional = TRUE, empty = TRUE)))
  x[, intersect(keep, names(x)), with = FALSE][order(Draw, StratumId, StateClassId, Age)] }

# plan: copy_plan()'s choice (sid, from); NULL = the newest result's own curves, or Source Result Scenario Id's
copy_curves <- function(opt, plan = NULL, seed = NA) {
  lp <- opt$CurveLibrary
  if (is.null(lp) || is.na(lp) || !nzchar(lp)) fail("Growth Curve Options: Copy from another library needs a Source Library (.ssim path)")
  lp <- normalizePath(lp, winslash = "/", mustWork = FALSE)
  if (!file.exists(lp)) fail("Source Library not found: %s", lp)
  if (identical(tolower(lp), tolower(main_library())))
    fail("Source Library is this library: use a Growth Curves scenario as a dependency instead")
  con <- DBI::dbConnect(RSQLite::SQLite(), lp, flags = RSQLite::SQLITE_RO); on.exit(DBI::dbDisconnect(con), add = TRUE)
  tb <- DBI::dbListTables(con); q <- function(sql) as.data.table(DBI::dbGetQuery(con, sql))
  if (!all(paste0("lucasCore_", COPY_SHEETS) %in% tb)) fail("Source Library %s does not use lucasCore (or predates growth curves)", basename(lp))
  sc2 <- q("SELECT ScenarioId, Name FROM core_Scenario")
  with_curves <- q("SELECT DISTINCT ScenarioId FROM lucasCore_OutputGrowthParameter")$ScenarioId
  from_draw <- !is.null(plan) && identical(plan$from, "draw")
  sid <- if (!is.null(plan) && !is.null(plan$sid) && !is.na(plan$sid)) plan$sid else opt$CurveScenarioId
  if (!is.null(sid) && !is.na(sid)) {
    if (!sid %in% sc2$ScenarioId) fail("Source Library %s has no scenario %d", basename(lp), sid)
    if (!sid %in% with_curves) fail("Source scenario %d (%s) has no growth curves: pick a result scenario of a run that included stage 2", sid, sc2[ScenarioId == sid, Name])
  } else {
    if (!length(with_curves)) fail("Source Library %s has no result scenario with growth curves (run stage 2 there first)", basename(lp))
    sid <- max(with_curves)
  }
  nm <- sc2[ScenarioId == sid, Name]
  say("Growth curves copied from %s, result scenario %d (%s)%s", lp, sid, nm, if (from_draw) sprintf(": draw %d of the FIA plots", seed) else "")
  # which edition of the source this was, for the model record (md_curves_note, src/metadata-record.R, reads this line): a library file
  # can be fitted again under the same name, so the result's id, the day it ran, its lucasCore version and the draws it holds say which
  ed <- copy_edition(con, sid)
  say("Curve source: library %s; result scenario %d; run %s; lucasCore %s; draws held %s; copied %s", basename(lp), sid, ed$date, ed$version, if (ed$draws > 0) as.character(ed$draws) else "none",
      if (from_draw) sprintf("draw %d", as.integer(seed)) else "the plots as sampled")

  # every sheet, keeping this library's columns; ecodivision and state class ids -> names through the source's lists
  str2 <- q("SELECT StratumId, Name FROM stsim_Stratum"); scl2 <- q("SELECT StateClassId, Name FROM stsim_StateClass")
  got <- setNames(lapply(COPY_SHEETS, function(sh) {
    x <- if (from_draw) q(sprintf("SELECT * FROM lucasCore_%s WHERE ScenarioId = %d AND Draw = %d", DRAW_SHEETS[[sh]], sid, as.integer(seed)))[, Draw := NULL] else q(sprintf("SELECT * FROM lucasCore_%s WHERE ScenarioId = %d", sh, sid))
    if ("StratumId" %in% names(x)) x[, StratumId := str2$Name[match(StratumId, str2$StratumId)]]
    if ("StateClassId" %in% names(x)) x[, StateClassId := scl2$Name[match(StateClassId, scl2$StateClassId)]]
    x }), COPY_SHEETS)
  for (sh in COPY_SHEETS) { keep <- names(as.data.table(datasheet(scn, ds(sh), optional = TRUE, empty = TRUE)))
    if (length(keep)) got[[sh]] <- got[[sh]][, intersect(keep, names(got[[sh]])), with = FALSE] }
  cw <- read_default("growth", "forest-type-crosswalk.csv"); scl <- stsim_list("StateClass"); stl <- stsim_list("Stratum")
  want <- CJ(StratumId = stl$Name, StateClassId = scl$Name[match(cw$StateClassId, scl$Id)])
  for (sh in c("MerchantableVolumeCurve", "CarbonCurve")) { x <- got[[sh]]
    bad <- setdiff(unique(c(x$StratumId, x$StateClassId)), c(stl$Name, scl$Name))
    have <- unique(x[, .(StratumId, StateClassId)]); miss <- fsetdiff(want, have)
    check(STAGE, sprintf("copied %s use this library's ecodivisions and state classes", sh), !length(bad), paste(head(bad, 5), collapse = "; "))
    check(STAGE, sprintf("copied %s cover every forest state class x ecodivision", sh), !nrow(miss) && nrow(x) > 0,
          sprintf("%d of %d cells%s", nrow(have), nrow(want), if (nrow(miss)) paste0("; missing e.g. ", paste(head(paste(miss$StratumId, miss$StateClassId, sep = " / "), 3), collapse = "; ")) else "")) }
  if (any(vapply(.checks, function(x) x$Status != "Pass", TRUE))) finish_checks()

  # the source's own Growth Curve Options: differences from this scenario's (stage 3 reads this scenario's for its FIA dead-carbon data)
  o2 <- if ("lucasCore_GrowthOptions" %in% tb) as.list(q(sprintf("SELECT * FROM lucasCore_GrowthOptions WHERE ScenarioId = %d", sid))) else NULL
  fit_cols <- c("LagYears", "MinPlotsLag", "MaximumLag", "Penalty", "MinPlotsEcodivision", "MaximumAge", "MinInventoryYear", "VolumeCapQuantile")
  diffs <- Filter(Negate(is.null), lapply(fit_cols, function(k) { a <- opt[[k]]; b <- o2[[k]]
    if (is.null(b) || !length(b)) return(NULL); if (identical(as.numeric(a), as.numeric(b)) || (all(is.na(a)) && all(is.na(b)))) NULL else sprintf("%s here %s, source %s", k, a, b) }))
  if (!is.null(o2) && length(o2) && length(diffs)) say("Growth Curve Options differ from the source's: %s", paste(diffs, collapse = "; "))
  else if (!is.null(o2) && !length(o2[[1]])) say("The source scenario's Growth Curve Options were empty (it used the package defaults)")

  for (sh in COPY_SHEETS) write_ds(got[[sh]], sh)
  rep <- if ("lucasCore_OutputGrowthReport" %in% tb) q(sprintf("SELECT FileName FROM lucasCore_OutputGrowthReport WHERE ScenarioId = %d", sid)) else data.table()
  if (from_draw) rep <- rep[0]   # (the report shows the source's own curves over the plots as sampled, not this draw's)
  rf <- if (nrow(rep) && !is.na(rep$FileName[1])) file.path(paste0(lp, ".data"), sprintf("Scenario-%d", sid), "lucasCore_OutputGrowthReport", basename(rep$FileName[1])) else NA_character_
  if (!is.na(rf) && file.exists(rf)) { to <- file.path(TD(), basename(rf)); file.copy(rf, to, overwrite = TRUE); write_ds(data.frame(FileName = to), "OutputGrowthReport") }
  check(STAGE, "growth curves copied from another library", TRUE, sprintf("%s, scenario %d (%s)%s: %d volume and %d carbon curve rows", basename(lp), sid, nm, if (from_draw) sprintf(", draw %d", seed) else "",
                                                                         nrow(got$MerchantableVolumeCurve), nrow(got$CarbonCurve)))
  invisible(got) }   # the copied sheets: stage 2 needs the carbon curves for site productivity (outputs reach the library only after the run)
