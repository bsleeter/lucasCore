# =============================================================================
# 02-spread.R - LOCA2 model spread in temperature and precipitation change, and a small set of models that spans it
# =============================================================================
# Reads 01-period-climatology.R's runs. Change = each run's 2041-2070 or 2071-2100 mean against its own 1991-2020 (historical
# 1991-2014 + the SSP's 2015-2020, as stage 7's delta method): annual mean T (C) and annual precipitation (%), and by season, for the
# 9 NOAA climate regions and CONUS.
#
# Picking models: within each region, SSP and period the models' dT and dP are standardized across models (z). Each model's place
# is its mean z over SSP2-4.5 and SSP5-8.5, 2071-2100 (the same model then stands for the same corner in every SSP). Roles:
#   hot-dry  max zT - zP     hot-wet   max zT + zP     warm-dry  max -zT - zP     warm-wet  max -zT + zP
#   middle   nearest the ensemble median (0, 0 in z)
# taken in that order, a model filling one role only. Only models with all three SSPs are eligible. Coverage: the share of the
# ensemble's dT range and dP range the five picks span.
# Usage: Rscript dev/climate/loca2-spread/02-spread.R [--out=dev/climate/loca2-spread/out]
# Writes <out>/deltas.csv, <out>/series.csv (regional annual anomalies), <out>/picks.csv, <out>/coverage.csv
# =============================================================================
suppressPackageStartupMessages(library(data.table)); options(width = 220)
a <- commandArgs(TRUE); OUT <- { m <- grep("^--out=", a, value = TRUE); if (length(m)) sub("^--out=", "", m) else "dev/climate/loca2-spread/out" }
R <- lapply(list.files(file.path(OUT, "runs"), "[.]rds$", full.names = TRUE), readRDS)
S <- rbindlist(lapply(R, function(x) x$series[, `:=`(gcm = x$gcm, member = x$member, ssp = x$ssp)]))
PER <- list(base = c(1991, 2020), mid = c(2041, 2070), late = c(2071, 2100))
SEA <- list(Annual = 1:12, DJF = c(12, 1, 2), MAM = 3:5, JJA = 6:8, SON = 9:11)

# period means by season: T the mean of the months, P the sum of the season's mean monthly totals
pm <- rbindlist(lapply(names(PER), function(p) { w <- S[y >= PER[[p]][1] & y <= PER[[p]][2]]
  mo <- w[, .(T = mean(T), Tx = mean(tasmax), Tn = mean(tasmin), P = mean(pr)), by = .(gcm, member, ssp, region, m)]
  rbindlist(lapply(names(SEA), function(s) mo[m %in% SEA[[s]], .(period = p, season = s, T = mean(T), Tx = mean(Tx), Tn = mean(Tn), P = sum(P)), by = .(gcm, member, ssp, region)])) }))
b <- pm[period == "base"]; f <- pm[period != "base"]
D <- b[f, on = .(gcm, member, ssp, region, season)][, .(gcm, member, ssp, region, period = i.period, season,
  T_base = T, P_base = P, dT = i.T - T, dTx = i.Tx - Tx, dTn = i.Tn - Tn, dP = 100 * (i.P / P - 1))]
fwrite(D[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 3) else v)], file.path(OUT, "deltas.csv"))

# annual anomalies against each run's own 1991-2020 (for trajectories)
A <- S[, .(T = mean(T), P = sum(pr)), by = .(gcm, ssp, region, y)]
A[A[y >= 1991 & y <= 2020, .(Tb = mean(T), Pb = mean(P)), by = .(gcm, ssp, region)], on = .(gcm, ssp, region), `:=`(dT = T - i.Tb, dP = 100 * (P / i.Pb - 1))]
setorder(A, gcm, ssp, region, y)
A[, `:=`(dT11 = frollmean(dT, 11, align = "center"), dP11 = frollmean(dP, 11, align = "center")), by = .(gcm, ssp, region)]
fwrite(A[y >= 1955 & y <= 2095 & (y %% 5 == 0 | y == 2095), .(gcm, ssp, region, y, dT11 = round(dT11, 2), dP11 = round(dP11, 1))], file.path(OUT, "series.csv"))

# ---- picks ----------------------------------------------------------------------------------------------------------------
full <- D[season == "Annual", uniqueN(ssp), by = gcm][V1 == 3, gcm]
z <- D[season == "Annual" & period == "late" & ssp %in% c("ssp245", "ssp585")]
z[, `:=`(zT = (dT - median(dT)) / sd(dT), zP = (dP - median(dP)) / sd(dP)), by = .(region, ssp)]
Z <- z[, .(zT = mean(zT), zP = mean(zP), n = .N), by = .(region, gcm)][gcm %in% full]
ROLES <- list(`hot-dry` = function(T, P) T - P, `hot-wet` = function(T, P) T + P, `warm-dry` = function(T, P) -T - P,
  `warm-wet` = function(T, P) -T + P, middle = function(T, P) -sqrt(T^2 + P^2))
pick <- function(zz) { left <- zz; out <- list()
  for (r in names(ROLES)) { s <- ROLES[[r]](left$zT, left$zP); i <- which.max(s)
    out[[r]] <- data.table(role = r, gcm = left$gcm[i], zT = left$zT[i], zP = left$zP[i]); left <- left[-i] }
  rbindlist(out) }
P <- Z[, pick(.SD), by = region]
fwrite(P[, .(region, role, gcm, zT = round(zT, 2), zP = round(zP, 2))], file.path(OUT, "picks.csv"))

# coverage of the five picks: share of the full ensemble's range (every model, each SSP and period)
C <- D[season == "Annual"][P[, .(region, gcm, pick = TRUE)], on = .(region, gcm), pick := TRUE][]
C[is.na(pick), pick := FALSE]
cov <- C[, .(models = uniqueN(gcm), dT_range = sprintf("%.1f to %.1f", min(dT), max(dT)), dP_range = sprintf("%+.0f to %+.0f", min(dP), max(dP)),
  dT_cover = round(100 * diff(range(dT[pick])) / diff(range(dT))), dP_cover = round(100 * diff(range(dP[pick])) / diff(range(dP)))), by = .(region, ssp, period)]
fwrite(cov, file.path(OUT, "coverage.csv"))

cat("Annual change 2071-2100 vs 1991-2020, CONUS:\n")
print(dcast(D[region == "CONUS" & season == "Annual" & period == "late"], gcm ~ ssp, value.var = c("dT", "dP"))[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 1) else v)])
cat("\nPicks (mean z of SSP2-4.5 and SSP5-8.5, 2071-2100):\n"); print(dcast(P, region ~ role, value.var = "gcm")[, .(region, `hot-dry`, `hot-wet`, middle, `warm-dry`, `warm-wet`)])
cat("\nHow often each model takes each role across the 10 regions:\n"); print(dcast(P[region != "CONUS"], gcm ~ role, fun.aggregate = length))
cat("\nCoverage, SSP5-8.5 2071-2100:\n"); print(cov[ssp == "ssp585" & period == "late"])
