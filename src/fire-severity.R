# =============================================================================
# fire-severity.R - severity patches within projected fires, and no high severity soon after high severity (to-do 2; prototype and
# tests in Pyrome 27: dev/fire-severity-patches/README.md; user decisions 2026-11-30)
# =============================================================================
# Projected fire picks each burned cell's severity from the drawn year's mix, so high, medium and low are speckled across an event and
# every cover type gets the same mix. In ST-Sim a cell's burn probability is the sum over the severity types of probability x proportion
# x multipliers, so any weight on a severity type also moves fire; weights w_k with sum_k sbar_k w_k = 1 (sbar: the long-run mix) leave
# burned area unchanged. Two options (the Fire page), both without calibration runs (user decision 2026-11-30: an earlier version tuned
# the mix with years-since-fire severity weights and a general reburn rule, which needed settings fitted to test runs in each pyrome):
#   * severity patches: an ordered logit (Low < Medium < High) fitted to the fire record gives a terrain predictor and state class and
#     age effects; z = terrain + SEVP$veg x (class + age at the setup's start) + a random field (broad and fine scales and noise). Within
#     each vegetation type z is split at that type's record mix by quantiles weighted by the fire pattern map, with a soft edge (the
#     split points solved so the soft edge keeps the mix); w_k = P_k / sbar_k. Each type so burns at its own record mix wherever fire
#     spreads, and the overall mix follows what burns. A pool of SEVP$pool surfaces is drawn from per iteration and year. Vegetation is
#     frozen at the setup's start.
#   * no high severity within `gap` years (default SEVP$high_gap) of a high-severity fire: the high member's types as their own
#     time-since-transition group, its initial map from the record, and a multiplier of 0 on the high member at 0 to `gap` years. In
#     the record (Pyrome 27, 1996-2023) no high severity burned within 5 years of high severity (0 of 68 cells), and 6-10 years after it
#     at about two-thirds of the usual rate. A cell in the window can still burn medium or low, so its chance of burning falls too.
# Pyrome 27, 2024-2033, one split for the whole landscape (results 103, 108): high cells' same-severity neighbours 0.52 / 0.61 (record
# 0.61, 0.16 before); no high severity within 5 years of high; burned area 2% below the original run; mix 15 / 27 / 58% under method 2
# but 20 / 30 / 50% under method 1 (record 16 / 23 / 61%), which the split by type addresses.
# =============================================================================

SEVP <- list(veg = 0.7, soft = 0.2, broad = 9600, fine = 1800, wts = c(0.5, 1, 0.3), pool = 20L, high_gap = 5L, min_group = 200L, min_cells = 1000L, min_type = 300L, min_sev = 100L,
             agebreaks = c(-1, 10, 30, 60, 100, 1e4), never = 99L)
SEV_HIGH_TYPE <- "Fire: No High Severity After High Severity"
SEV_TYPES <- c(SEV_HIGH_TYPE, "Fire: Severity by Time Since Fire", "Fire: Reburn")   # (the last two: an earlier version's rows, removed on a rerun)
SEV_AGE_LEV <- c("0-10", "11-30", "31-60", "61-100", "101+"); SEV_TSF_LEV <- c("none", "0-10", "11-20", "21-39")

# the Fire page's switches (FireOptions.SeverityPatches, HighSeverityRule; blank = off)
sev_on <- function(fo, col) { if (!nrow(fo) || !col %in% names(fo)) return(FALSE); v <- fo[[col]][1]
  !is.null(v) && !is.na(v) && (isTRUE(as.logical(v)) || identical(as.integer(v), -1L) || identical(as.integer(v), 1L)) }

# which member group is which severity ("Fire: High Severity [Type]" -> "H"); NA for anything else
sev_key <- function(members) { k <- ifelse(grepl("High", members), "H", ifelse(grepl("Medium|Moderate", members), "M", ifelse(grepl("Low", members), "L", NA_character_)))
  stats::setNames(k, members) }

sev_age_cls <- function(a) as.character(cut(a, SEVP$agebreaks, labels = SEV_AGE_LEV))
sev_tsf_cls <- function(t) as.character(cut(pmin(t, 40), c(-1, 10, 20, 39, 40), labels = c("0-10", "11-20", "21-39", "none")))

# terrain on the model grid P from a DEM: elevation (mean), slope and aspect (from about 90 m, averaged), topographic position (the
# elevation minus its mean within 1 and 3 km). Returns a matrix of ncell(P) rows
sev_terrain <- function(dem, P) {
  pad <- 6000; big <- terra::extend(terra::rast(P), ceiling(pad / terra::res(P)[1]))
  box <- terra::project(terra::as.polygons(terra::ext(big), crs = terra::crs(P)), terra::crs(dem))
  d <- terra::crop(dem, box, snap = "out"); f <- max(1L, round(terra::res(P)[1] / 90))
  t90 <- terra::disagg(big, f); d90 <- terra::project(d, t90, method = "bilinear")
  sl <- terra::terrain(d90, "slope", unit = "degrees"); as <- terra::terrain(d90, "aspect", unit = "radians")
  agg <- function(x) terra::aggregate(x, f, "mean", na.rm = TRUE)
  el <- agg(d90); cw <- function(rad) { w <- terra::focalMat(el, rad, "circle"); w[w > 0] <- 1; w }
  Tb <- c(el, agg(sl), agg(cos(as)), agg(sin(as)), el - terra::focal(el, cw(1000), "mean", na.rm = TRUE), el - terra::focal(el, cw(3000), "mean", na.rm = TRUE))
  names(Tb) <- c("Elevation", "Slope", "Northness", "Eastness", "TPI1km", "TPI3km")
  terra::values(terra::crop(Tb, terra::rast(P)), mat = TRUE)
}

# the fire record: every burned cell of every year with its severity, state class and age the year before, and years since its last
# fire in the record (40 = none). sev(y): a list of the severity members' burned fractions (names H, M, L); cls_at(y), age_at(y): the
# class name and age of every cell in year y (vectors). Returns the rows and each cell's last fire year and last high-severity fire year at the end
sev_record <- function(yrs, sev, cls_at, age_at, ncell) {
  last <- rep(NA_integer_, ncell); lastH <- last; rows <- list()
  for (y in sort(yrs)) { v <- sev(y); tot <- v$H + v$M + v$L; i <- which(tot >= 0.5)
    if (length(i)) { k <- max.col(cbind(v$H[i], v$M[i], v$L[i]), ties.method = "first")
      rows[[length(rows) + 1]] <- data.table::data.table(Year = y, Cell = i, Sev = factor(c("High", "Medium", "Low")[k], levels = c("Low", "Medium", "High")),
        Class = cls_at(y - 1L)[i], Age = age_at(y - 1L)[i], TSF = pmin(ifelse(is.na(last[i]), 40L, y - last[i]), 40L))
      last[i] <- y; lastH[i[k == 1L]] <- y } }
  list(D = data.table::rbindlist(rows), last = last, lastH = lastH)
}

# the ordered logit on the record: terrain splines, state class (classes under SEVP$min_type cells pooled by cover), age class,
# time-since-fire class, year as a factor. X: the terrain matrix. Returns the terrain predictor on the grid and the classed effects,
# each centred on the record's burned cells, and the record's mix; or, when the record cannot carry the fit, a sentence saying why
# (patches then stay off): under SEVP$min_cells burned cells, under SEVP$min_sev high or medium cells (Dorchester County, MD: 31 high
# and 99 medium of 11,340, the marsh burns nearly all low), or a fit that does not converge. A fit that fails with year as a factor
# (years with only one severity separate perfectly) is tried once more without it
sev_fit <- function(D, X) {
  D <- data.table::copy(D)[!is.na(Class)]; D <- cbind(D, data.table::as.data.table(X)[D$Cell]); D <- D[stats::complete.cases(D[, .(Elevation, Slope, Northness, Eastness, TPI1km, TPI3km, Age)])]
  if (nrow(D) < SEVP$min_cells) return(sprintf("%d burned cells in the fire record, under %d", nrow(D), SEVP$min_cells))
  nH <- sum(D$Sev == "High"); nM <- sum(D$Sev == "Medium")
  if (min(nH, nM) < SEVP$min_sev) return(sprintf("the fire record has %d high and %d medium severity cells of %d (%.1f%% low), under %d of each: no patches to place",
                                                  nH, nM, nrow(D), 100 * mean(D$Sev == "Low"), SEVP$min_sev))
  D[, Cover := sub(":.*", "", Class)]; D[, Type := Class]; few <- D[, .N, by = Type][N < SEVP$min_type, Type]; D[Type %in% few, Type := paste(Cover, "(other)")]
  few <- D[, .N, by = Type][N < SEVP$min_type, Type]; D[Type %in% few, Type := "(other)"]
  D[, Type := stats::relevel(factor(Type), ref = names(sort(-table(Type)))[1])]
  D[, AgeC := factor(sev_age_cls(Age), levels = SEV_AGE_LEV)]; D[, TSFc := factor(sev_tsf_cls(TSF), levels = SEV_TSF_LEV)]
  D[, Year := factor(Year)]
  fml <- Sev ~ Year + splines::ns(Elevation, 3) + splines::ns(Slope, 3) + Northness + Eastness + splines::ns(TPI1km, 3) + splines::ns(TPI3km, 3) + Type + AgeC + TSFc
  polr1 <- function(fml) tryCatch(suppressWarnings(MASS::polr(fml, data = D, Hess = FALSE)), error = function(e) e)
  fit <- polr1(fml); if (inherits(fit, "error")) fit <- polr1(stats::update(fml, . ~ . - Year))
  if (inherits(fit, "error")) return(sprintf("the severity model did not fit the record (%s)", conditionMessage(fit)))
  b <- stats::coef(fit)
  coefv <- function(pfx, lev) { v <- b[paste0(pfx, lev)]; v[is.na(v)] <- 0; v <- stats::setNames(v, lev); v - mean(v[as.character(D[[pfx]])]) }
  bT <- coefv("Type", levels(D$Type)); bA <- coefv("AgeC", SEV_AGE_LEV); bF <- coefv("TSFc", SEV_TSF_LEV)
  ter <- names(b)[grepl("Elevation|Slope|Northness|Eastness|TPI", names(b))]
  Xd <- as.data.frame(X); Xd$Year <- factor(levels(D$Year)[1], levels = levels(D$Year)); Xd$Type <- factor(levels(D$Type)[1], levels = levels(D$Type))
  Xd$AgeC <- factor(SEV_AGE_LEV[1], levels = SEV_AGE_LEV); Xd$TSFc <- factor(SEV_TSF_LEV[1], levels = SEV_TSF_LEV)
  tt <- stats::delete.response(stats::terms(fit)); mf <- stats::model.frame(tt, Xd, na.action = stats::na.pass, xlev = fit$xlevels)
  mm <- stats::model.matrix(tt, mf, xlev = fit$xlevels); eta <- drop(mm[, ter, drop = FALSE] %*% b[ter])
  eta <- eta - mean(eta[D$Cell], na.rm = TRUE); eta[is.na(eta)] <- 0
  sbar <- c(H = mean(D$Sev == "High"), M = mean(D$Sev == "Medium"), L = mean(D$Sev == "Low"))
  map <- unique(D[, .(Class, Type = as.character(Type))])
  list(eta_ter = eta, bT = bT, bA = bA, bF = bF, sbar = sbar, type_of = stats::setNames(map$Type, map$Class), n = nrow(D), years = nlevels(D$Year), zeta = fit$zeta)
}

# the ordinal probabilities at predictor eta with cutpoints giving the long-run mix at eta = 0, and the weights P_k / sbar_k
sev_probs <- function(eta, sbar) { z1 <- stats::qlogis(sbar[["L"]]); z2 <- stats::qlogis(sbar[["L"]] + sbar[["M"]])
  pL <- stats::plogis(z1 - eta); pLM <- stats::plogis(z2 - eta); cbind(H = 1 - pLM, M = pLM - pL, L = pL) }
sev_mult <- function(eta, sbar) sweep(sev_probs(eta, sbar), 2, sbar[c("H", "M", "L")], "/")

# the vegetation part of z at the start: class (a class the fit did not see: 0) and age class effects
sev_veg <- function(fit, cls, age) { t <- fit$type_of[cls]; t[is.na(t) & !is.na(cls)] <- NA
  v <- unname(fit$bT[t]); v[is.na(v)] <- 0; a <- unname(fit$bA[sev_age_cls(age)]); a[is.na(a)] <- 0; v + a }

# one random field on template r, mean 0 and sd 1: Gaussian noise on a grid of cell size Lc (m), cubic-spline interpolated
sev_field1 <- function(r, Lc) { g <- terra::rast(terra::ext(r), resolution = Lc, crs = terra::crs(r)); g <- terra::extend(g, 2)
  terra::values(g) <- stats::rnorm(terra::ncell(g)); f <- terra::values(terra::resample(g, r, method = "cubicspline"), mat = FALSE); f / stats::sd(f, na.rm = TRUE) }
sev_field <- function(r) { w <- SEVP$wts; (w[1] * sev_field1(r, SEVP$broad) + w[2] * sev_field1(r, SEVP$fine) + w[3] * stats::rnorm(terra::ncell(r))) / sqrt(sum(w^2)) }

# the static weights: z split at the pattern-weighted quantiles giving targets tg (H, M), soft edge; w_k = P_k / sbar_k
sev_split <- function(z, pb, tg, sbar, soft = SEVP$soft) { k <- which(pb > 0 & !is.na(z))
  wq <- function(p) { o <- order(z[k]); cw <- cumsum(pb[k][o]) / sum(pb[k]); z[k][o][which(cw >= p)[1]] }
  qH <- wq(1 - tg[["H"]]); qM <- wq(1 - tg[["H"]] - tg[["M"]]); s_ <- soft * stats::sd(z[k])
  pH <- stats::plogis((z - qH) / s_); pGeM <- stats::plogis((z - qM) / s_)
  cbind(H = pH / sbar[["H"]], M = pmax(pGeM - pH, 0) / sbar[["M"]], L = (1 - pGeM) / sbar[["L"]]) }


# the static weights at a target mix (default the record's): the soft edge alone shifts the shares (high about 1.5 points up at 0.2 sd),
# so the split points are solved on this surface until the pattern-weighted shares are the target (arithmetic on the surface and the
# pattern map, no run). The weights stay P_k / sbar_k with the record's overall mix, so burned area holds whatever the target
sev_split_mix <- function(z, pb, sbar, target = sbar, soft = SEVP$soft, passes = 6L) { tg <- target[c("H", "M")]; k <- which(pb > 0 & !is.na(z))
  for (i in seq_len(passes)) { W <- sev_split(z, pb, tg, sbar, soft); sh <- colSums(sweep(W[k, , drop = FALSE], 2, sbar[c("H", "M", "L")], "*") * pb[k]) / sum(pb[k])
    t3 <- c(tg[["H"]], tg[["M"]], 1 - sum(tg)) * target[c("H", "M", "L")] / pmax(sh, 1e-9); t3 <- t3 / sum(t3); tg <- c(H = t3[[1]], M = t3[[2]]) }
  sev_split(z, pb, tg, sbar, soft) }

# the record's mix by vegetation type (the fit's types: state class the year before the fire, small classes pooled by cover)
sev_type_mix <- function(D, fit) { D <- data.table::copy(D)[!is.na(Class)]; D[, Type := unname(fit$type_of[Class])]
  D[!is.na(Type), .(N = .N, H = mean(Sev == "High"), M = mean(Sev == "Medium"), L = mean(Sev == "Low")), by = Type][order(-N)] }

# the static weights split within each vegetation type at that type's record mix (user decision 2026-11-30: wherever fire spreads, each
# type burns at its own record mix, so the overall mix follows what burns and needs no calibration; Pyrome 27: one split for the whole
# landscape gave method 1 high 20% and medium 30% when its fire reached more forest than the pattern map implied). grp: each cell's type
# (NA: none); types with under SEVP$min_group cells of the pattern map, or unknown to the record, are split together at the overall mix
sev_split_types <- function(z, pb, grp, mixes, sbar, soft = SEVP$soft) { W <- matrix(1, length(z), 3, dimnames = list(NULL, c("H", "M", "L")))
  big <- mixes$Type[vapply(mixes$Type, function(g) sum(grp == g & pb > 0, na.rm = TRUE) >= SEVP$min_group, TRUE)]
  for (g in big) { i <- which(grp == g & !is.na(z)); m <- mixes[Type == g]; W[i, ] <- sev_split_mix(z[i], pb[i], sbar, c(H = m$H, M = m$M, L = m$L), soft) }
  i <- which(!(grp %in% big) & !is.na(z)); if (length(i) && any(pb[i] > 0)) W[i, ] <- sev_split_mix(z[i], pb[i], sbar, sbar, soft)
  W }

# Transition Multiplier and time-since-transition rows of the high-severity rule: the high member's types are tracked as their own
# time-since-transition group (the high member group), and the high member gets 0 at 0 to `years` years since its last fire
sev_high_rows <- function(high, high_types, years, t0yr) {
  list(tmv = data.table::data.table(Timestep = t0yr, TransitionGroupId = high, TSTGroupId = high, TSTMin = 0L, TSTMax = as.integer(years),
                                    TransitionMultiplierTypeId = SEV_HIGH_TYPE, Amount = 0),
       tst = data.table::data.table(TransitionTypeId = high_types, TransitionGroupId = high)) }

# The Fire page's years without high severity after a high-severity fire (FireOptions.HighSeverityGap; blank = SEVP$high_gap)
sev_gap <- function(fo) { v <- if (nrow(fo) && "HighSeverityGap" %in% names(fo)) suppressWarnings(as.integer(fo$HighSeverityGap[1])) else NA_integer_
  if (is.na(v)) SEVP$high_gap else v }

# The names the rows need that the library's definitions lack (character(0) = none missing)
sev_definitions <- function(prj, need = SEV_HIGH_TYPE) {
  miss <- setdiff(need, as.character(rsyncrosim::datasheet(prj, "stsim_TransitionMultiplierType", optional = TRUE, lookupsAsFactors = FALSE)$Name))
  if (length(miss)) sprintf("stsim_TransitionMultiplierType: %s", paste(miss, collapse = ", ")) else character(0) }

# Everything a Projection Setup gets (stage 9, fire method 1 or 2 with the fire years from the climate result). a: a list of
#   P (the grid), land, el (fire-eligible cells), pb (the fire pattern map's values), members, high_types (the high member's transition
#   types), yrs (record years), sev(y) (the members' burned fractions, names H, M, L), cls_at(y), age_at(y), cls0, age0 (state class
#   name and age at the start), dem, nit, pyrs, seed, ys (the start year: the initial years since high severity's), patches, high
#   (the two switches), gap (years without high severity after high severity), write_raster, say
# Returns list(sm (member rows per iteration and year), tmv, tst, its, summary), or NULL when nothing is on
sev_build <- function(a) {
  if (!a$patches && !a$high) return(NULL)
  key <- sev_key(a$members); if (!all(c("H", "M", "L") %in% key)) { a$say("Fire severity: the fire group's members are not high, medium and low (%s): severity patches and the high-severity rule off", paste(a$members, collapse = ", ")); return(NULL) }
  mem <- stats::setNames(names(key)[match(c("H", "M", "L"), key)], c("H", "M", "L"))
  R <- sev_record(a$yrs, a$sev, a$cls_at, a$age_at, length(a$land)); pb <- a$pb; pb[is.na(pb)] <- 0
  fit <- NULL; sm <- NULL; tmv <- NULL; tst <- NULL; its <- NULL; n_gap <- NA_real_
  if (a$patches) {
    X <- sev_terrain(a$dem, a$P); fit <- sev_fit(R$D, X)
    if (is.character(fit)) { a$say("Fire severity patches: %s: off (the drawn year's mix cell by cell)", fit); fit <- NULL } }
  if (!is.null(fit)) {
    z0 <- fit$eta_ter + SEVP$veg * sev_veg(fit, a$cls0, a$age0); mixes <- sev_type_mix(R$D, fit); grp <- unname(fit$type_of[a$cls0])
    set.seed(a$seed * 1000L + 61L); files <- list()
    for (j in seq_len(SEVP$pool)) { W <- sev_split_types(z0 + sev_field(a$P), pb, grp, mixes, fit$sbar)
      for (k in c("H", "M", "L")) { v <- rep(NA_real_, length(a$land)); v[a$land] <- 0; v[a$el] <- round(W[a$el, k], 3)
        files[[paste(k, j)]] <- a$write_raster(terra::setValues(terra::rast(a$P), v), sprintf("Projection-%s-Patch_%02d.tif", gsub("[^A-Za-z0-9]+", "-", sub(" [[]Type[]]$", "", mem[[k]])), j), "FLT4S") } }
    set.seed(a$seed * 1000L + 62L); idx <- matrix(sample.int(SEVP$pool, a$nit * length(a$pyrs), replace = TRUE), a$nit)
    sm <- data.table::rbindlist(lapply(c("H", "M", "L"), function(k) data.table::data.table(Iteration = rep(seq_len(a$nit), length(a$pyrs)), Timestep = rep(a$pyrs, each = a$nit),
      TransitionGroupId = mem[[k]], MultiplierFileName = unlist(files[paste(k, as.vector(idx))]))))
    a$say("Fire severity patches: ordered logit on %d burned cells of %d record years (mix high %.0f%%, medium %.0f%%, low %.0f%%); %d patch surfaces (terrain + %.1f x state class and age at %d + a random field of %g and %g km), each of %d vegetation types split at its own record mix (weighted by the fire pattern map; the largest: %s), the rest together at the overall mix",
          fit$n, fit$years, 100 * fit$sbar[["H"]], 100 * fit$sbar[["M"]], 100 * fit$sbar[["L"]], SEVP$pool, SEVP$veg, a$ys, SEVP$broad / 1000, SEVP$fine / 1000,
          sum(vapply(mixes$Type, function(g) sum(grp == g & pb > 0, na.rm = TRUE) >= SEVP$min_group, TRUE)), paste(sprintf("%s %.0f/%.0f/%.0f%%", sub("^[^:]*: ", "", mixes$Type[1:min(5, nrow(mixes))]), 100 * mixes$H[1:min(5, nrow(mixes))], 100 * mixes$M[1:min(5, nrow(mixes))], 100 * mixes$L[1:min(5, nrow(mixes))]), collapse = "; ")) }
  if (a$high) {
    # the years since each cell's last high-severity fire at the start (the record's; never = SEVP$never)
    t_end <- ifelse(is.na(R$lastH), SEVP$never, pmin(max(a$yrs) - R$lastH, SEVP$never)); t_end[!a$land] <- NA
    t0 <- if (a$ys >= max(a$yrs)) t_end else { x <- rep(SEVP$never, length(a$land)); x[!a$land] <- NA; x }
    hr <- sev_high_rows(mem[["H"]], a$high_types, a$gap, min(a$pyrs)); tmv <- hr$tmv; tst <- hr$tst
    its <- data.table::data.table(TransitionGroupId = mem[["H"]], TSTFileName = a$write_raster(terra::setValues(terra::rast(a$P), as.integer(t0)), sprintf("Fire-High-YearsSince_%d.tif", a$ys), "INT2S"))
    n_gap <- sum(t0[a$el] <= a$gap, na.rm = TRUE)
    a$say("Fire: no high severity within %d years of a high-severity fire (the high member x 0 at 0-%d years since its last fire); at the start %d fire-eligible cells (%.2f%%) are within that window",
          a$gap, a$gap, n_gap, 100 * n_gap / max(sum(a$el), 1)) }
  summ <- data.table::data.table(Item = c("Record burned cells", "Record mix high", "Record mix medium", "Years without high severity after high severity", "Cells in the window at the start"),
    Value = c(if (is.null(fit)) NA else fit$n, if (is.null(fit)) NA else fit$sbar[["H"]], if (is.null(fit)) NA else fit$sbar[["M"]], if (a$high) a$gap else NA, n_gap))
  list(sm = sm, tmv = tmv, tst = tst, its = its, summary = summ, fit = fit)
}
