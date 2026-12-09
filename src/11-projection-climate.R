# =============================================================================
# 11-projection-climate.R - stage 11: the climate and CO2 flow multipliers of the projection years, from one LOCA2 run and its SSP
# =============================================================================
# A Projection Climate scenario depends on a Build result and, above it, a Projection Setup result, and runs this stage alone. It takes from the Build the strata grid
# (stage 1), the historical end year (Build Options) and the climate effects (Climate Options), and from its own Climate page the
# LOCA2 scenario (SSP), climate model and replicate. It writes multipliers for the historical end + 1 to the Climate page's Last Year
# (blank = 2100), each an anomaly against the climate model's own 1991-2020 normal (historical run + SSP run: the delta method), so
# 1.0 means the climate the curves and decay rates were fitted to and the series joins stage 7's PRISM years without a step from model
# bias. Projections list this result above their Projection Setup (tools/new-projection.R --climate; 2.5.1: add the Build, then the
# setup, then this result): it carries the setup's starting maps and adds the flow spatial multipliers the setup lacks, and a projection needs only its own years (user decision 2026-10-24: one Build and one
# Projection Setup serve any number of climate futures).
# CO2 fertilization (to-do 46, src/co2.R): the Climate page's CO2 series (blank = Central) multiplies growth by 1 + beta ln(CO2 / the
# CO2 of the historical end year), CO2 from the SSP, beta by vegetation type, ECM share and stand age. The rows go to stsim_FlowMultiplier
# with the Build's own rows (this result's rows hide the Build's), so a projection that depends on this result gets both; the No Climate
# projection, which does not, gets no CO2 (user decision 2026-11-06).
# =============================================================================
source(file.path(rsyncrosim::ssimEnvironment()$PackageDirectory, "src", "shared.R"))
source(pkg_file("src", "climate.R"))
source(pkg_file("src", "loca2.R"))
source(pkg_file("src", "co2.R"))
source(pkg_file("src", "mortality.R"))
source(pkg_file("src", "fire-climate.R")); source(pkg_file("src", "prism.R"))
suppressPackageStartupMessages({ library(terra) })
STAGE <- "11 Projection Climate"
progressBar(type = "begin", totalSteps = 6)

opt <- read_ds("BuildOptions"); y1 <- opt$EndYear[1]
ic <- as.data.table(datasheet(scn, "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE))
if (!nrow(ic) || is.na(ic$StratumFileName[1])) fail("no strata rasters: this scenario must depend on a Build result")
P <- rast(ic$StratumFileName[1])
tm_part("dependencies")
# ---- dependencies (2.5.1: one order for every model): the Projection Setup result listed above the Build result (add the Build, then
# the setup), so this result carries the setup's starting maps and projections can list it on top. Without the setup, or with the Build
# above it, the result would carry the Build's maps and restart a projection from them (Dorchester projection 84, user decision 2026-12-02)
local({ deps <- run_dependencies()
  has <- function(id, sheet) nrow(datasheet(dep_scenario(id), sheet, optional = TRUE, lookupsAsFactors = FALSE)) > 0
  is_setup <- vapply(deps, function(id) has(id, ds("OutputProjectionSchedule")), TRUE)
  if (!any(is_setup)) fail(paste("add the Projection Setup result to this scenario's dependencies, after the Build result (Studio lists it on top):",
    "this result carries the setup's starting maps, which projections start from. %s"), dependency_note())
  top <- which(is_setup)[1]; above <- deps[seq_len(top - 1)]
  above <- above[vapply(above, function(id) has(id, "stsim_InitialConditionsSpatial"), TRUE)]
  if (length(above)) fail(paste("list the Projection Setup result (%d) above the Build result: result %s is above it, so this result would carry",
    "its starting maps, not the setup's. Remove the setup from the dependencies and add it again (Studio puts it on top). %s"),
    deps[top], paste(above, collapse = ", "), dependency_note()) })
wopt <- wetland_settings(); fm <- climate_flows(read_ds("ClimateOptions", cols = CLIMATE_EFFECT_COLS), STAGE, wetland_q10s(wopt))   # (Carbon Assumptions: Wetland Methane)

tm_part("the run")
# ---- the run: SSP, model and replicate --------------------------------------------------------------------------------------
pc <- as.data.table(datasheet(scn, ds("ProjectionClimate"), optional = TRUE, lookupsAsFactors = FALSE))
gv <- function(k) if (nrow(pc) && k %in% names(pc)) pc[[k]][1] else NA
sc_name <- gv("ClimateScenarioId"); gcm <- gv("ClimateModelId"); rep_name <- gv("ClimateReplicateId"); last <- gv("EndYear")
# CO2 fertilization: the Build's Climate Options when it sets one (an ensemble member's CO2 response), else this scenario's Climate page
co2_pick <- co2_series_pick(gv("Co2Series"), tryCatch(read_ds("ClimateOptions", cols = "Co2Series")$Co2Series[1], error = function(e) NA))   # (a library from before the column: none)
co2_choice <- co2_pick$series
# drought and insect mortality: the two settings of the Mortality and Climate page (src/mortality.R; blank = neither)
mk <- tryCatch(mortality_climate_options(tryCatch(read_ds("MortalityClimate"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
# a Projection Setup among the dependencies whose Mortality page hands the timing and amount to this result: its drawn blocks (the
# schedule), its rates by year (the lookup) and the units they are for
dep_find <- function(sheet, keep) { for (id in run_dependencies()) { z <- as.data.table(datasheet(dep_scenario(id), sheet, optional = TRUE, lookupsAsFactors = FALSE))
  if (nrow(z)) { z <- keep(z); if (nrow(z)) return(z) } }; NULL }
ms <- list(dv = dep_find("stsim_DistributionValue", function(z) z[!is.na(DistributionTypeId) & DistributionTypeId == MORT_RATE_ALL]))
if (!is.null(ms$dv)) { ms$sch <- dep_find(ds("OutputProjectionSchedule"), function(z) z[SamplingSet == MORT_SET])
  ms$tmv <- dep_find("stsim_TransitionMultiplierValue", function(z) z[TransitionGroupId == MORT_GROUP & !is.na(StateClassId) & !is.na(DistributionType)]) }
linked <- !is.null(ms$dv) && !is.null(ms$sch) && !is.null(ms$tmv)
# projected fire (to-do 9, src/fire-climate.R): a Projection Setup among the dependencies whose Fire page hands the fire years to this result:
# its own draws (the schedule, under FIRE_SET) and the reference years of its lookup
fk <- tryCatch(fire_climate_options(tryCatch(read_ds("FireClimate"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
fs9 <- list(dv = dep_find("stsim_DistributionValue", function(z) z[!is.na(DistributionTypeId) & DistributionTypeId == FIRE_RATE_ALL]))
if (!is.null(fs9$dv)) fs9$sch <- dep_find(ds("OutputProjectionSchedule"), function(z) z[SamplingSet == FIRE_SET])
fire_linked <- !is.null(fs9$dv) && !is.null(fs9$sch); fire_analog <- fire_linked && fk$analog
if (mk$on && !linked) fail(paste("Mortality and Climate: a timing strength or an increase in dry periods needs a Projection Setup result among this scenario's dependencies, added after the Build result,",
  "whose Mortality page has Timing and Amount set to 'From the Projection Climate result' (it holds the drawn blocks and the rates by year). Add it, or clear the two settings"))
if (is.na(sc_name)) fail("Climate: choose a Scenario (SSP)")
if (is.na(last)) last <- 2100L
if (last <= y1 || last > 2100) fail("Climate: Last Year must be after the Build's historical end year (%d) and at most 2100", y1)
sl <- as.data.table(datasheet(prj, ds("ClimateScenario"), optional = TRUE, lookupsAsFactors = FALSE)); s <- sl[Name == sc_name]
if (!nrow(s)) fail("Climate: scenario '%s' is not in the project's Climate Scenarios list", sc_name)
years <- (y1 + 1):last
if (!nrow(fm)) say("Every climate effect is None in the Build's Climate Options: no climate multipliers, CO2 only")
# the Sea Level page (read here: sea level alone, with every climate effect and CO2 None, still runs; 2.5.1)
source(pkg_file("src", "sea-level.R"))
slo <- tryCatch(slr_options(tryCatch(read_ds("SeaLevel"), error = function(e) data.table()), ssp = sc_name), error = function(e) fail("%s", conditionMessage(e)))
if (!nrow(fm) && co2_choice == "None" && !linked && !fire_linked && !slo$on) { say("CO2 fertilization is None too, and Sea Level is off: nothing to write"); finish_checks(); progressBar(type = "end"); quit(save = "no") }
out <- list(rows = data.table(), summ = data.table())
if (nrow(fm) || mk$on || fire_analog) {
  if (is.na(gcm)) fail("Climate: choose a Climate Model")
  src <- read_data_sources(c("Loca2Folder"))
  members <- basename(list.dirs(file.path(src$Loca2Folder, gcm), recursive = FALSE))
  have <- members[vapply(members, function(m) loca2_has_run(src$Loca2Folder, gcm, m, s$Code), TRUE)]
  rnum <- function(m) as.integer(sub("^r([0-9]+).*", "\\1", m)); have <- have[order(rnum(have), have)]
  if (!length(have)) {
    ml <- as.data.table(datasheet(prj, ds("ClimateModel"), optional = TRUE, lookupsAsFactors = FALSE))
    ok <- ml$Name[vapply(ml$Name, function(g) any(vapply(basename(list.dirs(file.path(src$Loca2Folder, g), recursive = FALSE)),
                                                         function(m) loca2_has_run(src$Loca2Folder, g, m, s$Code), TRUE)), TRUE)]
    fail("LOCA2 has no %s run of %s under %s. Models with %s: %s", sc_name, gcm, src$Loca2Folder, sc_name, paste(ok, collapse = ", ")) }
  if (is.na(rep_name)) { member <- have[1]; say("Replicate: blank, so %s (the lowest-numbered of %s with %s)", member, paste(have, collapse = ", "), sc_name)
  } else if (!rep_name %in% have) { fail("LOCA2 has no %s run of %s replicate %s. Replicates with %s: %s", sc_name, gcm, rep_name, sc_name, paste(have, collapse = ", "))
  } else member <- rep_name
  label <- sprintf("LOCA2 %s %s %s", gcm, member, sc_name)
  say("Projection climate: %s, %d-%d (the Build's historical end is %d)", label, y1 + 1, last, y1)
  if (nrow(fm)) prm <- climate_params(fm, P, STAGE, ic$StateClassFileName[1])
  if (any(vapply(.checks, function(x) x$Status != "Pass", TRUE))) finish_checks()
}
progressBar()

tm_part("LOCA2 against the climate model's own 19")
# ---- LOCA2 against the climate model's own 1991-2020 normal ---------------------------------------------------------------
if (nrow(fm)) {
  win <- climate_window(P)
  t0 <- Sys.time(); la <- function(var, yrs) loca2_annual(src$Loca2Folder, gcm, member, s$Code, var, yrs, win)
  LT <- la("tmean", 1991:2020); LP <- la("ppt", 1991:2020); LTn <- mean(LT); LPn <- mean(LP)
  TT <- la("tmean", c(y1, years)); PP <- la("ppt", c(y1, years))
  say("%s: annual climate read in %.1f min; model normal (1991-2020) over the study window %.1f C, %.0f mm", label,
      as.numeric(Sys.time() - t0, units = "mins"), global(LTn, "mean", na.rm = TRUE)[[1]], global(LPn, "mean", na.rm = TRUE)[[1]])
  em <- climate_emitter(fm, P, prm)
  lnrm <- climate_normals(LTn, LPn); Pl <- PP[[as.character(y1)]]
  # RAP fit: the October-September water year's rain by season from the same monthly files, against the model's own 1991-2020 normals
  SS <- NULL; if ("RAP fit" %in% fm$Model) { SS <- la("ppt_seasons", c(y1, years)); Sn <- lapply(la("ppt_seasons", 1991:2020), mean)
    say("RAP fit: water-year precipitation by season from %s monthly", label) }
  # the years' maps on parallel workers (src/climate.R): each year from its own fields and last year's rain
  climate_emit_years(em, fm, P, prm, years, list(T = TT, P = PP, S = SS, Sn = if (is.null(SS)) NULL else Sn, Tn = LTn, Pn = LPn, nrm = lnrm, climate = label), "Projection climate maps")
}
progressBar()

tm_part("checks and the join with the Build's PRI")
# ---- checks and the join with the Build's PRISM years --------------------------------------------------------------------
if (nrow(fm)) {
  out <- climate_finish(em, fm, P, STAGE); summ <- out$summ
  hist <- as.data.table(datasheet(scn, ds("OutputClimateSummary"), optional = TRUE, lookupsAsFactors = FALSE))
  if (nrow(hist) && "Climate" %in% names(hist)) {
    # reported, not tested: the last observed decade is one realization of the weather and the model's first decade another, with warming on top
    j <- merge(hist[Climate == "PRISM" & Timestep > y1 - 10, .(hist = mean(Mean)), by = FlowGroup],
               summ[Timestep <= y1 + 10, .(proj = mean(Mean)), by = FlowGroup], by = "FlowGroup")
    if (nrow(j)) say("Join (mean of the last historical decade -> the first projected decade): %s", paste(sprintf("%s %.3f -> %.3f", j$FlowGroup, j$hist, j$proj), collapse = "; "))
  }
  for (g in fm$FlowGroupId) with(summ[FlowGroup == g], say("%s (%s) projection: mean %.3f in %d-%d, %.3f in %d-%d", g, Model[1],
    mean(Mean[Timestep <= min(Timestep) + 9]), min(Timestep), min(Timestep) + 9, mean(Mean[Timestep > max(Timestep) - 10]), max(Timestep) - 9, max(Timestep)))
}
progressBar()

tm_part("CO2 fertilization")
# ---- CO2 fertilization (src/co2.R) ----------------------------------------------------------------------------------------
co2 <- NULL
if (co2_pick$build) say("CO2 fertilization: %s, set by the Build's Climate Options%s", co2_choice, if (co2_pick$page == co2_choice) " (the Climate page has the same)" else sprintf(" (this scenario's Climate page has %s, which is not used)", co2_pick$page))
if (co2_choice == "None") say("CO2 fertilization: None (growth does not respond to CO2)") else {
  rdc <- function(f) fread(pkg_file("defaults", "climate", f), na.strings = "", encoding = "UTF-8")
  if (!"CO2" %in% stsim_list("FlowMultiplierType")$Name) fail("CO2 fertilization: the library has no Flow Multiplier Type 'CO2' - run tools/sync-library.R on it")
  cap <- suppressWarnings(as.numeric(gv("Co2Ceiling"))); refp <- suppressWarnings(as.numeric(gv("Co2Reference")))
  ser <- tryCatch(co2_series(rdc("co2-ssp.csv"), s$Code, years, y1, refp, cap), error = function(e) fail("CO2 fertilization: %s", conditionMessage(e)))
  stl <- stsim_list("Stratum"); idc <- intersect(c("Id", "ID", "StratumId"), names(stl))[1]
  strata <- stl$Name[match(setdiff(unique(values(P, na.rm = TRUE)[, 1]), NA), stl[[idc]])]
  if (anyNA(strata) || !length(strata)) fail("CO2 fertilization: strata raster values not in the Stratum list")
  cl <- rdc("co2-classes.csv")[StateClassId %in% stsim_list("StateClass")$Name]
  bad <- setdiff(unique(cl$FlowGroupId), stsim_list("FlowGroup")$Name)
  if (length(bad)) fail("CO2 fertilization: flow groups not in the library: %s", paste(bad, collapse = "; "))
  adj <- as.data.table(datasheet(scn, ds("Co2Adjustment"), optional = TRUE, lookupsAsFactors = FALSE))
  # the table holds the betas of the Climate page's series: with another series from the Build they would undo the Build's choice
  if (nrow(adj) && co2_pick$build && co2_pick$page != co2_choice) { say("CO2 Betas: the table's %d rows are left out, since they are for the Climate page's %s series; the %s defaults are used", nrow(adj), co2_pick$page, co2_choice); adj <- adj[0] }
  if (nrow(adj)) { adj[, AgeBand := co2_band_id(AgeBand)]
    # a row for a class with no CO2 response changes nothing and is left out: a scenario made before 1.4.0 holds the defaults of
    # `Shrubland: Post Fire Shrub`, retired then and kept in the lists of existing libraries (its rerun failed a check here)
    bad <- adj[!StateClassId %in% cl$StateClassId, unique(StateClassId)]
    if (length(bad)) { say("CO2 Betas: %d row(s) left out, for classes with no CO2 response here (retired, or not forest, shrubland, grassland, wetland or agriculture): %s",
                           adj[StateClassId %in% bad, .N], paste(bad, collapse = "; "))
      adj <- adj[!StateClassId %in% bad] } }
  bands <- rdc("co2-age-bands.csv")
  bt <- co2_betas(cl, strata, co2_choice, rdc("co2-betas.csv"), bands, rdc("co2-ecm-share.csv"), if (nrow(adj)) adj else NULL)
  rows <- co2_rows(bt, ser, bands)
  lr <- ser$LnRatio[nrow(ser)]; bt[, LastMultiplier := round(pmax(0, 1 + Beta * lr), 4)]
  check(STAGE, "CO2 multipliers are between 0.5 and 2", all(between(rows$Value, 0.5, 2)), sprintf("range %.3f-%.3f", min(rows$Value), max(rows$Value)))
  say("CO2 fertilization: %s series, %s CO2 %.1f ppm in %d -> %.1f ppm in %d%s; reference %.1f ppm (%s)", co2_choice, sc_name, ser$CO2[1], years[1],
      ser$CO2[nrow(ser)], last, if (!is.na(cap)) sprintf(", held at the %.0f ppm ceiling", cap) else "", ser$Ref[1],
      if (!is.na(refp)) "the Climate page" else sprintf("the SSP's %d CO2", y1))
  for (ty in unique(bt$Type)) with(bt[Type == ty], say("  %s: beta %.3f-%.3f; multiplier in %d %.3f-%.3f", ty, min(Beta), max(Beta), last, min(LastMultiplier), max(LastMultiplier)))
  say("  CO2 Betas table: %s", if (nrow(adj)) sprintf("%d rows; %d of %d betas differ from the %s defaults", nrow(adj), bt[Source == "CO2 Betas table (edited)", .N], nrow(bt), co2_choice) else sprintf("empty, so the %s defaults", co2_choice))
  say("CO2 fertilization: %d flow multiplier rows (%d classes, %d strata, age bands for forest)", nrow(rows), uniqueN(rows$StateClassId), length(strata))
  co2 <- list(rows = rows, bt = bt, ser = ser)
}
progressBar()

tm_part("drought and insect mortality")
# ---- drought and insect mortality: the setup's draws placed and scaled by this run's dry periods (src/mortality.R) -----------
# A Projection Setup whose Mortality page hands the timing and amount to this result drew the blocks of historical years and wrote the
# rates as a lookup by the drawn year, with no values for the lookup's two variables. Here they are written to the External Variables
# sheet: the setup's blocks placed in time by the dryness of this run (timing strength) and a percentage on the rate of each year by
# the depth of its dry period (increase in dry periods); with both settings blank, the blocks as drawn and 100.
mcl <- NULL
if (linked) {
  mpo <- dep_find(ds("MortalityProjection"), function(z) z); blk <- mortality_projection_options(if (is.null(mpo)) data.table() else mpo)$block
  drm <- ms$sch[, .(Iteration = as.integer(Iteration), Timestep = as.integer(Timestep), HistoricalYear = as.integer(HistoricalYear))]; setorder(drm, Iteration, Timestep); pyr <- sort(unique(drm$Timestep))
  sev <- setNames(as.numeric(ms$dv$Value), as.integer(ms$dv$ExternalVariableMin))
  if (!all(drm$HistoricalYear %in% as.integer(names(sev)))) fail("Mortality and Climate: the setup's drawn years are not all in its rates by year; run the Projection Setup again")
  mult <- setNames(rep(1, length(pyr)), pyr); placed <- copy(drm); msum <- NULL
  if (!mk$on) say("Mortality and Climate: no timing strength and no increase in dry periods: the Projection Setup's blocks as it drew them (%d iterations, %d-%d)", uniqueN(drm$Iteration), min(pyr), max(pyr)) else {
    if (max(pyr) > last) fail("Mortality and Climate: the Projection Setup runs to %d and this Climate page's Last Year is %d; the last year must reach the setup's", max(pyr), last)
    # the forest open to the event: the cells of the setup's units (ecodivision and softwood class) in the Build's state class map
    scl <- stsim_list("StateClass"); stl2 <- stsim_list("Stratum"); sid <- function(l, n) as.integer(l[[intersect(c("Id", "ID"), names(l))[1]]][match(n, l$Name)])
    un <- unique(ms$tmv[, .(StratumId, StateClassId)]); vS <- values(rast(ic$StateClassFileName[1]), mat = FALSE); vP <- values(P, mat = FALSE)
    el <- which((vP * 1e5 + vS) %in% (sid(stl2, un$StratumId) * 1e5 + sid(scl, un$StateClassId)))
    if (!length(el)) fail("Mortality and Climate: no cell of the Build's state class map is in a class the setup's mortality rates name")
    ll <- project(xyFromCell(P, el), crs(P), "EPSG:4326")
    t0 <- Sys.time(); mm <- tryCatch(loca2_monthly_mean(src$Loca2Folder, gcm, member, s$Code, MORTK$first:max(pyr), ll), error = function(e) fail("Mortality and Climate: %s", conditionMessage(e)))
    def <- mortality_deficit(mm$y, mm$m, mm$P, mm$TX, mm$TN, mean(ll[, 2])); dry <- tryCatch(mortality_dryness(def), error = function(e) fail("%s", conditionMessage(e)))
    ry <- max(min(MORTK$norm), min(as.integer(names(dry)))):y1; dep <- tryCatch(mortality_depth(dry, ry), error = function(e) fail("%s", conditionMessage(e)))
    dp <- dep[as.character(pyr)]; dr <- dry[as.character(pyr)]; mult <- mortality_amount(dp, mk$amount)
    placed <- mortality_place(drm, sev, dr, blk, mk$timing, 20261125L)
    say("Mortality and Climate: %s monthly over %d cells of forest open to the event, read in %.1f min; water deficit %.0f mm a year in %d-%d, %.0f mm in the last ten projection years", label, length(el),
        as.numeric(Sys.time() - t0, units = "mins"), mean(def[as.character(intersect(MORTK$norm, as.integer(names(def))))]), min(MORTK$norm), max(MORTK$norm), mean(def[as.character(tail(pyr, 10))]))
    say("  dryness (the %d-year deficit against the %d years around each year): %.0f%% of the projection years are in a dry period; the deepest of %d-%d is %.2f SD and of the projection %.2f SD (depth %.2f, held at %g)",
        MORTK$window, MORTK$baseline, 100 * mean(dr > 0), min(ry), max(ry), attr(dep, "deepest"), max(dr), max(dp), MORTK$depth_cap)
    third <- function(d, m) { th <- quantile(dr, c(1, 2) / 3); r <- d[, .(r = mean(sev[as.character(HistoricalYear)])), by = Timestep][order(Timestep), r] * m; mean(r[dr > th[2]]) / mean(r[dr <= th[1]]) }
    r0 <- mean(sev[as.character(drm$HistoricalYear)]); r1 <- mean(sev[as.character(placed$HistoricalYear)] * mult[as.character(placed$Timestep)])
    say("  timing strength %.2f (blocks of %d years, %d iterations): the driest third of the projection years has %.2f times the rate of the wettest third (%.2f as the setup drew them)", mk$timing, blk, uniqueN(drm$Iteration),
        third(placed, mult), third(drm, 1))
    say("  increase in dry periods %.0f%%: the rate of a year is multiplied by 1 to %.2f (mean %.3f); the mean rate over all iterations and years goes from %.3f%% to %.3f%% (%+.1f%%)", 100 * mk$amount, max(mult), mean(mult), 100 * r0, 100 * r1, 100 * (r1 / r0 - 1))
    msum <- data.table(Timestep = pyr, WaterDeficit = round(def[as.character(pyr)], 1), Dryness = round(dr, 3), Depth = round(dp, 3), Multiplier = round(mult, 3),
      SetupRate = round(100 * drm[, mean(sev[as.character(HistoricalYear)]), keyby = Timestep]$V1, 4), Rate = round(100 * placed[, mean(sev[as.character(HistoricalYear)]), keyby = Timestep]$V1 * mult, 4)) }
  rows <- mortality_climate_rows(placed, mult); cnt <- function(d) d[, .N, keyby = .(Iteration, HistoricalYear)]
  check(STAGE, "mortality: each iteration keeps the years the setup drew, the same number of times", isTRUE(all.equal(cnt(placed), cnt(drm), check.attributes = FALSE)))
  check(STAGE, "mortality: a drawn year and a percentage within the lookup's range for every iteration and projection year", nrow(rows) == 2L * nrow(drm) && all(rows[ExternalVariableTypeId == MORT_EV_PCT, ExternalVariableValue] %in% MORT_PCTS))
  if (mk$timing <= 0) check(STAGE, "mortality: with no timing strength the years are where the setup drew them", identical(placed$HistoricalYear, drm$HistoricalYear))
  mcl <- list(rows = rows, summ = msum)
}

tm_part("projected fire")
# ---- projected fire: each projection year draws its fire year among the reference years whose fire season was most like its own -----
# (the Fire and Climate page: the analog draw of its Analog Years nearest years, blank = 10; or the setup's own draws). The index is the
# fire season's (May-September) heat and dryness from maximum temperature and precipitation: PRISM for the reference years, this LOCA2
# run for the projection years, put on PRISM's scale over 1984-2014 (src/fire-climate.R)
fcl <- NULL
if (fire_linked) {
  drf <- fs9$sch[, .(Iteration = as.integer(Iteration), Timestep = as.integer(Timestep), HistoricalYear = as.integer(HistoricalYear))]; setorder(drf, Iteration, Timestep); pyf <- sort(unique(drf$Timestep))
  ratio <- setNames(as.numeric(fs9$dv$Value), as.integer(fs9$dv$ExternalVariableMin)); hy <- sort(as.integer(names(ratio)))
  if (!all(drf$HistoricalYear %in% hy)) fail("Fire and Climate: the setup's drawn fire years are not all in its lookup; run the Projection Setup again")
  draw <- drf; fsum <- NULL
  if (!fk$analog) say("Fire and Climate: the Projection Setup's fire years as it drew them (%d iterations, %d-%d)", uniqueN(drf$Iteration), min(pyf), max(pyf)) else {
    if (max(pyf) > last) fail("Fire and Climate: the Projection Setup runs to %d and this Climate page's Last Year is %d; the last year must reach the setup's", max(pyf), last)
    lv <- which(!is.na(values(P, mat = FALSE))); set.seed(20261126L); pick <- lv[sort(sample.int(length(lv), min(FIREK$points, length(lv))))]
    ll <- project(xyFromCell(P, pick), crs(P), "EPSG:4326"); t0 <- Sys.time()
    psrc <- read_data_sources("PrismFolder")$PrismFolder
    so <- tryCatch(fire_prism_seasons(psrc, min(c(FIREK$base, hy)):max(c(FIREK$base, hy)), ll), error = function(e) fail("%s", conditionMessage(e)))
    mf <- tryCatch(loca2_monthly_mean(src$Loca2Folder, gcm, member, s$Code, min(FIREK$base):max(pyf), ll), error = function(e) fail("Fire and Climate: %s", conditionMessage(e)))
    sr <- fire_delta(fire_season(mf$y, mf$m, mf$TX, mf$P), so); base <- so[y %in% FIREK$base]
    ih <- fire_index(so[y %in% hy], base); ip <- fire_index(sr[y %in% pyf], base)
    draw <- fire_analog_draw(ip, ih, uniqueN(drf$Iteration), fk$k, 20261126L); near <- attr(draw, "analogs")
    r0 <- mean(ratio[as.character(drf$HistoricalYear)]); r1 <- mean(ratio[as.character(draw$HistoricalYear)])
    per <- function(d, a, b) { k <- d$Timestep >= a & d$Timestep <= b; if (any(k)) mean(ratio[as.character(d$HistoricalYear[k])]) else NA_real_ }
    say("Fire and Climate: PRISM 800 m fire seasons (May-September) of %d-%d and %s at %d points of the study area, read in %.1f min", min(so$y), max(so$y), label, length(pick), as.numeric(Sys.time() - t0, units = "mins"))
    say("  fire-season index (heat and dryness, SDs of 1984-2014): reference years %d-%d from %.2f to %.2f; projection years mean %.2f (%d-%d) and %.2f (last ten), %.0f%% above the hottest reference year",
        min(hy), max(hy), min(ih), max(ih), mean(ip), min(pyf), max(pyf), mean(tail(ip, 10)), 100 * mean(ip > max(ih)))
    say("  analog draw of the %d nearest reference years: burned area %.2f times the reference mean over all iterations and years (the setup drew %.2f); first ten years %.2f, last ten %.2f",
        min(fk$k, length(hy)), r1, r0, per(draw, min(pyf), min(pyf) + 9L), per(draw, max(pyf) - 9L, max(pyf)))
    fsum <- data.table(Timestep = pyf, FireSeasonTmax = round(sr$Tmax[match(pyf, sr$y)], 2), FireSeasonPrecip = round(sr$Precip[match(pyf, sr$y)], 1), FireIndex = round(ip[as.character(pyf)], 3),
      AnalogYears = vapply(as.character(pyf), function(k) paste(sort(near[[k]]), collapse = " "), ""),
      SetupBurned = round(drf[, mean(ratio[as.character(HistoricalYear)]), keyby = Timestep]$V1, 3), Burned = round(draw[, mean(ratio[as.character(HistoricalYear)]), keyby = Timestep]$V1, 3))
    fsum <- rbind(data.table(Timestep = hy, FireSeasonTmax = round(so$Tmax[match(hy, so$y)], 2), FireSeasonPrecip = round(so$Precip[match(hy, so$y)], 1), FireIndex = round(ih[as.character(hy)], 3),
      AnalogYears = "reference year", SetupBurned = round(ratio[as.character(hy)], 3), Burned = round(ratio[as.character(hy)], 3)), fsum) }
  cnt <- function(d) d[, .N, keyby = .(Iteration, Timestep)]
  check(STAGE, "fire: one drawn year for every iteration and projection year of the setup, each a year of its lookup", isTRUE(all.equal(cnt(draw), cnt(drf), check.attributes = FALSE)) && all(draw$HistoricalYear %in% hy))
  fcl <- list(rows = fire_climate_rows(draw), summ = fsum)
}

tm_part("sea-level rise")
# ---- sea-level rise (to-do 2, src/sea-level.R): coastal marsh drowning from NOAA's marsh migration maps -----------------------
# The Sea Level page (blank = off). The rows go to stsim_TransitionSpatialMultiplier, which hides the Projection Setup's: the setup's
# rows are carried over (every group but the two this writes after the historical end), so the setup must be a dependency.
slr <- NULL
if (slo$on) {
  dep_tsm <- NULL; nlcd <- NULL
  full_path <- function(f, id, sheet) ifelse(is.na(f), NA_character_, file.path(paste0(main_library(), ".data"), sprintf("Scenario-%d", id), sheet, basename(f)))
  # the Projection Setup result: the dependency with a projection schedule (stage 9 always writes one), in either order (2.5.1: it was
  # the first with transition maps after the first projection year, which missed a setup whose maps all start that year, as when its
  # fire years come from the Projection Climate result)
  setup_id <- NA_integer_
  for (id in run_dependencies()) { S0 <- dep_scenario(id)
    if (is.na(setup_id) && nrow(datasheet(S0, ds("OutputProjectionSchedule"), optional = TRUE, lookupsAsFactors = FALSE))) {
      z <- as.data.table(datasheet(S0, "stsim_TransitionSpatialMultiplier", optional = TRUE, lookupsAsFactors = FALSE))
      if (nrow(z)) { dep_tsm <- z[, MultiplierFileName := full_path(MultiplierFileName, id, "stsim_TransitionSpatialMultiplier")]; setup_id <- id } }
    if (is.null(nlcd)) { z <- as.data.table(datasheet(S0, ds("OutputNlcdAnnual"), optional = TRUE, lookupsAsFactors = FALSE))
      if (nrow(z)) nlcd <- z[, FileName := full_path(FileName, id, ds("OutputNlcdAnnual"))] } }
  if (is.null(dep_tsm)) fail("Sea Level: add the Projection Setup result to this scenario's dependencies, with the Build result: its transition spatial multipliers are carried into this result, whose own rows would otherwise hide them. %s", dependency_note())
  scl <- stsim_list("StateClass"); sid <- function(n) as.integer(scl$Id[match(n, scl$Name)])
  tr <- dependency_rows("stsim_Transition"); if (is.null(tr)) fail("Sea Level: no dependency has transition pathways: depend on a Build result")
  wc_groups <- unique(dep_tsm[grepl("^WaterChange-", basename(MultiplierFileName)) | TransitionGroupId %in% SLR$groups, TransitionGroupId])
  pmap <- setNames(lapply(wc_groups, function(g) { p <- unique(tr[TransitionTypeId == sub(" [Type]", "", g, fixed = TRUE), .(StateClassIdSource, StateClassIdDest)])
    list(from = sid(p$StateClassIdSource), to = sid(p$StateClassIdDest)) }), wc_groups)
  pmap <- pmap[vapply(pmap, function(m) length(m$from) > 0, TRUE)]
  miss <- setdiff(SLR$groups, names(pmap)); if (length(miss)) fail("Sea Level: the Build has no pathways for %s (lucasCore 2.1 or later Builds with water change on)", paste(miss, collapse = ", "))
  # migration (2.5): the Build's pathways to the two emergent classes from dry land, farmland and wetland (not Water or Barren, which
  # stage 6 uses for the record)
  mgroups <- if (slo$migrate) unname(SLR$migrate) else character()
  mmap <- setNames(lapply(mgroups, function(g) { p <- unique(tr[TransitionTypeId == sub(" [Type]", "", g, fixed = TRUE) & grepl(SLR$migrate_from, StateClassIdSource), .(StateClassIdSource, StateClassIdDest)])
    list(from = sid(p$StateClassIdSource), to = sid(p$StateClassIdDest)) }), mgroups)
  if (length(mgroups) && any(vapply(mmap, function(m) !length(m$from), TRUE))) fail("Sea Level: the Build has no pathways from dry land to marsh (lucasCore 2.5 or later Builds): run the Build again, or untick marsh migration on the Sea Level page")
  land <- !is.na(values(P, mat = FALSE)); cell_km2 <- prod(res(P)) / 1e6
  # the start-year landscape: the Build's start maps (the first dependency other than the setup with initial conditions, in either
  # order; 2.5.1: it was whichever dependency was listed first) with the record's water change up to the historical end replayed
  b_ic <- NULL; for (id in setdiff(run_dependencies(), setup_id)) { z <- as.data.table(datasheet(dep_scenario(id), "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE))
    if (nrow(z)) { b_ic <- full_path(z$StateClassFileName[1], id, "stsim_InitialConditionsSpatial"); break } }
  v0 <- values(rast(if (!is.null(b_ic)) b_ic else ic$StateClassFileName[1]), mat = FALSE)
  sic <- as.data.table(datasheet(dep_scenario(setup_id), "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE))
  if (nrow(sic)) for (k in grep("FileName$", names(sic), value = TRUE)) sic[[k]] <- full_path(sic[[k]], setup_id, "stsim_InitialConditionsSpatial")
  cur <- slr_classes_at_end(v0, dep_tsm[grepl("^WaterChange-", basename(MultiplierFileName)) & Timestep <= y1], pmap)
  # the Data Sources (recorded in Data Sources Used): the Sweet 2022 scenarios (blank = the package copy) and the region's NOAA marsh
  # migration maps from Data Sources Home (the Data Download's SeaLevelMarshFolder)
  srcs <- read_data_sources(c("SeaLevelScenarioFile", "SeaLevelMarshFolder"), optional = TRUE)
  mf <- srcs$SeaLevelMarshFolder
  if (is.na(mf)) fail("Sea Level: no NOAA marsh migration maps in Data Sources: run a Data Download for this study area with the dataset SeaLevelMarshFolder (NOAA SLR Viewer marsh migration), or set its folder on the Data Sources page")
  tab <- slr_table(srcs$SeaLevelScenarioFile)
  xy <- colMeans(xyFromCell(P, which(land))); ll <- project(matrix(xy, 1), crs(P), "EPSG:4326"); site <- slr_point(tab, ll[1], ll[2])
  lev <- function(yrs) slr_level(tab, site, slo$scenario, yrs)
  yrs <- (y1 + 1L):last; rise_h <- lev(y1) - lev(SLR$epoch); hy <- y1 - SLR$epoch
  steps <- slr_steps(max(lev(last) - lev(y1), rise_h))
  mpath <- function(s, k) file.path(mf, sprintf("%s_MarshMigration_%02d.tif", s, round(k * 10)))
  ext_tab <- fread(pkg_file("defaults", "sea-level", "noaa-marsh-migration-states.csv")); ext_tab <- ext_tab[file.exists(mpath(State, 0))]
  miss <- if (nrow(ext_tab)) ext_tab[!vapply(State, function(s) all(file.exists(mpath(s, steps))), TRUE), State] else character()
  if (length(miss)) fail("Sea Level: the NOAA marsh migration folder (%s) lacks maps up to %.1f ft for %s: run the Data Download again for this study area", mf, max(steps), paste(miss, collapse = ", "))
  rd <- if (nrow(ext_tab)) slr_read(P, land, steps, ext_tab, say, mpath) else NULL
  if (is.null(rd)) say("Sea Level: no NOAA marsh migration map covers the study area (%s): nothing written", if (file.exists(file.path(mf, "no-marsh-migration-map.txt"))) "the Data Download found none for this region: inland, the Great Lakes or Florida" else "none in its folder reaches it") else {
    acc <- slo$accretion; rec <- NA_real_
    if (is.na(acc)) { if (is.null(nlcd)) fail("Sea Level: accretion from the record needs the Build's annual NLCD (Build result, stage 5); or set an accretion rate")
      # the record's drowning: marsh lost to water and shore, not the net change (which the marsh migration gains offset; sea-level.R)
      rec <- slr_record_change(nlcd, land, cell_km2, SLR$epoch, y1); lost <- slr_record_drowning(nlcd, land, cell_km2, SLR$epoch, y1)
      if (is.na(lost)) lost <- max(0, -rec)
      acc0 <- slr_hindcast(rd$px$lm, rise_h, hy, lost / rd$px_km2, steps); acc <- acc0 * slo$percent / 100
      say("Sea Level: accretion from the record %.1f mm a year: %d-%d relative sea level rose %.0f cm (%.1f mm a year); the annual NLCD lost %.1f km2 of emergent wetland to water and shore (net change %+.1f km2, gains included), where the maps with no accretion imply %.1f km2 lost%s",
          acc0, SLR$epoch, y1, 100 * rise_h, 1000 * rise_h / hy, lost, rec, slr_changed(rd$px$lm, 0, rise_h, steps) * rd$px_km2,
          if (slo$percent != 100) sprintf(". At %.0f%% of it (the Sea Level page): %.1f mm a year", slo$percent, acc) else "") }
    else if (slo$percent != 100) say("Sea Level: the accretion percentage (%.0f%%) is ignored: the page sets a rate, %.1f mm a year", slo$percent, acc)
    net <- cummax(pmax(0, (lev(yrs) - lev(y1)) - acc / 1000 * (yrs - y1))); lo <- c(0, head(net, -1))
    npx <- cell_km2 / rd$px_km2; nc <- ncell(P)
    shares <- list(); shares[[SLR$groups[["water"]]]] <- vapply(seq_along(yrs), function(j) pmin(1, slr_cell_share(rd$px$lw, rd$px$cell, lo[j], net[j], steps, nc, npx)), numeric(nc))
    shares[[SLR$groups[["barren"]]]] <- vapply(seq_along(yrs), function(j) pmin(1, slr_cell_share(rd$px$ls, rd$px$cell, lo[j], net[j], steps, nc, npx)), numeric(nc))
    mlag <- NA_real_
    if (length(mgroups)) {
      # migration's own lag, fitted to the record as accretion is (src/sea-level.R header); without the Build's NLCD, the accretion rate
      mrec <- if (!is.null(nlcd)) slr_record_migration(nlcd, land, cell_km2, SLR$epoch, y1) else NA_real_
      mlag <- if (is.na(mrec)) acc else slr_hindcast(c(rd$px$le, rd$px$lp), rise_h, hy, mrec / rd$px_km2, steps)
      say("Sea Level: marsh migration lag %.1f mm a year: %s", mlag, if (is.na(mrec)) "the accretion rate (no annual NLCD in the Build to fit it to)" else
          sprintf("%d-%d the annual NLCD turned %.1f km2 of dry land, farmland and woody wetland to emergent wetland, where the maps at the full rise imply %.1f km2", SLR$epoch, y1, mrec,
                  (slr_changed(rd$px$le, 0, rise_h, steps) + slr_changed(rd$px$lp, 0, rise_h, steps)) * rd$px_km2))
      mnet <- cummax(pmax(0, (lev(yrs) - lev(y1)) - mlag / 1000 * (yrs - y1))); mlo <- c(0, head(mnet, -1))
      shares[[SLR$migrate[["salt"]]]] <- vapply(seq_along(yrs), function(j) pmin(1, slr_cell_share(rd$px$le, rd$px$cell, mlo[j], mnet[j], steps, nc, npx)), numeric(nc))
      shares[[SLR$migrate[["fresh"]]]] <- vapply(seq_along(yrs), function(j) pmin(1, slr_cell_share(rd$px$lp, rd$px$cell, mlo[j], mnet[j], steps, nc, npx)), numeric(nc)) }
    else say("Sea Level: marsh migration onto upland is off (the Sea Level page)")
    sgroups <- c(unname(SLR$groups), mgroups)
    pl <- slr_place(shares, cur, land, c(pmap[SLR$groups], mmap), cell_km2, yrs)
    off <- write_raster(mask(init(P, 0), P), "SeaLevel-Off.tif", "INT1U"); rows <- list()
    for (y in yrs) for (g in sgroups) { v <- pl$sel[[paste(y, g)]]; f <- off
      if (any(v > 0)) { v[!land] <- NA_integer_; f <- write_raster(setValues(rast(P), v), sprintf("SeaLevel-%s_%d.tif", gsub("[^A-Za-z0-9]+", "-", sub(" [Type]", "", g, fixed = TRUE)), y), "INT1U") }
      rows[[length(rows) + 1]] <- data.table(Timestep = y, TransitionGroupId = g, MultiplierFileName = f) }
    keep <- dep_tsm[!(TransitionGroupId %in% sgroups & Timestep > y1)]
    slr <- list(tsm = rbind(keep[, setdiff(names(keep), c("TransitionSpatialMultiplierId", "ScenarioId")), with = FALSE], rbindlist(rows), fill = TRUE))
    # a projection lists this result above the setup (tools/new-projection.R), so this result's initial conditions must be the setup's
    # hand-over (the historical run's final maps), not the Build's start maps a Projection Climate result otherwise holds
    if (nrow(sic)) slr$ic <- sic[, setdiff(names(sic), c("InitialConditionsSpatialId", "ScenarioId")), with = FALSE]
    ps <- dcast(pl$summ, Timestep ~ TransitionGroupId, value.var = "Placed"); fl <- dcast(pl$summ, Timestep ~ TransitionGroupId, value.var = "Flagged")
    slr$summ <- data.table(Timestep = yrs, Scenario = slo$scenario, Site = site, RiseCm = round(100 * (lev(yrs) - lev(y1)), 1), AccretionMm = round(acc, 2), NetCm = round(100 * net, 1),
      ToWater = round(fl[[SLR$groups[["water"]]]], 3), ToBarren = round(fl[[SLR$groups[["barren"]]]], 3), PlacedWater = ps[[SLR$groups[["water"]]]], PlacedBarren = ps[[SLR$groups[["barren"]]]])
    mcol <- function(d, k) if (length(mgroups)) d[[SLR$migrate[[k]]]] else NA_real_
    slr$summ[, `:=`(MigrationLagMm = if (is.na(mlag)) NA_real_ else round(mlag, 2), ToSalt =round(mcol(fl, "salt"), 3), ToFresh = round(mcol(fl, "fresh"), 3), PlacedSalt = mcol(ps, "salt"), PlacedFresh = mcol(ps, "fresh"))]
    say("Sea Level: %s at %s, %d-%d: rise %.0f cm, accretion %.1f mm a year, net %.0f cm; NOAA's maps change %.1f km2 to water and %.1f km2 to shore; placed on the model grid %.1f and %.1f km2 (left over %.2f and %.2f)",
        slo$scenario, site, y1, last, 100 * (lev(last) - lev(y1)), acc, 100 * max(net), sum(slr$summ$ToWater), sum(slr$summ$ToBarren), sum(slr$summ$PlacedWater), sum(slr$summ$PlacedBarren),
        pl$carry[[SLR$groups[["water"]]]] * cell_km2, pl$carry[[SLR$groups[["barren"]]]] * cell_km2)
    if (length(mgroups)) { dm <- pl$summ[TransitionGroupId %in% mgroups, .(Dropped = sum(Dropped)), by = TransitionGroupId]
      say("Sea Level: marsh migration: NOAA's maps turn %.1f km2 of dry land and wetland to salt marsh and %.1f km2 of dry land to fresh marsh; placed on the model grid %.1f and %.1f km2 (%.1f and %.1f km2 dropped, on developed land; left over %.2f and %.2f)",
          sum(slr$summ$ToSalt), sum(slr$summ$ToFresh), sum(slr$summ$PlacedSalt), sum(slr$summ$PlacedFresh), dm[TransitionGroupId == SLR$migrate[["salt"]], Dropped], dm[TransitionGroupId == SLR$migrate[["fresh"]], Dropped],
          pl$carry[[SLR$migrate[["salt"]]]] * cell_km2, pl$carry[[SLR$migrate[["fresh"]]]] * cell_km2) }
    check(STAGE, "sea level: the area placed and left over equals the area flagged less the area dropped and held back, by group", all(vapply(sgroups, function(g) { z <- pl$summ[TransitionGroupId == g]
      abs(sum(z$Placed) + pl$carry[[g]] * cell_km2 - (sum(z$Flagged) - sum(z$Dropped) - sum(z$Held))) < 1e-6 * max(1, sum(z$Flagged)) + 1e-6 }, TRUE)),
      paste(vapply(sgroups, function(g) { z <- pl$summ[TransitionGroupId == g]; sprintf("%s: placed %.2f + left %.2f against %.2f flagged - %.2f dropped - %.2f held", g, sum(z$Placed),
        pl$carry[[g]] * cell_km2, sum(z$Flagged), sum(z$Dropped), sum(z$Held)) }, ""), collapse = "; "))
    check(STAGE, "sea level: the setup's transition spatial multipliers are all carried over", nrow(keep) == nrow(dep_tsm[!(TransitionGroupId %in% sgroups & Timestep > y1)])) }
}

tm_part("outputs")
# ---- outputs: the projection years only (the Build's summary rows are not carried into this result) ------------------------
if (nrow(out$rows) && "Climate" %in% stsim_list("FlowMultiplierType")$Name) out$rows[, FlowMultiplierTypeId := "Climate"]
# this scenario's rows hide the Build's, so the Build's Site Productivity and Grass and Shrub Productivity multipliers (stage 8) come along
spm <- dependency_multipliers(c("Site Productivity", "Grass and Shrub Productivity", "Cropland Productivity", "Crop Harvest", "Crop Mix", "Tidal Marsh Productivity", "Marsh Salinity"))
spv <- opt$SiteProductivity[1]
if (is.null(spm) && !is.null(spv) && !is.na(spv) && (identical(suppressWarnings(as.integer(spv)), 2L) || startsWith(as.character(spv), "TreeMap")))
  fail("Site Productivity is on in the Build Options, but no dependency has its flow multiplier: depend on a Build result that ran stage 8. %s", dependency_note())
if (!is.null(spm)) { out$rows <- rbind(out$rows, spm[, intersect(names(spm), c("Iteration", "Timestep", "FlowGroupId", "FlowMultiplierTypeId", "MultiplierFileName")), with = FALSE], fill = TRUE)
  say("%s: the Build's flow multiplier carried over (%s)", paste(unique(spm$FlowMultiplierTypeId), collapse = " and "), paste(unique(spm$FlowGroupId), collapse = ", ")) }
if (nrow(out$rows)) write_stsim(out$rows, "FlowSpatialMultiplier")
if (nrow(out$summ)) write_ds(out$summ[, .(Timestep, FlowGroup, Model, Climate, Mean = round(Mean, 4), Min, Max)], "OutputClimateSummary")
if (!is.null(mcl) || !is.null(fcl)) { saveDatasheet(scn, as.data.frame(int_cols(rbind(if (!is.null(mcl)) mcl$rows, if (!is.null(fcl)) fcl$rows))), "core_ExternalVariableValue")   # (one sheet: mortality's rows and fire's)
  if (!is.null(mcl)) { if (!is.null(mcl$summ)) write_ds(mcl$summ, "OutputMortalityClimate")
    say("Mortality and Climate: %d External Variables rows written (the drawn year and the percentage on the rate, by iteration and year), for projections from that Projection Setup", nrow(mcl$rows)) }
  if (!is.null(fcl)) { if (!is.null(fcl$summ)) write_ds(fcl$summ, "OutputFireClimate")
    say("Fire and Climate: %d External Variables rows written (the drawn fire year by iteration and year), for projections from that Projection Setup", nrow(fcl$rows)) } }
if (!is.null(co2)) {
  # the Build's flow multipliers (stage 3: every carbon rate) come along, or this result's CO2 rows would hide them
  bfm <- dependency_rows("stsim_FlowMultiplier")
  if (is.null(bfm)) fail("CO2 fertilization: no dependency has flow multipliers (stage 3): depend on a Build result (the one with @ in its name, not the Build scenario). %s", dependency_note())
  if ("FlowMultiplierTypeId" %in% names(bfm)) bfm <- bfm[is.na(FlowMultiplierTypeId) | FlowMultiplierTypeId != "CO2"]
  bfm <- bfm[, setdiff(names(bfm), c("FlowMultiplierId", "ScenarioId")), with = FALSE]
  say("Flow multipliers: the Build's %d rows carried over, with %d CO2 rows", nrow(bfm), nrow(co2$rows))
  write_stsim(rbind(bfm, co2$rows, fill = TRUE), "FlowMultiplier")
  write_ds(co2$bt[, .(StateClassId, StratumId, AgeBand = CO2_BANDS(bands)[match(AgeBand, bands$AgeBand)], VegetationType = Type,
                      EcmShare, Beta, Source, LastMultiplier)], "OutputCo2Beta")
  write_ds(co2$ser[, .(Timestep, Scenario = sc_name, Co2 = CO2, Co2Used = Used, Reference = Ref, LnRatio = round(LnRatio, 5))], "OutputCo2Series")
}
if (!is.null(slr)) { write_stsim(slr$tsm, "TransitionSpatialMultiplier"); write_ds(slr$summ, "OutputSeaLevel")
  if (!is.null(slr$ic)) write_stsim(slr$ic, "InitialConditionsSpatial")
  say("Sea Level: %d transition spatial multiplier rows written (the Projection Setup's, with sea level's from %d)%s. A projection lists this result ABOVE the Projection Setup (tools/new-projection.R does)",
      nrow(slr$tsm), y1 + 1L, if (!is.null(slr$ic)) ", and the setup's hand-over initial conditions" else "") }
progressBar()
finish_checks()
tm_report()
progressBar(type = "end")
