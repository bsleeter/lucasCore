# =============================================================================
# release.R - the data release (to-do 14, Phase 3): chosen runs of a Build as a folder laid out for ScienceBase, with a CSDGM record each
# =============================================================================
# rl_release(lib, build, runs, out, dir, ...)  writes the whole folder; stage 17 and tools/data-release.R both call it:
#   <out>/README.txt  release.xml  contents.csv  model/  historical/<run>/  projections/<run>/  comparison/  archive/
# Reads the library by read-only SQL and the runs' maps from its data folder, and writes nothing to the library.
# The columns exported are exactly those of defaults/metadata/data-dictionary.csv: rl_check_tables compares each header with it.
# ScienceBase holds 100 files per item, so each map variable of a run is one zip of its yearly cloud-optimized GeoTIFFs, and each folder is an item of its own.
# Metadata must not interpret results (USGS model-output guidance, 2018): the records say what was done and what was compared, not what it means.
# What only a person can supply comes from the Release Information page (rl_read_info), over record-defaults.csv; what is still missing is listed in draft.
# Release status: a Draft lists it; Provisional and Approved fail on it. The metadata identifier is optional: in a ScienceBase release the Data Release team assigns
# it during publication (Metadata Review Checklist 2.6). One typed on the page goes on the parent record only; no record carries a placeholder or a copy.
# =============================================================================
suppressPackageStartupMessages({ library(data.table); library(DBI); library(RSQLite) })
if (!exists("md_model_content")) stop("source src/metadata.R and src/metadata-record.R before src/release.R")

rl_slug <- function(x) gsub("^-+|-+$", "", gsub("[^a-z0-9]+", "-", tolower(x)))
rl_ro <- function(lib) dbConnect(SQLite(), lib, flags = SQLITE_RO)

# ---- the runs -------------------------------------------------------------------------------------------------------------
# The historical run a projection starts from, else NA: the same rule as run-figures.R's find_history
rl_history <- function(con, rid) {
  if (!dbExistsTable(con, "lucasCore_ProjectionStart")) return(NA_integer_)
  q <- function(s, ...) dbGetQuery(con, sprintf(s, ...))
  par <- q("SELECT ScenarioId FROM core_ScenarioResult WHERE ResultId = %d", rid)$ScenarioId
  ids <- c(rid, par, if (length(par)) q("SELECT DependencyId FROM core_ScenarioDependency WHERE ScenarioId = %d ORDER BY Priority", par[1])$DependencyId)
  for (i in ids) { h <- q("SELECT HistoricalScenarioId FROM lucasCore_ProjectionStart WHERE ScenarioId = %d", i)$HistoricalScenarioId
    if (length(h) && !is.na(h[1])) return(as.integer(h[1])) }
  NA_integer_ }

rl_run_info <- function(con, rid) {
  n <- dbGetQuery(con, sprintf("SELECT Name FROM core_Scenario WHERE ScenarioId = %d", rid))$Name
  if (!length(n)) stop("result ", rid, " is not in this library")
  a <- dbGetQuery(con, sprintf("SELECT MIN(Timestep) y0, MAX(Timestep) y1, MIN(Iteration) i0, MAX(Iteration) i1 FROM stsim_OutputStratumState WHERE ScenarioId = %d", rid))
  if (is.na(a$y0)) stop("result ", rid, " has no ST-Sim output: list result scenarios of historical runs or projections")
  name <- sub(" \\(\\[.*$", "", n); h <- rl_history(con, rid)
  # the run's settings, for its process step: its parent's dependencies name the Build, the setup and the climate it ran on
  par <- dbGetQuery(con, sprintf("SELECT ScenarioId FROM core_ScenarioResult WHERE ResultId = %d", rid))$ScenarioId
  dep <- if (length(par)) dbGetQuery(con, sprintf("SELECT s.Name FROM core_ScenarioDependency d JOIN core_Scenario s ON s.ScenarioId = d.DependencyId WHERE d.ScenarioId = %d ORDER BY d.Priority", par[1]))$Name else character()
  tiles <- dbGetQuery(con, sprintf("SELECT COUNT(*) n FROM core_SpatialMultiprocessing WHERE ScenarioId = %d AND MaskFileName IS NOT NULL", rid))$n
  settings <- sprintf("Simulated %d to %d, %d iteration%s%s%s%s.", a$y0, a$y1, a$i1, if (a$i1 > 1) "s" else "", if (tiles) ", on spatial multiprocessing tiles" else "",
                      if (!is.na(h)) sprintf(", starting from historical result %d", h) else "",
                      if (length(dep)) paste0("; the scenario depends on: ", paste(sub(" \\(\\[.*$", "", dep), collapse = ", ")) else "")
  list(id = rid, name = name, slug = rl_slug(name), history = h, kind = if (is.na(h)) "historical" else "projection",
       folder = if (is.na(h)) "historical" else "projections", years = c(a$y0, a$y1), iterations = c(a$i0, a$i1), settings = settings) }

# Two results of one scenario have one name: the later takes its id
rl_unique_slugs <- function(runs) { s <- vapply(runs, `[[`, "", "slug"); d <- s %in% s[duplicated(s)]
  for (i in which(d)) runs[[i]]$slug <- sprintf("%s-%d", s[i], runs[[i]]$id)
  runs }

# ---- tables ---------------------------------------------------------------------------------------------------------------
# A run can be saved without its secondary or tertiary strata (ST-Sim's output options): its rows then hold none, and the column says All, as
# it does for a stratum the release leaves out. NA stays what it is in a run saved with them: a cell outside every unit of that stratum
RL_OUTPUT <- c("state-classes.csv" = "stsim_OutputStratumState", "transitions.csv" = "stsim_OutputStratumTransition", "stocks.csv" = "stsim_OutputStock", "flows.csv" = "stsim_OutputFlow")
rl_saved_strata <- function(con, table, rid) { t <- RL_OUTPUT[[table]]; a <- if (table == "flows.csv") "From" else ""
  vapply(c("Secondary", "Tertiary"), function(s) nrow(dbGetQuery(con, sprintf("SELECT 1 FROM %s WHERE ScenarioId = %d AND %s%sStratumId IS NOT NULL LIMIT 1", t, rid, a, s))) > 0, TRUE) }
# strata: 1 all three, 2 primary and secondary, 3 primary only, 4 none. A stratum left out keeps its column, holding "All", and its rows are added
# together. by_year: ordered by year first, so that rl_write_summary can work a year at a time
rl_table_sql <- function(table, rid, strata = 1L, by_year = FALSE, saved = c(TRUE, TRUE)) {
  join <- function(a = "") sprintf("LEFT JOIN stsim_Stratum p ON p.StratumId = o.%sStratumId LEFT JOIN stsim_SecondaryStratum s ON s.SecondaryStratumId = o.%sSecondaryStratumId LEFT JOIN stsim_TertiaryStratum t ON t.TertiaryStratumId = o.%sTertiaryStratumId", a, a, a)
  nm <- function(alias, keep) if (keep) paste0(alias, ".Name") else "'All'"
  head <- sprintf("o.Iteration AS iteration, o.Timestep AS year, %s AS primary_stratum, %s AS secondary_stratum, %s AS tertiary_stratum", nm("p", strata <= 3L), nm("s", strata <= 2L && saved[1]), nm("t", strata == 1L && saved[2]))
  q <- function(keys, n, value, from, a = "") { k <- seq_len(n); sprintf("SELECT %s, %s, %s FROM %s WHERE o.ScenarioId = %d GROUP BY %s ORDER BY %s", head, keys, value, sprintf(from, join(a)), rid,
                                                 paste(k, collapse = ", "), paste(if (by_year) c(k[-1], 1L) else k, collapse = ", ")) }
  switch(table,
    "state-classes.csv" = q("c.Name AS state_class", 6L, "SUM(o.Amount) AS area_ha", "stsim_OutputStratumState o %s JOIN stsim_StateClass c ON c.StateClassId = o.StateClassId"),
    "transitions.csv"   = q("g.Name AS transition_group", 6L, "SUM(o.Amount) AS area_ha", "stsim_OutputStratumTransition o %s JOIN stsim_TransitionGroup g ON g.TransitionGroupId = o.TransitionGroupId"),
    "stocks.csv"        = q("c.Name AS state_class, g.Name AS stock_group", 7L, "SUM(o.Amount) AS carbon_t", "stsim_OutputStock o %s JOIN stsim_StateClass c ON c.StateClassId = o.StateClassId JOIN stsim_StockGroup g ON g.StockGroupId = o.StockGroupId"),
    "flows.csv"         = q("c.Name AS state_class, y.Name AS transition_type, g.Name AS flow_group", 8L, "SUM(o.Amount) AS carbon_t", "stsim_OutputFlow o %s JOIN stsim_StateClass c ON c.StateClassId = o.FromStateClassId LEFT JOIN stsim_TransitionType y ON y.TransitionTypeId = o.TransitionTypeId JOIN stsim_FlowGroup g ON g.FlowGroupId = o.FlowGroupId", "From"),
    stop("no export for ", table)) }

# ---- what a release holds (the What to Include page; blank = the default) -------------------------------------------------------
# tables: 1 a summary across the iterations, 2 every iteration, 3 both. strata: see rl_table_sql. maps: per variable, 1 none, 2 the
# iterations listed, 3 every iteration (carbon and flow are averages: TRUE or FALSE). empty: write the maps of a group with nothing in
# them. archive: 1 the model ready to run, 2 the whole library, 3 none
rl_iterations <- function(text) { if (is.null(text) || is.na(text) || !nzchar(trimws(text))) return(1L)
  p <- strsplit(trimws(text), "[,; ]+")[[1]]; n <- suppressWarnings(as.integer(p))
  if (anyNA(n) || any(n < 1L) || any(as.character(n) != p)) stop("iterations to map: write whole numbers separated by commas, such as 1, 5, 11 (found: ", text, ")")
  sort(unique(n)) }
rl_content <- function(opt = NULL) {
  v <- function(k, d) { o <- if (is.null(opt) || !nrow(opt) || !k %in% names(opt)) NA else opt[[k]][1]; if (is.na(o)) d else o }
  code <- function(k, d, levels) { o <- v(k, d); if (is.numeric(o)) return(as.integer(o)); i <- match(as.character(o), levels); if (is.na(i)) stop(k, ": ", o, " is not one of its choices"); i }   # rsyncrosim gives a list column as its text
  per <- c("None", "The iterations listed", "Every iteration"); yes <- c("Yes", "No")
  x <- list(tables = code("Tables", 1L, c("A summary across the iterations", "Every iteration", "Both")), low = as.numeric(v("PercentileLow", 10)), high = as.numeric(v("PercentileHigh", 90)),
            strata = code("TableStrata", 1L, c("All three strata", "Primary and secondary", "Primary only", "None (the whole study area)")),
            maps = list(`state-class` = code("MapStateClass", 2L, per), age = code("MapAge", 2L, per), transition = code("MapTransition", 2L, per), stock = code("MapStock", 2L, per),
                        carbon = code("MapCarbon", 1L, yes) == 1L, flow = code("MapFlow", 1L, yes) == 1L),
            iterations = rl_iterations(as.character(v("MapIterations", NA))), empty = code("MapEmptyGroups", 1L, c("Left out", "Written")) == 2L,
            archive = code("Archive", 1L, c("The model, ready to run, without the results of the runs", "The whole library", "None")))
  if (!(x$low >= 0 && x$low < x$high && x$high <= 100)) stop(sprintf("percentiles of the summary: %s and %s; the lower must be below the upper, both from 0 to 100", x$low, x$high))
  x }
RL_EVERYTHING <- list(tables = 2L, low = 10, high = 90, strata = 1L, maps = list(`state-class` = 3L, age = 3L, transition = 3L, stock = 3L, carbon = TRUE, flow = TRUE), iterations = 1L, empty = TRUE, archive = 2L)

# What was chosen, in words, for a run's record and the README
rl_content_text <- function(content, n) { c1 <- content; pct <- function(p) format(p, trim = TRUE)
  st <- c("each combination of the three strata", "the primary and secondary strata, with the tertiary stratum added together", "the primary stratum, with the secondary and tertiary strata added together", "the whole study area, with the strata added together")[c1$strata]
  tb <- c(sprintf("as a summary across the %d iterations (%%s)", n), "for every iteration", sprintf("for every iteration and as a summary across the %d iterations (%%s)", n))[c1$tables]
  how <- sprintf("the mean, minimum and maximum and the %sth and %sth percentiles, an iteration with no row for a combination counting as zero", pct(c1$low), pct(c1$high))
  its <- paste(c1$iterations, collapse = ", "); per <- names(Filter(function(m) is.numeric(m), c1$maps)); lab <- c(`state-class` = "state class", age = "age", transition = "transition", stock = "carbon stock")
  pick <- function(k) { v <- lab[per[vapply(per, function(p) c1$maps[[p]] == k, TRUE)]]; if (length(v)) paste(v, collapse = ", ") else NULL }
  mp <- c(if (!is.null(pick(3L))) sprintf("%s maps of every iteration", pick(3L)), if (!is.null(pick(2L))) sprintf("%s maps of iteration%s %s", pick(2L), if (length(c1$iterations) > 1) "s" else "", its),
          if (!is.null(pick(1L))) sprintf("no %s maps", pick(1L)), if (!c1$maps$carbon) "no average carbon stock maps", if (!c1$maps$flow) "no average carbon flow maps",
          if (!c1$empty) "no maps of a group whose maps hold nothing but zeros")
  sprintf("This release holds the land and carbon tables %s, for %s. Of the maps of single iterations it holds: %s.", if (grepl("%s", tb, fixed = TRUE)) sprintf(tb, how) else tb, st, paste(mp, collapse = "; ")) }

# The quantile of sorted values (type 7, R's default)
rl_q <- function(s, p) { n <- length(s); h <- (n - 1) * p + 1; lo <- floor(h); hi <- ceiling(h); s[lo] + (h - lo) * (s[hi] - s[lo]) }
# One table as a summary across the iterations: <name>-summary.csv, a row per year and combination with the mean, minimum, maximum and two
# percentiles of the n iterations. ST-Sim writes no row for an iteration with nothing in a combination, so the missing ones count as zero.
# The query comes ordered by year and the summary is worked a year at a time, since a run's flows are hundreds of millions of rows
rl_write_summary <- function(con, table, rid, slug, out, n, low = 10, high = 90, strata = 1L, chunk = 1e6L) {
  file <- sub("[.]csv$", "-summary.csv", table); f <- file.path(out, file); unlink(f); rows <- 0; rng <- list(); cols <- NULL; buf <- NULL
  one <- function(d) { val <- names(d)[ncol(d)]; keys <- setdiff(names(d), c("iteration", val)); setnames(d, val, "v")
    s <- d[, { z <- sort(c(v, numeric(max(0L, n - .N)))); list(mean = sum(v) / n, minimum = z[1], maximum = z[length(z)], lower = rl_q(z, low / 100), upper = rl_q(z, high / 100)) }, by = keys]
    for (j in c("mean", "minimum", "maximum", "lower", "upper")) set(s, j = j, value = round(s[[j]], 4))
    s[, iterations := n]; s <- cbind(run = rep(slug, nrow(s)), s); cols <<- names(s)
    for (j in c("year", "mean", "minimum", "maximum", "lower", "upper")) if (nrow(s)) rng[[j]] <<- range(c(rng[[j]], range(s[[j]], na.rm = TRUE)))
    fwrite(s, f, append = rows > 0, na = "NA", bom = FALSE); rows <<- rows + nrow(s) }
  saved <- rl_saved_strata(con, table, rid); res <- dbSendQuery(con, rl_table_sql(table, rid, strata, by_year = TRUE, saved = saved)); on.exit(dbClearResult(res))
  repeat { d <- as.data.table(dbFetch(res, n = chunk)); done <- dbHasCompleted(res); buf <- if (is.null(buf)) d else rbind(buf, d)
    if (done) { if (nrow(buf) || !rows) one(buf); break }
    last <- buf$year[nrow(buf)]; whole <- buf$year < last; if (any(whole)) { one(buf[whole]); buf <- buf[!whole] } }
  list(file = file, path = f, rows = rows, ranges = rng, columns = cols, saved = saved) }

# One table to CSV in chunks (a run's flows are millions of rows), with what the record needs: rows, and each number column's range
rl_write_table <- function(con, table, rid, slug, out, chunk = 5e5L, strata = 1L) {
  f <- file.path(out, table); unlink(f); rows <- 0; rng <- list(); cols <- NULL
  saved <- rl_saved_strata(con, table, rid); res <- dbSendQuery(con, rl_table_sql(table, rid, strata, saved = saved)); on.exit(dbClearResult(res))
  repeat {
    d <- as.data.table(dbFetch(res, n = chunk)); if (!nrow(d) && rows > 0) break
    d <- cbind(run = rep(slug, nrow(d)), d); cols <- names(d)
    num <- intersect(names(d), c("area_ha", "carbon_t")); for (j in num) set(d, j = j, value = round(d[[j]], 4))
    for (j in intersect(names(d), c("iteration", "year", num))) if (nrow(d)) { r <- range(d[[j]], na.rm = TRUE); rng[[j]] <- range(c(rng[[j]], r)) }
    fwrite(d, f, append = rows > 0, na = "NA", bom = FALSE); rows <- rows + nrow(d)
    if (dbHasCompleted(res)) break
  }
  list(file = table, path = f, rows = rows, ranges = rng, columns = cols, saved = saved) }

rl_check_tables <- function(stats, dict) unlist(lapply(stats, function(s) {
  want <- md_columns(dict, s$file)$Column
  if (identical(s$columns, want)) character() else sprintf("%s: columns %s, the dictionary has %s", s$file, paste(s$columns, collapse = ","), paste(want, collapse = ",")) }))

# ---- tables from lucasCore's own output sheets -----------------------------------------------------------------------------
# Rows as a CSV, with what the record needs. Real numbers are rounded to 4 places, like the ST-Sim tables
rl_stats <- function(d, file, out) {
  dir.create(out, showWarnings = FALSE, recursive = TRUE); rng <- list()
  for (k in names(d)) if (is.double(d[[k]])) set(d, j = k, value = round(d[[k]], 4))
  for (k in setdiff(names(d), "run")) if (is.numeric(d[[k]]) && any(is.finite(d[[k]]))) rng[[k]] <- range(d[[k]][is.finite(d[[k]])])
  fwrite(d, file.path(out, file), na = "NA", bom = FALSE)
  list(file = file, path = file.path(out, file), rows = nrow(d), ranges = rng, columns = names(d)) }

# One query as a table of the release: the SQL names the columns as the dictionary does. NULL when the library has no such sheet (one
# made before it) or the result no rows, so the release leaves the table out
rl_write_query <- function(con, file, table, sql, out, run = NULL) {
  if (!dbExistsTable(con, table)) return(NULL)
  d <- as.data.table(dbGetQuery(con, sql)); if (!nrow(d)) return(NULL)
  if (!is.null(run)) d <- cbind(run = rep(run, nrow(d)), d)
  rl_stats(d, file, out) }

# The newest result of a stage that worked up this run (Wood Products, Run Figures), else NA
rl_newest <- function(con, table, rid) {
  if (!dbExistsTable(con, table)) return(NA_integer_)
  as.integer(dbGetQuery(con, sprintf("SELECT MAX(ScenarioId) id FROM %s WHERE RunScenarioId = %d", table, as.integer(rid)))$id) }

# A run's tables beyond ST-Sim's: harvested wood products (stage 18) and carbon against the Build's carbon capacity (stage 13), each from
# the newest result that names the run. Returns the tables written and the results they came from
rl_write_run_sheets <- function(con, rid, slug, out) {
  w <- rl_newest(con, "lucasCore_OutputWoodProducts", rid); k <- rl_newest(con, "lucasCore_OutputRunCapacity", rid); st <- list()
  if (!is.na(w)) st <- c(st, list(
    rl_write_query(con, "wood-products.csv", "lucasCore_OutputWoodProducts", sprintf("SELECT Iteration AS iteration, Year AS year, Source AS source, Variable AS variable, Mean AS mean, Lower AS lower, Upper AS upper FROM lucasCore_OutputWoodProducts WHERE ScenarioId = %d ORDER BY Variable, Iteration, Year", w), out, slug),
    rl_write_query(con, "wood-products-end-use.csv", "lucasCore_OutputWoodProductsEndUse", sprintf("SELECT Year AS year, EndUse AS end_use, InUse AS in_use FROM lucasCore_OutputWoodProductsEndUse WHERE ScenarioId = %d ORDER BY EndUse, Year", w), out, slug),
    rl_write_query(con, "wood-products-spin-up.csv", "lucasCore_OutputWoodProductsScale", sprintf("SELECT Iteration AS iteration, Region AS region, Wood AS wood, RunCarbon AS run_carbon, HistoryVolume AS history_volume, Scale AS scale FROM lucasCore_OutputWoodProductsScale WHERE ScenarioId = %d ORDER BY Region, Wood, Iteration", w), out, slug)))
  if (!is.na(k)) st <- c(st, list(
    rl_write_query(con, "carbon-against-capacity.csv", "lucasCore_OutputRunCapacity", sprintf("SELECT Year AS year, Stock AS stock, Capacity AS capacity, UpperBound AS upper_bound, RealisedShare AS realised_share, Deficit AS deficit, DeficitLandUse AS deficit_land_use, DeficitCover AS deficit_cover, DeficitDisturbed AS deficit_disturbed, DeficitLive AS deficit_live, DeficitDead AS deficit_dead FROM lucasCore_OutputRunCapacity WHERE ScenarioId = %d AND RunScenarioId = %d ORDER BY Year", k, as.integer(rid)), out, slug)))
  st <- Filter(Negate(is.null), st); has <- function(p) any(startsWith(vapply(st, `[[`, "", "file"), p))
  list(tables = st, wood = if (has("wood-products")) w else NA_integer_, capacity = if (has("carbon-against")) k else NA_integer_) }

# The Build's carbon capacity (stage 8): its two tables, with names for the strata and state class ids
rl_write_capacity_tables <- function(con, build, out) Filter(Negate(is.null), list(
  rl_write_query(con, "carbon-capacity.csv", "lucasCore_OutputCarbonCapacity", sprintf("SELECT p.Name AS primary_stratum, s.Name AS secondary_stratum, o.Cover AS land_cover, o.Cells AS cells, o.MeanCapacity AS mean_capacity, o.MeanStart AS mean_start, o.Capacity AS capacity, o.UpperBound AS upper_bound, o.StartStock AS start_stock, o.RealisedShare AS realised_share FROM lucasCore_OutputCarbonCapacity o LEFT JOIN stsim_Stratum p ON p.StratumId = o.StratumId LEFT JOIN stsim_SecondaryStratum s ON s.SecondaryStratumId = o.SecondaryStratumId WHERE o.ScenarioId = %d ORDER BY 1, 2, 3", build), out),
  rl_write_query(con, "carbon-capacity-by-type.csv", "lucasCore_OutputCarbonCapacityType", sprintf("SELECT p.Name AS primary_stratum, c.Name AS state_class, o.Cells AS cells, o.ReturnInterval AS return_interval, o.MeanAge AS mean_age, o.Live AS live, o.DeadWood AS dead_wood, o.Litter AS litter, o.Capacity AS capacity, o.UpperBound AS upper_bound FROM lucasCore_OutputCarbonCapacityType o LEFT JOIN stsim_Stratum p ON p.StratumId = o.StratumId LEFT JOIN stsim_StateClass c ON c.StateClassId = o.StateClassId WHERE o.ScenarioId = %d ORDER BY 1, 2", build), out)))

# ---- the results a run stands on ---------------------------------------------------------------------------------------------
# A projection reads a Projection Setup result (stages 9 and 10) and a Projection Climate result (stage 11) as well as the Build, and the Wood
# Products and Run Figures stages work a run's outputs up afterwards. The Build is the model record's; the others are described in the run's
# own record: each stage a process step, each dataset it read a source, and its checks rows of the run's validation.csv.
# The results the run's scenario depends on besides the Build, in the order they were made (the Build is listed last, the newest input first)
rl_run_dependencies <- function(con, rid, build) {
  par <- dbGetQuery(con, sprintf("SELECT ScenarioId FROM core_ScenarioResult WHERE ResultId = %d", as.integer(rid)))$ScenarioId; if (!length(par)) return(integer())
  d <- dbGetQuery(con, sprintf("SELECT d.DependencyId id FROM core_ScenarioDependency d JOIN core_ScenarioResult r ON r.ResultId = d.DependencyId WHERE d.ScenarioId = %d ORDER BY d.Priority DESC", par[1]))$id
  setdiff(as.integer(d), as.integer(build)) }

# The manifest row of the folder a dataset was read from: when it was downloaded, and whether by hand (as md_model_content's sources)
rl_held <- function(man, col, origin) { if (is.null(man) || !nrow(man)) return(data.table())
  m <- man[Column == col & Status == "done" & !is.na(Downloaded)]; if (!is.na(origin)) m <- m[Origin == sub("^the top of the home$", "top", origin)]
  m[order(Downloaded)][seq_len(nrow(m)) == nrow(m)] }

# One such result: log = its run log's lines. when: "before" the simulation (an input) or "after" it (worked up from its outputs)
rl_result_part <- function(con, id, log, cit, manifests = NULL, when = "before") {
  id <- as.integer(id); name <- sub(" \\(\\[.*$", "", dbGetQuery(con, sprintf("SELECT Name FROM core_Scenario WHERE ScenarioId = %d", id))$Name %||% sprintf("result %d", id))
  lg <- md_parse_log(log); lg$stages <- Filter(function(s) grepl("^[0-9]+$", s$number), lg$stages); nums <- vapply(lg$stages, `[[`, "", "number")
  own <- function(t) { if (!dbExistsTable(con, t)) return(data.table()); d <- as.data.table(dbGetQuery(con, sprintf("SELECT * FROM %s WHERE ScenarioId = %d", t, id)))
    if (nrow(d)) d[sub("^([0-9]+).*", "\\1", Stage) %in% nums] else d }   # a result holds its dependencies' rows too: keep the stages it ran itself
  v <- own("lucasCore_OutputValidation"); du <- own("lucasCore_OutputDataSources"); if (nrow(du)) du[, Number := sub("^([0-9]+).*", "\\1", Stage)]
  cited <- if (nrow(du)) intersect(unique(du$DataSource), cit$Column) else character()
  steps <- lapply(lg$stages, function(s) list(
    desc = paste0(s$name, ", in the result scenario \"", name, "\" (id ", id, "; lucasCore ", lg$lucasCore %||% "?", ", ST-Sim ", lg$stsim %||% "?", ", SyncroSim ", lg$syncrosim %||% "?", if (!is.na(s$time)) paste0("; run time ", s$time) else "", "). ", md_sentences(s$lines)),
    srcused = if (nrow(du)) intersect(unique(du[Number == s$number, DataSource]), cited) else character(), date = lg$date %||% format(Sys.Date(), "%Y%m%d")))
  sources <- Filter(Negate(is.null), lapply(cited, function(col) { h <- rl_held(manifests, col, du[DataSource == col, Origin][1])
    md_source(cit, col, if (nrow(h)) substr(h$Downloaded, 1, 10) else NA_character_, paste0("Read by ", paste(unique(vapply(lg$stages[nums %in% du[DataSource == col, Number]], `[[`, "", "name")), collapse = "; "), "."),
              by_hand = nrow(h) > 0 && identical(h$Method, "by hand")) }))
  list(id = id, name = name, when = when, steps = steps, sources = sources, uncited = if (nrow(du)) setdiff(unique(du$DataSource), cit$Column) else character(),
       validation = if (nrow(v)) v[, .(result = name, stage = Stage, check = Check, status = Status, detail = Detail)] else data.table(),
       sources_used = if (nrow(du)) du[, .(result = name, stage = Stage, data_source = DataSource, origin = Origin, files = Files, bytes = Bytes, sha256 = Sha256, note = Note)] else data.table()) }

# ---- the Build's carbon capacity maps ----------------------------------------------------------------------------------------
RL_CAPACITY_MAPS <- c(CapacityFileName = "natural-regime", UpperBoundFileName = "upper-bound", StartStockFileName = "start-stock", LiveFileName = "live", ForestShareFileName = "forest-share")
rl_write_capacity_maps <- function(con, data, build, out) {
  if (!dbExistsTable(con, "lucasCore_OutputCarbonCapacityMap")) return(NULL)
  d <- dbGetQuery(con, sprintf("SELECT * FROM lucasCore_OutputCarbonCapacityMap WHERE ScenarioId = %d", as.integer(build))); if (!nrow(d)) return(NULL)
  suppressPackageStartupMessages(library(terra)); dir.create(out, showWarnings = FALSE, recursive = TRUE); terraOptions(progress = 0)
  tmp <- rl_work(out); on.exit(unlink(tmp, recursive = TRUE)); n <- 0L; lo <- Inf; hi <- -Inf
  for (k in intersect(names(RL_CAPACITY_MAPS), names(d))) { if (is.na(d[[k]][1])) next
    f <- file.path(data, sprintf("Scenario-%d", as.integer(build)), "lucasCore_OutputCarbonCapacityMap", basename(d[[k]][1])); if (!file.exists(f)) next
    r <- rast(f); mm <- minmax(r, compute = TRUE); if (is.finite(mm[1, 1])) { lo <- min(lo, mm[1, 1]); hi <- max(hi, mm[2, 1]) }
    writeRaster(r, file.path(tmp, sprintf("carbon-capacity-%s.tif", RL_CAPACITY_MAPS[[k]])), filetype = "COG", datatype = "FLT4S", NAflag = -9999, gdal = "COMPRESS=DEFLATE", overwrite = TRUE); n <- n + 1L }
  if (!n) return(NULL)
  z <- rl_zip(tmp, file.path(out, "carbon-capacity-maps.zip"))
  list(file = basename(z), maps = n, ranges = list(value = c(lo, hi))) }


# ---- maps ---------------------------------------------------------------------------------------------------------------
# What a run's data folder holds. Group maps carry the group's id, averages iteration 0 (the mean across iterations); the stock maps
# are the same stock groups in each iteration kept, and their files always name the iteration
RL_MAPS <- rbindlist(list(
  list("state-class", "stsim_OutputSpatialState", "^sc[.]", "dictionary", "INT4S"),
  list("age", "stsim_OutputSpatialAge", "^age[.]", "dictionary", "INT4S"),
  list("transition", "stsim_OutputSpatialTransition", "^tg_", "stsim_TransitionGroup", "INT4S"),
  list("carbon", "stsim_OutputAverageSpatialStockGroup", "^avgstkg_", "stsim_StockGroup", "FLT4S"),
  list("stock", "stsim_OutputSpatialStockGroup", "^stkg_", "stsim_StockGroup", "FLT4S"),   # a run on a Build keeps them (src/iteration-stock-maps.R)
  list("flow", "stsim_OutputAverageSpatialFlowGroup", "^avgflog_", "stsim_FlowGroup", "FLT4S")))
setnames(RL_MAPS, c("Variable", "Folder", "Pattern", "Groups", "Type"))

# One row per map file of the run. years NULL = every year (the settled default)
rl_map_files <- function(data, rid, years = NULL) {
  x <- rbindlist(lapply(seq_len(nrow(RL_MAPS)), function(i) { m <- RL_MAPS[i]; d <- file.path(data, sprintf("Scenario-%d", rid), m$Folder)
    f <- if (dir.exists(d)) list.files(d, pattern = paste0(m$Pattern, ".*[.]tif$")) else character()
    if (!length(f)) return(NULL)
    data.table(Variable = m$Variable, Type = m$Type, Table = m$Groups, Path = file.path(d, f),
               GroupId = suppressWarnings(as.integer(sub("^[a-z]+_([0-9]+)[.].*$", "\\1", f))),
               Iteration = as.integer(sub("^.*[.]it([0-9]+)[.].*$", "\\1", f)), Year = as.integer(sub("^.*[.]ts([0-9]+)[.]tif$", "\\1", f))) }))
  if (!nrow(x)) return(x)
  if (!is.null(years)) x <- x[Year %in% years]
  x }

# A working folder for the maps of one zip, with a short name: a long group name in a deep release folder can pass Windows' 260 characters
rl_work <- function(out) { tmp <- file.path(out, "_w"); unlink(tmp, recursive = TRUE); dir.create(tmp, recursive = TRUE); tmp }
# Each variable (each group of a group variable) of the run as one zip of COGs in EPSG:5070, -9999 for no data. Returns one row per zip
rl_zip <- function(folder, zipfile) {
  unlink(zipfile); z <- Sys.which("zip")
  if (nzchar(z)) { w <- setwd(folder); on.exit(setwd(w)); system2(z, c("-q", "-0", "-r", shQuote(normalizePath(dirname(zipfile), winslash = "/") |> file.path(basename(zipfile))), ".")) }
  else if (.Platform$OS.type == "windows") system2("powershell", c("-NoProfile", "-Command", shQuote(sprintf("Add-Type -AssemblyName System.IO.Compression.FileSystem; [IO.Compression.ZipFile]::CreateFromDirectory('%s','%s',[IO.Compression.CompressionLevel]::NoCompression,$false)", normalizePath(folder), file.path(normalizePath(dirname(zipfile)), basename(zipfile))))))
  else stop("no zip program found")
  if (!file.exists(zipfile)) stop("could not write ", zipfile)
  zipfile }

# The maps a release holds of a run (rl_content): the average maps or not, and of the maps of single iterations none, the iterations listed or all
rl_choose_maps <- function(files, content, say = message) { if (!nrow(files)) return(files); m <- content$maps
  keep <- rep(TRUE, nrow(files)); for (v in c("carbon", "flow")) if (!m[[v]]) keep[files$Variable == v] <- FALSE
  for (v in c("state-class", "age", "transition", "stock")) { w <- files$Variable == v; if (!any(w)) next
    if (m[[v]] == 1L) keep[w] <- FALSE else if (m[[v]] == 2L) { keep[w & !files$Iteration %in% content$iterations] <- FALSE
      gone <- setdiff(content$iterations, files$Iteration[w]); if (length(gone)) say(sprintf("No %s maps of iteration %s: the run has none", v, paste(gone, collapse = ", "))) } }
  files[keep] }
rl_write_maps <- function(files, con, slug, out, say = message, many = NULL, empty = TRUE) {
  suppressPackageStartupMessages(library(terra))
  if (!nrow(files)) return(data.table(Variable = character(), Group = character(), File = character(), Path = character(), Maps = integer(), Min = numeric(), Max = numeric(), Year0 = integer(), Year1 = integer()))   # a run with no maps (or none in the years asked for)
  dir.create(out, showWarnings = FALSE, recursive = TRUE); terraOptions(progress = 0)
  if (is.null(many)) many <- length(unique(files[Iteration > 0L, Iteration])) > 1L   # (the run's iterations, when only some are written)
  names_of <- function(tbl, ids) { idc <- sub("^stsim_", "", tbl); dbGetQuery(con, sprintf("SELECT %sId AS Id, Name FROM %s WHERE %sId IN (%s)", idc, tbl, idc, paste(unique(ids), collapse = ","))) }
  group_of <- function(g) if (is.na(g$GroupId)) NA_character_ else { n <- names_of(g$Table, g$GroupId)$Name; if (length(n)) n else sprintf("group-%d", g$GroupId) }
  # the maps of one variable and group into a folder, under the release's names; returns the range of their values
  put <- function(g, group, tmp) { h <- files[Variable == g$Variable & (is.na(GroupId) | GroupId == g$GroupId)]; lo <- Inf; hi <- -Inf
    stem <- paste(c(g$Variable, if (!is.na(group)) rl_slug(group), slug), collapse = "-")
    for (k in seq_len(nrow(h))) {
      r <- rast(h$Path[k]); mm <- minmax(r, compute = TRUE); if (is.finite(mm[1, 1])) { lo <- min(lo, mm[1, 1]); hi <- max(hi, mm[2, 1]) }
      f <- paste0(stem, if ((many || g$Variable == "stock") && h$Iteration[k] > 0L) sprintf("-it%d", h$Iteration[k]) else "", "-", h$Year[k], ".tif")
      writeRaster(r, file.path(tmp, f), filetype = "COG", datatype = g$Type, NAflag = -9999, gdal = "COMPRESS=DEFLATE", overwrite = TRUE)
    }
    list(stem = stem, n = nrow(h), lo = lo, hi = hi, y0 = min(h$Year), y1 = max(h$Year), nothing = !is.finite(lo) || (lo == 0 && hi == 0)) }
  gr <- files[, .(N = .N), by = .(Variable, Type, Table, GroupId)]; one <- gr[Variable != "stock"]; st <- gr[Variable == "stock"]; left <- character()
  z1 <- rbindlist(lapply(seq_len(nrow(one)), function(i) { g <- one[i]; group <- group_of(g)
    tmp <- rl_work(out); on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
    p <- put(g, group, tmp); if (p$nothing && !empty) { left <<- c(left, p$stem); unlink(tmp, recursive = TRUE); return(NULL) }
    z <- rl_zip(tmp, file.path(out, paste0(p$stem, ".zip"))); unlink(tmp, recursive = TRUE)
    data.table(Variable = g$Variable, Group = group, File = basename(z), Path = z, Maps = p$n, Min = p$lo, Max = p$hi, Year0 = p$y0, Year1 = p$y1) }))
  if (length(left)) say(sprintf("%d groups with nothing in their maps left out: %s", length(left), paste(left, collapse = ", ")))
  if (!nrow(z1)) z1 <- data.table(Variable = character(), Group = character(), File = character(), Path = character(), Maps = integer(), Min = numeric(), Max = numeric(), Year0 = integer(), Year1 = integer())
  if (!nrow(st)) return(z1)
  # the stock maps of each iteration: every stock group in one zip, since a zip each would pass ScienceBase's 100 files in a run's folder
  tmp <- rl_work(out); on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  p <- lapply(seq_len(nrow(st)), function(i) { q <- put(st[i], group_of(st[i]), tmp); if (q$nothing && !empty) { unlink(list.files(tmp, pattern = paste0("^", q$stem, "-(it[0-9]+-)?[0-9]+[.]tif$"), full.names = TRUE)); return(NULL) }; q })
  p <- Filter(Negate(is.null), p); if (!length(p)) { unlink(tmp, recursive = TRUE); return(z1) }; v <- function(k) vapply(p, `[[`, 0, k)
  z <- rl_zip(tmp, file.path(out, paste0("stock-", slug, ".zip"))); unlink(tmp, recursive = TRUE)
  rbind(z1, data.table(Variable = "stock", Group = NA_character_, File = basename(z), Path = z, Maps = as.integer(sum(v("n"))), Min = min(v("lo")), Max = max(v("hi")), Year0 = as.integer(min(v("y0"))), Year1 = as.integer(max(v("y1"))))) }

# ---- definitions ----------------------------------------------------------------------------------------------------------
# definitions.csv of this library: every name of every kind, code = the value in the maps (state classes, transition types)
# Strata: only those the runs hold, since a library's strata lists can hold all of the United States. "X [Type]" is the group ST-Sim makes
# of the one type X, so it takes X's definition
rl_definitions <- function(con, dir, runs) {
  defs <- md_definitions(dir); ids <- paste(runs, collapse = ",")
  one <- function(kind, tbl, code = FALSE, where = "") { f <- dbListFields(con, tbl)
    d <- as.data.table(dbGetQuery(con, sprintf("SELECT Name, %s AS Code, %s AS Description FROM %s %s", if (code) "Id" else "NULL", if ("Description" %in% f) "Description" else "NULL", tbl, where)))
    if (!nrow(d)) return(NULL)
    e <- md_define(defs, kind, d$Name, own = setNames(as.character(d$Description), d$Name))
    data.table(kind = kind, name = d$Name, code = d$Code, definition = e$Definition, source = e$Source) }
  used <- function(tbl, col) one("Stratum", tbl, where = sprintf("WHERE %s IN (SELECT DISTINCT %s FROM stsim_OutputStratumState WHERE ScenarioId IN (%s))", col, col, ids))
  x <- rbindlist(list(one("StateClass", "stsim_StateClass", TRUE), one("TransitionGroup", "stsim_TransitionGroup"), one("TransitionType", "stsim_TransitionType", TRUE),
                      one("StockType", "stsim_StockType"), one("StockGroup", "stsim_StockGroup"), one("FlowType", "stsim_FlowType"), one("FlowGroup", "stsim_FlowGroup"),
                      used("stsim_Stratum", "StratumId"), used("stsim_SecondaryStratum", "SecondaryStratumId"), used("stsim_TertiaryStratum", "TertiaryStratumId")))
  for (p in list(c("TransitionGroup", "TransitionType"), c("StockGroup", "StockType"), c("FlowGroup", "FlowType"))) {
    i <- which(x$kind == p[1] & is.na(x$definition) & endsWith(x$name, " [Type]")); if (!length(i)) next
    m <- x[kind == p[2]][match(sub(" \\[Type\\]$", "", x$name[i]), name)]
    set(x, i, "definition", ifelse(is.na(m$definition), NA_character_, paste0("The one ", tolower(sub("(Transition|Stock|Flow)Type", "\\1", p[2])), " type of this name: ", m$definition))); set(x, i, "source", m$source) }
  x[!duplicated(x[, .(kind, name)])] }

# ---- quality --------------------------------------------------------------------------------------------------------------
# Simulated against recorded area of each transition group over the run's years. Numbers only. The record: the Build's Transition Summary
RL_NOT_A_RECORD <- c("NlcdPersist", "All")   # stage 6's Source of a map that allows a transition (src/6-historical-transitions.R)
rl_transition_compare <- function(con, build, rid) {
  src <- if ("Source" %in% dbListFields(con, "lucasCore_OutputTransitionSummary")) "Source" else "NULL"
  rec <- as.data.table(dbGetQuery(con, sprintf("SELECT Timestep, TransitionGroup, Area, %s AS Source FROM lucasCore_OutputTransitionSummary WHERE ScenarioId = %d", src, build)))
  sim <- as.data.table(dbGetQuery(con, sprintf("SELECT o.Timestep, g.Name AS TransitionGroup, SUM(o.Amount) / 100.0 / COUNT(DISTINCT o.Iteration) AS Sim FROM stsim_OutputStratumTransition o JOIN stsim_TransitionGroup g ON g.TransitionGroupId = o.TransitionGroupId WHERE o.ScenarioId = %d GROUP BY 1, 2", rid)))
  # NlcdPersist and All rows (the returns after a disturbance, reforestation) are where a transition may happen, not a record of one: no area to compare
  rec <- rec[!Source %in% RL_NOT_A_RECORD]
  if (!nrow(rec) || !nrow(sim)) return(data.table())
  # the record holds a mix of groups and [Type] groups: both roll up to the family, the name before the colon, which is itself a simulated group.
  # A family with no simulated group of its own name (Wetland Change) is the sum of the simulated groups the record names
  rec[, Family := sub(":.*$", "", TransitionGroup)]
  s1 <- sim[TransitionGroup %in% rec$Family, .(Simulated = sum(Sim), Y0 = min(Timestep), Y1 = max(Timestep)), by = .(Family = TransitionGroup)]
  s2 <- sim[TransitionGroup %in% rec[!Family %in% s1$Family, TransitionGroup]][, Family := sub(":.*$", "", TransitionGroup)][, .(Simulated = sum(Sim), Y0 = min(Timestep), Y1 = max(Timestep)), by = Family]
  x <- merge(rbind(s1, s2),
             rec[Timestep %in% sim$Timestep, .(Recorded = sum(Area)), by = Family], by = "Family")
  setnames(x, "Family", "TransitionGroup"); x[Recorded > 0][order(-Recorded)] }

# A run's tables against its maps: each year's mapped area and Total Ecosystem carbon, computed from the maps of the first iteration
rl_map_table_check <- function(con, files, rid, cell_ha) {
  suppressPackageStartupMessages(library(terra))
  y <- files[Variable == "state-class", Year]; if (!length(y)) return(list(ok = NA, detail = "no state class maps"))
  y <- y[length(y)]; sc <- files[Variable == "state-class" & Year == y][1]
  area <- dbGetQuery(con, sprintf("SELECT SUM(Amount) a FROM stsim_OutputStratumState WHERE ScenarioId = %d AND Iteration = %d AND Timestep = %d", rid, sc$Iteration, y))$a
  mapped <- global(!is.na(rast(sc$Path)), "sum", na.rm = TRUE)[1, 1] * cell_ha
  d <- abs(mapped - area) / area
  list(ok = d < 1e-6, detail = sprintf("%d: %.0f ha in the table, %.0f ha in the state class map", y, area, mapped)) }

# ---- the records ----------------------------------------------------------------------------------------------------------
# One entity per exported file: number columns carry the range actually found, the others the dictionary's domain
rl_entity <- function(dict, file, stats = NULL, label = file) {
  cols <- md_columns(dict, file); if (!nrow(cols)) stop("no dictionary rows for ", file)
  list(label = label, definition = sprintf("Columns of %s.", label), defsrc = "lucasCore data-dictionary.csv",
       attrs = lapply(seq_len(nrow(cols)), function(i) { c1 <- cols[i]; r <- stats$ranges[[c1$Column]]
         dom <- if (!is.null(r) && all(is.finite(r))) list(type = "range", min = format(r[1], scientific = FALSE, trim = TRUE), max = format(r[2], scientific = FALSE, trim = TRUE), units = c1$Units)
                else list(type = "unrep", text = c1$Domain %||% "Free text.")
         list(label = c1$Column, definition = paste0(c1$Definition, if (!is.na(c1$NullValue)) sprintf(" No data: %s.", c1$NullValue) else ""), defsrc = "lucasCore", domain = dom) })) }

rl_model_source <- function(x) {
  list(abbrev = "Model record", citation = x$citation, typesrc = "Online", time = substr(x$metadata$date, 1, 8), current = "publication date",
       contribution = "The Build this run simulates: its inputs, their sources and every Build stage. See model/model.xml.") }

# The first state class map's enumerated codes
rl_state_entity <- function(defs, dict, label) {
  d <- defs[kind == "StateClass" & !is.na(code)]; cols <- md_columns(dict, label)
  list(label = label, definition = cols$Definition[1], defsrc = "lucasCore", attrs = list(list(label = "Value", definition = cols$Definition[1], defsrc = "lucasCore",
    domain = list(type = "enum", values = lapply(seq_len(nrow(d)), function(i) list(value = as.character(d$code[i]), definition = paste0(d$name[i], ": ", d$definition[i] %||% "not defined"), source = "lucasCore definitions.csv")))))) }

rl_run_content <- function(model, run, facts, tables, maps, cmp, runlog, defs, dict, where, parts = list()) {
  x <- model; h <- run$kind == "historical"; yrs <- run$years; nit <- run$iterations[2]
  has <- function(f) f %in% vapply(tables, `[[`, "", "file")
  x$citation$title <- sprintf("LUCAS %s simulation \"%s\" of %s, %s-%s", run$kind, run$name, where, yrs[1], yrs[2])
  x$abstract <- paste(sprintf("This record describes the outputs of one %s simulation of land use and carbon in %s, %s to %s, %s Monte Carlo iteration%s, on the LUCAS model described in the model record.", run$kind, where, yrs[1], yrs[2], nit, if (nit > 1) "s" else ""),
                      "Tables give area by state class, area by transition group, carbon by stock group and carbon by flow group for each year and stratum; maps give the same variables by model cell where the run wrote them.",
                      if (has("wood-products.csv")) "Further tables give the carbon the run harvested as it is followed through wood products in use, landfills and dumps (the Wood Products stage).",
                      if (has("carbon-against-capacity.csv")) "A table sets the run's live biomass, dead wood and litter against the carbon capacity of the land (the model folder holds the capacity).")
  x$purpose <- "To make the outputs of the simulation available with the settings and inputs that produced them."
  x$supplinf <- sprintf("Result scenario \"%s\" (id %s) of the SyncroSim library \"%s\". Run time %s.", run$name, run$id, facts$lib, runlog$total %||% "not recorded")
  x$time <- list(begdate = as.character(yrs[1]), enddate = as.character(yrs[2]), current = "model output")
  x$draft <- c(setdiff(model$draft, c("drafted: title", "drafted: abstract", "drafted: purpose")), sprintf("drafted: title, abstract, purpose of %s", run$slug))
  x$notes <- model$notes[0]

  attracc <- if (!h) "This is a projection: its years have no record to compare with."
    else if (!nrow(cmp)) "No record of transition areas to compare with."
    else paste0("Area of each transition group simulated by this run against the record the Build read (Transition Summary), ", cmp$Y0[1], "-", cmp$Y1[1], ", in square kilometers: ",
                paste(sprintf("%s %s simulated, %s recorded", cmp$TransitionGroup, format(round(cmp$Simulated), big.mark = ",", trim = TRUE), format(round(cmp$Recorded), big.mark = ",", trim = TRUE)), collapse = "; "), ".")
  rows <- vapply(tables, function(s) sprintf("%s %s rows", s$file, format(s$rows, big.mark = ",", trim = TRUE)), "")
  vars <- if (nrow(maps)) paste(sprintf("%s (%d maps)", maps[, .(N = sum(Maps)), by = Variable]$Variable, maps[, .(N = sum(Maps)), by = Variable]$N), collapse = ", ") else "none"
  # the results the run stands on (parts): their stages as steps around the simulation's, their datasets as sources, their checks counted
  psteps <- function(w) unlist(lapply(Filter(function(p) p$when == w, parts), `[[`, "steps"), recursive = FALSE)
  psrc <- unlist(lapply(parts, `[[`, "sources"), recursive = FALSE); psrc <- psrc[!duplicated(vapply(psrc, `[[`, "", "abbrev"))]
  pval <- rbindlist(lapply(parts, `[[`, "validation"), fill = TRUE)
  pv <- if (!nrow(pval)) "" else paste0(sprintf(" The other results this run stands on (%s) ran %d validation checks of their own: %d passed and %d did not (run-validation.csv in the run's folder).", paste(sprintf("\"%s\"", unique(pval$result)), collapse = ", "), nrow(pval), sum(pval$status == "Pass"), sum(pval$status != "Pass")),
                                         if (any(pval$status != "Pass")) paste0(" Not passed: ", paste(sprintf("%s - %s (%s)", pval[status != "Pass", stage], pval[status != "Pass", check], pval[status != "Pass", status]), collapse = "; "), ".") else "")
  x$quality <- list(attracc = attracc,
    logic = paste0("Every column written is the data dictionary's, checked by name when the release was written. The checksums are in contents.csv. Validation checks on the Build are in the model record.", pv),
    complete = sprintf("Tables: %s, every year. %s Maps in this release: %s. A cell's value is -9999 outside the study area. Group maps of stocks and flows are the mean across iterations%s.", paste(rows, collapse = "; "), run$held %||% "The land and carbon tables have a row for every iteration.", vars, if (nrow(maps[Variable == "stock"])) "; the stock maps are the stock groups in single iterations" else ""),
    horizpa = x$quality$horizpa, sources = c(list(rl_model_source(model)), psrc),
    steps = c(psteps("before"), lapply(runlog$stages, function(s) list(desc = paste0(s$name, " (lucasCore ", runlog$lucasCore %||% "?", ", ST-Sim ", runlog$stsim %||% "?", ", SyncroSim ", runlog$syncrosim %||% "?", "). ", run$settings, " ", if (startsWith(s$name, "ST-Sim")) "" else md_sentences(s$lines[!startsWith(s$lines, "[")])), srcused = "Model record", date = runlog$date %||% format(Sys.Date(), "%Y%m%d"))), psteps("after")))
  r_of <- function(v) { m <- maps[Variable == v]; list(ranges = list(value = c(min(m$Min), max(m$Max)))) }
  ent <- lapply(tables, function(s) rl_entity(dict, s$file, s))
  if (nrow(maps[Variable == "state-class"])) ent <- c(ent, list(rl_state_entity(defs, dict, "state-class-<run>-<year>.tif")))
  for (p in list(c("age", "age-<run>-<year>.tif"), c("transition", "transition-<group>-<run>-<year>.tif"), c("carbon", "carbon-<group>-<run>-<year>.tif"), c("stock", "stock-<group>-<run>-it<n>-<year>.tif"), c("flow", "flow-<group>-<run>-<year>.tif")))
    if (nrow(maps[Variable == p[1]])) ent <- c(ent, list(rl_entity(dict, p[2], r_of(p[1]))))
  x$entities <- ent
  x$overview$eaover <- paste0("Names in the tables and codes in the maps are defined in definitions.csv, and columns in data-dictionary.csv, in the release's model folder.", if (nrow(pval)) " The run's folder also holds run-validation.csv and run-data-sources-used.csv: the checks and the datasets of the other results the run stands on." else "")
  x$distribution$formname <- "CSV; zip of cloud-optimized GeoTIFF; PNG"
  x }

# The parent record: the release as a whole
rl_read_info <- function(con, sid) md_read_info(con, sid)   # in metadata-record.R, which stage 16 reads too

rl_no_id <- function(x) { x$theme <- Filter(function(t) t$thesaurus != "USGS Metadata Identifier", x$theme); x }

# What is still to supply for the whole release: the placeholders, and the release text the generator drafted
rl_to_supply <- function(model, info) {
  d <- setdiff(model$draft, c("drafted: title", "drafted: abstract", "drafted: purpose", "placeholder: MetadataId"))
  for (k in c("Title", "Abstract", "Purpose")) if (!md_supplied(info, k)) d <- c(d, paste("drafted: release", tolower(k)))
  if (!md_supplied(info, "IpdsNumber")) d <- c(d, "to supply: IpdsNumber")
  d }

rl_parent_content <- function(model, runs, where, info = NULL) {
  x <- if (md_supplied(info, "MetadataId")) model else rl_no_id(model); y0 <- min(vapply(runs, function(r) r$years[1], 0)); y1 <- max(vapply(runs, function(r) r$years[2], 0))
  x$citation$title <- sprintf("LUCAS simulations of land use and carbon in %s, %s-%s", where, y0, y1)
  x$abstract <- paste(sprintf("This data release holds %d simulation%s of land use and carbon in %s made with the LUCAS model (lucasCore package for ST-Sim in SyncroSim): %s.", length(runs), if (length(runs) > 1) "s" else "", where,
                              paste(vapply(runs, function(r) sprintf("%s (%s, %s-%s)", r$name, r$kind, r$years[1], r$years[2]), ""), collapse = "; ")),
                      "It holds the model record, each simulation's tables and maps with its own record, the figures and the model archive.")
  x$purpose <- "To make the simulations available with the model, inputs and settings that produced them."
  x$supplinf <- "See README.txt for the folders and contents.csv for every file, with its size and SHA-256 checksum."
  if (md_supplied(info, "Title")) x$citation$title <- trimws(info$Title)
  if (md_supplied(info, "Abstract")) x$abstract <- trimws(info$Abstract)
  if (md_supplied(info, "Purpose")) x$purpose <- trimws(info$Purpose)
  if (md_supplied(info, "RevisionNotes")) x$supplinf <- paste0(x$supplinf, " Revision notes: ", trimws(info$RevisionNotes))
  if (md_supplied(info, "AssociatedPublications")) x$supplinf <- paste0(x$supplinf, " Associated publications: ", trimws(info$AssociatedPublications))
  x$time <- list(begdate = as.character(y0), enddate = as.character(y1), current = "model output")
  x$draft <- c(setdiff(model$draft, c("drafted: title", "drafted: abstract", "drafted: purpose")), "drafted: release title, abstract, purpose")
  x$quality$sources <- list(rl_model_source(model)); x$quality$steps <- list(list(desc = "The release folder was written by the lucasCore Data Release stage from the simulations' result scenarios.", srcused = "Model record", date = format(Sys.Date(), "%Y%m%d")))
  x$quality$attracc <- "See each simulation's record."; x$quality$logic <- "See each simulation's record."
  x$quality$complete <- "Every simulation named in the abstract, whole, with the products listed in contents.csv."
  x$entities <- list(); x$overview$eaover <- "Each table and map is described in its simulation's record; names and codes in model/definitions.csv and columns in model/data-dictionary.csv. The release also holds README.txt (the folders and how to cite the release), contents.csv (every file with its size and SHA-256 checksum), release.xml, and in model/ the records and tables model.xml, validation.csv (the Build's checks), data-sources-used.csv (the datasets the Build read) and, for a Build that holds the carbon capacity, carbon-capacity.csv and carbon-capacity-by-type.csv. A run's folder has run-validation.csv and run-data-sources-used.csv, for the other results it stands on: the Projection Setup and Projection Climate a projection ran on, and the Wood Products and Run Figures stages that worked the run up. The figures folders hold PNG figures drawn from the tables. archive/ holds the SyncroSim library backup (.ssimbak, in numbered parts when it is over 30 GB) and how-to-rerun.txt; each simulation has its run.xml, and a comparison of simulations its comparison.xml."
  x$distribution$formname <- "CSV; zip of cloud-optimized GeoTIFF; PNG; XML"
  x }

# ---- figures --------------------------------------------------------------------------------------------------------------
# The results to take figures and comparisons from, the newest of each: Build Figures on this Build, Run Figures of a released run, and a
# comparison of released runs only
rl_find_results <- function(con, build, runs) {
  ids <- paste(runs, collapse = ",")
  q <- function(s, ...) dbGetQuery(con, sprintf(s, ...))
  has <- function(t) dbExistsTable(con, t)
  bf <- if (has("lucasCore_OutputBuildFigure")) q("SELECT MAX(f.ScenarioId) id FROM lucasCore_OutputBuildFigure f JOIN core_ScenarioResult r ON r.ResultId = f.ScenarioId JOIN core_ScenarioDependency d ON d.ScenarioId = r.ScenarioId WHERE d.DependencyId = %d", build)$id else NA
  rf <- if (has("lucasCore_OutputRunFigure")) q("SELECT MAX(ScenarioId) id FROM lucasCore_OutputRunFigure WHERE RunScenarioId IN (%s) GROUP BY RunScenarioId", ids)$id else integer()
  cf <- integer()
  if (has("lucasCore_OutputCompareFigure") && has("lucasCore_CompareRunOptions")) for (i in sort(unique(q("SELECT ScenarioId FROM lucasCore_OutputCompareFigure")$ScenarioId), decreasing = TRUE)) {
    if (all(q("SELECT RunScenarioId FROM lucasCore_CompareRunOptions WHERE ScenarioId = %d", i)$RunScenarioId %in% runs)) { cf <- i; break } }
  wf <- if (has("lucasCore_OutputWoodProductsFigure")) q("SELECT MAX(ScenarioId) id FROM lucasCore_OutputWoodProductsFigure WHERE RunScenarioId IN (%s) GROUP BY RunScenarioId", ids)$id else integer()
  list(build = bf[!is.na(bf)], run = rf, wood = wf, compare = cf) }

# Figures of the listed results, each sent to the folder its result belongs to
rl_copy_figures <- function(con, data, ids, where_run) {
  have <- function(t) dbExistsTable(con, t); got <- character()
  for (id in ids) for (t in c("lucasCore_OutputBuildFigure", "lucasCore_OutputRunFigure", "lucasCore_OutputWoodProductsFigure", "lucasCore_OutputCompareFigure")) { if (!have(t)) next
    d <- as.data.table(dbGetQuery(con, sprintf("SELECT * FROM %s WHERE ScenarioId = %d", t, id))); if (!nrow(d)) next
    for (i in seq_len(nrow(d))) { out <- where_run(t, d[i])
      if (is.null(out)) next
      dir.create(out, showWarnings = FALSE, recursive = TRUE)
      f <- file.path(data, sprintf("Scenario-%d", id), t, basename(d$FileName[i]))
      if (file.exists(f)) { file.copy(f, file.path(out, tolower(basename(f))), overwrite = TRUE); got <- c(got, file.path(out, tolower(basename(f)))) } } }
  got }

# ---- the comparison -------------------------------------------------------------------------------------------------------
# The comparison result's tables, with the run's short name for its id and the dictionary's column names. A table the result has no rows for
# (no carbon capacity in the Build, no management costs) is left out, and a column a library made before it lacks is NA
RL_COMPARE <- list("compare-carbon.csv" = c(table = "lucasCore_OutputCompareCarbon", role = "Role", start_year = "StartYear", end_year = "EndYear", carbon_start = "CarbonStart", carbon_end = "CarbonEnd", carbon_change = "CarbonChange", vs_baseline = "VsBaseline", biomass_change = "BiomassChange", dom_soil_change = "DomSoilChange", npp = "NPP", nep = "NEP", lulc_loss = "LulcLoss", nbp = "NBP", hwp_stored = "HwpStored", hwp_stock_change = "HwpStockChange", nbp_with_products = "NbpWithProducts"),
                   "compare-land.csv" = c(table = "lucasCore_OutputCompareLand", role = "Role", start_year = "StartYear", end_year = "EndYear", fire = "Fire", harvest = "Harvest", urbanization = "Urbanization", forest_change = "ForestChange", developed_change = "DevelopedChange"),
                   "compare-capacity.csv" = c(table = "lucasCore_OutputCompareCapacity", role = "Role", start_year = "StartYear", end_year = "EndYear", capacity = "Capacity", upper_bound = "UpperBound", stock_start = "StockStart", stock_end = "StockEnd", share_start = "ShareStart", share_end = "ShareEnd", deficit_end = "DeficitEnd", vs_baseline = "VsBaseline", deficit_land_use = "DeficitLandUse", deficit_cover = "DeficitCover", deficit_disturbed = "DeficitDisturbed", deficit_live = "DeficitLive", deficit_dead = "DeficitDead"),
                   "compare-cost.csv" = c(table = "lucasCore_OutputCompareCost", role = "Role", iterations = "Iterations", cost = "Cost", revenue = "Revenue", net_cost = "NetCost", net_cost_low = "NetCostLow", net_cost_high = "NetCostHigh", extra_net_cost = "ExtraNetCost", carbon_gain = "CarbonGain", usd_per_mg_c = "UsdPerMgC", usd_per_mg_c_low = "UsdPerMgCLow", usd_per_mg_c_high = "UsdPerMgCHigh", usd_per_mg_co2e = "UsdPerMgCO2e", carbon_gain_with_products = "CarbonGainWithProducts", usd_per_mg_c_with_products = "UsdPerMgCWithProducts", usd_per_mg_c_with_products_low = "UsdPerMgCWithProductsLow", usd_per_mg_c_with_products_high = "UsdPerMgCWithProductsHigh", usd_per_mg_co2e_with_products = "UsdPerMgCO2eWithProducts"))
rl_write_compare <- function(con, id, runs, out, dict) {
  dir.create(out, showWarnings = FALSE, recursive = TRUE)
  Filter(Negate(is.null), lapply(names(RL_COMPARE), function(f) { m <- RL_COMPARE[[f]]; t <- m[["table"]]; m <- m[names(m) != "table"]; if (!dbExistsTable(con, t)) return(NULL)
    d <- as.data.table(dbGetQuery(con, sprintf("SELECT * FROM %s WHERE ScenarioId = %d", t, id))); if (!nrow(d)) return(NULL)
    slug <- vapply(d$RunScenarioId, function(r) { w <- Filter(function(x) x$id == r, runs); if (length(w)) w[[1]]$slug else sprintf("result-%d", r) }, "")
    e <- data.table(run = slug); for (k in names(m)) set(e, j = k, value = if (m[[k]] %in% names(d)) d[[m[[k]]]] else NA_real_)
    fwrite(e, file.path(out, f), na = "NA")
    num <- setdiff(names(e), c("run", "role")); rng <- list(); for (k in num) if (any(!is.na(e[[k]]))) rng[[k]] <- range(e[[k]], na.rm = TRUE)
    list(file = f, path = file.path(out, f), rows = nrow(e), ranges = rng, columns = names(e)) })) }

rl_compare_content <- function(parent, stats, dict, where, runs) {
  x <- rl_no_id(parent); x$citation$title <- sprintf("Comparison of LUCAS simulations of %s", where)
  x$abstract <- paste0("Figures and summary tables comparing these simulations: ", paste(vapply(runs, `[[`, "", "name"), collapse = "; "), ".")
  x$purpose <- "To set the simulations side by side."; x$supplinf <- NA_character_
  x$quality$complete <- "One row per simulation in each table."; x$entities <- lapply(stats, function(s) rl_entity(dict, s$file, s))
  x }

# ---- the model archive ----------------------------------------------------------------------------------------------------
# ScienceBase takes no file over 30 GB, and the backup of a library that holds several runs is larger: such a backup is cut into numbered parts
# (bytes of the one file, in order), which how-to-rerun.txt says how to join. Returns the files that replace f
rl_split <- function(f, limit = 25e9, block = 64e6) {
  size <- file.size(f); if (size <= limit) return(f)
  n <- ceiling(size / limit); parts <- sprintf("%s.part%02dof%02d.%s", tools::file_path_sans_ext(f), seq_len(n), n, tools::file_ext(f))
  src <- file(f, "rb"); on.exit(close(src))
  for (p in parts) { dst <- file(p, "wb"); left <- limit
    while (left > 0) { b <- readBin(src, "raw", min(block, left)); if (!length(b)) break; writeBin(b, dst); left <- left - length(b) }
    close(dst) }
  if (sum(file.size(parts)) != size) stop("the backup could not be cut into parts: ", basename(f))
  on.exit(); close(src); unlink(f); parts }

rl_archive <- function(lib, out, console, limit = 25e9) {
  dir.create(out, showWarnings = FALSE, recursive = TRUE); bk <- paste0(lib, ".backup"); before <- if (dir.exists(bk)) list.files(bk, full.names = TRUE) else character()
  st <- system2(console, c("--backup", sprintf("--lib=\"%s\"", lib), "--extdata"), stdout = TRUE, stderr = TRUE)
  new <- setdiff(if (dir.exists(bk)) list.files(bk, full.names = TRUE) else character(), before)
  if (!length(new)) stop("no backup written: ", paste(st, collapse = " "))
  for (f in new) { ok <- file.rename(f, file.path(out, basename(f))); if (!ok) { file.copy(f, file.path(out, basename(f))); unlink(f) } }
  whole <- file.path(out, basename(new)); files <- unlist(lapply(whole, rl_split, limit = limit)); cut <- length(files) > length(whole)
  writeLines(c("How to rerun these simulations", "",
    "1. Install SyncroSim, its stsim package and the lucasCore version named in the records.",
    if (cut) c(sprintf("2. The backup is over ScienceBase's size for one file, so it is in %d parts. Download them all and join them, in order, into one file:", length(files)),
               sprintf("     Windows:      copy /b \"%s\" \"%s\"", paste(basename(files), collapse = "\"+\""), basename(whole[1])),
               sprintf("     Linux, macOS: cat %s > \"%s\"", paste(sprintf("\"%s\"", basename(files)), collapse = " "), basename(whole[1])),
               "   The joined file's size is the sum of the parts' sizes in contents.csv. Restore it into a new library (SyncroSim Studio, File menu).")
    else "2. Restore the .ssimbak backup in this folder into a new library (SyncroSim Studio, File menu).",
    "3. Open the library. The result scenarios named in the records hold these runs; their parent scenarios hold the settings.",
    "4. Run a parent scenario to repeat a simulation. Land change is stochastic, so a rerun gives a new draw from the same model."), file.path(out, "how-to-rerun.txt"))
  files }

# The results a ready-to-run copy leaves out: the runs themselves and what was worked up from them (figures, comparisons, wood products, records, releases)
rl_run_products <- function(con) dbGetQuery(con, "SELECT DISTINCT r.ResultId id FROM core_ScenarioResult r JOIN core_Pipeline p ON p.ScenarioId = r.ResultId JOIN core_StageName n ON n.StageNameId = p.StageNameId WHERE n.Name LIKE '%ST-Sim%' OR n.Name LIKE '%Figures%' OR n.Name LIKE '%Compare Runs%' OR n.Name LIKE '%Wood Products%' OR n.Name LIKE '%Model Record%' OR n.Name LIKE '%Data Release%'")$id
# A copy of the library without the output rows of those results: every table is copied whole but for the rows of its Output tables that belong to
# them, so the copy is made without reading the runs' hundreds of millions of rows twice. SyncroSim then deletes the result scenarios from the copy
rl_model_library <- function(lib, to, drop, console) {
  unlink(to); con <- dbConnect(RSQLite::SQLite(), to); on.exit(dbDisconnect(con))
  dbExecute(con, sprintf("ATTACH DATABASE 'file:%s?mode=ro' AS s", utils::URLencode(normalizePath(lib, winslash = "/")))); dbExecute(con, "PRAGMA journal_mode = OFF"); dbExecute(con, "PRAGMA synchronous = OFF")
  m <- dbGetQuery(con, "SELECT type, name, sql FROM s.sqlite_master WHERE name NOT LIKE 'sqlite_%'"); tb <- m[m$type == "table", ]
  for (i in seq_len(nrow(tb))) { dbExecute(con, tb$sql[i]); t <- tb$name[i]
    out_rows <- length(drop) && grepl("_Output", t, fixed = TRUE) && "ScenarioId" %in% dbGetQuery(con, sprintf("PRAGMA s.table_info('%s')", t))$name
    dbExecute(con, sprintf("INSERT INTO main.[%s] SELECT * FROM s.[%s]%s", t, t, if (out_rows) sprintf(" WHERE ScenarioId NOT IN (%s)", paste(drop, collapse = ",")) else "")) }
  if (nrow(dbGetQuery(con, "SELECT 1 FROM s.sqlite_master WHERE name = 'sqlite_sequence'"))) { dbExecute(con, "DELETE FROM main.sqlite_sequence"); dbExecute(con, "INSERT INTO main.sqlite_sequence SELECT * FROM s.sqlite_sequence") }
  for (i in which(m$type != "table" & !is.na(m$sql))) dbExecute(con, m$sql[i])
  dbExecute(con, "DETACH DATABASE s"); on.exit(); dbDisconnect(con)
  for (id in sort(drop, decreasing = TRUE)) system2(console, c("--delete", "--scenario", sprintf("--lib=\"%s\"", to), sprintf("--sid=%d", id), "--force"), stdout = TRUE, stderr = TRUE)
  left <- { c2 <- dbConnect(RSQLite::SQLite(), to); on.exit(dbDisconnect(c2)); dbGetQuery(c2, sprintf("SELECT ScenarioId FROM core_Scenario WHERE ScenarioId IN (%s)", paste(c(drop, -1L), collapse = ",")))$ScenarioId }
  if (length(left)) stop("the ready-to-run copy still holds result ", paste(left, collapse = ", "))
  to }
# The backup of that copy: the library as <name> model.ssim with the files of the results it keeps, backed up by SyncroSim, in archive/
rl_archive_model <- function(lib, out, console, work, limit = 25e9) {
  dir.create(out, showWarnings = FALSE, recursive = TRUE); unlink(work, recursive = TRUE); dir.create(work, recursive = TRUE); on.exit(unlink(work, recursive = TRUE))
  con <- dbConnect(RSQLite::SQLite(), lib, flags = RSQLite::SQLITE_RO); drop <- as.integer(rl_run_products(con)); dbDisconnect(con)
  to <- rl_model_library(lib, file.path(work, paste0(tools::file_path_sans_ext(basename(lib)), " model.ssim")), drop, console)
  d <- paste0(lib, ".data"); keep <- setdiff(list.files(d), sprintf("Scenario-%d", drop))
  if (length(keep)) { dir.create(paste0(to, ".data")); file.copy(file.path(d, keep), paste0(to, ".data"), recursive = TRUE) }
  st <- system2(console, c("--backup", sprintf("--lib=\"%s\"", to), "--extdata"), stdout = TRUE, stderr = TRUE); new <- list.files(paste0(to, ".backup"), full.names = TRUE)
  if (!length(new)) stop("no backup written: ", paste(st, collapse = " "))
  for (f in new) { ok <- file.rename(f, file.path(out, basename(f))); if (!ok) { file.copy(f, file.path(out, basename(f))); unlink(f) } }
  whole <- file.path(out, basename(new)); files <- unlist(lapply(whole, rl_split, limit = limit))
  writeLines(c("How to rerun these simulations", "",
    "This backup is the model, ready to run: the library with its Build, the results the runs start from (Projection Setup, Projection Climate)",
    "and every scenario, without the results of the runs themselves, their figures and their wood products. The release's tables and maps hold those.", "",
    "1. Install SyncroSim, its stsim package and the lucasCore version named in the records.",
    if (length(files) > length(whole)) sprintf("2. Join the %d parts of the backup, in order, into one file (Windows: copy /b part1+part2 whole; Linux, macOS: cat), then restore it into a new library (SyncroSim Studio, File menu).", length(files))
    else "2. Restore the .ssimbak backup in this folder into a new library (SyncroSim Studio, File menu).",
    "3. Run the historical scenario, or a projection scenario, to repeat a simulation. Land change is stochastic, so a rerun gives a new draw from the same model.",
    "   The projections start from the Projection Setup result in the library, which was made from the released historical run.",
    "4. The Wood Products, Run Figures and Compare Runs scenarios keep their settings. Pick the new run on each one's page before running it."), file.path(out, "how-to-rerun.txt"))
  list(files = files, dropped = drop) }

# ---- the whole release ----------------------------------------------------------------------------------------------------
rl_write_xml <- function(x, f) { dir.create(dirname(f), showWarnings = FALSE, recursive = TRUE); xml2::write_xml(md_csdgm(x), f); f }

rl_readme <- function(parent, runs, draft, out) { there <- function(...) dir.exists(file.path(out, ...)); c(
  parent$citation$title, strrep("=", nchar(parent$citation$title)), "",
  strwrap(parent$abstract, 90), "",
  if (length(draft)) c("DRAFT: this folder is not ready to publish. Still to supply:", paste0("  - ", draft), "") else character(),
  "Folders", "-------", "release.xml       the parent metadata record (FGDC CSDGM)", "contents.csv      every file, with its size and SHA-256 checksum",
  "model/            the Build: model.xml, definitions.csv, data-dictionary.csv, validation.csv, data-sources-used.csv, figures",
  if (file.exists(file.path(out, "model", "carbon-capacity.csv"))) "                  and its carbon capacity: carbon-capacity.csv, carbon-capacity-by-type.csv, maps/",
  vapply(runs, function(r) sprintf("%-17s %s, %s-%s: run.xml, %s", paste0(r$folder, "/", r$slug, "/"), r$kind, r$years[1], r$years[2],
    paste(c("tables/", if (there(r$folder, r$slug, "maps")) "maps/", if (there(r$folder, r$slug, "figures")) "figures/", if (file.exists(file.path(out, r$folder, r$slug, "run-validation.csv"))) "run-validation.csv and run-data-sources-used.csv (the other results it stands on)"), collapse = ", ")), ""),
  if (there("comparison")) "comparison/       comparison figures and tables, where the runs were compared",
  if (there("archive")) "archive/          the SyncroSim library backup (in numbered parts when it is large) and how to rerun it",
  "review/           for the reviewers: DO NOT upload this folder (it is not in contents.csv)", "",
  "Each folder is one ScienceBase item (a child item for a folder inside another): none holds more than 100 files.", "",
  if (any(vapply(runs, function(r) there(r$folder, r$slug, "maps"), TRUE))) c("Maps: each zip in maps/ holds one variable's yearly cloud-optimized GeoTIFFs, EPSG:5070, no data -9999.", "File names give the variable, the group, the run and the year.", ""),
  "How to cite: see the citation in release.xml.") }

rl_contents <- function(out, rows = list()) {
  f <- list.files(out, recursive = TRUE, all.files = FALSE); f <- f[f != "contents.csv" & !startsWith(f, "review/")]   # review/ is not published
  d <- data.table(file = f, product = sub("/.*$", "", f), bytes = file.size(file.path(out, f)))
  d[!grepl("/", file), product := "release"]
  d[, sha256 := vapply(file.path(out, file), function(p) digest::digest(file = p, algo = "sha256"), "")]
  fwrite(d, file.path(out, "contents.csv")); d }

# content checks (the mp check comes on top). Each row: Check, Pass, Detail
RL_DRAFT_CHECK <- "no placeholder or drafted text is left"   # a Draft release lists it; stage 17 fails on it for Provisional and Approved
rl_checks <- function(contents, defs, stats_issues, xml, draft, maps_check) {
  a <- function(check, pass, detail = "") data.table(Check = check, Pass = isTRUE(pass), Detail = paste(detail, collapse = "; "))
  by_item <- contents[, .N, by = .(item = dirname(file))]; big <- contents[bytes > 30e9]   # each folder is a ScienceBase item of its own: a run's tables, maps and figures are three
  undef <- defs[is.na(definition)]; raw <- unlist(lapply(xml, readLines, warn = FALSE))
  rbind(a("every table's columns match the data dictionary", !length(stats_issues), stats_issues),
        a("every name has a definition", !nrow(undef), if (nrow(undef)) sprintf("%d names without one: %s", nrow(undef), paste(head(undef$name, 8), collapse = ", ")) else ""),
        a("a table's area matches its state class map", all(unlist(maps_check$ok) %in% c(TRUE, NA)), unlist(maps_check$detail)),
        a("no folder holds more than ScienceBase's 100 files", max(by_item$N) <= 100, paste(by_item[N > 100, sprintf("%s: %d", item, N)], collapse = ", ")),
        a("no file passes ScienceBase's 30 GB", !nrow(big), big$file),
        a("no machine path in a record", !any(grepl("[A-Za-z]:[/\\\\][A-Za-z]", raw)), head(grep("[A-Za-z]:[/\\\\][A-Za-z]", raw, value = TRUE), 3)),
        a(RL_DRAFT_CHECK, !length(draft), draft)) }

# The Build's carbon capacity as part of the model record: its two tables and the zip of its maps are written to mdir and each becomes an entity,
# with the rows and ranges read from the files. Stage 17 keeps the files; stage 16 writes them to a scratch folder for the numbers alone
rl_model_capacity <- function(model, con, data, build, dict, mdir, maps = TRUE) {
  cap <- rl_write_capacity_tables(con, build, mdir); capm <- if (maps) rl_write_capacity_maps(con, data, build, file.path(mdir, "maps")) else NULL
  model$entities <- c(model$entities, lapply(cap, function(s) rl_entity(dict, s$file, s)), if (!is.null(capm)) list(rl_entity(dict, "carbon-capacity-<layer>.tif", capm)))
  if (length(cap) || !is.null(capm)) model$distribution$formname <- "GeoTIFF; CSV; zip of cloud-optimized GeoTIFF"
  list(model = model, cap = cap, capm = capm) }
# for md_write_record(extend = ): the same addition for a model record written on its own (stage 16, tools/model-record.R)
rl_model_extend <- function(lib, build, dir, work) function(x) {
  con <- rl_ro(lib); on.exit({ dbDisconnect(con); unlink(work, recursive = TRUE) }); dir.create(work, showWarnings = FALSE, recursive = TRUE)
  rl_model_capacity(x, con, paste0(normalizePath(lib, winslash = "/"), ".data"), build, md_dictionary(dir), work)$model }

rl_release <- function(lib, build, runs, out, dir, every = 1L, years = NULL, maps = TRUE, archive = TRUE, console = NA_character_, say = message, info_scenario = NA_integer_, links = TRUE, content = rl_content()) {
  lib <- normalizePath(lib, winslash = "/"); data <- paste0(lib, ".data"); dict <- md_dictionary(dir)
  dir.create(out, showWarnings = FALSE, recursive = TRUE)
  con <- rl_ro(lib); on.exit(dbDisconnect(con))
  info <- if (is.na(info_scenario)) NULL else rl_read_info(con, info_scenario)
  facts <- md_build_facts(lib, build); whole <- md_model_content(facts, dir, info); model <- rl_no_id(whole)
  R <- rl_unique_slugs(lapply(runs, function(r) rl_run_info(con, r)))
  where <- paste(sub("^[^:]+: ", "", facts$study_area), collapse = ", "); if (!nzchar(where)) where <- "the conterminous United States"
  home_mp <- md_mp_default(facts$home); xml <- character(); issues <- character(); checks <- list(ok = list(), detail = list()); compare <- list()

  # the model
  mdir <- file.path(out, "model"); dir.create(mdir, showWarnings = FALSE)
  dict <- copy(dict); dict[, Definition := gsub("<high>", format(content$high, trim = TRUE), gsub("<low>", format(content$low, trim = TRUE), Definition, fixed = TRUE), fixed = TRUE)]
  defs <- rl_definitions(con, dir, runs); fwrite(defs, file.path(mdir, "definitions.csv"), na = "NA"); fwrite(dict, file.path(mdir, "data-dictionary.csv"), na = "NA")
  fwrite(setnames(facts$validation[, .(Stage, Check, Status, Detail)], tolower), file.path(mdir, "validation.csv"), na = "NA")
  su <- facts$sources_used
  if (nrow(su)) fwrite(su[, .(stage = Stage, data_source = DataSource, origin = Origin, files = Files, bytes = Bytes, sha256 = Sha256, note = Note)], file.path(mdir, "data-sources-used.csv"), na = "NA")
  if (!is.null(facts$boundary)) { bf <- as.character(facts$boundary$BoundaryFileName[1])   # (the study area's own boundary: stage 1's copy of its outline)
    if (!is.na(bf) && file.exists(bf)) { file.copy(bf, file.path(mdir, "study-area-boundary.geojson"), overwrite = TRUE); say("Model: the study area boundary (study-area-boundary.geojson)") }
    else say(sprintf("Model: the study area boundary's outline is not in the Build result (%s): run the Build again to keep it", basename(bf))) }
  # the Build's carbon capacity, where it holds one: two tables and a zip of its maps, each an entity of the model record
  mc <- rl_model_capacity(model, con, data, build, dict, mdir, maps); model <- mc$model; cap <- mc$cap; capm <- mc$capm; issues <- c(issues, rl_check_tables(cap, dict))
  if (length(cap) || !is.null(capm))
    say(sprintf("Model: the carbon capacity (%s)", paste(c(vapply(cap, `[[`, "", "file"), if (!is.null(capm)) sprintf("%s, %d maps", capm$file, capm$maps)), collapse = ", ")))
  xml <- c(xml, rl_write_xml(model, file.path(mdir, "model.xml")))
  say(sprintf("Model: definitions of %d names; record model.xml", nrow(defs)))

  # the runs
  L <- suppressWarnings(rsyncrosim::ssimLibrary(lib))
  log_of <- function(id) { invisible(capture.output(l <- rsyncrosim::runLog(rsyncrosim::scenario(L, id)))); unlist(strsplit(paste(l, collapse = "\n"), "\r?\n")) }; cit <- md_citations(dir)
  for (r in R) { d <- file.path(out, r$folder, r$slug); tb <- file.path(d, "tables"); dir.create(tb, showWarnings = FALSE, recursive = TRUE)
    say(sprintf("Run %d (%s): %s-%s", r$id, r$slug, r$years[1], r$years[2]))
    base <- c("state-classes.csv", "transitions.csv", "stocks.csv", "flows.csv"); n_it <- r$iterations[2] - r$iterations[1] + 1L
    st <- c(if (content$tables != 2L) lapply(base, function(t) rl_write_summary(con, t, r$id, r$slug, tb, n_it, content$low, content$high, content$strata)),
            if (content$tables != 1L) lapply(base, function(t) rl_write_table(con, t, r$id, r$slug, tb, strata = content$strata)))
    r$held <- rl_content_text(content, n_it); sv <- Reduce(`&`, lapply(st, `[[`, "saved"))
    if (!all(sv)) { r$held <- paste(r$held, sprintf("The run was saved without its %s strat%s, so %s in the tables.", paste(c("secondary", "tertiary")[!sv], collapse = " and "), if (sum(!sv) > 1) "a" else "um", if (sum(!sv) > 1) "those columns hold All" else "that column holds All")); say(sprintf("Saved without its %s strata: All in the tables", paste(c("secondary", "tertiary")[!sv], collapse = " and "))) }
    r$settings <- paste(r$settings, r$held)
    # its own sheets: harvested wood products and carbon against the capacity, from the newest result that names the run
    rs <- rl_write_run_sheets(con, r$id, r$slug, tb); st <- c(st, rs$tables)
    issues <- c(issues, rl_check_tables(st, dict))
    say(paste(vapply(st, function(s) sprintf("%s %s rows", s$file, format(s$rows, big.mark = ",", trim = TRUE)), ""), collapse = ", "))
    y <- if (!is.null(years)) years else if (every > 1L) unique(c(seq(r$years[1], r$years[2], by = every), r$years[2])) else NULL
    all_maps <- rl_map_files(data, r$id, y); fm <- rl_choose_maps(all_maps, content, say)
    m <- if (maps) rl_write_maps(fm, con, r$slug, file.path(d, "maps"), say, many = nrow(all_maps) && length(unique(all_maps[Iteration > 0L, Iteration])) > 1L, empty = content$empty) else data.table(Variable = character(), Maps = integer(), Min = numeric(), Max = numeric())
    if (maps) say(sprintf("%d map zips, %d maps", nrow(m), sum(m$Maps)))
    k <- rl_map_table_check(con, fm, r$id, facts$grid$cell^2 / 1e4); checks$ok <- c(checks$ok, k$ok); checks$detail <- c(checks$detail, sprintf("%s: %s", r$slug, k$detail))
    lg <- md_parse_log(log_of(r$id))
    cmp <- if (r$kind == "historical") rl_transition_compare(con, build, r$id) else data.table(); compare[[r$name]] <- cmp
    # the other results the run stands on: the Projection Setup and Projection Climate it depends on, then the stages that worked it up
    ids <- rbind(data.table(id = rl_run_dependencies(con, r$id, build), when = "before"), data.table(id = unique(na.omit(c(rs$wood, rs$capacity))), when = "after"))
    parts <- lapply(seq_len(nrow(ids)), function(i) rl_result_part(con, ids$id[i], log_of(ids$id[i]), cit, facts$manifests, ids$when[i]))
    pv <- rbindlist(lapply(parts, `[[`, "validation"), fill = TRUE); pu <- rbindlist(lapply(parts, `[[`, "sources_used"), fill = TRUE)
    if (nrow(pv)) fwrite(pv, file.path(d, "run-validation.csv"), na = "NA"); if (nrow(pu)) fwrite(pu, file.path(d, "run-data-sources-used.csv"), na = "NA")
    if (length(parts)) say(sprintf("Also in its record: %s (%d checks, %d datasets)", paste(vapply(parts, function(p) sprintf("%s [%d]", p$name, p$id), ""), collapse = "; "), nrow(pv), length(unique(pu$data_source))))
    un <- unique(unlist(lapply(parts, `[[`, "uncited"))); if (length(un)) say(sprintf("No citation for %s: not among the record's sources", paste(un, collapse = ", ")))
    xml <- c(xml, rl_write_xml(rl_run_content(model, r, facts, st, m, cmp, lg, defs, dict, where, parts), file.path(d, "run.xml")))
  }

  # figures, each with its run
  loc <- function(t, row) { if (t == "lucasCore_OutputBuildFigure") return(file.path(mdir, "figures"))
    if (t == "lucasCore_OutputCompareFigure") return(file.path(out, "comparison", "figures"))
    w <- Filter(function(r) identical(as.integer(r$id), as.integer(row$RunScenarioId)), R); if (length(w)) file.path(out, w[[1]]$folder, w[[1]]$slug, "figures") else NULL }
  found <- rl_find_results(con, build, runs)
  fig <- rl_copy_figures(con, data, unlist(found), loc); say(sprintf("%d figures copied, from results %s", length(fig), paste(unlist(found), collapse = ", ")))

  # the parent, the archive, the readme and the contents
  parent <- rl_parent_content(whole, R, where, info)
  arch <- "archive/ holds the SyncroSim library backup (.ssimbak, in numbered parts when it is over 30 GB) and how-to-rerun.txt;"; if (!grepl(arch, parent$overview$eaover, fixed = TRUE)) stop("the parent record's sentence on the archive has changed")
  parent$overview$eaover <- sub(arch, c("archive/ holds a SyncroSim backup (.ssimbak) of the model, ready to run (the library without the results of the runs, their figures and wood products, which the tables and maps hold) and how-to-rerun.txt;", arch, "the release holds no backup of the library;")[if (archive) content$archive else 3L], parent$overview$eaover, fixed = TRUE)
  xml <- c(xml, rl_write_xml(parent, file.path(out, "release.xml")))
  if (length(found$compare)) { cs <- rl_write_compare(con, found$compare, R, file.path(out, "comparison"), dict); issues <- c(issues, rl_check_tables(cs, dict))
    xml <- c(xml, rl_write_xml(rl_compare_content(parent, cs, dict, where, R), file.path(out, "comparison", "comparison.xml"))) }
  if (archive && content$archive == 2L) { a <- rl_archive(lib, file.path(out, "archive"), console); say(sprintf("Model archive, the whole library: %s", paste(basename(a), collapse = ", "))) }
  if (archive && content$archive == 1L) { a <- rl_archive_model(lib, file.path(out, "archive"), console, file.path(out, "_m")); say(sprintf("Model archive, the model ready to run (without results %s): %s", paste(a$dropped, collapse = ", "), paste(basename(a$files), collapse = ", "))) }
  held <- rl_content_text(content, max(vapply(R, function(r) r$iterations[2] - r$iterations[1] + 1L, 0L)))
  held <- paste(held, c("The library backup in archive/ is the model, ready to run: the library without the results of the runs, their figures and wood products.", "The library backup in archive/ is the whole library, with every iteration of every run.", "The release holds no backup of the library; it is available from the point of contact.")[content$archive])
  draft <- unique(rl_to_supply(model, info)); writeLines(c(rl_readme(parent, R, draft, out), "", "What was chosen for this release", "-------------------------------", strwrap(held, 90)), file.path(out, "README.txt"))
  contents <- rl_contents(out); chk <- rl_checks(contents, defs, issues, xml, draft, checks)
  mp <- rbindlist(lapply(xml, function(f) { m <- md_mp(f, home_mp); if (is.null(m) || !nrow(m)) NULL else cbind(Record = sub(paste0(out, "/"), "", f, fixed = TRUE), m) }))
  if (!nrow(mp)) mp <- data.table(Record = character(), Level = character(), Message = character())   # none found: no NA row, and sum(Level == "Error") is 0
  say("Review packet: checking the files")
  review <- rl_review_checks(out, contents, xml, R, defs, dict, chk, info %||% list(), links)
  rl_review_packet(out, dir, contents, review, mp, R, compare, facts, model, parent, draft, info %||% list(), xml, home_mp)
  say(sprintf("Review packet: review/, %d of %d must-pass checks passed", sum(review[Level == "must", Pass] %in% TRUE), sum(review$Level == "must")))
  list(out = out, runs = R, contents = contents, checks = chk, review = review, mp = mp, records = xml, draft = draft, status = info$ReleaseStatus %||% "Draft", ipds = info$IpdsNumber %||% NA_character_, mp_found = !is.na(home_mp) && file.exists(home_mp)) }
