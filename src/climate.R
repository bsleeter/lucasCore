# =============================================================================
# climate.R - the climate-effect models shared by stage 7 (historical, PRISM) and stage 11 (projection, LOCA2)
# =============================================================================
# Climate Options picks the model of each effect; defaults/climate/flow-multipliers.csv lists the flow groups of each:
#   Forest growth      None | NCEAS NPP | Tree ring (default)
#   Non-forest growth  None | NCEAS NPP | RAP fit (default)
#   Decomposition      None | Q10 (default)
#   Wetland growth     None | NCEAS NPP | Temperature (default) | Temperature and NCEAS NPP: emergent marsh, the flow group Net Growth
#                      Wetland: Total (to-do 54, 2026-11-16). Forested wetlands grow on the forest flows and take Forest growth
#   NCEAS NPP   forest NPP = min(f(MAT), f(MAP)), non-forest NPP = f(MAP) (Del Grosso and others, 2008, the NCEAS model: its tree and non-tree equations; named Miami NPP until 2026-12, but it is not the Miami model of Lieth, 1975); multiplier = year / normal
#   Tree ring   1 + PrecipCoef (P/Pn - 1) + PrecipLagCoef (P last year/Pn - 1) + TempCoef (T - Tn), coefficients by ecodivision
#               (defaults/climate/tree-ring-coefficients.csv, tools/make_tree_ring_coefficients.R)
#   RAP fit     grass and shrub growth fitted to RAP NPP 1986-2023 at the sample windows, by ecodivision, half variance-scaled
#               (defaults/climate/rap-climate-coefficients.csv; tools/make_rap_climate_coefficients.R, dev/nonforest/07-...):
#               1 + sum_k (Coef_k + AridCoef_k ar) s_k + (PrecipLagCoef + PrecipLagAridCoef ar) pl + TempCoef (T - Tn), floored at 0;
#               s_k = (season k's rain - its normal) / the water year's normal, for Oct-Dec, Jan-Mar, Apr-Jun, Jul-Sep of the
#               October-September water year; pl = last water year / normal - 1; ar = log(water-year normal / 500 mm), clamped to the
#               range the ecodivision's fit saw. PRISM monthly in stage 7; LOCA2 monthly in stage 11
#   Temperature the temperature term of NCEAS NPP alone, f(T) / f(Tn) with f = 1 / (1 + exp(1.584 - 0.0622 T)): about 4% more growth
#               per degree C near 15 C. For tidal marsh, which tides and rivers water (rain is a poor driver of its growth)
#   Temperature and NCEAS NPP   Temperature in the cells that start as estuarine emergent marsh, NCEAS NPP (the smaller of its
#               temperature and precipitation terms) in every other cell: inland marsh
#   Q10         Q10 ^ ((T - Tn) / 10), Q10 read from the CBM DOM table for the listed pools (the same values stage 3 uses)
#   None        no multiplier: the flow runs at normal climate every year
# Every multiplier is an anomaly against the 1991-2020 normal of its own data, so 1.0 means "the climate the curves and decay rates
# were fitted to" for PRISM years and LOCA2 years alike (the delta method).
# =============================================================================

WETLAND_GROWTH <- c("None", "NCEAS NPP", "Temperature", "Temperature and NCEAS NPP")   # Climate Options: Wetland Growth, 1 to 4
TIDAL_MARSH_CLASS <- "Wetland: Estuarine Emergent"
SOIL_Q10_GROUP <- "Q10 Soil Flows"   # the upland soil's CO2 flow (Emission: BG Slow -> Atmosphere): a multiplier only when the soil's Q10 is not 1
# the Climate Options columns climate_flows reads: stages 7 and 11 ask for these alone, so a Build that differs only in another
# column of the sheet (CO2 fertilization, which acts in stage 11) does not run stage 7 again (src/resume.R). ResponseDraws is one of
# them: climate_flows reads the number of draws from the same sheet (without it the draws read as blank and never ran, 2.5.4 dev)
CLIMATE_EFFECT_COLS <- c("ForestGrowthModel", "NonForestGrowthModel", "DecompositionModel", "WetlandGrowthModel", "ResponseDraws")
# the flow groups and model of each climate effect, from Climate Options; None effects dropped
climate_flows <- function(co, stage, q10 = NULL) {   # q10: fixed Q10s by flow group that replace the table's (Wetland Methane)
  choice <- function(v, labels) { v <- v[1]; if (is.null(v) || is.na(v)) return(NA_character_)
    if (is.numeric(v)) labels[v] else labels[match(sub("miami npp", "nceas npp", tolower(v), fixed = TRUE), tolower(labels))] }   # the name before the rename still reads
  model <- c(ForestGrowth = choice(co$ForestGrowthModel, c("None", "NCEAS NPP", "Tree ring")),
             NonForestGrowth = choice(co$NonForestGrowthModel, c("None", "NCEAS NPP", "RAP fit")),
             Decomposition = choice(co$DecompositionModel, c("None", "Q10")),
             WetlandGrowth = choice(co$WetlandGrowthModel, WETLAND_GROWTH))
  # a scenario or library from before the choice (no value): the default, as the Climate Options page shows it
  if (is.na(model[["WetlandGrowth"]])) model[["WetlandGrowth"]] <- WETLAND_GROWTH[3]
  if (anyNA(model)) fail("Climate Options: unrecognised choice for %s", paste(names(model)[is.na(model)], collapse = ", "))
  fm <- read_default("climate", "flow-multipliers.csv"); fg <- stsim_list("FlowGroup")$Name
  # a group with its own fixed Q10 (Q10 Wetland CH4) that a library made before it lacks is left out: its flows then run at 1
  if (!"Q10" %in% names(fm)) fm[, Q10 := NA_character_]
  for (g in intersect(names(q10), fm$FlowGroupId)) if (!is.na(q10[[g]]) && !isTRUE(all.equal(as.numeric(fm[FlowGroupId == g, Q10]), q10[[g]]))) { say("%s: Q10 %s set by the scenario (Wetland Methane; the package value is %s)", g, format(q10[[g]]), fm[FlowGroupId == g, Q10]); fm[FlowGroupId == g, Q10 := as.character(q10[[g]])] }
  old <- !is.na(fm$Q10) & !fm$FlowGroupId %in% fg
  if (any(old)) { say("Not in this library (it predates them), so no multiplier: %s", paste(fm$FlowGroupId[old], collapse = "; ")); fm <- fm[!old] }
  # the upland soil (BG Slow): Q10 1 in the CBM table, so no multiplier; with another Q10 (Climate Options: Q10 of soil, or the Dead
  # Organic Matter Parameters) its CO2 flow follows temperature through Q10 Soil Flows, a group libraries from before 2.6 lack
  dpt <- read_dom_parameters(); options(lucas.dom.parameters = dpt); qs <- unique(dpt[Pool == "BG Slow", Q10])
  if (all(qs == 1)) fm <- fm[FlowGroupId != SOIL_Q10_GROUP]
  else if (model[["Decomposition"]] == "Q10") { say("Soil (BG Slow) Q10 %s: the upland soil's CO2 release follows each year's temperature (%s)", paste(format(qs), collapse = ", "), SOIL_Q10_GROUP)
    if (!SOIL_Q10_GROUP %in% fg) fail("The soil has a Q10 of %s, but this library has no flow group %s to carry its temperature response: update the library to this lucasCore (open it in Studio), or run tools/sync-library.R", paste(format(qs), collapse = ", "), SOIL_Q10_GROUP) }
  check(stage, "every climate flow group exists", all(fm$FlowGroupId %in% fg), paste(setdiff(fm$FlowGroupId, fg), collapse = "; "))
  fm[, Model := model[Role]]
  say("Climate Options: forest growth = %s; non-forest growth = %s; wetland growth = %s; decomposition = %s", model[["ForestGrowth"]], model[["NonForestGrowth"]], model[["WetlandGrowth"]], model[["Decomposition"]])
  # Climate response draws in the run (below): kept for climate_params, which reads the draws
  nd <- tryCatch(climate_draws_n(co), error = function(e) fail("%s", conditionMessage(e)))
  if (!is.na(nd)) { has <- c(`forest growth` = model[["ForestGrowth"]] == "Tree ring", `non-forest growth` = model[["NonForestGrowth"]] == "RAP fit")
    mdl <- c(`forest growth` = model[["ForestGrowth"]], `non-forest growth` = model[["NonForestGrowth"]])
    for (k in names(has)[!has]) say("Climate response draws in the run (%d): %s is %s, which has no draws, so every iteration runs with the same %s response", nd, k, mdl[[k]], k)
    if (!any(has)) nd <- NA_integer_ }
  options(lucas.climate.draws = nd)
  fm[Model != "None"] }

# ---- Climate response draws in the run (uncertainty plan, work package 5) ----------------------------------------------------------
# How well a method's coefficients are known (which method is right is a member setting of the ensemble). Climate Options:
# ResponseDraws = n makes iteration k of a run use draw k of the tree-ring coefficients (defaults/climate/draws/
# tree-ring-coefficients.csv, tools/make_tree_ring_coefficients.R --draws=N: the tree-ring sites drawn again with replacement inside
# each ecodivision and pooled the same way) and of the RAP fit coefficients (defaults/climate/draws/rap-climate-coefficients.csv,
# tools/make_rap_climate_coefficients.R --draws=N: the sample windows drawn again with replacement inside each ecodivision and fitted
# the same way). The emitter then writes, beside each year's forest and non-forest growth map, one map per draw, as rows
# of iteration k; iteration n + 1 is given the package's own maps again, because ST-Sim carries an iteration's rows on to the next.
# The Q10s have no draws. Stage 7 (the historical years) and stage 11 (a projection's years) both come through here,
# so iteration k of a projection keeps the coefficients its historical iteration had.
CLIMATE_DRAWS <- list(`Tree ring` = list(f = "tree-ring-coefficients.csv", what = "tree-ring", tool = "tools/make_tree_ring_coefficients.R",
                                         cols = c(bp = "PrecipCoef", bl = "PrecipLagCoef", bt = "TempCoef")),
                      `RAP fit` = list(f = "rap-climate-coefficients.csv", what = "RAP fit", tool = "tools/make_rap_climate_coefficients.R",
                                       cols = c(ond = "OndCoef", jfm = "JfmCoef", amj = "AmjCoef", jas = "JasCoef", bl = "PrecipLagCoef", bt = "TempCoef",
                                                ond_a = "OndAridCoef", jfm_a = "JfmAridCoef", amj_a = "AmjAridCoef", bl_a = "PrecipLagAridCoef")))
climate_draws_n <- function(co) { v <- if (is.null(co) || is.null(co[["ResponseDraws"]]) || !length(co[["ResponseDraws"]])) NA else co[["ResponseDraws"]][1]
  v <- suppressWarnings(as.integer(v)); if (is.na(v)) return(NA_integer_)
  if (v < 1L || v > 100L) stop(sprintf("Climate Options: Climate response draws in the run is %d; give a whole number from 1 to 100, or leave it blank", v), call. = FALSE)
  v }
# the coefficients of draws 1 to n by stratum id (tab: the table of draws; ids: the strata of the study area): a list by draw of
# data.frames (Id and the coefficients by the names emit() uses: for the tree ring bp, bl, bt). md: the model, a name of
# CLIMATE_DRAWS. Stops when a draw or a stratum is not held
climate_draw_coefs <- function(tab, n, ids, md = "Tree ring") { cols <- CLIMATE_DRAWS[[md]]$cols; what <- CLIMATE_DRAWS[[md]]$what
  tab <- as.data.table(tab); miss <- setdiff(seq_len(n), unique(as.integer(tab$Draw)))
  if (length(miss)) stop(sprintf("Climate response draws in the run: the package holds draws %s of the %s coefficients, not draw %d; give a smaller number, or make more with %s --draws=N",
                                 paste(range(as.integer(tab$Draw)), collapse = " to "), what, miss[1], CLIMATE_DRAWS[[md]]$tool), call. = FALSE)
  lapply(seq_len(n), function(k) { x <- tab[as.integer(Draw) == k]; i <- match(ids, as.integer(x$Id))
    if (anyNA(i)) stop(sprintf("Climate response draw %d has no %s coefficients for stratum %s", k, what, paste(ids[is.na(i)], collapse = ", ")), call. = FALSE)
    cbind(data.frame(Id = ids), as.data.frame(lapply(cols, function(cn) as.numeric(x[[cn]][i])))) }) }
# one draw's multiplier in every cell: sid, the cells' stratum ids; pr, pl, ta: the year's precipitation ratio, last year's, and the
# temperature anomaly in the cells; floored at 0 and rounded as the package's own map is
climate_draw_values <- function(cf, sid, pr, pl, ta) { i <- match(sid, cf$Id); round(pmax(1 + cf$bp[i] * (pr - 1) + cf$bl[i] * (pl - 1) + cf$bt[i] * ta, 0), 3) }
# the same for the RAP fit: ar, the cells' aridity (clamped to the package's range for the ecodivision, which the draws keep); s, the
# year's seasonal rain terms (a list by RAP_SEASONS); pl, last water year's rain term; ta, the temperature anomaly
climate_draw_rap_values <- function(cf, sid, ar, s, pl, ta) { i <- match(sid, cf$Id)
  round(pmax(1 + (cf$ond[i] + cf$ond_a[i] * ar) * s$ond + (cf$jfm[i] + cf$jfm_a[i] * ar) * s$jfm + (cf$amj[i] + cf$amj_a[i] * ar) * s$amj + cf$jas[i] * s$jas +
               (cf$bl[i] + cf$bl_a[i] * ar) * pl + cf$bt[i] * ta, 0), 3) }

# the parameters the models need on the model grid P: Q10 by flow group, tree-ring and RAP fit coefficients by primary stratum
climate_params <- function(fm, P, stage, state_class_file = NULL) {
  # Q10s from Carbon Assumptions: Dead Organic Matter Parameters (to-do 21; package default = CBM-CFS3's). The pools of one climate flow
  # group must share a Q10; where ecodivision rows give a group a different Q10, it is a raster on the model grid (P holds stratum ids).
  dpt <- getOption("lucas.dom.parameters"); if (is.null(dpt)) dpt <- read_dom_parameters()   # (climate_flows read them)
  stl <- stsim_list("Stratum")
  pool_of <- c(`0` = "AG Very Fast", `1` = "BG Very Fast", `2` = "AG Fast", `3` = "BG Fast", `4` = "AG Medium", `5` = "AG Slow", `6` = "BG Slow",
               `7` = "Snag Stem", `8` = "Snag Branch", `9` = "Snag Stem", `10` = "Snag Branch")
  q_at <- function(pools, st) { x <- dpt[!is.na(StratumId) & StratumId %in% st & Pool %in% pools]; x <- rbind(x, dpt[is.na(StratumId) & Pool %in% setdiff(pools, x$Pool)])
    unique(round(x$Q10, 4)) }
  q10 <- setNames(lapply(seq_len(nrow(fm)), function(i) { if (fm$Model[i] != "Q10") return(NA_real_)
    if ("Q10" %in% names(fm) && !is.na(fm$Q10[i]) && nzchar(fm$Q10[i])) { say("%s: Q10 %s (defaults/climate/flow-multipliers.csv)", fm$FlowGroupId[i], fm$Q10[i]); return(as.numeric(fm$Q10[i])) }
    pools <- unique(pool_of[strsplit(fm$CbmPools[i], "|", fixed = TRUE)[[1]]]); base <- q_at(pools, NA_character_)
    ss <- unique(na.omit(dpt[Pool %in% pools, StratumId])); qs <- lapply(ss, function(s) q_at(pools, s))
    if (length(base) != 1 || any(lengths(qs) != 1)) { check(stage, sprintf("the dead pools of %s (%s) share one Q10 (Dead Organic Matter Parameters)", fm$FlowGroupId[i],
                                                                           paste(pools, collapse = ", ")), FALSE, paste(unique(c(base, unlist(qs))), collapse = ", ")); return(NA_real_) }
    qs <- unlist(qs); dif <- qs != base
    if (!any(dif)) return(base)
    say("%s: Q10 %.3g, by ecodivision %s", fm$FlowGroupId[i], base, paste(sprintf("%s %.3g", ss[dif], qs[dif]), collapse = ", "))
    classify(P, cbind(as.integer(stl$Id[match(ss[dif], stl$Name)]), qs[dif]), others = base) }), fm$FlowGroupId)
  # the linear models (tree ring for forest, RAP fit for grass and shrub): coefficient rasters by primary stratum
  lin <- list(`Tree ring` = list(f = "tree-ring-coefficients.csv", what = "tree-ring",
                                  cols = c(bp = "PrecipCoef", bl = "PrecipLagCoef", bt = "TempCoef")),
              `RAP fit` = list(f = "rap-climate-coefficients.csv", what = "RAP fit", cols = RAP_COEF))
  coef <- list()
  for (md in intersect(names(lin), fm$Model)) {
    tc <- read_default("climate", lin[[md]]$f)
    ids <- as.integer(terra::unique(P)[[1]]); miss <- setdiff(ids, as.integer(tc$Id))
    check(stage, sprintf("every ecodivision has %s coefficients", lin[[md]]$what), !length(miss), paste("strata without:", paste(miss, collapse = ", ")))
    cols <- lin[[md]]$cols; nocol <- setdiff(cols, names(tc))
    check(stage, sprintf("%s has every coefficient column", lin[[md]]$f), !length(nocol), paste(nocol, collapse = ", "))
    coef[[md]] <- lapply(cols, function(k) classify(P, cbind(as.integer(tc$Id), as.numeric(tc[[k]])), others = NA))
    used <- tc[as.integer(Id) %in% ids]
    if (md == "Tree ring") say("%s coefficients (precip, last year's precip, temperature): %s", md,
        paste(sprintf("%s %s/%s/%s (%s)", used$StratumId, used$PrecipCoef, used$PrecipLagCoef, used$TempCoef, used$Source), collapse = "; "))
    else say("RAP fit coefficients (Oct-Dec, Jan-Mar, Apr-Jun, Jul-Sep rain; last year's; temperature; scale): %s",
        paste(sprintf("%s %s/%s/%s/%s/%s/%s x%s (%s)", used$StratumId, used$OndCoef, used$JfmCoef, used$AmjCoef, used$JasCoef, used$PrecipLagCoef,
                      used$TempCoef, used$Scale, used$Source), collapse = "; "))
  }
  # Wetland growth = Temperature and NCEAS NPP: the cells that start as estuarine emergent marsh (the scenario's state class map)
  tidal <- NULL
  if ("Temperature and NCEAS NPP" %in% fm$Model) { scl <- stsim_list("StateClass"); id <- as.integer(scl$Id[match(TIDAL_MARSH_CLASS, scl$Name)])
    if (is.null(state_class_file) || is.na(state_class_file) || !file.exists(state_class_file) || is.na(id)) { say("Wetland growth: no state class map (or no %s class), so every marsh cell takes NCEAS NPP", TIDAL_MARSH_CLASS)
    } else { S <- rast(state_class_file); tidal <- mask(ifel(!is.na(S) & S == id, 1, 0), P)
      say("Wetland growth: %d cells start as estuarine emergent marsh and take the temperature response; every other cell NCEAS NPP", as.integer(global(tidal, "sum", na.rm = TRUE)[[1]])) } }
  # Climate response draws in the run: the tree-ring and RAP fit coefficients of each draw, by the study area's strata
  draws <- NULL; nd <- getOption("lucas.climate.draws", NA_integer_)
  if (!is.na(nd)) for (md in intersect(names(CLIMATE_DRAWS), fm$Model)) { cd <- CLIMATE_DRAWS[[md]]
    f <- pkg_file("defaults", "climate", "draws", cd$f)
    if (!file.exists(f)) fail("Climate response draws in the run: this lucasCore has no table of draws of the %s coefficients (defaults/climate/draws/%s); make them with %s --draws=N", cd$what, cd$f, cd$tool)
    ids <- as.integer(terra::unique(P)[[1]]); cfs <- tryCatch(climate_draw_coefs(fread(f), nd, ids, md), error = function(e) fail("%s", conditionMessage(e)))
    if (is.null(draws)) draws <- list(n = nd, sid = as.integer(values(P, mat = FALSE)), coef = list())
    draws$coef[[md]] <- cfs; all <- rbindlist(cfs)
    if (md == "Tree ring") say("Climate response draws in the run: %d draws of the tree-ring coefficients; across draws, precipitation %.3f to %.3f, last year's precipitation %.3f to %.3f, temperature %.4f to %.4f", nd,
        min(all$bp), max(all$bp), min(all$bl), max(all$bl), min(all$bt), max(all$bt))
    else say("Climate response draws in the run: %d draws of the RAP fit coefficients; across draws, April-June rain %.3f to %.3f, last year's rain %.3f to %.3f, temperature %.4f to %.4f", nd,
        min(all$amj), max(all$amj), min(all$bl), max(all$bl), min(all$bt), max(all$bt)) }
  list(q10 = q10, coef = coef, coef_r = coef[["Tree ring"]], tidal = tidal, draws = draws) }

# the RAP fit columns of defaults/climate/rap-climate-coefficients.csv, by the names emit() uses
RAP_COEF <- c(ond = "OndCoef", jfm = "JfmCoef", amj = "AmjCoef", jas = "JasCoef", bl = "PrecipLagCoef", bt = "TempCoef",
              ond_a = "OndAridCoef", jfm_a = "JfmAridCoef", amj_a = "AmjAridCoef", bl_a = "PrecipLagAridCoef", amin = "AridMin", amax = "AridMax")
RAP_SEASONS <- list(ond = 10:12, jfm = 1:3, amj = 4:6, jas = 7:9)   # months of the water year ending in year y: ond is of y - 1

# what emit() takes for RAP fit: S, the year's rain by season (a list by RAP_SEASONS); S1, last year's; Sn, the 1991-2020 normals
rap_water_year <- function(S, S1, Sn) list(S = S, Sn = Sn, Pn = Reduce(`+`, Sn), Pl = Reduce(`+`, S1))

nceas_t <- function(t) 2540 / (1 + exp(1.584 - 0.0622 * t))   # the temperature term of NCEAS NPP (Del Grosso and others, 2008), alone
nceas <- function(t, p, forest) { if (!forest) return(6116 * (1 - exp(-6.05e-5 * p)))
  min(2540 / (1 + exp(1.584 - 0.0622 * t)), (0.551 * p^1.055) / exp(0.000306 * p)) }
climate_normals <- function(Tn, Pn) list(forest = nceas(Tn, Pn, TRUE), nonforest = nceas(Tn, Pn, FALSE))

# the lon/lat window of the climate data around the model grid
climate_window <- function(P) ext(project(as.polygons(ext(P) + 20000, crs = crs(P)), "EPSG:4269")) + 0.5   # NAD83 lon/lat: the model grid's datum, so no datum shift (PRISM is NAD83; LOCA2's WGS84 is within a metre)

# an emitter: emit() writes one year's multiplier rasters for every flow group and records the rows and a summary
climate_emitter <- function(fm, P, prm) {
  land <- !is.na(values(P, mat = FALSE))
  e <- new.env(); e$rows <- list(); e$summ <- list(); e$draws <- list(); e$unfilled <- 0
  # grow the source field about 9 km into its no-data margin (coast), then interpolate to the model grid; anything still empty is the
  # fill. 9 km is two cells of PRISM's 4 km grid, the reach this had before PRISM 800 m (ten cells of that; LOCA2's 6 km: two)
  to_grid <- function(x, fill = 1) { if (global(is.na(x), "sum")[[1]] > 0) for (k in seq_len(max(2L, as.integer(round((2 / 24) / res(x)[1]))))) x <- focal(x, 3, "mean", na.policy = "only", na.rm = TRUE)
    r <- mask(project(x, P, method = "bilinear"), P); n <- global(is.na(r) & !is.na(P), "sum")[[1]]
    r <- mask(cover(r, init(P, fill)), P); attr(r, "unfilled") <- n; r }
  # Ty, Py: the year's annual mean temperature and precipitation; Pl: last year's precipitation; Tn, Pn: the 1991-2020 normal of the same
  # data; nrm: the normal's NCEAS NPP; wy: the water years RAP fit uses (rap_water_year()): S, the year's seasonal rain (a list by
  # RAP_SEASONS), Sn their 1991-2020 normals, Pn the water-year normal, Pl last water year's rain
  e$emit <- function(y, Ty, Py, Pl, Tn, Pn, nrm, climate, wy = NULL) {
    tr <- NULL   # the tree-ring terms, made once a year for every forest flow group
    # a field put on the model grid once a year (2026-12-08): the temperature anomaly is the same field for the tree-ring term, RAP fit
    # and every Q10 group that has a map, and two groups with the same Q10 or the same model ask for the same field. Each was
    # filled, reprojected and masked again for every group: stage 7 of a Kitsap test Build spent 50 of its 160 seconds there
    memo <- list(); tg <- function(key, x, fill = 1) { if (is.null(memo[[key]])) memo[[key]] <<- to_grid(x, fill); memo[[key]] }
    for (j in seq_len(nrow(fm))) { g <- fm$FlowGroupId[j]; md <- fm$Model[j]
      r <- if (md == "Tree ring") { cf <- prm$coef[[md]]
        if (is.null(tr)) tr <- list(pr = to_grid(Py / Pn), pl = to_grid(Pl / Pn), ta = tg("dT", Ty - Tn, fill = 0))
        max(1 + cf$bp * (tr$pr - 1) + cf$bl * (tr$pl - 1) + cf$bt * tr$ta, 0)
      } else if (md == "RAP fit") { cf <- prm$coef[[md]]
        if (is.null(wy)) stop("RAP fit needs water-year precipitation (emit(wy = ...))")
        ar <- max(min(to_grid(log(wy$Pn / 500), fill = 0), cf$amax), cf$amin)
        s <- lapply(names(RAP_SEASONS), function(k) to_grid((wy$S[[k]] - wy$Sn[[k]]) / wy$Pn, fill = 0)); names(s) <- names(RAP_SEASONS)
        pl <- to_grid(wy$Pl / wy$Pn - 1, fill = 0); ta <- tg("dT", Ty - Tn, fill = 0); rp <- list(ar = ar, s = s, pl = pl, ta = ta)   # (rp: kept for the draws)
        max(1 + (cf$ond + cf$ond_a * ar) * s$ond + (cf$jfm + cf$jfm_a * ar) * s$jfm + (cf$amj + cf$amj_a * ar) * s$amj + cf$jas * s$jas +
              (cf$bl + cf$bl_a * ar) * pl + cf$bt * ta, 0)
      } else if (md == "NCEAS NPP") { forest <- fm$Role[j] %in% c("ForestGrowth", "WetlandGrowth"); tg(if (forest) "nceas forest" else "nceas nonforest", nceas(Ty, Py, forest) / nrm[[if (forest) "forest" else "nonforest"]])   # marsh: the smaller of the temperature and precipitation terms, as forest
      } else if (md == "Temperature") { tg("nceas t", nceas_t(Ty) / nceas_t(Tn))
      } else if (md == "Temperature and NCEAS NPP") { rm <- tg("nceas forest", nceas(Ty, Py, TRUE) / nrm$forest)
        if (is.null(prm$tidal)) rm else { rt <- tg("nceas t", nceas_t(Ty) / nceas_t(Tn)); x <- ifel(prm$tidal == 1, rt, rm); attr(x, "unfilled") <- max(attr(rm, "unfilled"), attr(rt, "unfilled")); x }
      } else { q <- prm$q10[[g]]; if (inherits(q, "SpatRaster")) q^(tg("dT", Ty - Tn, fill = 0) / 10) else tg(paste("q10", paste(sprintf("%.17g", q), collapse = " ")), q^((Ty - Tn) / 10)) }   # Q10 by ecodivision: a raster
      if (!is.null(attr(r, "unfilled"))) e$unfilled <- max(e$unfilled, attr(r, "unfilled"))
      r <- round(r, 3)
      f <- write_raster(r, sprintf("%s_%d.tif", gsub("[^A-Za-z0-9]+", "-", g), y), "FLT4S")
      v <- values(r, mat = FALSE)[land]
      e$rows[[length(e$rows) + 1]] <- data.table(Timestep = y, FlowGroupId = g, MultiplierFileName = f)
      # Climate response draws in the run: the same map with each draw's coefficients, for iteration k
      if (!is.null(prm$draws) && md %in% names(prm$draws$coef)) { d <- prm$draws; gv <- function(x) values(x, mat = FALSE); dm <- numeric(d$n)
        tv <- if (md == "Tree ring") list(pr = gv(tr$pr), pl = gv(tr$pl), ta = gv(tr$ta)) else list(ar = gv(rp$ar), s = lapply(rp$s, gv), pl = gv(rp$pl), ta = gv(rp$ta))
        for (k in seq_len(d$n)) { ck <- d$coef[[md]][[k]]
          vk <- if (md == "Tree ring") climate_draw_values(ck, d$sid, tv$pr, tv$pl, tv$ta) else climate_draw_rap_values(ck, d$sid, tv$ar, tv$s, tv$pl, tv$ta)
          dm[k] <- mean(vk[land], na.rm = TRUE)
          if (anyNA(vk[land])) stop(sprintf("climate response draw %d: a land cell has no multiplier in %d", k, y))
          fk <- write_raster(setValues(rast(P), vk), sprintf("%s_%d_it%03d.tif", gsub("[^A-Za-z0-9]+", "-", g), y, k), "FLT4S")
          e$rows[[length(e$rows) + 1]] <- data.table(Iteration = k, Timestep = y, FlowGroupId = g, MultiplierFileName = fk) }
        e$draws[[length(e$draws) + 1]] <- data.table(Timestep = y, FlowGroup = g, Lowest = min(dm), Highest = max(dm), Own = mean(v, na.rm = TRUE)) }
      e$summ[[length(e$summ) + 1]] <- data.table(Timestep = y, FlowGroup = g, Model = md, Climate = climate, Mean = mean(v, na.rm = TRUE), Min = min(v, na.rm = TRUE),
                                                 Max = max(v, na.rm = TRUE), NaCells = sum(is.na(v))) } }
  e }

# emit() for many years on parallel workers (2026-12-08): a year's maps are made from that year's fields and last year's rain alone,
# so the years run side by side and the parent takes their rows in year order, as the loop wrote them. Stage 11 of a Kitsap test
# library spent 85 of its 200 seconds making 77 years of maps one year after another. fields: T and P, the annual series with a
# layer named by year (P also the year before the first); S, NULL or the water year's rain by season (a list by RAP_SEASONS, the
# year before the first too) and Sn its normals; Tn, Pn, nrm the normals; climate the label of the summary rows.
climate_pack <- function(x) if (inherits(x, "SpatRaster")) terra::wrap(x) else if (is.list(x) && !is.data.frame(x)) lapply(x, climate_pack) else x
climate_unpack <- function(x) if (inherits(x, "PackedSpatRaster")) terra::unwrap(x) else if (is.list(x) && !is.data.frame(x)) lapply(x, climate_unpack) else x
# Stage 7's fields are PRISM files, which a worker reads itself (fields$read = "prism": win, the window as four numbers; tmean and
# ppt, the annual files by year; sea, NULL or the monthly files of each season by year), so no year's fields are held or sent by the
# stage: 800 m PRISM over a large region is too much to hold for every year at once
prism_year_fields <- function(y, f) { win <- terra::ext(f$win); cut <- function(p) terra::crop(terra::rast(p), win)
  seas <- function(yy) sapply(names(f$sea), function(k) sum(terra::rast(lapply(f$sea[[k]][[as.character(yy)]], cut))), simplify = FALSE)
  list(Ty = cut(f$tmean[[as.character(y)]]), Py = cut(f$ppt[[as.character(y)]]), Pl = cut(f$ppt[[as.character(y - 1)]]),
       wy = if (is.null(f$sea)) NULL else rap_water_year(seas(y), seas(y - 1), f$Sn)) }
# one year of the normal period, read on a worker: its annual fields and its seasons, packed to send back
prism_normal_year <- function(y, f) { suppressPackageStartupMessages(library(terra)); win <- ext(f$win); cut <- function(p) crop(rast(p), win)
  list(T = wrap(cut(f$tmean[[as.character(y)]])), P = wrap(cut(f$ppt[[as.character(y)]])),
       S = if (is.null(f$sea)) NULL else sapply(names(f$sea), function(k) wrap(sum(rast(lapply(f$sea[[k]][[as.character(y)]], cut)))), simplify = FALSE)) }
climate_year_fields <- function(y, f) { if (identical(f$read, "prism")) return(prism_year_fields(y, f)); k <- as.character(y); k1 <- as.character(y - 1)
  list(Ty = f$T[[k]], Py = f$P[[k]], Pl = f$P[[k1]], wy = if (is.null(f$S)) NULL else rap_water_year(lapply(f$S, `[[`, k), lapply(f$S, `[[`, k1), f$Sn)) }
# (a worker sets PROJ as the stage does, clear_syncrosim_proj(): without it LOCA2's WGS84 fields went onto the NAD83 grid by another
# datum shift, and a cell in most maps rounded the other way in the third decimal)
climate_worker_setup <- function(b) { suppressPackageStartupMessages({ library(terra); library(data.table) }); clear_syncrosim_proj(); b <- climate_unpack(b)
  # the model grid from its file where it has one, and every raster on that grid given the grid's own extent: a packed raster comes
  # back with its corners a few billionths of a metre off, which the maps written from it carried (the same cell values in a file
  # of other bytes, so a later stage took its inputs for changed)
  if (!is.null(b$Pfile)) b$P <- rast(b$Pfile)
  snap <- function(x) if (inherits(x, "SpatRaster")) { if (nrow(x) == nrow(b$P) && ncol(x) == ncol(b$P)) ext(x) <- ext(b$P); x } else if (is.list(x) && !is.data.frame(x)) lapply(x, snap) else x
  b$prm <- snap(b$prm)
  assign(".climate_w", list(em = climate_emitter(b$fm, b$P, b$prm), f = b$f), envir = globalenv()); NULL }
climate_worker_year <- function(y) { w <- get(".climate_w", envir = globalenv()); e <- w$em; f <- w$f
  e$rows <- list(); e$summ <- list(); e$draws <- list(); e$unfilled <- 0; x <- climate_year_fields(y, f)
  e$emit(y, x$Ty, x$Py, x$Pl, f$Tn, f$Pn, f$nrm, f$climate, x$wy)
  list(rows = e$rows, summ = e$summ, draws = e$draws, unfilled = e$unfilled) }
CLIMATE_WORKER_NAMES <- c("climate_emitter", "climate_unpack", "climate_year_fields", "prism_year_fields", "climate_worker_setup", "climate_worker_year", "rap_water_year", "nceas", "nceas_t",
                          "climate_draw_values", "climate_draw_rap_values", "RAP_SEASONS", "write_raster", "write_raster_at", "TD", "env", "clear_syncrosim_proj")
climate_emit_years <- function(em, fm, P, prm, years, fields, label) {
  pfile <- tryCatch(terra::sources(P)[1], error = function(e) ""); onfile <- !is.na(pfile) && nzchar(pfile) && file.exists(pfile)
  b <- climate_pack(list(fm = fm, P = if (onfile) NULL else P, Pfile = if (onfile) pfile, prm = prm, f = fields))  # (the worker's function is the one defined at the top level: a function made here would be sent with this call's rasters, which took
  # as long to send to each worker as its years took to make)
  res <- par_lapply_mem(as.list(years), climate_worker_year, label,
    init = function(cl, nw) { parallel::clusterExport(cl, CLIMATE_WORKER_NAMES, envir = globalenv()); parallel::clusterCall(cl, climate_worker_setup, b); NULL })
  for (r in res) { em$rows <- c(em$rows, r$rows); em$summ <- c(em$summ, r$summ); em$draws <- c(em$draws, r$draws); em$unfilled <- max(em$unfilled, r$unfilled) }
  invisible(em) }

# the rows and summary of an emitter, with a constant 1.0 the year after the last (ST-Sim keeps the last multiplier otherwise)
climate_finish <- function(e, fm, P, stage) {
  summ <- rbindlist(e$summ); rows <- rbindlist(e$rows, fill = TRUE); last <- max(summ$Timestep)
  one <- write_raster(mask(init(P, 1), P), "One.tif", "FLT4S")
  rows <- rbind(rows, data.table(Timestep = last + 1, FlowGroupId = fm$FlowGroupId, MultiplierFileName = one), fill = TRUE)
  # Climate response draws in the run: the iteration after the last draw is given the package's own maps by name (ST-Sim would carry
  # the last draw's on), and every iteration its own 1.0 the year after the last
  if ("Iteration" %in% names(rows) && any(!is.na(rows$Iteration))) { n <- max(rows$Iteration, na.rm = TRUE); dg <- unique(rows[!is.na(Iteration), FlowGroupId])
    own <- rows[is.na(Iteration) & FlowGroupId %in% dg & Timestep <= last]; own[, Iteration := n + 1L]
    rows <- rbind(rows, own, CJ(Iteration = seq_len(n + 1L), Timestep = last + 1, FlowGroupId = dg)[, MultiplierFileName := one], use.names = TRUE)
    dd <- rbindlist(e$draws); dd[, Spread := Highest - Lowest]
    check(stage, "climate response draws: every draw has a map for every year of its flow groups", nrow(rows[!is.na(Iteration) & Iteration <= n & Timestep <= last]) == n * length(dg) * uniqueN(summ$Timestep),
          sprintf("%d maps for %d draws, %d flow group(s) and %d years", nrow(rows[!is.na(Iteration) & Iteration <= n & Timestep <= last]), n, length(dg), uniqueN(summ$Timestep)))
    for (g in dg) with(dd[FlowGroup == g], say("Climate response draws in the run: %d draws for %s; in a year the study-area mean multiplier differs between draws by %.3f on average and %.3f at most (in %d); iteration %d runs with the package's own",
        n, g, mean(Spread), max(Spread), Timestep[which.max(Spread)], n + 1L)) }
  check(stage, "every land cell has a multiplier in every year", all(summ$NaCells == 0), sprintf("%d cell-years without one", sum(summ$NaCells)))
  # (growth can reach 0: a desert cell's precipitation in a very dry year against a small normal; tree ring is floored at 0)
  check(stage, "multipliers are finite and not negative", all(is.finite(summ$Min) & summ$Min >= 0 & is.finite(summ$Max)), sprintf("range %.3f-%.3f", min(summ$Min), max(summ$Max)))
  if (e$unfilled > 0) say("Cells beyond the gap fill (set to normal): %d", e$unfilled)
  mb <- sum(file.size(unique(rows$MultiplierFileName))) / 2^20
  say("Rasters: %d files, %.0f MB (%.2f MB each)", uniqueN(rows$MultiplierFileName), mb, mb / uniqueN(rows$MultiplierFileName))
  list(rows = rows, summ = summ) }
