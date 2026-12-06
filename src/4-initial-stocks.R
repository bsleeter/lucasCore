# =============================================================================
# 4-initial-stocks.R - stage 4: spin-up and initial carbon stocks by age and last disturbance, per ecodivision x forest state class
# =============================================================================
# Replaces lucasbuilder's spin-up (3-spinup-pre.R, an stsim run, 4-spinup-post.R) with the CBM dead-carbon dynamics of src/dom.R:
# repeated cycles of growth to the return interval ended by high-severity fire (or, per Carbon Assumptions: Spin-up, a share of them
# by clearcut), solved directly as their limit (fixed point), then
# the most recent disturbance - high-severity fire or clearcut - then growth to every age 0..MaximumAge. Live pools come from the
# stage 2 carbon curves; turnover and decay are the flow multipliers stage 3 wrote (read back here, so the spin-up uses exactly the
# calibrated rates the model runs with); disturbances are the LUCAS event flows. The return interval of each cell is the one stage 3
# calibrated with. Output: Initial Stock Curves, one row per cell x last disturbance x age, every pool in Mg C/ha - the table stage 8
# maps to initial stock rasters with the fire history (as the CONUS 1km build did with its fire and harvest state attribute tables).
# Needs stages 2 and 3 (same pipeline, or dependencies on their results).
# =============================================================================
source(file.path(rsyncrosim::ssimEnvironment()$PackageDirectory, "src", "shared.R"))
for (f in c("flows.R", "dom.R")) source(pkg_file("src", f))
STAGE <- "4 Initial Stocks"; stage_begin()
progressBar(type = "begin", totalSteps = 4)

cc <- as.data.table(datasheet(scn, ds("CarbonCurve"), optional = TRUE, lookupsAsFactors = FALSE))
if (!nrow(cc)) fail("Live-Tree Carbon Curves are empty: run stage 2 first (same pipeline, or depend on a stage 2 result)")
dc <- as.data.table(datasheet(scn, ds("OutputDecayCalibration"), optional = TRUE, lookupsAsFactors = FALSE))
if (!nrow(dc)) fail("Decay Calibration is empty: run stage 3 first (same pipeline, or depend on a stage 3 result)")
fm <- as.data.table(datasheet(scn, "stsim_FlowMultiplier", optional = TRUE, lookupsAsFactors = FALSE))
# (the rates are the flow types' own "[Type]" groups; other multipliers on forest classes, such as the Wetland Methane uncertainty draws, are not rates)
fm <- fm[is.na(AgeMin) & grepl("^(Biomass Turnover|Decay|Emission|Transfer|Stabilization):", FlowGroupId) & endsWith(FlowGroupId, " [Type]") & is_forest_class(StateClassId)]
# Growth Curve Options: FIA Draws in the Run - stage 3 wrote each draw's rates as the rows of iteration k; the spin-up is run again for
# each, on that draw's carbon curves (FIA Draws: Live-Tree Carbon Curves), into FIA Draws: Initial Stock Curves
source(pkg_file("src", "resample.R")); rdraw <- tryCatch(run_draws(as.list(read_ds("GrowthOptions", cols = "RunDraws"))), error = function(e) fail("%s", conditionMessage(e)))
fm_it <- if ("Iteration" %in% names(fm)) fm[!is.na(Iteration)] else fm[0]
if ("Iteration" %in% names(fm)) fm <- fm[is.na(Iteration)]
if (!nrow(fm)) fail("no forest turnover and decay flow multipliers: run stage 3 first")
dcc <- NULL
if (!is.na(rdraw)) { dcc <- as.data.table(datasheet(scn, ds("DrawCarbonCurve"), optional = TRUE, lookupsAsFactors = FALSE))
  if (!nrow(dcc) || !all(seq_len(rdraw) %in% dcc$Draw)) fail("FIA draws in the run is %d, but FIA Draws: Live-Tree Carbon Curves does not hold draws 1 to %d: run stage 2 first", rdraw, rdraw)
  if (!all(seq_len(rdraw) %in% fm_it$Iteration)) fail("FIA draws in the run is %d, but the flow multipliers hold no rates for iterations 1 to %d: run stage 3 first", rdraw, rdraw)
  setnames(dcc, c("StratumId", "StateClassId"), c("Stratum", "StateClass")) }
setnames(cc, c("StratumId", "StateClassId"), c("Stratum", "StateClass"))
fo <- fread(pkg_file("defaults", "stockflow", "stsim_FlowOrder.csv"))
# the event flows stage 3 wrote (the LUCAS defaults plus its per-forest-type fire rows), so the spin-up disturbs as the model will
ev <- as.data.table(datasheet(scn, "stsim_FlowPathway", optional = TRUE, lookupsAsFactors = FALSE))[!is.na(TransitionGroupId)]
ev <- ev[!FlowTypeId %in% PEAT_FIRE_FLOWS & !FromStockTypeId %in% "DOM: Peat"]   # as stage 3 calibrated (src/flows.R): the spin-up has no peat
if (!nrow(ev)) fail("no transition-triggered flow pathways: run stage 3 first")
LAST <- c(Fire = "Fire: High Severity [Type]", Clearcut = "Forest Harvest: Forest Clearcut [Type]")
# the cells stage 3 calibrated: the study area's ecodivisions x every forest type (all of CONUS when stage 3 ran without a study area)
cells <- unique(cc[, .(Stratum, StateClass)])[paste(Stratum, StateClass) %in% paste(dc$StratumId, dc$StateClassId)]
cells[, ri := as.integer(dc$ReturnInterval[match(paste(Stratum, StateClass), paste(dc$StratumId, dc$StateClassId))])]
if (anyNA(cells$ri)) fail("Decay Calibration has no return interval for %d cells", cells[is.na(ri), .N])
# the share of historical cycles ended by clearcut (Carbon Assumptions: Spin-up) stage 3 calibrated with; none in older results = 0
cells[, hist_cc := if ("HistoricalClearcutShare" %in% names(dc)) as.numeric(dc$HistoricalClearcutShare)[match(paste(Stratum, StateClass), paste(dc$StratumId, dc$StateClassId))] else 0]
cells[is.na(hist_cc), hist_cc := 0]
say("Spin-up: %d cells, return intervals %d-%d yr; historical cycles ended by clearcut in %d cells (share %.2f-%.2f); last disturbance: %s", nrow(cells), min(cells$ri), max(cells$ri),
    cells[hist_cc > 0, .N], min(cells$hist_cc), max(cells$hist_cc), paste(names(LAST), collapse = ", "))
progressBar()

# ---- spin-up per cell -----------------------------------------------------------------------------------------------
POOL_COLS <- c(names(LIVE_POOLS), names(DOM_POOLS))
bal <- 0
# the spin-up of every cell on carbon curves cc and rates fm (bal: the largest error of the one-year check, kept across calls)
spin_all <- function(cc, fm) { res <- vector("list", nrow(cells))
for (i in seq_len(nrow(cells))) { s <- cells$Stratum[i]; c0 <- cells$StateClass[i]; ri <- cells$ri[i]
  x <- fm[StratumId == s & StateClassId == c0]
  vals <- ch4_unsplit(setNames(as.numeric(x$Value), sub(" \\[Type\\]$", "", x$FlowGroupId)))   # a wetland class's CO2 and CH4 emissions back as one (src/flows.R)
  m <- dom_matrices(vals, fo)                                   # already calibrated: no further multipliers
  live <- as.matrix(cc[Stratum == s & StateClass == c0][order(Age), names(LIVE_POOLS), with = FALSE])
  ages <- cc[Stratum == s & StateClass == c0][order(Age), Age]
  hist <- spinup_history(ev, c0, ri, cells$hist_cc[i], s)
  res[[i]] <- rbindlist(lapply(names(LAST), function(d) {
    dom <- dom_by_age(m, live, ri, hist, disturbance_matrices(ev, LAST[[d]], c0, ri, s))
    # one more check of the dynamics: a year of decay and turnover from age a lands on age a + 1
    a <- min(50L, nrow(dom) - 2L); nxt <- m$A %*% dom[a + 1, ] + m$Apost %*% (m$Tm %*% live[a + 1, ])
    bal <<- max(bal, max(abs(nxt - dom[a + 2, ])))
    data.table(StratumId = s, StateClassId = c0, TransitionGroupId = LAST[[d]], Age = ages, live, dom) })) }
out <- rbindlist(res)
out[, `:=`(TotalLive = rowSums(.SD[, names(LIVE_POOLS), with = FALSE]), TotalDOM = rowSums(.SD[, names(DOM_POOLS), with = FALSE]))]
out }
out <- spin_all(cc, fm)
dout <- if (is.na(rdraw)) NULL else rbindlist(lapply(seq_len(rdraw), function(k) cbind(Draw = k, spin_all(dcc[Draw == k], fm_it[Iteration == k]))))
progressBar()

# ---- checks ---------------------------------------------------------------------------------------------------------
check(STAGE, "every forest cell has stocks for each last disturbance at every age", nrow(out) == nrow(cells) * length(LAST) * uniqueN(cc$Age),
      sprintf("%d rows", nrow(out)))
check(STAGE, "every pool is finite and non-negative", all(sapply(out[, ..POOL_COLS], function(v) all(is.finite(v) & v >= -1e-9))))
check(STAGE, "one year of decay and turnover from age 50 lands on age 51", bal < 1e-8, sprintf("max error %.2e Mg C/ha", bal))
yr <- out[Age == 0, .(snag = mean(SnagStem + SnagBranch), down = mean(AGM + AGF)), by = TransitionGroupId]
check(STAGE, "fire leaves more snags at age 0 than clearcut does", yr[TransitionGroupId == LAST[["Fire"]], snag] > yr[TransitionGroupId == LAST[["Clearcut"]], snag],
      sprintf("mean snags at age 0: fire %.1f, clearcut %.1f Mg C/ha", yr[TransitionGroupId == LAST[["Fire"]], snag], yr[TransitionGroupId == LAST[["Clearcut"]], snag]))
s100 <- out[Age == 100, lapply(.SD, mean), .SDcols = c("TotalLive", "TotalDOM", "SnagStem", "AGS", "BGS")]
say("Mean stocks at age 100 (Mg C/ha): live %.1f, DOM %.1f (snag stem %.1f, AG slow %.1f, BG slow %.1f)", s100$TotalLive, s100$TotalDOM, s100$SnagStem, s100$AGS, s100$BGS)
progressBar()

r4 <- function(v) round(v, 4)
write_ds(out[, c(list(StratumId = StratumId, StateClassId = StateClassId, TransitionGroupId = TransitionGroupId, Age = Age),
                 lapply(.SD, r4)), .SDcols = c(POOL_COLS, "TotalLive", "TotalDOM")], "InitialStockCurve")
if (!is.null(dout)) {
  check(STAGE, "every draw in the run has stocks for every cell, last disturbance and age, finite and not negative", nrow(dout) == rdraw * nrow(out) && all(sapply(dout[, ..POOL_COLS], function(v) all(is.finite(v) & v >= -1e-9))), sprintf("%d draws x %d rows", rdraw, nrow(out)))
  d100 <- dout[Age == 100, .(live = mean(TotalLive), dom = mean(TotalDOM), soil = mean(BGS)), by = Draw]
  say("FIA draws in the run: %d spin-ups. Mean stocks at age 100 across draws (Mg C/ha): live %.1f to %.1f (as sampled %.1f), DOM %.1f to %.1f (%.1f), BG slow %.1f to %.1f (%.1f)", rdraw,
      min(d100$live), max(d100$live), s100$TotalLive, min(d100$dom), max(d100$dom), s100$TotalDOM, min(d100$soil), max(d100$soil), s100$BGS)
  write_ds(dout[, c(list(Draw = Draw, StratumId = StratumId, StateClassId = StateClassId, TransitionGroupId = TransitionGroupId, Age = Age),
                    lapply(.SD, r4)), .SDcols = c(POOL_COLS, "TotalLive", "TotalDOM")], "DrawInitialStockCurve") }
progressBar()
finish_checks()
stage_done()
progressBar(type = "end")
