# =============================================================================
# growth-draws.R - stage 2 for a national growth library: the curves of many draws of the FIA plots, fitted in one run
# =============================================================================
# Growth Curve Options: FIA Draws = N (uncertainty plan, "National growth and rates library"; user decision 2026-12-05). Beside its
# own curves, fitted to the plots as sampled, stage 2 fits the curves of draws 1 to N: draw k is the FIA plot resampling seed k
# (src/resample.R), so a Build with seed k that copies draw k makes its own FIA fits (site productivity, dead wood) from the same
# plots. The draws are independent, so their fits run side by side on one cluster, in three passes:
#   1. the lags (per lag class, and per forest type with enough plots) and the live carbon fits, which need no lag;
#   2. the merchantable volume fits, each with its type's lag;
#   3. each draw's tables put together (parameters, volume curves, carbon parameters, carbon pools).
# Every step is the one stage 2 runs for its own curves (src/growth.R, src/carbon.R), on the draw's plots. Stage 2 also runs the
# plots as sampled through here and checks the result against its own curves, so the two cannot drift apart unseen.
# The tables come back as stage 2 writes them (names, rounding), with a Draw column, for the Draw sheets.
# G (the worker's copy of what every task needs): x, xcv (growth_data, carbon_data + vol, as sampled), eco, clim, opt, cw, sets,
# classes, fixed_lag, stem (density by state class name), fine (fine root share by state class id), ages, scl, stl (Id, Name).
# =============================================================================

draw_grp <- function(s) as.integer(unlist(strsplit(s, ";")))
draw_rows <- function(d, grp, seed) fia_resample(d[fortyp_grp %in% grp], seed)

# one fit of passes 1 and 2; returns the fit, or list(error =)
draw_task <- function(t) tryCatch({
  if (t$kind == "lag") return(list(lag = fit_lag(draw_rows(G$x, draw_grp(t$groups), t$seed), G$opt)))
  d <- draw_rows(if (t$kind == "carbon") G$xcv else G$x, draw_grp(t$groups), t$seed)
  if (t$kind == "carbon") return(list(fit = fit_forest_type(d, G$eco$ecodiv, G$clim, G$opt, 0), fol = fit_share(d$stdage, d$c_fol, d$c_live), bg = fit_share(d$stdage, d$c_bg, d$c_live)))
  if (nrow(d) < 30) return(list(error = sprintf("only %d plots", nrow(d))))
  list(fit = fit_forest_type(d, G$eco$ecodiv, G$clim, G$opt, t$lag)) }, error = function(e) list(error = conditionMessage(e)))

# pass 3: one draw's tables from its fits. vfits, cfits: by FiaTypeGroups; sets: FiaTypeGroups, LagSource
draw_tables <- function(t) tryCatch({
  cw <- G$cw; eco <- G$eco; opt <- G$opt; ages <- G$ages; sets <- t$sets
  nm_sc <- function(id) G$scl$Name[match(id, as.integer(G$scl$Id))]; nm_st <- function(id) G$stl$Name[match(id, as.integer(G$stl$Id))]
  par <- data.table::rbindlist(lapply(seq_len(nrow(cw)), function(i) { f <- data.table::copy(t$vfits[[cw$FiaTypeGroups[i]]]$fit)
    f[, `:=`(StateClassId = as.integer(cw$StateClassId[i]), FiaTypeGroups = cw$FiaTypeGroups[i], LagSource = sets[FiaTypeGroups == cw$FiaTypeGroups[i], LagSource])]; f }))
  par <- merge(par, eco, by = "ecodiv"); par[, StateClassName := nm_sc(StateClassId)][, StratumName := nm_st(StratumId)]
  cur <- par[, .(Age = ages, MerchantableVolume = wb_curve(ages, A, k, c, L)), by = .(StratumName, StateClassName, StratumId, StateClassId)]
  cpar <- data.table::rbindlist(lapply(seq_len(nrow(cw)), function(i) { cf <- t$cfits[[cw$FiaTypeGroups[i]]]; f <- data.table::copy(cf$fit)
    f[, `:=`(StateClassId = as.integer(cw$StateClassId[i]), FiaTypeGroups = cw$FiaTypeGroups[i], f_s0 = cf$fol[["s0"]], f_sinf = cf$fol[["s_inf"]], f_tau = cf$fol[["tau"]],
             r_s0 = cf$bg[["s0"]], r_sinf = cf$bg[["s_inf"]], r_tau = cf$bg[["tau"]])]; f }))
  cpar <- merge(cpar, eco, by = "ecodiv"); cpar[, StateClassName := nm_sc(StateClassId)][, StratumName := nm_st(StratumId)]
  pools <- data.table::rbindlist(lapply(seq_len(nrow(cpar)), function(i) { p <- cpar[i]
    V <- cur[StratumId == p$StratumId & StateClassId == p$StateClassId][order(Age), MerchantableVolume]
    r <- cbm_pools(ages, wb_curve(ages, p$A, p$k, p$c, 0), c(s0 = p$f_s0, s_inf = p$f_sinf, tau = p$f_tau), c(s0 = p$r_s0, s_inf = p$r_sinf, tau = p$r_tau),
                   merch_carbon(V, G$stem[[p$StateClassName]]), G$fine[[as.character(p$StateClassId)]])
    r[, `:=`(StratumName = p$StratumName, StateClassName = p$StateClassName, StratumId = p$StratumId, StateClassId = p$StateClassId)] }))
  dr <- t$draw
  list(GrowthParameter = par[, .(Draw = dr, StratumId = StratumName, StateClassId = StateClassName, Method, Plots, Lag = round(L, 2), LagSource, A = round(A, 3), k = signif(k, 6), c = round(c, 4),
                                 VolumeAtMaxAge = round(wb_curve(rep(opt$MaximumAge, .N), A, k, c, L), 1), FiaTypeGroups)],
       VolumeCurve = cur[, .(Draw = dr, StratumId = StratumName, StateClassId = StateClassName, Age, MerchantableVolume = round(MerchantableVolume, 3))],
       CarbonCurve = pools[, .(Draw = dr, StratumId = StratumName, StateClassId = StateClassName, Age, Merchantable = round(Merchantable, 4), Foliage = round(Foliage, 4), Other = round(Other, 4),
                               CoarseRoots = round(CoarseRoots, 4), FineRoots = round(FineRoots, 4), TotalLive = round(TotalLive, 4))],
       CarbonParameter = cpar[, .(Draw = dr, StratumId = StratumName, StateClassId = StateClassName, Method, Plots, A = round(A, 3), k = signif(k, 6), c = round(c, 4),
                                  FoliageShare0 = round(f_s0, 4), FoliageShareMature = round(f_sinf, 4), FoliageShareTau = round(f_tau, 2),
                                  RootShare0 = round(r_s0, 4), RootShareMature = round(r_sinf, 4), RootShareTau = round(r_tau, 2),
                                  MerchCarbonDensity = round(unlist(G$stem[StateClassName]), 4),
                                  MerchCappedAges = pools[, sum(MerchCapped), by = .(StratumId, StateClassId)][cpar, on = c("StratumId", "StateClassId"), V1])]) },
  error = function(e) list(error = conditionMessage(e)))

# the lag of each set of a draw (as stage 2 chooses it): the type's own with enough plots, else its lag class's
draw_lags <- function(sets, plots, lag_of, opt, fixed_lag) {
  s <- data.table::copy(sets); s[, plots := plots]
  if (fixed_lag) return(s[, `:=`(Lag = opt$LagYears, LagSource = "Fixed")][])
  s[, Lag := ifelse(plots >= opt$MinPlotsLag, lag_of(paste0("type:", FiaTypeGroups)), lag_of(paste0("class:", LagClass)))]
  s[, LagSource := ifelse(plots >= opt$MinPlotsLag, "Type", paste("Class", LagClass))][] }

# every draw of `seeds` (NA = the plots as sampled) on cluster cl, whose workers hold G and the fitting functions. draws: the Draw
# value written for each seed. Returns list(GrowthParameter, VolumeCurve, CarbonCurve, CarbonParameter, errors).
fit_draws <- function(seeds, draws, G, cl) {
  sets <- G$sets; classes <- G$classes; errs <- character()
  note <- function(what, r) { bad <- vapply(r, function(z) !is.null(z$error), TRUE); if (any(bad)) errs <<- c(errs, sprintf("%s: %s", what[bad], vapply(r[bad], function(z) z$error, ""))); bad }
  # the plots of each set in each draw (the type's own lag needs enough of them)
  n_set <- lapply(seeds, function(s) { k <- fia_draw(G$x$pid, s); n <- G$x[, .(n = sum(k[.I])), by = fortyp_grp]
    vapply(sets$FiaTypeGroups, function(g) sum(n$n[n$fortyp_grp %in% draw_grp(g)]), 0) })
  t1 <- list()
  for (j in seq_along(seeds)) {
    if (!G$fixed_lag) { own <- sets$FiaTypeGroups[n_set[[j]] >= G$opt$MinPlotsLag]
      for (i in seq_len(nrow(classes))) t1[[length(t1) + 1]] <- list(kind = "lag", j = j, seed = seeds[j], key = paste0("class:", classes$LagClass[i]), groups = classes$FiaTypeGroups[i])
      for (g in own) t1[[length(t1) + 1]] <- list(kind = "lag", j = j, seed = seeds[j], key = paste0("type:", g), groups = g) }
    for (g in sets$FiaTypeGroups) t1[[length(t1) + 1]] <- list(kind = "carbon", j = j, seed = seeds[j], key = g, groups = g) }
  r1 <- parallel::clusterApplyLB(cl, t1, draw_task); tj <- vapply(t1, `[[`, 0L, "j"); tk <- vapply(t1, `[[`, "", "kind"); tkey <- vapply(t1, `[[`, "", "key")
  note(sprintf("draw %s, %s %s", draws[tj], tk, tkey), r1)
  t2 <- list(); set_tab <- vector("list", length(seeds))
  for (j in seq_along(seeds)) { lg <- r1[tj == j & tk == "lag"]; names(lg) <- tkey[tj == j & tk == "lag"]
    lag_of <- function(key) vapply(key, function(k) if (is.null(lg[[k]]) || is.null(lg[[k]]$lag)) NA_real_ else lg[[k]]$lag, 0)
    st <- draw_lags(sets, n_set[[j]], lag_of, G$opt, G$fixed_lag); set_tab[[j]] <- st
    for (i in seq_len(nrow(st))) if (!is.na(st$Lag[i])) t2[[length(t2) + 1]] <- list(kind = "volume", j = j, seed = seeds[j], key = st$FiaTypeGroups[i], groups = st$FiaTypeGroups[i], lag = st$Lag[i])
    else errs <- c(errs, sprintf("draw %s, no lag for %s", draws[j], st$FiaTypeGroups[i])) }
  r2 <- parallel::clusterApplyLB(cl, t2, draw_task); vj <- vapply(t2, `[[`, 0L, "j"); vkey <- vapply(t2, `[[`, "", "key")
  note(sprintf("draw %s, volume %s", draws[vj], vkey), r2)
  if (length(errs)) return(list(errors = errs))
  t3 <- lapply(seq_along(seeds), function(j) list(draw = draws[j], sets = set_tab[[j]], vfits = stats::setNames(r2[vj == j], vkey[vj == j]), cfits = stats::setNames(r1[tj == j & tk == "carbon"], tkey[tj == j & tk == "carbon"])))
  r3 <- parallel::clusterApplyLB(cl, t3, draw_tables); note(sprintf("draw %s, tables", draws), r3)
  if (length(errs)) return(list(errors = errs))
  out <- lapply(c("GrowthParameter", "VolumeCurve", "CarbonCurve", "CarbonParameter"), function(k) data.table::rbindlist(lapply(r3, `[[`, k)))
  names(out) <- c("GrowthParameter", "VolumeCurve", "CarbonCurve", "CarbonParameter"); c(out, list(errors = errs)) }
