# =============================================================================
# 2-growth-curves.R - stage 2: merchantable volume curves for every forest state class x FIA ecodivision
# =============================================================================
# Replaces "Calculate Growth Curves - Weibull.R" (one interactive fit per type group x ecodivision, fitted to age medians, 68 of
# the 551 cells) with the method in src/growth.R. Writes the Merchantable Volume Curves (ages 0 to Maximum Age) that stage 3
# turns into carbon parameters, the fitted parameters with the method used for each cell, and a PDF of every curve over its data.
# Growth Curve Options can instead copy all of these from a result scenario of another lucasCore library (src/growth-copy.R).
# =============================================================================
source(file.path(rsyncrosim::ssimEnvironment()$PackageDirectory, "src", "shared.R"))
source(pkg_file("src", "growth.R")); source(pkg_file("src", "prism.R")); source(pkg_file("src", "carbon.R")); source(pkg_file("src", "fia.R"))
suppressPackageStartupMessages({ library(terra); library(sf); library(parallel) })
STAGE <- "2 Growth Curves"; stage_begin()
progressBar(type = "begin", totalSteps = 6)

opt <- as.list(read_ds("GrowthOptions"))

# Build Options: Site Productivity = TreeMap site class (to-do 35, src/siteproductivity.R): the growth multiplier per forest type x
# ecodivision x FIA site class, from the fitting plots' live carbon / the carbon curve at their age; stage 5 maps it to the cells
site_on <- { bo <- read_ds("BuildOptions", cols = "SiteProductivity"); v <- if (nrow(bo) && "SiteProductivity" %in% names(bo)) bo$SiteProductivity[1] else NA
  !is.na(v) && (identical(suppressWarnings(as.integer(v)), 2L) || startsWith(as.character(v), "TreeMap")) }
site_table <- function(xc, curves, cw, eco, scl, stl) {
  source(pkg_file("src", "treemap.R")); source(pkg_file("src", "siteproductivity.R"))
  p <- site_plots(xc, fia_sites(read_data_sources("FiaDataMartFolder")$FiaDataMartFolder), cw, curves, eco)
  if (!nrow(p)) fail("Site productivity: no fitting plot has both a site class (FIA DataMart Folder COND tables) and a carbon curve (%d curve rows)", nrow(curves))
  m <- site_multipliers(p, unique(curves[, .(StateClassId, StratumId)]))
  wm <- m[, .(n = sum(Plots), mean = sum(Plots * Multiplier) / sum(Plots)), by = .(StateClassId, StratumId)][n > 0]
  check(STAGE, "site productivity: the plot-weighted mean multiplier is 1 in every forest type x ecodivision (within 2%, after the cap)",
        all(abs(wm$mean - 1) <= 0.02), sprintf("largest difference %.3f", max(abs(wm$mean - 1))))
  check(STAGE, "site productivity: every forest type x ecodivision has a finite multiplier for site classes 1-7 within the cap",
        m[, .N, by = .(StateClassId, StratumId)][, all(N == 7)] && all(is.finite(m$Multiplier) & m$Multiplier >= SITE_CAP[1] & m$Multiplier <= SITE_CAP[2]))
  own <- m[Basis == "forest type x ecodivision", uniqueN(paste(StateClassId, StratumId))]
  say("Site productivity (TreeMap site class): %d fitting plots with a site class; %d of %d forest type x ecodivision cells have their own values, the rest their type's; multipliers %.2f-%.2f",
      nrow(p), own, nrow(unique(m[, .(StateClassId, StratumId)])), min(m$Multiplier), max(m$Multiplier))
  write_ds(m[, .(StratumId = stl$Name[match(StratumId, as.integer(stl$Id))], StateClassId = scl$Name[match(StateClassId, as.integer(scl$Id))], SiteClass, Plots,
                 RawRatio = round(RawRatio, 4), Multiplier = round(Multiplier, 4), Basis)], "OutputSiteProductivity") }
# Growth Curve Options: copy the curves of another library's result scenario instead of fitting (src/growth-copy.R)
src_choice <- if (is.null(opt$CurveSource) || is.na(opt$CurveSource)) "Fit new curves" else if (is.numeric(opt$CurveSource))
  c("Fit new curves", "Copy from another library")[opt$CurveSource] else as.character(opt$CurveSource)
# Growth Curve Options: FIA Plot Resampling Seed (src/resample.R). Curves are copied only from a result fitted with the same seed (or,
# with no seed here, with none): copied curves of another draw would not agree with the fits this Build makes from its own draw.
source(pkg_file("src", "resample.R")); source(pkg_file("src", "growth-copy.R"))
fseed <- tryCatch(fia_seed(opt), error = function(e) fail("%s", conditionMessage(e)))
# The source may be a national growth library holding many draws (Growth Curve Options: FIA Draws there, src/growth-draws.R): a Build
# with seed k then copies draw k.
ndraw <- tryCatch(fia_draws(opt), error = function(e) fail("%s", conditionMessage(e)))
if (!is.na(ndraw) && !is.na(fseed)) fail("Growth Curve Options: FIA draws (%d) and a resampling seed (%d) are both set. A library that fits draws fits its own curves to the plots as sampled: leave the seed blank", ndraw, fseed)
plan <- NULL
if (identical(src_choice, "Copy from another library")) { plan <- copy_plan(opt, fseed)
  if (is.na(plan$sid) && !isTRUE(plan$unread)) { src_choice <- "Fit new curves"
    say("Growth curves are fitted here, not copied: this Build's FIA plot resampling seed is %s, and in the source library %s. Curves are copied only between fits to the same draw of the plots",
        if (is.na(fseed)) "blank" else as.character(fseed), plan$why) }
  else if (!is.na(ndraw)) say("Growth Curve Options: FIA draws (%d) is not used: draws are fitted only with Fit new curves", ndraw) }
# Growth Curve Options: FIA Draws in the Run - iteration k of a run uses draw k of the source result's curves (stages 3, 4 and 8 make that
# draw's decay rates, spin-up and starting stock maps). The Build's own curves stay the plots as sampled: they are what an iteration
# past the last draw runs with, and what the reports show.
rdraw <- tryCatch(run_draws(opt), error = function(e) fail("%s", conditionMessage(e)))
if (!is.na(rdraw)) {
  if (!is.na(fseed)) fail("Growth Curve Options: FIA draws in the run (%d) and a resampling seed (%d) are both set. The seed gives the whole Build one draw; draws in the run give each iteration its own. Leave one blank", rdraw, fseed)
  if (!identical(src_choice, "Copy from another library")) fail("Growth Curve Options: FIA draws in the run (%d) needs curves copied from a library that holds the draws (Copy from another library, a national growth library fitted with FIA Draws)", rdraw) }
if (identical(src_choice, "Copy from another library")) {
  got <- copy_curves(opt, plan, fseed)
  if (!is.na(rdraw)) { study <- tryCatch(study_ecodivisions(), error = function(e) NULL)
    dcv <- copy_run_draws(opt, plan$sid, rdraw, study); write_ds(dcv, "DrawCarbonCurve")
    cells_d <- dcv[, .(n = uniqueN(paste(StratumId, StateClassId))), by = Draw]
    check(STAGE, "every draw in the run has a carbon curve for every cell of the study area", uniqueN(cells_d$n) == 1 && nrow(cells_d) == rdraw, sprintf("%d draws x %d cells", nrow(cells_d), cells_d$n[1]))
    say("FIA draws in the run: draws 1 to %d of the source result's carbon curves copied (%d cells%s, %d rows); iteration k of a run uses draw k", rdraw, cells_d$n[1],
        if (is.null(study)) "" else sprintf(" of the study area's %d ecodivisions", length(study)), nrow(dcv)) }
  if (site_on) {   # the multipliers against the copied curves, from this library's FIA data
    scl <- stsim_list("StateClass"); stl <- stsim_list("Stratum"); cw <- read_growth_inputs(scl)$cw
    ef <- read_data_sources("EcodivisionFile")$EcodivisionFile; eco <- st_drop_geometry(read_sf(ef))
    eco <- unique(data.table(ecodiv = as.character(eco$ecodiv), StratumId = as.integer(eco$StrtmId)))[StratumId %in% as.integer(stl$Id)]
    fx <- fia_tables(opt, ef); xc <- fia_resample(carbon_data(fx$cond, fx$dist, opt), fseed)
    cc <- as.data.table(got$CarbonCurve)   # names, as the sheet holds them
    cc <- cc[, .(StateClassId = as.integer(scl$Id[match(StateClassId, scl$Name)]), StratumId = as.integer(stl$Id[match(StratumId, stl$Name)]), Age, TotalLive)]
    site_table(xc, cc, cw, eco, scl, stl) }
  finish_checks(); stage_done(); progressBar(type = "end"); quit(save = "no") }

src <- read_data_sources(c("EcodivisionFile", "PrismFolder"))
fixed_lag <- !is.null(opt$LagYears) && !is.na(opt$LagYears)
say("Growth options: lag %s, penalty %g, min plots per ecodivision %d, ages 0-%d, inventories from %d, volume cap q%.3f",
    if (fixed_lag) sprintf("fixed at %g yr", opt$LagYears) else sprintf("fitted per forest type (0-%g yr; class lag below %d plots)", opt$MaximumLag, opt$MinPlotsLag),
    opt$Penalty, opt$MinPlotsEcodivision, opt$MaximumAge, opt$MinInventoryYear, opt$VolumeCapQuantile)

# ---- the cells: forest state classes x primary strata ---------------------------------------------------------------
scl <- stsim_list("StateClass"); stl <- stsim_list("Stratum")
gi <- read_growth_inputs(scl); cw <- gi$cw   # Carbon Assumptions: Growth Inputs over the package defaults
miss <- setdiff(cw$StateClassId, scl$Id); if (length(miss)) fail("forest-type crosswalk state classes not in stsim State Class: %s", paste(miss, collapse = ", "))
eco <- st_drop_geometry(read_sf(src$EcodivisionFile))
if (!all(c("ecodiv", "StrtmId") %in% names(eco))) fail("%s needs fields ecodiv and StrtmId", basename(src$EcodivisionFile))
eco <- unique(data.table(ecodiv = as.character(eco$ecodiv), StratumId = as.integer(eco$StrtmId)))
eco <- eco[StratumId %in% as.integer(stl$Id)]
miss <- setdiff(as.integer(stl$Id), eco$StratumId); if (length(miss)) fail("stsim Strata with no ecodivision in %s: %s", basename(src$EcodivisionFile), paste(miss, collapse = ", "))
say("Cells: %d forest state classes x %d ecodivisions = %d curves", nrow(cw), nrow(eco), nrow(cw) * nrow(eco))
progressBar()

# ---- data and ecodivision climate -----------------------------------------------------------------------------------
fx <- fia_tables(opt, src$EcodivisionFile)   # Growth Curve Options: FIA Data (src/fia.R)
x <- growth_data(fx$cond, fx$dist, opt)
if (!is.na(fseed)) { n0 <- nrow(x); p0 <- uniqueN(x$pid); x <- fia_resample(x, fseed)
  say("FIA plots: resampled with seed %d (each plot repeated by its own draw, the same in every fit of this Build): %d of %d plots drawn, %d plot-conditions from %d", fseed, uniqueN(x$pid), p0, nrow(x), n0) }
say("FIA: %d plot-conditions after filters (%d plots)", nrow(x), uniqueN(x$pid))
# (Climate Options: PRISM Grid, 800 m or 4 km; the ecodivision means are the same to two decimals)
pres <- tryCatch(prism_pick(src$PrismFolder, prism_choice(read_ds("ClimateOptions", cols = "PrismGrid")$PrismGrid)), error = function(e) fail("%s", conditionMessage(e))); source_note("PrismFolder", sprintf("PRISM %s grid", pres))
clim <- ecodiv_climate(src$EcodivisionFile, src$PrismFolder, pres); say("Ecodivision climate: PRISM %s normals (1991-2020)", pres)
progressBar()

grp_of <- function(s) as.integer(unlist(strsplit(s, ";")))
sets <- unique(cw[, .(FiaTypeGroups, LagClass)], by = "FiaTypeGroups")
sets[, plots := sapply(FiaTypeGroups, function(s) x[fortyp_grp %in% grp_of(s), .N])]
classes <- cw[, .(FiaTypeGroups = paste(unique(grp_of(FiaTypeGroups)), collapse = ";")), by = LagClass]
nw <- max(1, min(nrow(sets) + nrow(classes), detectCores() - 1))
cl <- makeCluster(nw)
clusterExport(cl, c("x", "eco", "clim", "opt", "grp_of", "wb_curve", "fit_single", "fit_type", "fit_lag", "fit_forest_type"))
invisible(clusterEvalQ(cl, library(data.table)))

# ---- lags: per forest type with enough plots, else the class's ------------------------------------------------------
t0 <- Sys.time()
if (fixed_lag) { sets[, `:=`(Lag = opt$LagYears, LagSource = "Fixed")]
} else {
  jobs <- c(setNames(classes$FiaTypeGroups, paste0("class:", classes$LagClass)),
            setNames(sets[plots >= opt$MinPlotsLag]$FiaTypeGroups, paste0("type:", sets[plots >= opt$MinPlotsLag]$FiaTypeGroups)))
  lg <- parLapply(cl, jobs, function(s) tryCatch(fit_lag(x[fortyp_grp %in% grp_of(s)], opt), error = function(e) conditionMessage(e)))
  names(lg) <- names(jobs)
  bad <- lg[sapply(lg, is.character)]; if (length(bad)) fail("lag fits failed: %s", paste(names(bad), unlist(bad), sep = " - ", collapse = "; "))
  # look up one value per row: unlist() of a list with missing names drops them and shifts every later lag onto the wrong type
  get_lag <- function(key) vapply(key, function(k) if (is.null(lg[[k]])) NA_real_ else lg[[k]], 0)
  sets[, Lag := ifelse(plots >= opt$MinPlotsLag, get_lag(paste0("type:", FiaTypeGroups)), get_lag(paste0("class:", LagClass)))]
  if (anyNA(sets$Lag)) fail("no lag for: %s", paste(sets[is.na(Lag), FiaTypeGroups], collapse = ", "))
  sets[, LagSource := ifelse(plots >= opt$MinPlotsLag, "Type", paste("Class", LagClass))]
  say("Class lags: %s", paste(sprintf("%s %.1f", classes$LagClass, get_lag(paste0("class:", classes$LagClass))), collapse = ", "))
  say("Type lags: %s", paste(sets[, sprintf("%s %.1f (%s)", FiaTypeGroups, Lag, LagSource)], collapse = "; "))
}

# ---- fit each distinct set of FIA type groups once ---------------------------------------------------------------
fit_set <- function(i) { s <- sets$FiaTypeGroups[i]; d <- x[fortyp_grp %in% grp_of(s)]
  if (nrow(d) < 30) return(list(error = sprintf("only %d plots", nrow(d))))
  r <- tryCatch(fit_forest_type(d, eco$ecodiv, clim, opt, sets$Lag[i]), error = function(e) conditionMessage(e))
  if (is.character(r)) list(error = r) else list(fit = r) }
clusterExport(cl, c("sets", "fit_set"))
fits <- parLapply(cl, seq_len(nrow(sets)), fit_set); stopCluster(cl); names(fits) <- sets$FiaTypeGroups
say("Fitted %d type-group sets on %d workers in %.1f min", nrow(sets), nw, as.numeric(Sys.time() - t0, units = "mins"))
bad <- Filter(function(f) !is.null(f$error), fits)
if (length(bad)) fail("growth fits failed: %s", paste(sprintf("%s (%s)", names(bad), sapply(bad, `[[`, "error")), collapse = "; "))
progressBar()

# ---- parameters and curves ------------------------------------------------------------------------------------------
par <- rbindlist(lapply(seq_len(nrow(cw)), function(i) { f <- copy(fits[[cw$FiaTypeGroups[i]]]$fit)
  f[, `:=`(StateClassId = as.integer(cw$StateClassId[i]), FiaTypeGroups = cw$FiaTypeGroups[i], LagSource = sets[FiaTypeGroups == cw$FiaTypeGroups[i], LagSource])]; f }))
par <- merge(par, eco, by = "ecodiv")
par[, StateClassName := scl$Name[match(StateClassId, as.integer(scl$Id))]][, StratumName := stl$Name[match(StratumId, as.integer(stl$Id))]]
ages <- 0:opt$MaximumAge
cur <- par[, .(Age = ages, MerchantableVolume = wb_curve(ages, A, k, c, L)), by = .(StratumName, StateClassName, StratumId, StateClassId)]

conv <- par[Method == "Fitted" & converged == FALSE, .N]
check(STAGE, "every forest state class x ecodivision has a curve", nrow(par) == nrow(cw) * nrow(eco) && !anyNA(par$A),
      sprintf("%d of %d cells", par[!is.na(A), .N], nrow(cw) * nrow(eco)))
check(STAGE, "volumes are finite and non-negative", all(is.finite(cur$MerchantableVolume)) && all(cur$MerchantableVolume >= 0))
check(STAGE, "curves never decrease with age", cur[, all(diff(MerchantableVolume) >= -1e-9), by = .(StratumId, StateClassId)][, all(V1)])
q99 <- x[, .(q99 = quantile(vol, .99)), by = fortyp_grp]
vmax <- par[, .(vmax = wb_curve(opt$MaximumAge, A, k, c, L)), by = .(StateClassId, FiaTypeGroups, ecodiv)]
vmax[, q99 := sapply(FiaTypeGroups, function(s) max(q99$q99[q99$fortyp_grp %in% as.integer(strsplit(s, ";")[[1]])]))]
check(STAGE, sprintf("volume at age %d stays within 3x the type's 99th-percentile plot volume", opt$MaximumAge), all(vmax$vmax <= 3 * vmax$q99),
      sprintf("worst ratio %.2f", max(vmax$vmax / vmax$q99)))
say("Cells by method: %s; fitted cells where the optimiser hit its iteration limit: %d",
    paste(par[, .N, by = Method][, sprintf("%s %d", Method, N)], collapse = ", "), conv)

write_ds(par[, .(StratumId = StratumName, StateClassId = StateClassName, Method, Plots, Lag = round(L, 2), LagSource, A = round(A, 3), k = signif(k, 6), c = round(c, 4),
                 VolumeAtMaxAge = round(wb_curve(opt$MaximumAge, A, k, c, L), 1), FiaTypeGroups)], "OutputGrowthParameter")
write_ds(cur[, .(StratumId = StratumName, StateClassId = StateClassName, Age, MerchantableVolume = round(MerchantableVolume, 3))], "MerchantableVolumeCurve")
progressBar()

# ---- live-tree carbon and CBM pools (src/carbon.R) ------------------------------------------------------------------
xc <- fia_resample(carbon_data(fx$cond, fx$dist, opt), fseed)
xcv <- copy(xc)[, vol := c_live]   # fit_forest_type fits the column vol
say("FIA carbon: %d plot-conditions after filters", nrow(xcv))
t0 <- Sys.time(); cl <- makeCluster(nw)
clusterExport(cl, c("xcv", "eco", "clim", "opt", "grp_of", "sets", "wb_curve", "fit_single", "fit_type", "fit_forest_type", "fit_share", "share_curve"))
invisible(clusterEvalQ(cl, library(data.table)))
cfits <- parLapply(cl, seq_len(nrow(sets)), function(i) { d <- xcv[fortyp_grp %in% grp_of(sets$FiaTypeGroups[i])]
  tryCatch(list(fit = fit_forest_type(d, eco$ecodiv, clim, opt, 0), fol = fit_share(d$stdage, d$c_fol, d$c_live), bg = fit_share(d$stdage, d$c_bg, d$c_live)),
           error = function(e) list(error = conditionMessage(e))) })
stopCluster(cl); names(cfits) <- sets$FiaTypeGroups
say("Fitted live-tree carbon for %d type-group sets in %.1f min", nrow(sets), as.numeric(Sys.time() - t0, units = "mins"))
bad <- Filter(function(f) !is.null(f$error), cfits)
if (length(bad)) fail("carbon fits failed: %s", paste(sprintf("%s (%s)", names(bad), sapply(bad, `[[`, "error")), collapse = "; "))
cpar <- rbindlist(lapply(seq_len(nrow(cw)), function(i) { cf <- cfits[[cw$FiaTypeGroups[i]]]; f <- copy(cf$fit)
  f[, `:=`(StateClassId = as.integer(cw$StateClassId[i]), FiaTypeGroups = cw$FiaTypeGroups[i], f_s0 = cf$fol[["s0"]], f_sinf = cf$fol[["s_inf"]], f_tau = cf$fol[["tau"]],
           r_s0 = cf$bg[["s0"]], r_sinf = cf$bg[["s_inf"]], r_tau = cf$bg[["tau"]])]; f }))
cpar <- merge(cpar, eco, by = "ecodiv")
cpar[, StateClassName := scl$Name[match(StateClassId, as.integer(scl$Id))]][, StratumName := stl$Name[match(StratumId, as.integer(stl$Id))]]
dens <- gi$dens; dens[, MgCPerM3 := as.numeric(MgCPerM3)]
miss <- setdiff(cw$StateClassId, dens$StateClassId); if (length(miss)) fail("Growth Inputs / merch-carbon-density.csv has no density for state classes %s (run tools/make_wood_density.R)", paste(miss, collapse = ", "))
stem <- setNames(as.list(dens$MgCPerM3[match(cw$StateClassId, dens$StateClassId)]), scl$Name[match(cw$StateClassId, scl$Id)])
pools <- rbindlist(lapply(seq_len(nrow(cpar)), function(i) { p <- cpar[i]
  V <- cur[StratumId == p$StratumId & StateClassId == p$StateClassId][order(Age), MerchantableVolume]
  r <- cbm_pools(ages, wb_curve(ages, p$A, p$k, p$c, 0), c(s0 = p$f_s0, s_inf = p$f_sinf, tau = p$f_tau), c(s0 = p$r_s0, s_inf = p$r_sinf, tau = p$r_tau),
                 merch_carbon(V, stem[[p$StateClassName]]), gi$fine[[as.character(p$StateClassId)]])
  r[, `:=`(StratumName = p$StratumName, StateClassName = p$StateClassName, StratumId = p$StratumId, StateClassId = p$StateClassId)] }))
pc <- c("Merchantable", "Foliage", "Other", "CoarseRoots", "FineRoots")
check(STAGE, "every forest state class x ecodivision has a carbon curve", nrow(cpar) == nrow(cw) * nrow(eco) && !anyNA(cpar$A), sprintf("%d cells", nrow(cpar)))
check(STAGE, "carbon pools are finite and non-negative", all(sapply(pools[, ..pc], function(v) all(is.finite(v) & v >= 0))))
check(STAGE, "carbon pools add up to total live carbon", max(abs(rowSums(pools[, ..pc]) - pools$TotalLive)) < 1e-6)
check(STAGE, "total live carbon never decreases with age", pools[, all(diff(TotalLive) >= -1e-9), by = .(StratumId, StateClassId)][, all(V1)])
yc <- pools[Age %in% 1:5, .(c = min(TotalLive)), by = .(StratumId, StateClassId)]
check(STAGE, "regenerating stands carry live carbon from age 1 (so they have NPP)", all(yc$c > 0), sprintf("smallest age 1-5 value %.3f Mg C/ha", min(yc$c)))
capped <- pools[, mean(MerchCapped)]
check(STAGE, "merchantable carbon from volume fits inside aboveground wood in at least 95% of cell-ages", capped <= 0.05, sprintf("%.1f%% capped", 100 * capped))
say("Merchantable carbon density (Mg C/m3, FIA wood and bark): %s", paste(sprintf("%s %.3f", sub("^Forest: ", "", names(stem)), unlist(stem)), collapse = "; "))
write_ds(pools[, .(StratumId = StratumName, StateClassId = StateClassName, Age, Merchantable = round(Merchantable, 4), Foliage = round(Foliage, 4), Other = round(Other, 4),
                   CoarseRoots = round(CoarseRoots, 4), FineRoots = round(FineRoots, 4), TotalLive = round(TotalLive, 4))], "CarbonCurve")
write_ds(cpar[, .(StratumId = StratumName, StateClassId = StateClassName, Method, Plots, A = round(A, 3), k = signif(k, 6), c = round(c, 4),
                  FoliageShare0 = round(f_s0, 4), FoliageShareMature = round(f_sinf, 4), FoliageShareTau = round(f_tau, 2),
                  RootShare0 = round(r_s0, 4), RootShareMature = round(r_sinf, 4), RootShareTau = round(r_tau, 2),
                  MerchCarbonDensity = round(unlist(stem[StateClassName]), 4),
                  MerchCappedAges = pools[, sum(MerchCapped), by = .(StratumId, StateClassId)][cpar, on = c("StratumId", "StateClassId"), V1])], "OutputCarbonParameter")
if (site_on) site_table(xc, pools[, .(StateClassId, StratumId, Age, TotalLive)], cw, eco, scl, stl)
progressBar()

# ---- a national growth library: the curves of draws 1 to N of the FIA plots, in one run (src/growth-draws.R) --------------------
if (!is.na(ndraw)) {
  source(pkg_file("src", "growth-draws.R")); t0 <- Sys.time()
  G <- list(x = x, xcv = xcv, eco = eco, clim = clim, opt = opt, cw = cw, sets = sets[, .(FiaTypeGroups, LagClass)], classes = classes, fixed_lag = fixed_lag, stem = stem, fine = gi$fine, ages = ages,
            scl = as.data.table(scl)[, .(Id, Name)], stl = as.data.table(stl)[, .(Id, Name)])
  nwd <- max(1, min(detectCores() - 1, (ndraw + 1) * (2 * nrow(sets) + nrow(classes)))); cl <- makeCluster(nwd)
  pkgdir <- dirname(dirname(pkg_file("src", "growth.R"))); clusterExport(cl, c("G", "pkgdir"), envir = environment())
  invisible(clusterEvalQ(cl, { library(data.table); for (f in c("growth.R", "carbon.R", "resample.R", "growth-draws.R")) source(file.path(pkgdir, "src", f)) }))
  dr <- fit_draws(c(NA_integer_, seq_len(ndraw)), c(0L, seq_len(ndraw)), G, cl); stopCluster(cl); rm(G)
  if (length(dr$errors)) fail("FIA draws: %d fits failed: %s", length(dr$errors), paste(head(dr$errors, 8), collapse = "; "))
  # draw 0 is the plots as sampled, fitted by the draws' code: it must give the curves above
  v0 <- dr$VolumeCurve[Draw == 0][cur[, .(StratumId = StratumName, StateClassId = StateClassName, Age, mv = round(MerchantableVolume, 3))], on = c("StratumId", "StateClassId", "Age")]
  c0 <- dr$CarbonCurve[Draw == 0][pools[, .(StratumId = StratumName, StateClassId = StateClassName, Age, tl = round(TotalLive, 4))], on = c("StratumId", "StateClassId", "Age")]
  check(STAGE, "FIA draws: the plots as sampled, fitted by the draws' code, give this stage's own curves", !anyNA(v0$MerchantableVolume) && !anyNA(c0$TotalLive) && max(abs(v0$MerchantableVolume - v0$mv)) < 1e-6 && max(abs(c0$TotalLive - c0$tl)) < 1e-6,
        sprintf("largest difference: volume %.2g m3/ha, live carbon %.2g Mg C/ha", max(abs(v0$MerchantableVolume - v0$mv), na.rm = TRUE), max(abs(c0$TotalLive - c0$tl), na.rm = TRUE)))
  nc <- nrow(cw) * nrow(eco)
  check(STAGE, "FIA draws: every draw has a volume and a carbon curve for every forest state class x ecodivision", dr$GrowthParameter[Draw > 0, .N, by = Draw][, .N == ndraw && all(N == nc)] && dr$CarbonParameter[Draw > 0, .N, by = Draw][, .N == ndraw && all(N == nc)],
        sprintf("%d draws x %d cells", ndraw, nc))
  check(STAGE, "FIA draws: curves are finite, not negative and never decrease with age", all(is.finite(dr$VolumeCurve$MerchantableVolume) & dr$VolumeCurve$MerchantableVolume >= 0) && all(is.finite(dr$CarbonCurve$TotalLive) & dr$CarbonCurve$TotalLive >= 0) &&
          dr$CarbonCurve[, all(diff(TotalLive) >= -1e-3), by = .(Draw, StratumId, StateClassId)][, all(V1)])
  sp <- dr$CarbonCurve[Draw > 0 & Age == 100, .(cv = 100 * sd(TotalLive) / mean(TotalLive)), by = .(StratumId, StateClassId)]
  say("FIA draws: %d draws of the plots fitted on %d workers in %.1f min; live carbon at age 100 varies between draws by %.1f%% in the median cell (10%% of cells under %.1f%%, 10%% over %.1f%%)",
      ndraw, nwd, as.numeric(Sys.time() - t0, units = "mins"), stats::median(sp$cv, na.rm = TRUE), stats::quantile(sp$cv, 0.1, na.rm = TRUE), stats::quantile(sp$cv, 0.9, na.rm = TRUE))
  write_ds(dr$GrowthParameter[Draw > 0], "DrawGrowthParameter"); write_ds(dr$VolumeCurve[Draw > 0], "DrawVolumeCurve")
  write_ds(dr$CarbonCurve[Draw > 0], "DrawCarbonCurve"); write_ds(dr$CarbonParameter[Draw > 0], "DrawCarbonParameter"); rm(dr)
}

# ---- report: every curve over a sample of its plots -----------------------------------------------------------------
pdf_file <- file.path(TD(), "GrowthCurves.pdf")
grDevices::pdf(pdf_file, width = 14, height = 10)
set.seed(1)
for (i in seq_len(nrow(cw))) { sc <- as.integer(cw$StateClassId[i]); g <- as.integer(strsplit(cw$FiaTypeGroups[i], ";")[[1]])
  graphics::par(mfrow = c(4, 5), mar = c(2.5, 2.5, 2, 0.5), oma = c(0, 0, 3, 0), mgp = c(1.4, 0.4, 0), cex = 0.7)
  ymax <- max(par[StateClassId == sc, wb_curve(opt$MaximumAge, A, k, c, L)], quantile(x[fortyp_grp %in% g, vol], .99))
  for (j in seq_len(nrow(eco))) { e <- eco$ecodiv[j]; p <- par[StateClassId == sc & ecodiv == e]; d <- x[fortyp_grp %in% g & ecodiv == e]
    if (nrow(d) > 1500) d <- d[sample(.N, 1500)]
    graphics::plot(d$stdage, d$vol, pch = 16, cex = 0.3, col = grDevices::adjustcolor("grey40", 0.35), xlim = c(0, opt$MaximumAge), ylim = c(0, ymax),
                   xlab = "Stand age (yr)", ylab = "m3/ha", main = sprintf("%s  %s, n=%d", e, p$Method, p$Plots))
    graphics::lines(ages, wb_curve(ages, p$A, p$k, p$c, p$L), lwd = 2,
                    col = c(Fitted = "#1b6ca8", Climate = "#d1495b", CONUS = "#edae49")[p$Method]) }
  graphics::mtext(sprintf("%s (FIA %s), lag %.1f yr (%s): blue = fitted, red = climate-predicted, orange = CONUS-wide", par[StateClassId == sc, StateClassName][1], cw$FiaTypeGroups[i], par[StateClassId == sc, L][1], par[StateClassId == sc, LagSource][1]), outer = TRUE, cex = 1)
}
# carbon pages: live-tree carbon over its plots, merchantable carbon dashed
for (i in seq_len(nrow(cw))) { sc <- as.integer(cw$StateClassId[i]); g <- as.integer(strsplit(cw$FiaTypeGroups[i], ";")[[1]])
  graphics::par(mfrow = c(4, 5), mar = c(2.5, 2.5, 2, 0.5), oma = c(0, 0, 3, 0), mgp = c(1.4, 0.4, 0), cex = 0.7)
  ymax <- max(pools[StateClassId == sc, max(TotalLive)], quantile(xc[fortyp_grp %in% g, c_live], .99))
  for (j in seq_len(nrow(eco))) { e <- eco$ecodiv[j]; p <- cpar[StateClassId == sc & ecodiv == e]; d <- xc[fortyp_grp %in% g & ecodiv == e]
    if (nrow(d) > 1500) d <- d[sample(.N, 1500)]
    q <- pools[StateClassId == sc & StratumId == p$StratumId]
    graphics::plot(d$stdage, d$c_live, pch = 16, cex = 0.3, col = grDevices::adjustcolor("grey40", 0.35), xlim = c(0, opt$MaximumAge), ylim = c(0, ymax),
                   xlab = "Stand age (yr)", ylab = "Mg C/ha", main = sprintf("%s  %s, n=%d", e, p$Method, p$Plots))
    graphics::lines(q$Age, q$TotalLive, lwd = 2, col = c(Fitted = "#1b6ca8", Climate = "#d1495b", CONUS = "#edae49")[p$Method])
    graphics::lines(q$Age, q$Merchantable, lwd = 1.5, lty = 2, col = "grey20") }
  graphics::mtext(sprintf("%s (FIA %s): live-tree carbon (solid; blue fitted, red climate, orange CONUS), merchantable carbon from volume (dashed)", cpar[StateClassId == sc, StateClassName][1], cw$FiaTypeGroups[i]), outer = TRUE, cex = 1)
}
grDevices::dev.off()
write_ds(data.frame(FileName = pdf_file), "OutputGrowthReport")
progressBar()
finish_checks()
stage_done()
progressBar(type = "end")
