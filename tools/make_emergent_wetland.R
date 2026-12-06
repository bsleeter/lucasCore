# =============================================================================
# make_emergent_wetland.R - emergent wetland rates and starting pools by ecodivision, fitted to regional targets (to-do 39 step 1)
# =============================================================================
# Run from the package root: Rscript tools/make_emergent_wetland.R
# Reads defaults/stockflow/emergent-wetland-regions.csv (targets by class and region, each with its source) and
# emergent-wetland-ecodivisions.csv (the region of each ecodivision, one for estuarine and one for palustrine) and tidal-marsh-npp.csv
# (the USGS tidal marsh NPP map by ecodivision, dev/nonforest/09-tidal-marsh-npp.R: estuarine NPP and peak foliage where the map holds
# 10 km2 or more of the class), fits each ecodivision x
# class with src/nonforest-solve.R nf_fit_emergent (ST-Sim's flow order; peak live carbon, year-end litter and BG Slow, burial into
# Deep Soil), and writes:
#   defaults/stockflow/nonforest-multipliers-wetland.csv  emergent rows: growth split, turnover, each pool's total loss, burial share
#   defaults/stockflow/nonforest-net-growth.csv          emergent rows: Net Growth = NPP
#   defaults/initialstocks/emergent-wetland.csv          by ecodivision and class: the fitted steady state. BG Slow holds the soil to 1 m
#                                                        (0-30 + 30-100 cm) and Deep Soil starts at 0, so a cell's soil means the same in
#                                                        every class (user 2026-11-07); Deep Soil gains only the carbon buried during a run
#   defaults/stockflow/emergent-wetland-fit.csv          one row per ecodivision x class: targets, fitted rates, burial share
#   defaults/stockflow/nonforest-pathways.csv            emergent rows: the classes' own flow types for litter and soil losses, a CH4 flow beside each
#                                                        belowground CO2 emission, and aboveground litter to the soil
# Methane (2026-11-16): the region's CH4 target (Mg C/ha/yr) is met by a share of the carbon BG Slow and BG Very Fast already emit
# (src/nonforest-solve.R nf_fit_ch4), solved after the budget is fitted, so no rate, pool, burial or lateral flux of the fit changes.
# Structure as lucasWet's (2026-11-24; src/nonforest-solve.R NF_EMERGENT_TYPES, NF_AG_TO_SOIL): aboveground litter feeds the soil (a
# share of its loss out of the emission share), the soil's CO2 and CH4 run at flow order 6.6, and the litter and soil flows go by the
# emergent classes' own flow types. The targets are the same, so NPP, the pools, burial and methane are what they were; the soil's
# loss rate and its CO2 rise by the litter now routed through it.
# The values these replace (the CONUS 1 km build's, from coastal Louisiana field data via IBIS; the same in every ecodivision) are kept
# once in defaults/stockflow/legacy-ibis/ for the step 3 target-source choice. The carbon method presets lose their emergent rows, so a
# filled Grassland, Shrubland and Wetland Carbon sheet no longer overrides the package's ecodivision values (tools/sync-library.R drops
# such rows from existing libraries when they still hold the legacy values exactly). Rerunning is harmless.
# =============================================================================
suppressPackageStartupMessages(library(data.table))
source("src/nonforest-solve.R")
EMERGENT <- c("Wetland: Estuarine Emergent", "Wetland: Palustrine Emergent")
d <- function(...) file.path("defaults", ...)
rd <- function(...) fread(d(...), colClasses = "character", na.strings = "", encoding = "UTF-8")
wr <- function(x, ...) fwrite(x, d(...), na = "", quote = "auto")

fm <- rd("stockflow", "nonforest-multipliers-wetland.csv"); ng <- rd("stockflow", "nonforest-net-growth.csv")
pa <- rd("stockflow", "nonforest-pathways.csv"); memb <- rd("stockflow", "stsim_FlowTypeGroupMembership.csv"); ord <- rd("stockflow", "stsim_FlowOrder.csv")
ini <- rd("initialstocks", "emergent-wetland.csv"); st <- rd("initialstocks", "stock-types.csv")
reg <- rd("stockflow", "emergent-wetland-regions.csv"); eco <- rd("stockflow", "emergent-wetland-ecodivisions.csv")
num <- c("NPP", "AgShare", "PeakFoliage", "RootShoot", "AgLitter", "BgLitter", "Soil0to30", "Soil30to100", "Burial", "CH4")
for (k in num) set(reg, j = k, value = as.numeric(reg[[k]]))
tmap <- rd("stockflow", "tidal-marsh-npp.csv")[, `:=`(Km2 = as.numeric(Km2), MapNPP = as.numeric(MapNPP))]; MIN_KM2 <- 10
stopifnot(!anyNA(reg[, ..num]),all(eco$StratumId %in% fm$StratumId), all(unique(fm[StateClassId %in% EMERGENT, StratumId]) %in% eco$StratumId))

# ---- keep the legacy values once ---------------------------------------------------------------------------------------------
dir.create(d("stockflow", "legacy-ibis"), showWarnings = FALSE)
if (!file.exists(d("stockflow", "legacy-ibis", "emergent-multipliers.csv"))) {
  wr(fm[StateClassId %in% EMERGENT], "stockflow", "legacy-ibis", "emergent-multipliers.csv")
  wr(ng[StateClassId %in% EMERGENT], "stockflow", "legacy-ibis", "emergent-net-growth.csv")
  wr(ini, "stockflow", "legacy-ibis", "emergent-initial-stocks.csv")
  for (m in c("cbm-defaults", "fia-measured")) for (f in c("nonforest-rates", "nonforest-growth")) {
    x <- rd("carbon-assumptions", m, paste0(f, ".csv")); wr(x[StateClassId %in% EMERGENT], "stockflow", "legacy-ibis", sprintf("preset-%s-%s.csv", m, f)) }
  cat("Kept the legacy emergent wetland values in defaults/stockflow/legacy-ibis/\n") }
leg_m <- rd("stockflow", "legacy-ibis", "emergent-multipliers.csv")   # fit from the legacy shares, so a rerun gives the same values

# ---- pathways: the emergent classes' own flow types, a CH4 flow beside each belowground CO2 emission, and aboveground litter to the
# soil (a rerun changes nothing) --------------------------------------------------------------------------------------------
g4 <- NF_CH4; em <- pa$FromStateClassId %in% EMERGENT; A2S <- sub(" \\[Type\\]$", "", NF_EMERGENT$ag_soil)
pa[em & FlowTypeId %in% names(NF_EMERGENT_TYPES), FlowTypeId := unname(NF_EMERGENT_TYPES[FlowTypeId])]
add <- NULL
if (!any(em & pa$FlowTypeId %in% g4$ch4)) add <- pa[em & FlowTypeId %in% g4$co2][, `:=`(ToStockTypeId = g4$sink, FlowTypeId = unname(g4$ch4[match(FlowTypeId, g4$co2)]))]
if (!any(em & pa$FlowTypeId == A2S)) add <- rbind(add, pa[em & FlowTypeId == "Lateral Transport: AG Very Fast -> Aquatic"][, `:=`(ToStockTypeId = NF_EMERGENT_POOLS[["k_soil"]], FlowTypeId = A2S)])
if (!is.null(add)) pa <- rbind(pa, add)[order(match(FromStratumId, unique(FromStratumId)), match(FromStateClassId, unique(FromStateClassId)))]
o4 <- function(x) as.numeric(ord$Order[match(x, ord$FlowTypeId)])   # each CH4 flow at the order of its pool's CO2 emission; the soil's with burial and lateral export
stopifnot(!anyNA(o4(c(g4$ch4, g4$co2, A2S))), all(o4(g4$ch4) == o4(g4$co2)), o4(g4$co2[["soil"]]) == o4(sub(" \\[Type\\]$", "", NF_EMERGENT$burial)),
          !any(pa[FromStateClassId %in% EMERGENT, FlowTypeId] %in% names(NF_EMERGENT_TYPES)), all(pa[FlowTypeId %in% NF_EMERGENT_TYPES, FromStateClassId] %in% EMERGENT))

# ---- fit each ecodivision x class --------------------------------------------------------------------------------------------
# (a function of the targets, so a draw of them is fitted the same way: the draws section at the end)
fit_all <- function(reg, tmap, share_of = NULL, quiet = FALSE) { fits <- list(); newm <- list(); pools <- list()
for (i in seq_len(nrow(eco))) for (cls in EMERGENT) {
  e <- eco$StratumId[i]; r <- if (cls == EMERGENT[1]) eco$EstuarineRegion[i] else eco$PalustrineRegion[i]
  t <- reg[StateClassId == cls & Region == r]; if (nrow(t) != 1) stop(sprintf("no targets for %s in region %s", cls, r))
  # estuarine NPP from the USGS tidal marsh map where it holds MIN_KM2 or more of the class in the ecodivision (to-do 39 step 10, user
  # 2026-11-08: recalibrate to the map; the regional values were inference); peak foliage = the map's peak aboveground carbon (one crop
  # a year: aboveground NPP, a third of the total). Palustrine keeps its regional targets: the model's class is mostly inland marsh,
  # which the map does not cover.
  tm <- tmap[StratumId == e & StateClassId == cls & Km2 >= MIN_KM2]
  if (cls == EMERGENT[1] && nrow(tm)) { t <- copy(t); t[, `:=`(NPP = round(tm$MapNPP, 2), PeakFoliage = round(tm$MapNPP / 3, 3))]; nsrc <- "USGS tidal marsh map" } else nsrc <- "region"
  p <- pa[FromStratumId == e & FromStateClassId == cls]; m0 <- nf_emergent_prepare(leg_m[StratumId == e & StateClassId == cls, .(FlowGroupId, Value)], NF_AG_TO_SOIL[[cls]])
  tgt <- function(t) list(npp = t$NPP, ag_share = t$AgShare, foliage = t$PeakFoliage, roots = t$PeakFoliage * t$RootShoot, ag_litter = t$AgLitter,
                          bg_litter = t$BgLitter, soil = t$Soil0to30 + t$Soil30to100, burial = t$Burial)
  tg <- tgt(t); fit <- tryCatch(nf_fit_emergent(p, m0, memb, ord, tg), error = function(err) err)
  # where the map's NPP cannot supply the region's burial (Savanna, south Florida: map 2.83 against the region's 1.62 Mg C/ha/yr), the
  # map's NPP is kept and burial gives way (user 2026-11-08: hitting NPP matters more than the burial rate): scaled by map / region NPP,
  # then lowered by a tenth at a time until the soil target and burial can both be held; the burial used is recorded
  if (inherits(fit, "error") && nsrc != "region") { b0 <- t$Burial; rnpp <- reg[StateClassId == cls & Region == r, NPP]; t <- copy(t); t[, Burial := round(b0 * NPP / rnpp, 4)]
    repeat { tg <- tgt(t); fit <- tryCatch(nf_fit_emergent(p, m0, memb, ord, tg), error = function(err) err)
      if (!inherits(fit, "error") || t$Burial < 0.01) break; t[, Burial := round(Burial * 0.9, 4)] }
    nsrc <- sprintf("USGS tidal marsh map; burial lowered from %.2f to %.3f (the map's NPP cannot supply the region's)", b0, t$Burial)
    if (!quiet) cat(sprintf("%s %s: map NPP %.2f; burial lowered from %.2f to %.3f Mg C/ha/yr\n", e, cls, t$NPP, b0, t$Burial)) }
  if (inherits(fit, "error")) stop(sprintf("%s %s (NPP %s, %s): %s", e, cls, t$NPP, nsrc, conditionMessage(fit)), call. = FALSE)
  m1 <- fit$mult[, Value := round(Value, 6)]
  # methane: the share of the belowground emission that meets the region's target, on the rates as written
  # (a draw keeps the central fit's methane share of the belowground emission, share_of: the methane target has its own uncertainty,
  # Wetland Methane's draws, whose factors are worked out from that share, so the share must be the same in every draw)
  ch4_t <- if (is.null(share_of)) t$CH4 else share_of[[paste(e, cls)]] * nf_fit_ch4(p, m1, memb, ord, t$NPP, 0)$gas
  c4 <- tryCatch(nf_fit_ch4(p, m1, memb, ord, t$NPP, ch4_t), error = function(err) stop(sprintf("%s %s: %s", e, cls, conditionMessage(err)), call. = FALSE))
  m1 <- c4$mult[, Value := round(Value, 6)]
  # starting pools: the steady state of the rates as written (rounded), so a Build starts where the rates hold it
  ss <- nf_steady(nf_flows(p, m1, memb, ord), t$NPP)
  newm[[length(newm) + 1]] <- m1[, `:=`(StratumId = e, StateClassId = cls)]
  pools[[length(pools) + 1]] <- data.table(StratumID = e, StateClassID = cls, pool = c(names(ss$stock), "Deep Soil"), Value = c(ss$stock, 0))
  g <- NF_EMERGENT; v <- function(x) m1[FlowGroupId == x, Value]
  fits[[length(fits) + 1]] <- data.table(StratumId = e, StateClassId = cls, Region = r, NppSource = nsrc, NPP = t$NPP, PeakFoliage = t$PeakFoliage, PeakLive = round(tg$foliage + tg$roots, 3),
    FoliageTurnover = v(g$k_fol), RootTurnover = v(g$k_root), AgLitterLoss = v(g$k_ag), BgLitterLoss = v(g$k_bg), SoilLoss = v(g$k_soil),
    BurialShare = v(g$burial), SoilEmissionShare = v(g$soil_emit), Burial = round(ss$sink[["Deep Soil"]], 4), Aquatic = round(ss$sink[["Aquatic"]], 4),
    YearEndLive = round(sum(ss$stock[c("Biomass: Foliage", "Biomass: Fine Root")]), 3), Soil = round(ss$stock[["DOM: Belowground Slow"]], 2),
    Dieback = paste(fit$dieback, collapse = "; "), CH4 = round(ss$sink[[g4$sink]], 4), CH4Share = round(c4$share, 6), BelowgroundEmission = round(c4$gas, 4), AgLitterToSoilShare = v(g$ag_soil)) }
  list(fits = rbindlist(fits), newm = rbindlist(newm), pools = rbindlist(pools)) }
ARGS <- commandArgs(TRUE); arg <- function(n, d = NA) { v <- sub(paste0("^--", n, "=?"), "", grep(paste0("^--", n, "(=|$)"), ARGS, value = TRUE)); if (length(v)) v[1] else d }
OUT <- arg("out", "defaults"); NDRAW <- suppressWarnings(as.integer(arg("draws", "0")))   # --out=<folder>: write there, leaving the package alone (reads stay from defaults/)
if (OUT != "defaults") wr <- function(x, ...) { f <- file.path(OUT, ...); dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE); fwrite(x, f, na = "", quote = "auto") }
CEN <- fit_all(reg, tmap); fits <- CEN$fits; newm <- CEN$newm; pools <- CEN$pools

# ---- write the package tables ------------------------------------------------------------------------------------------------
fm <- fm[!(StateClassId %in% EMERGENT & FlowGroupId %in% paste(names(NF_EMERGENT_TYPES), "[Type]"))]   # the emergent litter and soil losses are under the classes' own flow types now
fm[newm, on = .(StratumId, StateClassId, FlowGroupId), Value := as.character(i.Value)]
add <- newm[!fm, on = .(StratumId, StateClassId, FlowGroupId)]   # the rows of the classes' own flow types, the methane shares and litter to the soil, the first time
add <- add[!startsWith(FlowGroupId, "LULC: ")]   # the legacy copy's land-use event rows: the package table no longer holds them for these classes (2026-12-06: a rerun put 380 back)
if (nrow(add)) fm <- rbind(fm, add[, .(StratumId, StateClassId, FlowGroupId, Value = as.character(Value))], fill = TRUE)
wr(pa, "stockflow", "nonforest-pathways.csv")
wr(fm, "stockflow", "nonforest-multipliers-wetland.csv")
ng[fits, on = .(StratumId, StateClassId), Value := as.character(i.NPP)]
wr(ng, "stockflow", "nonforest-net-growth.csv")
attr_of <- setNames(st$Attribute, st$StockTypeId)
pools[, StateAttributeTypeID := attr_of[pool]]
if (anyNA(pools$StateAttributeTypeID)) stop("a pool has no attribute in stock-types.csv: ", paste(unique(pools[is.na(StateAttributeTypeID), pool]), collapse = "; "))
out <- pools[, .(StratumID, StateClassID, StateAttributeTypeID, AgeMin = NA_character_, AgeMax = NA_character_, Value = as.character(round(Value, 4)))]
wr(out[order(StratumID, StateClassID, StateAttributeTypeID)], "initialstocks", "emergent-wetland.csv")
wr(fits, "stockflow", "emergent-wetland-fit.csv")

# ---- presets: no emergent rows (the package holds ecodivision values a class-wide row would override) ---------------------------
for (m in c("cbm-defaults", "fia-measured")) for (f in c("nonforest-rates", "nonforest-growth")) {
  x <- rd("carbon-assumptions", m, paste0(f, ".csv")); wr(x[!StateClassId %in% EMERGENT], "carbon-assumptions", m, paste0(f, ".csv")) }

cat(sprintf("Fitted %d ecodivision x class budgets; NPP %.1f-%.1f, burial %.2f-%.2f Mg C/ha/yr, soil to 1 m %.0f-%.0f Mg C/ha\n",
            nrow(fits), min(fits$NPP), max(fits$NPP), min(fits$Burial), max(fits$Burial), min(fits$Soil), max(fits$Soil)))
print(unique(fits[, !c("StratumId")]), nrows = 50)

# ---- draws (--draws=N): the emergent wetland tables of N draws of the regional targets, for Non-forest draws in the run -----------
# (uncertainty plan, work package 5; src/nonforest-draws.R; the grassland and shrubland draws are tools/make_grass_shrub.R's.)
# The regional targets are literature values and inferences with no stated ranges (emergent-wetland-regions.csv, Source), so every one
# is an assumed value: draw k (seed EW_SEED + k, so a draw is the same whatever N is) multiplies each target of a class and region by a
# factor drawn from a triangle about 1 whose 5th and 95th percentiles are 1 -/+ EW_SPREAD, and fits every ecodivision again, so a
# draw's starting pools are the steady state of its own rates and a run of it does not drift.
#   One factor per class, region and target: NPP, the aboveground share, peak foliage, root:shoot, the two litter pools, soil carbon to
#   1 m (one factor for both depths) and burial. An ecodivision takes its region's factors. Where estuarine NPP comes from the USGS
#   tidal marsh map, the map's NPP takes the region's NPP factor (the map's own error is not published by ecodivision) and peak foliage
#   stays a third of it, as in the package's fit.
#   Methane is not drawn here: a draw keeps the package fit's methane share of the belowground emission, so methane moves with that
#   emission, and the uncertainty of the methane targets stays with Wetland Methane's own draws (src/wetland-params.R), whose factors
#   assume that share.
# A draw that cannot be fitted (a target no rate can hold) is drawn again from seed EW_SEED + k + 1000 x the attempt, up to EW_TRIES.
# Writes defaults/stockflow/draws/ and defaults/initialstocks/draws/ (.rds, the text a .csv would hold, a Draw column first) and
# stockflow/draws/emergent-wetland-drawn-values.csv (every drawn target beside the package's).
EW_SEED <- 5600L; EW_SPREAD <- 0.20; EW_TRIES <- 10L
if (!is.na(NDRAW) && NDRAW > 0) {
  h <- EW_SPREAD / (1 - sqrt(0.1)); rtri1 <- function(n) { u <- runif(n); ifelse(u < 0.5, 1 - h + h * sqrt(2 * u), 1 + h - h * sqrt(2 * (1 - u))) }
  PAR <- c("NPP", "AgShare", "PeakFoliage", "RootShoot", "AgLitter", "BgLitter", "Soil", "Burial")
  share_of <- setNames(as.numeric(fits$CH4Share), paste(fits$StratumId, fits$StateClassId))
  rg_of <- rbind(eco[, .(StratumId, StateClassId = EMERGENT[1], Region = EstuarineRegion)], eco[, .(StratumId, StateClassId = EMERGENT[2], Region = PalustrineRegion)])
  draw_inputs <- function(s) { set.seed(s); r <- copy(reg); f <- matrix(rtri1(nrow(r) * length(PAR)), nrow(r), dimnames = list(NULL, PAR))
    for (p in setdiff(PAR, "Soil")) set(r, j = p, value = r[[p]] * f[, p])
    r[, `:=`(Soil0to30 = Soil0to30 * f[, "Soil"], Soil30to100 = Soil30to100 * f[, "Soil"], AgShare = pmin(AgShare, 0.95))]
    tm <- copy(tmap); k <- match(paste(tm$StateClassId, rg_of$Region[match(paste(tm$StratumId, tm$StateClassId), paste(rg_of$StratumId, rg_of$StateClassId))]), paste(r$StateClassId, r$Region))
    tm[!is.na(k), MapNPP := MapNPP * f[k[!is.na(k)], "NPP"]]
    rec <- rbindlist(lapply(PAR, function(p) data.table(StateClassId = reg$StateClassId, Region = reg$Region, Parameter = if (p == "Soil") "Soil0to100" else p,
                                                        Central = if (p == "Soil") reg$Soil0to30 + reg$Soil30to100 else reg[[p]], Factor = round(f[, p], 5))))[, Value := signif(Central * Factor, 6)]
    list(reg = r, tmap = tm, rec = rec) }
  one_draw <- function(k) { why <- character()
    for (a in 0:(EW_TRIES - 1L)) { di <- draw_inputs(EW_SEED + k + 1000L * a); r <- tryCatch(fit_all(di$reg, di$tmap, share_of = share_of, quiet = TRUE), error = function(e) conditionMessage(e))
      if (!is.character(r)) return(c(r, list(rec = di$rec, why = why))); why <- c(why, r) }
    stop(sprintf("draw %d could not be fitted in %d attempts: %s", k, EW_TRIES, paste(why, collapse = " | ")), call. = FALSE) }
  put_rds <- function(x, ...) { tf <- tempfile(fileext = ".csv"); on.exit(unlink(tf)); fwrite(x, tf, na = "", quote = "auto")
    y <- fread(tf, colClasses = "character", na.strings = "", encoding = "UTF-8"); y[, Draw := as.integer(Draw)]
    f <- file.path(OUT, ...); dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE); saveRDS(as.data.frame(y), f, compress = "xz") }
  fm_e <- fm[StateClassId %in% EMERGENT]; ng_e <- ng[StateClassId %in% EMERGENT]; D <- list(fm = list(), ng = list(), ini = list(), rec = list())
  # a pass takes about three minutes, so the draws are fitted side by side
  cl <- parallel::makeCluster(min(NDRAW, max(1L, parallel::detectCores() - 4L)))
  parallel::clusterExport(cl, ls(globalenv()), envir = globalenv()); invisible(parallel::clusterEvalQ(cl, suppressPackageStartupMessages(library(data.table))))
  RES <- tryCatch(parallel::parLapply(cl, seq_len(NDRAW), one_draw), finally = parallel::stopCluster(cl))
  for (k in seq_len(NDRAW)) { r <- RES[[k]]
    x <- copy(fm_e); x[r$newm, on = .(StratumId, StateClassId, FlowGroupId), Value := as.character(i.Value)]
    stopifnot(nrow(r$newm[!startsWith(FlowGroupId, "LULC: ")][!x, on = .(StratumId, StateClassId, FlowGroupId)]) == 0)
    g <- copy(ng_e); g[r$fits, on = .(StratumId, StateClassId), Value := as.character(i.NPP)]
    p <- r$pools[, .(StratumID, StateClassID, StateAttributeTypeID = attr_of[pool], AgeMin = NA_character_, AgeMax = NA_character_, Value = as.character(round(Value, 4)))][order(StratumID, StateClassID, StateAttributeTypeID)]
    D$fm[[k]] <- cbind(Draw = k, x); D$ng[[k]] <- cbind(Draw = k, g); D$ini[[k]] <- cbind(Draw = k, p); D$rec[[k]] <- cbind(Draw = k, r$rec, Attempt = length(r$why) + 1L)
    cat(sprintf("draw %d fitted%s: NPP %.1f-%.1f, soil %.0f-%.0f, burial %.2f-%.2f\n", k, if (length(r$why)) sprintf(" on attempt %d (before: %s)", length(r$why) + 1L, substr(r$why[1], 1, 160)) else "",
                min(r$fits$NPP), max(r$fits$NPP), min(r$fits$Soil), max(r$fits$Soil), min(r$fits$Burial), max(r$fits$Burial))) }
  put_rds(rbindlist(D$fm), "stockflow", "draws", "nonforest-multipliers-emergent-wetland.rds"); put_rds(rbindlist(D$ng), "stockflow", "draws", "nonforest-net-growth-emergent-wetland.rds")
  put_rds(rbindlist(D$ini), "initialstocks", "draws", "emergent-wetland.rds"); wr(rbindlist(D$rec), "stockflow", "draws", "emergent-wetland-drawn-values.csv")
  cat(sprintf("%d draws of the emergent wetland tables written under %s (spread of the targets +/-%.0f%% as a 90%% interval)\n", NDRAW, OUT, 100 * EW_SPREAD)) }
