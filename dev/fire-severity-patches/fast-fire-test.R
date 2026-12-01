# Fast fire test (about 25 min instead of about 85): stage 9 alone, its fire rows swapped into a copy of a full Projection Setup
# result (so stage 10's suitability, which fire does not use, is recycled), then a short projection.
#   1. a copy of the setup input with only stage 9 in its pipeline is run (about 10 min)
#   2. a copy of the full setup result gets that run's fire rows: every row of the fire group and its severity members in the
#      spatial multipliers, multiplier values, size distribution and prioritization, ignitions, time since transition and its initial
#      map, the fire lookup's distribution values, and the Fire page and its outputs. Every other row stays the full result's.
#   3. a copy of the projection runs on it for `years` years (all iterations: they cost nothing extra), with the same dependencies.
# Usage: Rscript fast-fire-test.R <library> <setup input id> <full setup result id> <projection id> <climate result id> <build id> <label> [years = 10] [stage 9 result to reuse]
# (the setup input's other stages must match the full result's: only fire may differ)
suppressMessages({ library(rsyncrosim); library(data.table) })
a <- commandArgs(TRUE); L <- a[1]; s_in <- as.integer(a[2]); s_full <- as.integer(a[3]); p_src <- as.integer(a[4]); clim <- as.integer(a[5]); build <- as.integer(a[6])
lab <- a[7]; yrs <- if (length(a) > 7) as.integer(a[8]) else 10L; x9_id <- if (length(a) > 8) as.integer(a[9]) else NA_integer_
lib <- suppressWarnings(ssimLibrary(L, session = session())); t_all <- Sys.time()
FIRE_RATE_ALL <- "Fire Rate: Study Area"; FIRE_SEV <- "Fire Severity: "
mins <- function(t) as.numeric(difftime(Sys.time(), t, units = "mins"))

# ---- 1. stage 9 alone --------------------------------------------------------------------------------------------------------
if (!is.na(x9_id)) { x9 <- scenario(lib, x9_id); X <- x9_id; cat("stage 9 alone: reusing result", X, "\n") } else {
  s9 <- scenario(lib, sprintf("Fast fire test %s - stage 9", lab), sourceScenario = s_in)
  saveDatasheet(s9, data.frame(StageNameId = "9 - Projection Transitions", RunOrder = 1), "core_Pipeline")
  t0 <- Sys.time(); x9 <- run(s9); X <- scenarioId(x9); cat(sprintf("stage 9 alone: result %d in %.1f min\n", X, mins(t0)))
  lg <- strsplit(paste(runLog(x9), collapse = "\n"), "\n")[[1]]; cat(unique(grep("^Fire|rror|Failure", trimws(lg), value = TRUE)), sep = "\n") }

# ---- 2. its fire rows into a copy of the full setup result -------------------------------------------------------------------
ns <- scenario(lib, sprintf("Fast fire test %s - setup", lab), sourceScenario = s_full)
fo <- as.data.table(datasheet(x9, "lucasCore_FireOptions", lookupsAsFactors = FALSE)); fg <- if (nrow(fo) && "TransitionGroupId" %in% names(fo) && !is.na(fo$TransitionGroupId[1])) as.character(fo$TransitionGroupId[1]) else "Fire"
ds <- function(s, name) as.data.table(datasheet(s, paste0("stsim_", name), optional = TRUE, lookupsAsFactors = FALSE))
xdir <- file.path(paste0(L, ".data"), sprintf("Scenario-%d", X))
full_path <- function(d, name, col) { if (col %in% names(d)) d[!is.na(get(col)) & nzchar(get(col)), (col) := normalizePath(file.path(xdir, paste0("stsim_", name), basename(get(col))), winslash = "\\", mustWork = TRUE)]; d }
is_fire <- function(g) !is.na(g) & (g == fg | startsWith(g, paste0(fg, ": ")))
swap <- function(name, fire_row, file_col = NA) {
  b <- ds(ns, name); x <- ds(x9, name); drop <- c(paste0(name, "Id"), "ScenarioId")
  b <- b[, setdiff(names(b), drop), with = FALSE]; x <- x[, setdiff(names(x), drop), with = FALSE]
  bf <- if (nrow(b)) fire_row(b) else logical(0); xf <- if (nrow(x)) fire_row(x) else logical(0)
  new <- x[xf]; if (!is.na(file_col)) new <- full_path(new, name, file_col)
  out <- rbind(b[!bf], new, fill = TRUE)
  if (nrow(out) || nrow(b)) saveDatasheet(ns, as.data.frame(out), paste0("stsim_", name), append = FALSE)
  cat(sprintf("  %-38s fire rows %5d -> %5d, other rows kept %d\n", name, sum(bf), nrow(new), sum(!bf))) }
by_group <- function(d) is_fire(d$TransitionGroupId)
cat("swapping the fire rows into a copy of setup result", s_full, "\n")
swap("TransitionSpatialMultiplier", by_group, "MultiplierFileName")
swap("TransitionSpatialInitiationMultiplier", by_group, "MultiplierFileName")
swap("TransitionMultiplierValue", by_group)
swap("TransitionSizeDistribution", by_group); swap("TransitionSizePrioritization", by_group)
swap("TimeSinceTransitionGroup", by_group); swap("InitialTSTSpatial", by_group, "TSTFileName")
swap("DistributionValue", function(d) !is.na(d$DistributionTypeId) & (d$DistributionTypeId == FIRE_RATE_ALL | startsWith(d$DistributionTypeId, FIRE_SEV)))
for (sh in c("lucasCore_FireOptions", "lucasCore_OutputFireSeverity", "lucasCore_OutputFireSize", "lucasCore_OutputFireSlope")) {
  d <- datasheet(x9, sh, optional = TRUE, lookupsAsFactors = FALSE); d <- d[, setdiff(names(d), c(paste0(sub("^lucasCore_", "", sh), "Id"), "ScenarioId")), drop = FALSE]
  saveDatasheet(ns, d, sh, append = FALSE) }

# ---- 3. a short projection ---------------------------------------------------------------------------------------------------
np <- scenario(lib, sprintf("Fast fire test %s - projection %d years", lab, yrs), sourceScenario = p_src); dependency(np) <- c(scenarioId(ns), clim, build)
rc <- datasheet(np, "stsim_RunControl"); y_end <- as.integer(rc$MinimumTimestep) + yrs; rc$MaximumTimestep <- y_end; saveDatasheet(np, rc, "stsim_RunControl")
cat(sprintf("projection %d: %s to %d, %s iterations, dependencies %s\n", scenarioId(np), rc$MinimumTimestep, y_end, rc$MaximumIteration, paste(dependency(np)$ScenarioId, collapse = ", ")))
t0 <- Sys.time(); rp <- run(np); cat(sprintf("projection result %d in %.1f min (total %.1f min)\n", scenarioId(rp), mins(t0), mins(t_all)))
saveRDS(c(stage9 = X, setup = scenarioId(ns), projection = scenarioId(np), result = scenarioId(rp)), sprintf("fast-fire-test-%s.rds", gsub("[^A-Za-z0-9]+", "-", lab)))
