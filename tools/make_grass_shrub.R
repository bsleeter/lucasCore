# =============================================================================
# make_grass_shrub.R - grassland and shrubland growth, soil decay and starting pools by ecodivision from a CONUS sample (to-do 39)
# =============================================================================
# Run from the package root: Rscript tools/make_grass_shrub.R
# Reads dev/nonforest/03-grass-shrub-sample.csv (dev/nonforest/03-grass-shrub-sample.R: RAP NPP 2014-2023 and gNATSGO soil in 3 x 3 km
# windows across CONUS, by class as stage 5 maps it) and, for each ecodivision x grassland or shrubland class:
#   targets   NPP = RAP herb + shrub NPP (the tree band left out); soil 0-30 cm and whole profile from gNATSGO. An ecodivision keeps its
#             own value with >= MIN_WINDOWS windows and >= MIN_CELLS cells of the class; otherwise the class's CONUS mean (all windows).
#   rates     literature only (defaults/stockflow/grass-shrub-literature.csv and chaparral-age.csv; the report "Grass and shrub turnover
#             and decay", user decisions 2026-11-06): growth split, live turnover and dead pool decay; CBM-CFS3's split of each dead
#             pool's loss; litter decay, AG Slow emission and soil decay solved so the ordered steady state (src/nonforest-solve.R)
#             holds the litter, AG Slow and gNATSGO whole-profile soil targets. Chaparral grows by age (see below). No IBIS value is used.
#   pools     the steady state of those rates (chaparral: by age after a high-severity fire). BG Slow holds the whole soil profile
#             (gNATSGO soc0_999), as it does for forest, agriculture and developed land; Deep Soil starts at 0 (user 2026-11-07: one soil
#             definition for every class; only wetland burial adds to Deep Soil)
# Writes the grass and shrub rows of defaults/stockflow/nonforest-multipliers-grassland-shrubland.csv and nonforest-net-growth.csv,
# defaults/initialstocks/grassland-shrubland.csv (by ecodivision), initialstocks/chaparral.csv (by ecodivision and age),
# defaults/stockflow/grass-shrub-targets.csv (the targets with their source and counts), grass-shrub-fit.csv and
# chaparral-growth-by-age.csv. Today's IBIS values are kept once in defaults/stockflow/legacy-ibis/ (the legacy choice); the carbon
# method presets lose their grass and shrub rows (a class-wide row would override the ecodivision values). Rerunning is harmless.
# =============================================================================
suppressPackageStartupMessages(library(data.table))
source("src/nonforest-solve.R")
MIN_WINDOWS <- 5L; MIN_CELLS <- 500L
d <- function(...) file.path("defaults", ...)
rd <- function(...) fread(d(...), colClasses = "character", na.strings = "", encoding = "UTF-8")
wr <- function(x, ...) fwrite(x, d(...), na = "", quote = "auto")

fm <- rd("stockflow", "nonforest-multipliers-grassland-shrubland.csv"); ng <- rd("stockflow", "nonforest-net-growth.csv")
pa <- rd("stockflow", "nonforest-pathways.csv"); memb <- rd("stockflow", "stsim_FlowTypeGroupMembership.csv"); ord <- rd("stockflow", "stsim_FlowOrder.csv")
st <- rd("initialstocks", "stock-types.csv"); GS <- sort(unique(fm$StateClassId)); ECO <- sort(unique(fm$StratumId))

# ---- keep the legacy values once ---------------------------------------------------------------------------------------------
L <- d("stockflow", "legacy-ibis"); dir.create(L, showWarnings = FALSE)
if (!file.exists(file.path(L, "grass-shrub-multipliers.csv"))) {
  wr(fm, "stockflow", "legacy-ibis", "grass-shrub-multipliers.csv")
  wr(ng[StateClassId %in% GS], "stockflow", "legacy-ibis", "grass-shrub-net-growth.csv")
  wr(rd("initialstocks", "grassland-shrubland.csv"), "stockflow", "legacy-ibis", "grass-shrub-initial-stocks.csv")
  for (m in c("cbm-defaults", "fia-measured")) for (f in c("nonforest-rates", "nonforest-growth")) {
    x <- rd("carbon-assumptions", m, paste0(f, ".csv")); wr(x[StateClassId %in% GS], "stockflow", "legacy-ibis", sprintf("preset-%s-%s-grass-shrub.csv", m, f)) }
  cat("Kept the legacy grassland and shrubland values in defaults/stockflow/legacy-ibis/\n") }
lm <- rd("stockflow", "legacy-ibis", "grass-shrub-multipliers.csv")

# ---- the inputs a draw changes, and everything made from them as one function (make_tables) -----------------------------------------
# make_tables(s, lit, cpv) makes every table from one set of inputs: the sample of windows (targets), the literature rates and the
# chaparral parameters. Called once with the inputs as they are, it gives the package tables (written at the end, as before); called
# with drawn inputs (--draws=N, the last section) it gives the tables of a draw, whose starting pools are the steady state of that
# draw's own rates. `own_of` (draws only) keeps each ecodivision x class on the central tables' choice of its own sample or the CONUS
# mean, so a draw does not switch source because a resample fell under the window or cell minimum.
ARGS <- commandArgs(TRUE); arg <- function(k, d = NA_character_) { m <- grep(sprintf("^--%s=", k), ARGS, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
S0 <- fread("dev/nonforest/03-grass-shrub-sample.csv")[is.na(error) & cells > 0]
LIT0 <- rd("stockflow", "grass-shrub-literature.csv"); CP0 <- rd("stockflow", "chaparral-age.csv"); CPV0 <- setNames(as.numeric(CP0$Value), CP0$Parameter)
make_tables <- function(s, lit, cpv, own_of = NULL, lim = NULL, quiet = FALSE) {
if (quiet) { cat <- function(...) invisible(); print <- function(...) invisible() }
ng <- copy(ng); TAB <- list(); wr <- function(x, ...) TAB[[paste(..., sep = "/")]] <<- x
s <- copy(s)
s[, Npp := NppAnnual + NppPerennial + NppShrub]
agg <- function(x) x[, .(Windows = uniqueN(window), Cells = sum(cells), Treed = sum(treed, na.rm = TRUE), NPP = weighted.mean(Npp, nppCells, na.rm = TRUE),
                         NppTree = weighted.mean(NppTree, nppCells, na.rm = TRUE),
                         Soil0to30 = weighted.mean(Soil0to30, soilCells, na.rm = TRUE), Soil0to999 = weighted.mean(Soil0to999, soilCells, na.rm = TRUE)), by = StateClassId]
own <- s[, agg(.SD), by = StratumId]; conus <- agg(s)
# RAP's herbaceous share of each class's NPP at its CONUS mean: splits the growth of a class with HerbOf and ShrubOf (to-do 55)
herb_share <- s[, .(h = weighted.mean(NppAnnual + NppPerennial, nppCells, na.rm = TRUE) / weighted.mean(Npp, nppCells, na.rm = TRUE)), by = StateClassId]
herb_share <- setNames(herb_share$h, herb_share$StateClassId)
tg <- CJ(StratumId = ECO, StateClassId = GS)
tg[, src := StateClassId]
tg <- merge(tg, own, by.x = c("StratumId", "src"), by.y = c("StratumId", "StateClassId"), all.x = TRUE)
tg[, Source := fifelse(!is.na(Windows) & Windows >= MIN_WINDOWS & Cells >= MIN_CELLS & is.finite(NPP) & is.finite(Soil0to999), "ecodivision sample", "CONUS class mean")]
if (!is.null(own_of)) tg[, Source := fifelse(own_of[paste(StratumId, StateClassId)] & !is.na(Windows) & is.finite(NPP) & is.finite(Soil0to999), "ecodivision sample", "CONUS class mean")]
cm <- conus[match(tg$src, StateClassId)]; fb <- which(tg$Source == "CONUS class mean")
for (k in c("NPP", "NppTree", "Soil0to30", "Soil0to999", "Windows", "Cells")) set(tg, i = fb, j = k, value = cm[[k]][fb])
# draws only: an ecodivision whose own sample is thin (lim$thin) moves with its class's CONUS mean instead of its own resample: its
# central value times the drawn CONUS mean over the central one (see GS_MIN_EFF in the draws section)
if (!is.null(lim)) { th <- which(tg$Source == "ecodivision sample" & lim$thin[paste(tg$StratumId, tg$StateClassId)] %in% TRUE)
  c0 <- lim$conus[match(tg$src, StateClassId)]; ce <- lim$cen[match(paste(tg$StratumId, tg$StateClassId), paste(lim$cen$StratumId, lim$cen$StateClassId))]
  for (k in c("NPP", "Soil0to30", "Soil0to999")) set(tg, i = th, j = k, value = (ce[[k]] * cm[[k]] / c0[[k]])[th]) }
tg[src != StateClassId, Source := paste(Source, "(Non-sage targets)")]
# ecodivisions where most NLCD 2001 grass and shrub cells are trees by 2014-2023 (RAP): their own values rest on the few cells left
tr <- fread("dev/nonforest/03-grass-shrub-sample.csv")[is.na(error), .(share = sum(treed, na.rm = TRUE) / (sum(cells) + sum(treed, na.rm = TRUE))), by = StratumId]
tg[, TreedShare := round(tr$share[match(StratumId, tr$StratumId)], 2)]
tg[startsWith(Source, "ecodivision") & TreedShare > 0.7, Source := paste(Source, "- few untreed cells (most of the ecodivision's NLCD 2001 grass and shrub is trees by 2014-2023)")]
tg[StateClassId == "Grassland: Irrigated Perennial", Source := paste(Source, "- small sample (RAP is not meant for irrigated land; alfalfa and irrigated pasture are Agriculture: Pasture)")]
if (anyNA(tg$NPP) || anyNA(tg$Soil0to999)) stop("no targets for: ", paste(unique(tg[is.na(NPP) | is.na(Soil0to999), src]), collapse = "; "))
# the soil target is the whole profile, in BG Slow (user 2026-11-07); Deep Soil starts at 0 (it is wetland burial only)
tg[, Deep := 0][, NPP := round(NPP, 4)]   # NPP as written, so the fit and the table agree


# ---- literature rates (defaults/stockflow/grass-shrub-literature.csv; report "Grass and shrub turnover and decay", user 2026-11-06) ----
# No IBIS value is used (IBIS stays the legacy choice in defaults/stockflow/legacy-ibis/): each class's growth split and live turnover,
# where turnover goes, and every dead pool's decay rate come from the literature table; each dead pool's loss is split between the
# atmosphere and the next pool as CBM-CFS3's defaults do (0.815 emitted for AG very fast, 0.83 for the other fast and medium pools; AG
# Slow: decay fully emitted plus 0.006/yr mixed into BG Slow; Kurz et al. 2009 via libcbm). Literature rates are continuous (k, per
# year): a year's fraction is 1 - exp(-k); dieback is a fraction of 1. Three values are solved so the ordered steady state holds a
# target: AG very fast litter's decay (aboveground litter, AG very fast + fast, = AgLitter), AG Slow's emission (= AgSlow) and BG Slow's
# emission (= the ecodivision's gNATSGO 0-30 cm soil). Turnover goes: foliage -> AG very fast; fine roots -> BG very fast; coarse
# roots -> BG fast; wood -> snag branches (SnagShareOfWood) and AG fast; a snag branch falls to AG fast (0.58 of its loss) or decays (0.42;
# CBM's fall 0.10 vs decay 0.0718). Live and litter rates are set once per class (and moisture) at the class's CONUS mean NPP; each
# ecodivision keeps them, so its live and litter carbon follow its NPP, and only its soil decay is its own.
moist <-rd("stockflow", "ecodivision-moisture.csv"); tg[, Moisture := moist$Moisture[match(StratumId, moist$StratumId)]]
if (anyNA(tg$Moisture)) stop("no moisture class for: ", paste(unique(tg[is.na(Moisture), StratumId]), collapse = "; "))
frac <- function(k) 1 - exp(-k)
FOL <- "Biomass: Foliage"; WOOD <- "Biomass: Other Wood"; FR <- "Biomass: Fine Root"; CR <- "Biomass: Coarse Root"
AGVF <- "DOM: Aboveground Very Fast"; AGF <- "DOM: Aboveground Fast"; AGM <- "DOM: Aboveground Medium"; SB <- "DOM: Snag Branch"; SS <- "DOM: Snag Stem"
BGVF <- "DOM: Belowground Very Fast"; BGF <- "DOM: Belowground Fast"; AGS <- "DOM: Aboveground Slow"; BGS <- "DOM: Belowground Slow"
TY <- function(x) paste(x, "[Type]")
NG <- c(Foliage = TY("Net Growth Non Forest: Atmosphere -> Foliage"), Wood = TY("Net Growth Non Forest: Atmosphere -> Other Wood"), Fine = TY("Net Growth Non Forest: Atmosphere -> Fine Roots"),
        Coarse = TY("Net Growth Non Forest: Atmosphere -> Coarse Roots"), Merch = TY("Net Growth Non Forest: Atmosphere -> Merchantable"))
GROWTH_GROUPS <- unname(NG)
EM_SHARE <- c(AGVF = 0.815, other = 0.83); SNAG_FALL <- 0.10 / (0.10 + 0.0718)
params_of <- function(cls) { r <- lit[StateClassId == cls]; if (!nrow(r)) stop("no literature row for ", cls)
  if (!is.na(r$RatesOf)) { b <- params_of(r$RatesOf); b$AgLitter <- r$AgLitter; b$AgSlow <- r$AgSlow; b$StateClassId <- cls; return(b) }
  # a class with a herbaceous and a shrub part (to-do 55): the shrub class's rates as the base, its own targets and parts kept
  if (!is.na(r$ShrubOf)) { b <- params_of(r$ShrubOf); for (k in c("AgLitter", "AgSlow", "StateClassId", "HerbOf", "ShrubOf", "AgLiveTarget", "RootLiveTarget")) b[[k]] <- r[[k]]; return(b) }
  r }
# the class's rate table: every group of the class's flows, from the literature
lit_rates <- function(cls, moisture, shares = NULL) {
  r <- params_of(cls); g <- function(x) suppressWarnings(as.numeric(r[[x]]))
  m <- lm[StratumId == ECO[1] & StateClassId == cls, .(FlowGroupId, Value = 0)]
  set <- function(grp, v) { if (!grp %in% m$FlowGroupId) stop(cls, ": no group ", grp); m[FlowGroupId == grp, Value := v] }
  sh <- if (is.null(shares)) c(Foliage = g("ShareFoliage"), Wood = g("ShareWood"), Fine = g("ShareFineRoot"), Coarse = g("ShareCoarseRoot")) else shares
  for (k in names(sh)) set(NG[[k]], sh[[k]])
  set(TY("Biomass Turnover: Foliage -> AG Very Fast"), if (identical(r$kFoliage, "dieback")) 1 else frac(g("kFoliage")))
  if (!is.na(g("kWood"))) { fw <- frac(g("kWood")); s <- if (identical(r$SnagShareOfWood, "fit")) 0.5 else g("SnagShareOfWood")
    set(TY("Biomass Turnover: Other Wood -> Snag Branches"), fw * s); set(TY("Biomass Turnover: Other Wood -> AG Fast"), fw * (1 - s)) }
  fk <- if (moisture == "Moist") "kFineRootMoist" else "kFineRootDry"
  set(TY("Biomass Turnover: Fine Roots -> BG Very Fast"), if (identical(r[[fk]], "dieback")) 1 else frac(g(fk)))   # dieback: annual grass roots
  if (!is.na(g("kCoarseRoot"))) set(TY("Biomass Turnover: Coarse Roots -> BG Fast"), frac(g("kCoarseRoot")))
  two <- function(pool, from_to_slow, k, em) { f <- frac(k); set(TY(sprintf("Emission: %s -> Atmosphere", pool)), f * em); set(TY(sprintf("Decay: %s", from_to_slow)), f * (1 - em)) }
  two("AG Very Fast", "AG Very Fast -> AG Slow", 0.5, EM_SHARE[["AGVF"]])                      # solved below
  two("AG Fast", "AG Fast -> AG Slow", if (is.na(g("kAgFast"))) 0.1435 else g("kAgFast"), EM_SHARE[["other"]])
  two("AG Medium", "AG Medium -> AG Slow", if (is.na(g("kAgMedium"))) 0.0374 else g("kAgMedium"), EM_SHARE[["other"]])
  two("BG Very Fast", "BG Very Fast -> BG Slow", g("kBgVeryFast"), EM_SHARE[["other"]])
  two("BG Fast", "BG Fast -> BG Slow", g("kBgFast"), EM_SHARE[["other"]])
  fs <- frac(if (is.na(g("kSnagBranch"))) 0.0718 + 0.10 else g("kSnagBranch"))
  set(TY("Transfer: Snag Branch -> AG Fast"), fs * SNAG_FALL); set(TY("Emission: Snag Branch -> Atmosphere"), fs * (1 - SNAG_FALL) * EM_SHARE[["other"]])
  set(TY("Decay: Snag Branch -> AG Slow"), fs * (1 - SNAG_FALL) * (1 - EM_SHARE[["other"]]))
  set(TY("Transfer: Snag Stem -> AG Medium"), 0.032); set(TY("Emission: Snag Stem -> Atmosphere"), 0.0187 * EM_SHARE[["other"]]); set(TY("Decay: Snag Stem -> AG Slow"), 0.0187 * (1 - EM_SHARE[["other"]]))
  set(TY("Emission: AG Slow -> Atmosphere"), 0.015); set(TY("Transfer: AG Slow -> BG Slow"), 0.006)
  set(TY("Emission: BG Slow -> Atmosphere"), 0.0033)
  m }
refnpp <- setNames(conus$NPP, conus$StateClassId)
path_of <- function(e, cls) pa[FromStratumId == e & FromStateClassId == cls]
loss_of <- function(p, m, pool) { g <- intersect(paste(unique(p[FromStockTypeId == pool, FlowTypeId]), "[Type]"), m$FlowGroupId); sum(m[FlowGroupId %in% g, Value]) }
# the litter target counts leaf and fine litter (AG very fast) for grass and the sage family (user 2026-11-06: Nagy et al. 2021 measured
# litter; fine woody debris follows its literature rate on its own), and AG very fast + fast for chaparral (its litter stocks include
# fine woody litter: Bohlman 2018, Riggan 1988)
# ---- live stocks fitted to literature (to-do 55; report "Chaparral NPP and shrub stocks", user 2026-11-09: RAP NPP for every class,
# stocks fitted to the best literature estimates) --------------------------------------------------------------------------------
# A class with AgLiveTarget and RootLiveTarget (Mg C/ha of live carbon at the class's CONUS mean NPP; grass aboveground = peak, which a
# foliage pool that dies back each year holds at the year's end) gets the rates that hold them:
#   grass, roots turning over: foliage share = AgLive / NPP, fine roots the rest; fine-root turnover solved for RootLive
#   grass, roots dying back (annual): every pool is the year's growth, so only the split is fitted: foliage share = AgLive / (AgLive +
#                RootLive); the stocks then follow NPP (RAP's NPP is above the field total for annual grass, report section 3)
#   shrub: wood turnover solved so foliage + wood = AgLive (foliage turnover kept: it is measured); fine- and coarse-root turnover scaled together so fine + coarse
#          roots = RootLive (fine-root turnover kept)
# Each solved rate is printed with the literature value it replaces, as a check on plausibility.
# A class whose growth is part herbaceous and part shrub (HerbOf, ShrubOf; to-do 55, user 2026-11-09: non-sage and native sage steppe):
# RAP's herbaceous share h of the class's NPP grows as the HerbOf grass (foliage dying back, fine roots at its turnover) and 1 - h as the
# ShrubOf shrub (its split and turnover). One foliage and one fine-root pool hold both parts, so each takes the turnover that gives the
# same steady stock as the two parts apart: f = 1 / (w_herb / f_herb + w_shrub / f_shrub), w = each part's share of the pool's growth.
mixed_rates <- function(cls, mo, r) {
  h <- herb_share[[cls]]; gp <- params_of(r$HerbOf); sp <- params_of(r$ShrubOf); n <- function(p, k) as.numeric(p[[k]])
  fk <- if (mo == "Moist") "kFineRootMoist" else "kFineRootDry"
  herb <- h * c(Foliage = n(gp, "ShareFoliage"), Wood = 0, Fine = n(gp, "ShareFineRoot"), Coarse = 0)
  shrub <- (1 - h) * c(Foliage = n(sp, "ShareFoliage"), Wood = n(sp, "ShareWood"), Fine = n(sp, "ShareFineRoot"), Coarse = n(sp, "ShareCoarseRoot"))
  sh <- herb + shrub; m <- lit_rates(cls, mo, shares = sh)
  eq <- function(wh, fh, fs) 1 / (wh / fh + (1 - wh) / fs)
  fF <- eq(herb[["Foliage"]] / sh[["Foliage"]], 1, frac(n(sp, "kFoliage")))
  fR <- eq(herb[["Fine"]] / sh[["Fine"]], if (identical(gp[[fk]], "dieback")) 1 else frac(n(gp, fk)), frac(n(sp, fk)))
  m[FlowGroupId == TY("Biomass Turnover: Foliage -> AG Very Fast"), Value := fF]; m[FlowGroupId == TY("Biomass Turnover: Fine Roots -> BG Very Fast"), Value := fR]
  cat(sprintf("  %s (%s): RAP herbaceous share %.3f; growth split foliage %.3f, wood %.3f, fine roots %.3f, coarse roots %.3f; foliage turnover %.3f, fine roots %.3f /yr
",
              cls, mo, h, sh[["Foliage"]], sh[["Wood"]], sh[["Fine"]], sh[["Coarse"]], -log(1 - min(fF, 1 - 1e-9)), -log(1 - fR)))
  m }
fit_stocks <- function(cls, mo, p, npp) {
  r <- params_of(cls); ag <- suppressWarnings(as.numeric(r$AgLiveTarget)); rt <- suppressWarnings(as.numeric(r$RootLiveTarget))
  if (is.na(ag) || is.na(rt) || !is.na(r$RatesOf)) return(lit_rates(cls, mo))
  grass <- identical(r$kFoliage, "dieback"); fk <- if (mo == "Moist") "kFineRootMoist" else "kFineRootDry"
  if (grass) {
    a <- if (identical(r[[fk]], "dieback")) ag / (ag + rt) else ag / npp
    if (a <= 0 || a >= 1) stop(sprintf("%s: aboveground target %.2f against NPP %.2f leaves no share for roots", cls, ag, npp))
    m <- lit_rates(cls, mo, shares = c(Foliage = a, Wood = 0, Fine = 1 - a, Coarse = 0))
    if (!identical(r[[fk]], "dieback")) m <- nf_fit_pool(p, m, memb, ord, npp, FR, rt, only = TY("Biomass Turnover: Fine Roots -> BG Very Fast"))$mult
    cat(sprintf("  %s (%s): foliage share %.3f (was %s), fine-root turnover %.3f/yr (was %s)\n", cls, mo, a, r$ShareFoliage,
                -log(1 - min(m[FlowGroupId == TY("Biomass Turnover: Fine Roots -> BG Very Fast"), Value], 1 - 1e-9)), r[[fk]]))
    return(m) }
  m <- if (is.na(r$HerbOf)) lit_rates(cls, mo) else mixed_rates(cls, mo, r)

  wg <- c(TY("Biomass Turnover: Other Wood -> Snag Branches"), TY("Biomass Turnover: Other Wood -> AG Fast"))
  m <- nf_fit_pool(p, m, memb, ord, npp, WOOD, ag, over = c(FOL, WOOD), only = wg)$mult
  # roots: fine- and coarse-root turnover scaled by one factor (their literature ratio kept) so fine + coarse = RootLive (2026-11-09: coarse
  # alone needed 0.9/yr for non-sage in moist ecodivisions, where its herbaceous fine roots already hold most of the target)
  rg <- c(TY("Biomass Turnover: Fine Roots -> BG Very Fast"), TY("Biomass Turnover: Coarse Roots -> BG Fast"))
  m <- nf_fit_pool(p, m, memb, ord, npp, c(FR, CR), rt, only = rg)$mult
  kw <- -log(1 - sum(m[FlowGroupId %in% wg, Value])); kc <- -log(1 - m[FlowGroupId == TY("Biomass Turnover: Coarse Roots -> BG Fast"), Value]); kf <- -log(1 - min(m[FlowGroupId == rg[1], Value], 1 - 1e-9))
  cat(sprintf("  %s (%s): wood turnover %.3f/yr (was %s); fine-root %.3f/yr and coarse-root %.3f/yr (were %s, %s)
", cls, mo, kw, r$kWood, kf, kc, r[[if (mo == "Moist") "kFineRootMoist" else "kFineRootDry"]], r$kCoarseRoot))
  m }
fit_litter_slow <- function(p, m, npp, r) {
  m <- nf_fit_pool(p, m, memb, ord, npp, AGVF, as.numeric(r$AgLitter), over = if (identical(r$StateClassId, "Shrubland: Chaparral")) c(AGVF, AGF) else AGVF)$mult
  nf_fit_pool(p, m, memb, ord, npp, AGS, as.numeric(r$AgSlow), only = TY("Emission: AG Slow -> Atmosphere"))$mult }

# ---- chaparral by age (defaults/stockflow/chaparral-age.csv) ----------------------------------------------------------------
# Aboveground live at the end of the year the stand is `age`: AG(a) = AgMax x s x (1 - exp(-AgRate x (a + 1))), s = the ecodivision's
# NPP / the class's CONUS mean NPP (age 0 = the fire year: the fire resets the age, then that year's flows look up age 0). Foliage
# share f(a) = FoliageMature + FoliageYoung x exp(-FoliageDecline x (a + 1)); wood = the rest. Roots: RootShoot x mature aboveground at
# maturity, a share RootSurvival of them alive just after a fire, recovering on the aboveground curve's rate; FineRootShare of them fine.
# Turnover runs before growth (flow order 6, then 7), so growth that year is G_i(a) = B_i(a) - B_i(a - 1) x (1 - f_i); Net Growth by age
# is the sum, the growth split by age the shares; from AgeMax on the mature values. Standing dead: the share of wood turnover that stays
# standing is solved so snag branches hold SnagToLive x aboveground live at maturity. The package's high-severity fire rows for chaparral
# (defaults/stockflow/event-pathways.csv, written here) burn FireFoliage of foliage (rest to litter), FireWood of wood (rest standing),
# FireDead of litter and standing dead and FireAgSlow of AG Slow, and kill 1 - RootSurvival of the roots (to root litter). Starting pools
# by age: the mature steady state burned that way and grown on in ST-Sim's flow order (src/nonforest-solve.R nf_after_fire).
CHAP <- "Shrubland: Chaparral"; AGE_MAX <- as.integer(cpv[["AgeMax"]])
chap_live <- function(scale) { ag <- function(a) cpv[["AgMax"]] * scale * (1 - exp(-cpv[["AgRate"]] * (a + 1)))
  fsh <- function(a) cpv[["FoliageMature"]] + cpv[["FoliageYoung"]] * exp(-cpv[["FoliageDecline"]] * (a + 1))
  rm <- cpv[["RootShoot"]] * cpv[["AgMax"]] * scale; r0 <- cpv[["RootSurvival"]]
  root <- function(a) rm * (r0 + (1 - r0) * (1 - exp(-cpv[["AgRate"]] * (a + 1))))
  list(Foliage = function(a) if (a < 0) 0 else ag(a) * fsh(a), Wood = function(a) if (a < 0) 0 else ag(a) * (1 - fsh(a)),
       Fine = function(a) cpv[["FineRootShare"]] * (if (a < 0) r0 * rm else root(a)), Coarse = function(a) (1 - cpv[["FineRootShare"]]) * (if (a < 0) r0 * rm else root(a)),
       mature = c(Foliage = cpv[["AgMax"]] * scale * cpv[["FoliageMature"]], Wood = cpv[["AgMax"]] * scale * (1 - cpv[["FoliageMature"]]),
                  Fine = cpv[["FineRootShare"]] * rm, Coarse = (1 - cpv[["FineRootShare"]]) * rm)) }
POOL_OF <- c(Foliage = FOL, Wood = WOOD, Fine = FR, Coarse = CR)
chap_mature <- function(m, p, scale) { L <- chap_live(scale); f <- vapply(names(POOL_OF), function(i) loss_of(p, m, POOL_OF[[i]]), 1)
  G <- f * L$mature; list(npp = sum(G), shares = G / sum(G)) }
chap_rates <- function(p) {   # the class's rates at the CONUS mean NPP (scale 1), with the snag share and litter and AG Slow solved
  r <- params_of(CHAP); m <- lit_rates(CHAP, "Dry", shares = c(Foliage = 0.25, Wood = 0.25, Fine = 0.25, Coarse = 0.25))
  fw <- frac(as.numeric(r$kWood)); L <- chap_live(1)
  setsnag <- function(s) { m[FlowGroupId == TY("Biomass Turnover: Other Wood -> Snag Branches"), Value := fw * s]; m[FlowGroupId == TY("Biomass Turnover: Other Wood -> AG Fast"), Value := fw * (1 - s)] }
  grow <- function() { mt <- chap_mature(m, p, 1); for (k in names(mt$shares)) m[FlowGroupId == NG[[k]], Value := mt$shares[[k]]]; mt$npp }
  gap <- function(s) { setsnag(s); npp <- grow(); nf_steady(nf_flows(p, m, memb, ord), npp)$stock[[SB]] - cpv[["SnagToLive"]] * sum(L$mature[c("Foliage", "Wood")]) }
  if (sign(gap(1e-6)) == sign(gap(1))) stop(sprintf("chaparral: no share of wood turnover gives standing dead %.2f x aboveground live (%.2f at all-standing)", cpv[["SnagToLive"]], gap(1)))
  s <- uniroot(gap, c(1e-6, 1), tol = 1e-12)$root; setsnag(s); npp <- grow()
  m <- fit_litter_slow(p, m, npp, r)
  list(mult = m, snag_share = s, npp = npp) }
# Chaparral's high-severity fire as Carbon Assumptions: Disturbance Flows rows for the class (stage 3 builds every high-severity fire
# event from that sheet, or from the method's preset, defaults/carbon-assumptions/<method>/disturbance-flows.csv; a class's row for a
# from -> to pair hides the all-classes rows of that pair at every age, so every pair the presets' all-classes rows use gets a chaparral
# row, 0 where chaparral moves nothing). To = Atmosphere is the carbon burned (stage 3 splits it 90% CO2, 9% CO, 1% CH4).
fire_rows <- function() {
  gen <- rbindlist(lapply(c("cbm-defaults", "fia-measured"), function(m) rd("carbon-assumptions", m, "disturbance-flows.csv")))[Disturbance == "High-severity fire" & is.na(StratumId) & is.na(StateClassId)]
  burn <- c(setNames(rep(cpv[["FireDead"]], 4), c(AGVF, AGF, AGM, SB)), setNames(cpv[["FireFoliage"]], FOL), setNames(cpv[["FireWood"]], WOOD), setNames(cpv[["FireAgSlow"]], AGS), setNames(cpv[["FireDead"]], SS))
  keep <- c(setNames(1 - cpv[["FireFoliage"]], paste(FOL, AGVF)), setNames(1 - cpv[["FireWood"]], paste(WOOD, SB)),
            setNames(1 - cpv[["RootSurvival"]], paste(FR, BGVF)), setNames(1 - cpv[["RootSurvival"]], paste(CR, BGF)))
  pairs <- unique(rbind(unique(gen[, .(FromStockTypeId, ToStockTypeId)]),
                        data.table(FromStockTypeId = c(FOL, WOOD, FR, CR, names(burn)), ToStockTypeId = c(AGVF, SB, BGVF, BGF, rep("Atmosphere", length(burn))))))
  pairs[, Share := mapply(function(f, t) if (t == "Atmosphere") (if (f %in% names(burn)) burn[[f]] else 0) else { k <- paste(f, t); if (k %in% names(keep)) keep[[k]] else 0 }, FromStockTypeId, ToStockTypeId)]
  rows <- pairs[, .(StratumId = NA_character_, StateClassId = CHAP, Disturbance = "High-severity fire", AgeMin = NA_character_, FromStockTypeId, ToStockTypeId, Share = as.character(signif(Share, 6)))]
  list(rows = rows, fire = pairs[Share > 0, .(From = FromStockTypeId, To = ToStockTypeId, Share)]) }
FIRE <- fire_rows()
chap_age <- function(e, scale, m, deep) {
  p <- path_of(e, CHAP); L <- chap_live(scale); f <- vapply(names(POOL_OF), function(i) loss_of(p, m, POOL_OF[[i]]), 1)
  G <- t(vapply(0:(AGE_MAX - 1), function(a) vapply(names(POOL_OF), function(i) L[[i]](a) - L[[i]](a - 1) * (1 - f[[i]]), 1), f))
  mt <- chap_mature(m, p, scale)
  gr <- data.table(Age = 0:AGE_MAX, Growth = c(rowSums(G), mt$npp), Foliage = c(G[, "Foliage"] / rowSums(G), mt$shares[["Foliage"]]),
                   Wood = c(G[, "Wood"] / rowSums(G), mt$shares[["Wood"]]), Fine = c(G[, "Fine"] / rowSums(G), mt$shares[["Fine"]]), Coarse = c(G[, "Coarse"] / rowSums(G), mt$shares[["Coarse"]]))
  if (any(as.matrix(gr[, -1]) < 0)) stop("chaparral: negative growth at some age in ", e)
  rates_at <- function(a) { r <- gr[Age == min(a, AGE_MAX)]; x <- copy(m); for (k in names(POOL_OF)) x[FlowGroupId == NG[[k]], Value := r[[k]]]; x }
  growth_at <- function(a) gr[Age == min(a, AGE_MAX), Growth]
  S0 <- nf_steady(nf_flows(p, rates_at(AGE_MAX), memb, ord), mt$npp)$stock; S0[["Deep Soil"]] <- deep
  list(growth = gr, pools = nf_after_fire(p, memb, ord, rates_at, growth_at, S0, FIRE$fire, AGE_MAX), npp = mt$npp) }

# ---- the sage family by age (defaults/stockflow/shrub-age.csv; to-do 39 step 8, 2026-11-08) ------------------------------------
# Big sagebrush is killed by fire and comes back from seed over decades; the grasses and forbs between the shrubs regrow in a year or two
# and take the space the shrubs leave (dev/nonforest/08-shrub-fire-recovery.R: RAP NPP in MTBS perimeters against unburned cells of the
# same class and window, 1988-2022 fires). So by years since a high-severity fire a, for each class in shrub-age.csv:
#   Net Growth(a)  = the class's mature Net Growth x G(a): Growth0 in the fire year, Growth1 the year after, 1 from then on (RAP: total
#                    NPP 0.8-0.9 of the unburned neighbours in the first two years, about 1 or more after)
#   woody shares   wood and coarse roots (the shrubs' own pools) = the mature shares x W(a), W(a) = (1 - exp(-WoodyK x (a + 1)))^WoodyP, with no lag
#   other shares   foliage and fine roots take the rest, in the mature foliage : fine root ratio (the herbaceous layer filling in)
# from AgeMax on the mature values. Turnover and decay stay the class's. Starting pools by age: the mature steady state after the
# class's high-severity fire (defaults/stockflow/nonforest-fire.csv, which tools/make_nonforest_fire.R writes as the fire rows), grown on
# in ST-Sim's flow order (nf_after_fire), as chaparral's.
sa <- rd("stockflow", "shrub-age.csv"); for (k in c("AgeMax", "WoodyK", "WoodyP", "Growth0", "Growth1")) set(sa, j = k, value = as.numeric(sa[[k]]))
# ages written: each year to 39, then 5-year bins (each holds its first age's values) to AgeMax, which holds the mature values
age_starts <- function(amax) sort(unique(c(0:min(39, amax), if (amax >= 40) seq(40, amax, by = 5), amax)))
SAGE_AGE <- sa$StateClassId
nff <- rd("stockflow", "nonforest-fire.csv")
fire_of <- function(cls) { r <- nff[StateClassId == cls & Severity == "High"]; if (!nrow(r)) stop("nonforest-fire.csv: no high-severity row for ", cls)
  v <- function(k) as.numeric(r[[k]])
  data.table(From = c(FOL, WOOD, AGVF, AGF, AGM, AGS, SB, SS, FOL, WOOD, FR, CR), To = c(rep("Atmosphere", 8), AGVF, SB, BGVF, BGF),
             Share = c(v("Foliage"), v("Wood"), v("Litter"), v("Litter"), v("AgMedium"), v("AgSlow"), v("Snag"), v("Snag"), v("FoliageKilled"), v("WoodKilled"), v("RootKilled"), v("RootKilled")))[Share > 0] }
sage_age <- function(e, cls, m, npp, deep) {
  a_ <- sa[StateClassId == cls]; amax <- as.integer(a_$AgeMax); p <- path_of(e, cls)
  sh <- vapply(names(POOL_OF), function(k) m[FlowGroupId == NG[[k]], Value], 1)
  W <- function(a) (1 - exp(-a_$WoodyK * (a + 1)))^a_$WoodyP
  G <- function(a) if (a == 0) a_$Growth0 else if (a == 1) a_$Growth1 else 1
  A <- age_starts(amax); bin <- function(a) A[findInterval(min(a, amax), A)]
  gr <- rbindlist(lapply(A, function(a) { w <- if (a >= amax) 1 else W(a); x <- sh; x[c("Wood", "Coarse")] <- sh[c("Wood", "Coarse")] * w
    rest <- 1 - sum(x[c("Wood", "Coarse")]); x[c("Foliage", "Fine")] <- rest * sh[c("Foliage", "Fine")] / sum(sh[c("Foliage", "Fine")])
    data.table(Age = a, Growth = npp * (if (a >= amax) 1 else G(a)), Foliage = x[["Foliage"]], Wood = x[["Wood"]], Fine = x[["Fine"]], Coarse = x[["Coarse"]]) }))
  rates_at <- function(a) { r <- gr[Age == bin(a)]; x <- copy(m); for (k in names(POOL_OF)) x[FlowGroupId == NG[[k]], Value := r[[k]]]; x }
  growth_at <- function(a) gr[Age == bin(a), Growth]
  S0 <- nf_steady(nf_flows(p, m, memb, ord), npp)$stock; S0[["Deep Soil"]] <- deep
  gr[, AgeTo := c(A[-1] - 1L, NA)]
  pl <- nf_after_fire(p, memb, ord, rates_at, growth_at, S0, fire_of(cls), amax)
  # AgeMax and older is the mature stand (a cell unburned since 1900, stage 5): the steady state itself, not the regrowth at AgeMax
  # (96-98% of it for the sage classes, the slowest pools still filling)
  pl[Age == amax & pool %in% names(S0), Value := S0[pool]]
  list(growth = gr, pools = pl) }

# ---- class rates, then each ecodivision x class ------------------------------------------------------------------------------
refs <- list(); chap_ref <- NULL
own_rates <- lit[is.na(RatesOf), StateClassId]
for (cls in intersect(GS, own_rates)) for (mo in unique(tg$Moisture)) {
  p <- path_of(ECO[1], cls)
  if (cls == CHAP) { if (is.null(chap_ref)) chap_ref <- chap_rates(p); refs[[paste(cls, mo)]] <- chap_ref$mult; next }
  refs[[paste(cls, mo)]] <- fit_litter_slow(p, fit_stocks(cls, mo, p, refnpp[[cls]]), refnpp[[cls]], params_of(cls)) }
# a class with RatesOf takes that class's rates whole, its solved litter and AG Slow rates included (user 2026-11-06: Native Sage Steppe
# uses Sage's turnover, so its biomass and litter follow its NPP; its AgLitter row is then not used); only its soil decay is its own
src_of <- function(cls) { r <- lit[StateClassId == cls, RatesOf]; if (is.na(r)) cls else src_of(r) }
for (cls in setdiff(GS, own_rates)) for (mo in unique(tg$Moisture)) refs[[paste(cls, mo)]] <- refs[[paste(src_of(cls), mo)]]
fits <- list(); newm <- list(); pools <- list(); chap_g <- list(); chap_p <- list(); sage_g <- list(); sage_p <- list()
for (i in seq_len(nrow(tg))) {
  e <- tg$StratumId[i]; cls <- tg$StateClassId[i]; p <- path_of(e, cls); m0 <- refs[[paste(cls, tg$Moisture[i])]]
  scale <- tg$NPP[i] / refnpp[[cls]]; npp <- if (cls == CHAP) chap_ref$npp * scale else tg$NPP[i]
  m1 <- nf_fit_pool(p, m0, memb, ord, npp, BGS, tg$Soil0to999[i])$mult; m1[, Value := signif(Value, 8)]
  ss <- nf_steady(nf_flows(p, m1, memb, ord), npp)
  newm[[i]] <- copy(m1)[, `:=`(StratumId = e, StateClassId = cls)]
  if (cls == CHAP) { ca <- chap_age(e, scale, m1, tg$Deep[i]); chap_g[[e]] <- ca$growth[, StratumId := e]; chap_p[[e]] <- ca$pools[, StratumID := e] }
  else if (cls %in% SAGE_AGE) { sg <- sage_age(e, cls, m1, npp, tg$Deep[i]); sage_g[[i]] <- sg$growth[, `:=`(StratumId = e, StateClassId = cls)]
    sage_p[[i]] <- sg$pools[, `:=`(StratumID = e, StateClassID = cls)] }
  else pools[[i]] <- data.table(StratumID = e, StateClassID = cls, pool = c(names(ss$stock), "Deep Soil"), Value = c(ss$stock, tg$Deep[i]))
  st0 <- ss$stock; lv <- st0[grep("^Biomass", names(st0))]
  fits[[i]] <- data.table(StratumId = e, StateClassId = cls, Moisture = tg$Moisture[i], RapNPP = round(tg$NPP[i], 4), ModelNPP = round(npp, 4),
                          Live = round(sum(lv), 3), Aboveground = round(sum(lv[intersect(c(FOL, WOOD), names(lv))]), 3), Roots = round(sum(lv[intersect(c(FR, CR), names(lv))]), 3),
                          AgLitter = round(sum(st0[intersect(c(AGVF, AGF), names(st0))]), 3), StandingDead = round(sum(st0[intersect(c(SB, SS), names(st0))]), 3),
                          AgSlow = round(st0[[AGS]], 3), Soil = round(st0[[BGS]], 2), DeepSoil = round(tg$Deep[i], 2),
                          AgVeryFastDecay = signif(loss_of(p, m1, AGVF), 4), AgSlowEmission = signif(m1[FlowGroupId == TY("Emission: AG Slow -> Atmosphere"), Value], 4),
                          SoilEmission = signif(loss_of(p, m1, BGS), 4)) }
fits <- rbindlist(fits); newm <- rbindlist(newm); pools <- rbindlist(pools); chap_g <- rbindlist(chap_g); chap_p <- rbindlist(chap_p)
sage_g <- rbindlist(sage_g); sage_p <- rbindlist(sage_p)

# ---- write -------------------------------------------------------------------------------------------------------------------
fm2 <- copy(lm)[, AgeMin := as.character(AgeMin)][, AgeMax := as.character(AgeMax)]
fm2[newm[, .(StratumId, StateClassId, FlowGroupId, v = as.character(Value))], on = .(StratumId, StateClassId, FlowGroupId), Value := i.v]
cg <- rbindlist(lapply(names(NG), function(k) chap_g[, .(StratumId, Age, FlowGroupId = NG[[k]], Value = if (k == "Merch") 0 else get(k))]))
cg[, `:=`(StateClassId = CHAP, AgeMin = as.character(Age), AgeMax = as.character(ifelse(Age == AGE_MAX, NA, Age)), Value = as.character(signif(Value, 8)))][, Age := NULL]
amax_of <- setNames(as.integer(sa$AgeMax), sa$StateClassId)
sg <- rbindlist(lapply(names(NG), function(k) sage_g[, .(StratumId, StateClassId, Age, AgeTo, FlowGroupId = NG[[k]], Value = if (k == "Merch") 0 else get(k))]))
sg[, `:=`(AgeMin = as.character(Age), AgeMax = as.character(AgeTo), Value = as.character(signif(Value, 8)))][, c("Age", "AgeTo") := NULL]
fm2 <- rbind(fm2[!(StateClassId %in% c(CHAP, SAGE_AGE) & FlowGroupId %in% GROWTH_GROUPS)], cg, sg, fill = TRUE)
fm2 <- fm2[StateClassId %in% GS]   # a class retired from the package table (Post Fire Shrub, 2026) stays out: the legacy copy still lists it
setorder(fm2, StratumId, StateClassId, FlowGroupId, na.last = FALSE)
wr(fm2, "stockflow", "nonforest-multipliers-grassland-shrubland.csv")
ng[fits, on = .(StratumId, StateClassId), Value := as.character(i.ModelNPP)]
tmpl <- ng[StateClassId == CHAP][1]
chg <- chap_g[, .(StratumId, AgeMin = as.character(Age), AgeMax = as.character(ifelse(Age == AGE_MAX, NA, Age)), Value = as.character(round(Growth, 5)))]
chg <- cbind(tmpl[rep(1, nrow(chg)), setdiff(names(ng), c("StratumId", "AgeMin", "AgeMax", "Value")), with = FALSE], chg)[, StateClassId := CHAP]
sgg <- sage_g[, .(StratumId, StateClassId, AgeMin = as.character(Age), AgeMax = as.character(AgeTo), Value = as.character(round(Growth, 5)))]
sgg <- cbind(tmpl[rep(1, nrow(sgg)), setdiff(names(ng), c("StratumId", "StateClassId", "AgeMin", "AgeMax", "Value")), with = FALSE], sgg)
ng <- rbind(ng[!StateClassId %in% c(CHAP, SAGE_AGE)], chg, sgg, fill = TRUE)[, names(ng), with = FALSE]
wr(ng, "stockflow", "nonforest-net-growth.csv")
attr_of <- setNames(st$Attribute, st$StockTypeId)
pools[, StateAttributeTypeID := attr_of[pool]]
if (anyNA(pools$StateAttributeTypeID)) stop("a pool has no attribute in stock-types.csv")
out <- pools[, .(StratumID, StateClassID, StateAttributeTypeID, AgeMin = NA_character_, AgeMax = NA_character_, Value = as.character(round(Value, 4)))]
wr(out[order(StratumID, StateClassID, StateAttributeTypeID)], "initialstocks", "grassland-shrubland.csv")
chap_p <- chap_p[pool %in% names(attr_of)][, `:=`(StateClassID = CHAP, StateAttributeTypeID = attr_of[pool])]
wr(chap_p[, .(StratumID, StateClassID, StateAttributeTypeID, AgeMin = as.character(Age), AgeMax = as.character(ifelse(Age == AGE_MAX, NA, Age)), Value = as.character(round(pmax(Value, 0), 4)))][
  order(StratumID, StateAttributeTypeID, as.integer(AgeMin))], "initialstocks", "chaparral.csv")
sage_p <- sage_p[pool %in% names(attr_of)][, StateAttributeTypeID := attr_of[pool]]
# pools at the ages the growth rows start (each year to 39, then 5-year bins): stage 8 gives a cell the pools of its bin
sage_p <- merge(sage_p, unique(sage_g[, .(StratumID = StratumId, StateClassID = StateClassId, Age, AgeTo)]), by = c("StratumID", "StateClassID", "Age"))
wr(sage_p[, .(StratumID, StateClassID, StateAttributeTypeID, AgeMin = as.character(Age), AgeMax = as.character(AgeTo), Value = as.character(round(pmax(Value, 0), 4)))][
  order(StratumID, StateClassID, StateAttributeTypeID, as.integer(AgeMin))], "initialstocks", "shrub-age.csv")
wr(sage_g[, .(StratumId, StateClassId, Age, Growth = round(Growth, 5), FoliageShare = round(Foliage, 5), WoodShare = round(Wood, 5), FineRootShare = round(Fine, 5), CoarseRootShare = round(Coarse, 5))],
   "stockflow", "shrub-growth-by-age.csv")
# chaparral's fire rows (and every other grass, shrub and emergent wetland class's) are written by tools/make_nonforest_fire.R from
# defaults/stockflow/nonforest-fire.csv and chaparral-age.csv; FIRE above is the same high-severity fire, for the starting pools
wr(tg[, .(StratumId, StateClassId, Source, Moisture, Windows, Cells, TreedCellsLeftOut = Treed, EcodivisionTreedShare = TreedShare, NPP = round(NPP, 4), NppTree = round(NppTree, 4),
          Soil0to30 = round(Soil0to30, 2), Soil0to999 = round(Soil0to999, 2), DeepSoil = round(Deep, 2))], "stockflow", "grass-shrub-targets.csv")
wr(fits, "stockflow", "grass-shrub-fit.csv")
wr(chap_g[, .(StratumId, Age, Growth = round(Growth, 5), FoliageShare = round(Foliage, 5), WoodShare = round(Wood, 5), FineRootShare = round(Fine, 5), CoarseRootShare = round(Coarse, 5))],
   "stockflow", "chaparral-growth-by-age.csv")
for (m in c("cbm-defaults", "fia-measured")) for (f in c("nonforest-rates", "nonforest-growth")) {
  x <- rd("carbon-assumptions", m, paste0(f, ".csv")); wr(x[!StateClassId %in% GS], "carbon-assumptions", m, paste0(f, ".csv")) }
cat(sprintf("chaparral: standing share of wood turnover %.3f; mature NPP at the CONUS mean %.2f Mg C/ha/yr (RAP %.2f)\n", chap_ref$snag_share, chap_ref$npp, refnpp[[CHAP]]))
print(fits[, .(n = .N, RapNPP = round(median(RapNPP), 2), ModelNPP = round(median(ModelNPP), 2), Live = round(median(Live), 2), AG = round(median(Aboveground), 2), Roots = round(median(Roots), 2),
               Litter = round(median(AgLitter), 2), Dead = round(median(StandingDead), 2), AgS = round(median(AgSlow), 2), LitterK = round(median(AgVeryFastDecay), 3)), by = .(StateClassId, Moisture)])
list(tables = TAB, targets = tg, fits = fits, conus = conus) }

# ---- the package tables: the inputs as they are -----------------------------------------------------------------------------------
# --out=<folder> writes under that folder in place of defaults/ (a check that leaves the package alone; reads stay from defaults/)
OUT <- arg("out", "defaults"); put <- function(x, k) { f <- file.path(OUT, k); dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE); fwrite(x, f, na = "", quote = "auto") }
NDRAW <- suppressWarnings(as.integer(arg("draws", "0")))
if (is.na(arg("draws-only"))) { CEN <- make_tables(S0, LIT0, CPV0); for (k in names(CEN$tables)) put(CEN$tables[[k]], k) } else CEN <- make_tables(S0, LIT0, CPV0, quiet = TRUE)

# ---- draws (--draws=N): the tables of N draws of the inputs, for rate draws in a run (uncertainty work package 5) -------------------
# Draw k (seed GS_SEED + k, so a draw is the same whatever N is) changes two kinds of input and solves everything again, so its
# starting pools are the steady state of its own rates and a run of it does not drift:
#   measured  the targets: the sample's windows are drawn again with replacement inside each ecodivision (a window keeps all its
#             classes, so NPP and soil stay together); the CONUS class means come from the same resample. This is the sampling
#             error of the windows only, not any bias of RAP or gNATSGO.
#   assumed   the literature values: each numeric rate, share and stock target of a class's row in grass-shrub-literature.csv, and
#             the chaparral growth parameters, times a factor drawn from a triangle about 1 whose 5th and 95th percentiles are
#             1 -/+ GS_SPREAD (no published range; the size is a package default). Growth shares are scaled back to sum to 1. One
#             factor per class and parameter, the same in every ecodivision. The fire shares and AgeMax are not drawn (transfer
#             fractions are a later piece), nor the constants taken from CBM-CFS3 in lit_rates.
# A draw whose rates cannot hold its targets (a solve fails) is drawn again (one_draw below); only one that fails GS_TRIES times is
# left out of the tables, and reported.
# Writes defaults/stockflow/draws/ and defaults/initialstocks/draws/: the same tables with a Draw column, grass and shrub rows only
# (as .rds), and grass-shrub-drawn-values.csv (every drawn value beside the central one, Kind measured or assumed).
GS_SEED <- 5500L; GS_SPREAD <- 0.20
if (!is.na(NDRAW) && NDRAW > 0) {
  h <- GS_SPREAD / (1 - sqrt(0.1)); rtri1 <- function(n) { u <- runif(n); ifelse(u < 0.5, 1 - h + h * sqrt(2 * u), 1 + h - h * sqrt(2 * (1 - u))) }
  LITNUM <- c("ShareFoliage", "ShareWood", "ShareFineRoot", "ShareCoarseRoot", "kFoliage", "kWood", "kFineRootDry", "kFineRootMoist", "kCoarseRoot", "SnagShareOfWood",
              "kAgFast", "kAgMedium", "kSnagBranch", "kBgVeryFast", "kBgFast", "AgLitter", "AgSlow", "AgLiveTarget", "RootLiveTarget")
  CPDRAWN <- c("AgMax", "AgRate", "FoliageMature", "FoliageYoung", "FoliageDecline", "RootShoot", "FineRootShare", "RootSurvival", "SnagToLive")
  own_of <- CEN$targets[, setNames(startsWith(Source, "ecodivision"), paste(StratumId, StateClassId))]
  # Thin samples (user 2026-12-06: limit them). The targets are cell-weighted means, so a few large windows can carry an ecodivision:
  # its effective number of windows is (sum w)^2 / sum w^2, w = a window's cells of the class. Under GS_MIN_EFF, for NPP or for soil,
  # resampling swings the target widely (to 2.7 times the central value in a first test), so such an ecodivision keeps its central
  # value and takes only the relative change of its class's CONUS mean in the draw. The package tables are not changed by this.
  GS_MIN_EFF <- 10
  eff <- S0[, .(e = min(sum(nppCells, na.rm = TRUE)^2 / sum(nppCells^2, na.rm = TRUE), sum(soilCells, na.rm = TRUE)^2 / sum(soilCells^2, na.rm = TRUE))), by = .(StratumId, StateClassId)]
  LIM <- list(thin = setNames(!is.finite(eff$e) | eff$e < GS_MIN_EFF, paste(eff$StratumId, eff$StateClassId)), cen = CEN$targets[, .(StratumId, StateClassId, NPP, Soil0to30, Soil0to999)], conus = CEN$conus)
  cat(sprintf("thin samples (effective windows under %g): %d of the %d ecodivision x class targets that use their own sample follow their class's CONUS mean in the draws\n", GS_MIN_EFF,
              sum(LIM$thin[names(own_of)[own_of]] %in% TRUE), sum(own_of)))
  draw_inputs <- function(k) { set.seed(GS_SEED + k); rec <- list()
    s <- S0[, { w <- unique(window); pick <- w[sample.int(length(w), length(w), replace = TRUE)]
                rbindlist(lapply(seq_along(pick), function(i) .SD[window == pick[i]][, window := i])) }, by = StratumId]
    lit <- copy(LIT0)
    for (i in seq_len(nrow(lit))) for (cn in LITNUM) { v <- suppressWarnings(as.numeric(lit[[cn]][i])); if (is.na(v) || v == 0) next
      f <- rtri1(1); nv <- v * f; if (cn %in% c("SnagShareOfWood")) nv <- min(nv, 0.999)
      set(lit, i, cn, as.character(signif(nv, 6))); rec[[length(rec) + 1]] <- data.table(StratumId = NA_character_, StateClassId = lit$StateClassId[i], Parameter = cn, Central = v, Value = signif(nv, 6), Kind = "assumed") }
    sc <- c("ShareFoliage", "ShareWood", "ShareFineRoot", "ShareCoarseRoot")   # growth shares sum to 1 again
    for (i in seq_len(nrow(lit))) { v <- suppressWarnings(as.numeric(unlist(lit[i, ..sc]))); if (all(is.na(v))) next; v[is.na(v)] <- 0; v <- v / sum(v); for (j in seq_along(sc)) set(lit, i, sc[j], as.character(signif(v[j], 6))) }
    cpv <- CPV0; for (cn in CPDRAWN) { f <- rtri1(1); nv <- cpv[[cn]] * f; if (cn %in% c("FineRootShare", "RootSurvival", "FoliageMature")) nv <- min(nv, 0.99)
      rec[[length(rec) + 1]] <- data.table(StratumId = NA_character_, StateClassId = "Shrubland: Chaparral", Parameter = cn, Central = cpv[[cn]], Value = signif(nv, 6), Kind = "assumed"); cpv[[cn]] <- nv }
    list(s = s, lit = lit, cpv = cpv, rec = rbindlist(rec)) }
  KEEP <- c("stockflow/nonforest-multipliers-grassland-shrubland.csv", "stockflow/nonforest-net-growth.csv", "initialstocks/grassland-shrubland.csv", "initialstocks/chaparral.csv", "initialstocks/shrub-age.csv")
  acc <- setNames(vector("list", length(KEEP)), KEEP); recs <- list(); skipped <- character()
  # one draw takes as long as the package tables do (about ten minutes), so the draws run side by side
  # a set of drawn values that cannot be solved (a litter target no decay rate can hold, say) is not a possible class: draw k is then
  # drawn again from seed GS_SEED + k + 1000 x the attempt, up to GS_TRIES times, and the record keeps the attempt that was used
  GS_TRIES <- 10L
  one_draw <- function(k) { why <- character()
    for (a in 0:(GS_TRIES - 1L)) { di <- draw_inputs(k + 1000L * a); r <- tryCatch(make_tables(di$s, di$lit, di$cpv, own_of = own_of, lim = LIM, quiet = TRUE), error = function(e) conditionMessage(e))
      if (!is.character(r)) return(list(tables = r$tables[KEEP], targets = r$targets, rec = di$rec, why = why)); why <- c(why, r) }
    paste(why, collapse = " | ") }
  cl <- parallel::makeCluster(min(NDRAW, max(1L, parallel::detectCores() - 4L)))
  parallel::clusterExport(cl, ls(globalenv()), envir = globalenv()); invisible(parallel::clusterEvalQ(cl, suppressPackageStartupMessages(library(data.table))))
  res <- tryCatch(parallel::parLapply(cl, seq_len(NDRAW), one_draw), finally = parallel::stopCluster(cl))
  for (k in seq_len(NDRAW)) { r <- res[[k]]; di <- list(rec = if (is.list(r)) r$rec else NULL)
    if (is.character(r)) { skipped <- c(skipped, sprintf("draw %d: %s", k, r)); cat(sprintf("draw %d skipped: %s\n", k, r)); next }
    for (t in KEEP) { x <- copy(r$tables[[t]]); if (t == "stockflow/nonforest-net-growth.csv") x <- x[StateClassId %in% GS]; acc[[t]][[k]] <- cbind(Draw = k, x) }
    tgc <- merge(r$targets[, .(StratumId, StateClassId, NPP, Soil0to999)], CEN$targets[, .(StratumId, StateClassId, cNPP = NPP, cSoil = Soil0to999)], by = c("StratumId", "StateClassId"))
    recs[[k]] <- cbind(Draw = k, rbind(di$rec, tgc[, .(StratumId, StateClassId, Parameter = "NPP", Central = cNPP, Value = round(NPP, 4), Kind = "measured")],
                                       tgc[, .(StratumId, StateClassId, Parameter = "Soil0to999", Central = cSoil, Value = round(Soil0to999, 2), Kind = "measured")]))
    recs[[k]][, Attempt := length(r$why) + 1L]
    cat(sprintf("draw %d done%s\n", k, if (length(r$why)) sprintf(" on attempt %d (before: %s)", length(r$why) + 1L, paste(r$why, collapse = " | ")) else "")) }
  # The draw tables are N times the package tables (165 MB as text for 12 draws), so they are kept as .rds (xz: about 1 MB for 12):
  # the text a .csv would hold, column by column, so a stage reads them as it reads the package tables (src/nonforest-draws.R).
  put_rds <- function(x, k) { tf <- tempfile(fileext = ".csv"); on.exit(unlink(tf)); fwrite(x, tf, na = "", quote = "auto")
    y <- fread(tf, colClasses = "character", na.strings = "", encoding = "UTF-8"); y[, Draw := as.integer(Draw)]
    f <- file.path(OUT, sub("\\.csv$", ".rds", k)); dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE); saveRDS(as.data.frame(y), f, compress = "xz") }
  for (t in KEEP) put_rds(rbindlist(acc[[t]]), sub("/", "/draws/", t))
  put(rbindlist(recs), "stockflow/draws/grass-shrub-drawn-values.csv")
  cat(sprintf("%d of %d draws written under %s (spread of assumed values +/-%.0f%% as a 90%% interval)%s\n", NDRAW - length(skipped), NDRAW, OUT, 100 * GS_SPREAD,
              if (length(skipped)) paste0("; skipped: ", paste(skipped, collapse = " | ")) else "")) }
