# =============================================================================
# new-projection.R - add a stand-alone projection scenario: ST-Sim alone, its inputs from a Projection Setup result (mode 2)
# =============================================================================
# Real runs stand alone (user decision 2026-10-23): a projection is an ST-Sim-only scenario whose dependencies supply every input -
# the Projection Setup result (stage 9's draws, targets and fire maps, stage 10's surfaces, and the hand-over: the historical run's
# final state class, age and stock maps as initial conditions; tools/new-projection-setup.R --historical=<id>), then the Build result
# it was made on (flow pathways, climate multipliers, ...), then Stock-Flow Definitions. ST-Sim runs from the historical end for
# --years years. ST-Sim-only scenarios can also run side by side (library multiprocessing, multi-scenario).
# A setup made without the hand-over still works with --stage9: the projection then runs stage 9 itself (names the historical run in
# Projection Start) before ST-Sim, as before - but such scenarios cannot run under multi-scenario multiprocessing.
# Usage: Rscript tools/new-projection.R <library.ssim> --build=<Projection Setup result> [--climate=<Projection Climate result>] [--years=10]
#                                       [--iterations=<n>] [--name="..."] [--replace] [--base=<Build result>] [--also=<id,...>]
#   --base        the Build result the setup was made on (default: found among the setup's dependencies by its name, "Build ...")
#   --also        further results after it (a setup on a quick-test result: --base=<the quick test> --also=<the Build it reran stages on>)
#        Rscript tools/new-projection.R <library.ssim> --build=<result> --historical=<result id> --stage9 [...]   (legacy)
#   --years       projection years to run (default 10; at most to the projection end)
#   --iterations  Monte Carlo iterations (default: the setup's, the draws stage 9 made)
#   --climate     the Projection Climate result (tools/new-projection-climate.R) whose LOCA2 run drives the projection years; without
#                 it they run at normal climate
#   --off=<list>  switch transitions off in this run, a sensitivity test (src/run-switches.R): shortcuts landuse, harvest,
#                 management, fire, mortality or all, or any transition group by name, separated by commas. The setup is not changed
# Prints the new scenario id on the last line.
# =============================================================================
suppressPackageStartupMessages({ library(rsyncrosim); library(data.table) })
a <- commandArgs(TRUE); opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), a, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
pos <- a[!grepl("^--", a)]; if (!length(pos)) stop("usage: Rscript tools/new-projection.R <library.ssim> --build=<Projection Setup result> [--years=10]")
L <- ssimLibrary(normalizePath(pos[1], winslash = "/")); P <- rsyncrosim::project(L, "Definitions")
sc <- as.data.table(scenario(L, summary = TRUE)); legacy <- "--stage9" %in% a
bid <- as.integer(opt("build", NA)); if (is.na(bid) || !bid %in% sc[IsResult == "Yes", ScenarioId]) stop("--build must be a result scenario id (a Projection Setup result)")
B <- scenario(L, bid)
sfd <- sc[Name == "Stock-Flow Definitions" & IsResult == "No", ScenarioId][1]   # absent in a library made in Studio (stage 0 put them in the Build)
sfd <- if (is.na(sfd)) integer(0) else sfd
# a Projection Setup result keeps only the sheets of its own stages: the projection also needs the Build result its setup was made on
setup <- nrow(suppressWarnings(as.data.table(datasheet(B, "lucasCore_OutputSuitability", optional = TRUE)))) > 0 || grepl("^Projection Setup", sc[ScenarioId == bid, Name])
build_of <- NA_integer_
if (setup) { par <- sc[ScenarioId == bid, ParentId]; d <- as.data.table(dependency(scenario(L, if (is.na(par)) bid else par)))
  build_of <- suppressWarnings(as.integer(opt("base", NA)))   # --base: a setup on a quick-test result (its name has no "Build")
  if (is.na(build_of)) build_of <- d[grepl("Build", Name, fixed = TRUE), ScenarioId][1]; if (is.na(build_of)) stop("cannot find the Build result the Projection Setup was made on: pass --base=<id>") }
also <- if (is.na(opt("also", NA))) integer(0) else as.integer(strsplit(opt("also", NA), ",")[[1]])   # further results after the Build (a quick test: the Build it reran stages on)
# the hand-over the setup made (its Projection Start)
pst <- suppressWarnings(as.data.table(datasheet(B, "lucasCore_ProjectionStart", optional = TRUE)))
hid_setup <- if (nrow(pst) && "HistoricalScenarioId" %in% names(pst)) pst$HistoricalScenarioId[1] else NA
hid <- as.integer(opt("historical", NA))
if (!legacy) {
  if (is.na(hid_setup)) stop(sprintf("result %d has no hand-over: make the Projection Setup with --historical=<historical run> (tools/new-projection-setup.R), or pass --historical=<id> --stage9", bid))
  if (!is.na(hid) && hid != hid_setup) stop(sprintf("the setup starts from historical run %d, not %d", hid_setup, hid))
  hid <- hid_setup
} else if (is.na(hid) || !hid %in% sc[IsResult == "Yes", ScenarioId]) stop("--stage9 needs --historical=<result id>")
yh <- max(as.data.table(datasheet(B, "lucasCore_OutputNlcdAnnual"))$Year)
ps <- suppressWarnings(as.data.table(datasheet(B, "lucasCore_OutputProjectionSchedule", optional = TRUE)))
if (!nrow(ps)) stop(sprintf("result %d has no projection schedule (tick Run a projection in Build Options and run stage 9)", bid))
pend <- max(ps$Timestep); pit <- max(ps$Iteration)
ye <- min(pend, yh + as.integer(opt("years", 10))); it <- as.integer(opt("iterations", pit))
if (it > pit) stop(sprintf("the projection schedule has %d iterations", pit))
# --off: transitions switched off in this run (src/run-switches.R); the default name carries what is off
sw <- NULL
if (!is.na(opt("off", NA))) { here <- tryCatch(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE)))), error = function(e) "tools")
  pkg <- normalizePath(file.path(here, ".."), winslash = "/"); source(file.path(pkg, "src", "run-switches.R")); sw <- switch_plan(P, opt("off", NA), pkg) }
nm <- opt("name", paste0(sprintf("Projection %d-%d from %s", yh + 1, ye, sc[ScenarioId == hid, sub(" \\(\\[.*", "", Name)]), if (!is.null(sw)) switch_suffix(sw) else ""))
if (nrow(sc[Name == nm & IsResult == "No"])) { if (!"--replace" %in% a) stop(sprintf("scenario '%s' exists (use --replace)", nm))
  for (i in sc[Name == nm & IsResult == "No", ScenarioId]) delete(L, scenario = i, force = TRUE) }
S <- rsyncrosim::scenario(P, nm)
# One order for every projection (2.5.1): the Projection Climate result first, then the setup, then the Build, then the definitions.
# The climate result holds the projection-year flow multipliers (the setup has none, so they win over the Build's PRISM ones) and,
# because its Climate Setup lists the Projection Setup above the Build, the setup's starting maps (the hand-over); with Sea Level on
# it also holds the setup's transition maps with the sea-level ones added. Every other sheet the projection needs comes from the setup
# (multipliers, adjacency, state attributes, targets) or the Build (the whole Flow Pathways feed). A climate result made with the
# Build above the setup (or without the setup) carries the Build's start-year map instead, which would replace the hand-over: the
# check below stops on it. Without a climate result the projection years run at normal climate (the Build's PRISM multipliers end
# with 1.0 the year after the historical end).
clim <- as.integer(opt("climate", NA))
if (!is.na(clim)) { if (!clim %in% sc[IsResult == "Yes", ScenarioId]) stop("--climate must be a result scenario id (a Projection Climate result)")
  if (!nrow(suppressWarnings(as.data.table(datasheet(scenario(L, clim), "stsim_FlowSpatialMultiplier", optional = TRUE))))) stop(sprintf("result %d has no flow multipliers: run its stage 11 first", clim))
} else cat("note: no --climate: the projection years run at normal climate (make a Projection Climate scenario with tools/new-projection-climate.R)\n")
cl <- if (!is.na(clim)) clim else integer(0)
# a setup whose Mortality page hands the timing and amount to the Projection Climate result has the rates as a lookup and no drawn years:
# the climate result must hold them (lucasCore 2.0.3; ST-Sim stops on a lookup whose variables have no values)
nr <- function(id, sheet, keep = function(z) z) { z <- suppressWarnings(as.data.table(datasheet(scenario(L, id), sheet, optional = TRUE, lookupsAsFactors = FALSE))); if (nrow(z)) nrow(keep(z)) else 0L }
if (setup && nr(bid, "stsim_DistributionValue", function(z) z[!is.na(DistributionTypeId) & startsWith(as.character(DistributionTypeId), "Mortality Rate")]) > 0) {
  if (is.na(clim)) stop(sprintf("Projection Setup %d takes the timing and amount of drought and insect mortality from a Projection Climate result (its Mortality page): pass --climate=<a Projection Climate result that depends on this setup> (tools/new-projection-climate.R --setup=%d)", bid, bid))
  if (!nr(clim, "core_ExternalVariableValue")) stop(sprintf("Projection Climate result %d has no drawn years for drought and insect mortality: it must depend on Projection Setup %d (tools/new-projection-climate.R --setup=%d) and be run with lucasCore 2.0.3 or later", clim, bid, bid)) }
# the climate result must come from a Climate Setup that listed this Projection Setup above the Build (its starting maps are then the setup's)
if (setup && length(cl)) { cpar <- sc[ScenarioId == cl, ParentId]; cd <- as.data.table(dependency(scenario(L, if (is.na(cpar)) cl else cpar)))
  top <- if (nrow(cd)) cd[order(Priority), ScenarioId][1] else NA
  if (is.na(top) || top != bid) stop(sprintf(paste0("Projection Climate result %d was made %s: its starting maps are not this setup's, and listed above the setup it would ",
    "restart the projection from them. Run its Climate Setup again with the Build result, then Projection Setup result %d added after it (on top)"),
    cl, if (!nrow(cd) || !bid %in% cd$ScenarioId) sprintf("without Projection Setup result %d among its dependencies", bid) else sprintf("with result %d above Projection Setup result %d", top, bid), bid)) }
dependency(S) <- c(cl, bid, if (setup) build_of, also, sfd)   # (legacy, a Build result with stage 9 in the pipeline: climate first too)
if (!is.null(sw)) { if (legacy) stop("--off works on a stand-alone projection, not with --stage9 (stage 9 would write the run's multipliers again)")
  switch_apply(S, P, sw, lapply(c(cl, bid, if (setup) build_of, also), function(i) scenario(L, i))) }
if (legacy) { saveDatasheet(S, data.frame(HistoricalScenarioId = hid), "lucasCore_ProjectionStart")
  # Projection Start shares a feed with Projection Options, and a dependency supplies whole feeds: copy the options
  po <- suppressWarnings(as.data.frame(datasheet(B, "lucasCore_ProjectionOptions", lookupsAsFactors = FALSE)))
  po <- po[, setdiff(names(po), c("ProjectionOptionsId", "ScenarioId")), drop = FALSE]
  if (nrow(po)) saveDatasheet(S, po, "lucasCore_ProjectionOptions") }
saveDatasheet(S, data.frame(MinimumTimestep = yh, MaximumTimestep = ye, MinimumIteration = 1L, MaximumIteration = it, IsSpatial = TRUE), "stsim_RunControl")
saveDatasheet(S, data.frame(SummaryOutputSC = TRUE, SummaryOutputSCTimesteps = 1L, SummaryOutputSCAges = FALSE, SummaryOutputSCZeroValues = FALSE,
                            SummaryOutputTR = TRUE, SummaryOutputTRTimesteps = 1L, SummaryOutputTRAges = FALSE, SummaryOutputTRIntervalMean = FALSE,
                            SummaryOutputTA = TRUE, SummaryOutputTATimesteps = 1L, SummaryOutputTAAges = FALSE), "stsim_OutputOptions")   # (TA: management costs, to-do 58)
ev <- ye - yh
saveDatasheet(S, data.frame(RasterOutputSC = TRUE, RasterOutputSCTimesteps = ev, RasterOutputAge = TRUE, RasterOutputAgeTimesteps = ev), "stsim_OutputOptionsSpatial")
saveDatasheet(S, data.frame(SummaryOutputST = TRUE, SummaryOutputSTTimesteps = 1L, SummaryOutputFL = TRUE, SummaryOutputFLTimesteps = 1L,
                            AvgSpatialOutputST = TRUE, AvgSpatialOutputSTTimesteps = ev, AvgSpatialOutputFL = FALSE,
                            SpatialOutputST = TRUE, SpatialOutputSTTimesteps = ev), "stsim_OutputOptionsStockFlow")   # every iteration's stock maps too (src/iteration-stock-maps.R)
stages <- levels(datasheet(S, "core_Pipeline", lookupsAsFactors = TRUE, optional = TRUE)$StageNameId)
st <- grep("ST-Sim|stsim", stages, value = TRUE, ignore.case = TRUE)[1]
if (legacy && !"9 - Projection Transitions" %in% stages) stop("this library has no stage 9 (made before it existed): make the library from a current starter")
saveDatasheet(S, data.frame(StageNameId = if (legacy) c("9 - Projection Transitions", st) else st, RunOrder = if (legacy) 1:2 else 1L), "core_Pipeline")
description(S) <- sprintf(paste0("Stand-alone projection %d-%d, %d iteration(s), spatial (made by tools/new-projection.R). Starts from historical run %d's %d state class, ",
  "age and stock maps. %s Depends on %sresult %d%s%s. Maps in %d and %d."), yh + 1, ye, it, hid, yh,
  if (legacy) "Pipeline: stage 9 (writes the starting maps and the draws) then ST-Sim." else "Pipeline: ST-Sim alone; the Projection Setup made the hand-over, the draws and the surfaces.",
  "", bid, paste0(if (!is.na(clim)) sprintf(", the Projection Climate result '%s' (%d)", sc[ScenarioId == clim, Name], clim) else " (no Projection Climate: normal climate in the projection years)",
                  if (setup) sprintf(", its Build result %d", build_of) else ""), if (length(sfd)) sprintf(" and Stock-Flow Definitions (%d)", sfd) else "", yh, ye)
if (!is.null(sw)) description(S) <- paste0(description(S), switch_describe(sw))
cat(sprintf("scenario '%s': from historical run %d (%d), %s %d, %d-%d, %d iteration(s), %s\n", nm, hid, yh, if (setup) "setup" else "build", bid, yh + 1, ye, it,
            if (legacy) "stage 9 + ST-Sim" else "ST-Sim only"))
cat(scenarioId(S), "\n")
