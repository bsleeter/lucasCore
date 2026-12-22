# =============================================================================
# 28-fire-flow-cell-test.R - what the new high-severity fire flows do to the decay calibration, the dead pools and a fire's emission
# =============================================================================
# The four Sierra Nevada forest types in the Mediterranean Mountains (M260), with the package's own functions (src/calibrate.R
# cal_fit_measured, src/dom.R) and no SyncroSim run. Inputs: the carbon curves, return intervals and snag fall rates of the Sierra
# Nevada library's Build (read-only), FIA's mature-stand dead wood (the DataMart cache), CBM rates of the package. Two event tables:
#   old   the table before this branch (git HEAD~: main) with the four fitted fire snag shares - what the library was built with
#   new   this branch's table, no snag shares
# For each: the decay multipliers refitted as stage 3 fits an ecodivision (snag, down log and fine woody debris shared by the types,
# litter and duff per type), the mature-stand pools against FIA, the dead pools 0-20 years after a high-severity fire, and the carbon
# a high-severity fire emits from a stand at the return interval and from a 60-year-old stand. The ecodivision's mean temperature is
# not stored in the library: it is chosen as the value at which the old table's refit is closest to the library's stored multipliers.
# Writes dev/fia/out-fire-budget/cell-test.csv. Read-only.
# Usage: Rscript dev/fia/28-fire-flow-cell-test.R [base git ref for the old table, default main]
# =============================================================================
pkg <- local({ d <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); while (!file.exists(file.path(d, "package.xml")) && dirname(d) != d) d <- dirname(d); d })
suppressPackageStartupMessages({ library(data.table); library(DBI) })
for (f in c("flows.R", "dom.R", "calibrate.R")) source(file.path(pkg, "src", f))
base <- commandArgs(TRUE)[1]; if (is.na(base)) base <- "main"
lib <- Sys.getenv("LUCAS_TEST_LIBRARY", "F:/lucasCore/dev/libs/Sierra Nevada.ssim"); BUILD <- 18L; ECO <- "Mediterranean Mountains"; ECODIV <- "M260"
dm <- file.path(Sys.getenv("LUCAS_DATA_HOME", "F:/lucas-master/Data Sources"), "FIA/DataMart")
rd <- function(...) fread(file.path(pkg, "defaults", ...), colClasses = "character", na.strings = "")
con <- dbConnect(RSQLite::SQLite(), sprintf("file:%s?mode=ro&immutable=1", lib), flags = RSQLite::SQLITE_RO)
q <- function(s) as.data.table(dbGetQuery(con, s))
cc <- q(sprintf("SELECT s.Name Stratum, c.Name StateClass, k.Age, k.Merchantable, k.Other, k.Foliage, k.FineRoots, k.CoarseRoots FROM lucasCore_CarbonCurve k JOIN stsim_Stratum s ON s.StratumId = k.StratumId JOIN stsim_StateClass c ON c.StateClassId = k.StateClassId WHERE k.ScenarioId = %d AND s.Name = '%s'", BUILD, ECO))
st <- q(sprintf("SELECT s.Name Stratum, c.Name StateClass, o.* FROM lucasCore_OutputDecayCalibration o JOIN stsim_Stratum s ON s.StratumId = o.StratumId JOIN stsim_StateClass c ON c.StateClassId = o.StateClassId WHERE o.ScenarioId = %d AND s.Name = '%s' AND o.Level = 'Ecodivision'", BUILD, ECO))
dbDisconnect(con)
sc <- rd("stsim", "stsim_StateClass.csv"); cw <- rd("growth", "forest-type-crosswalk.csv")[, StateClassId := as.integer(StateClassId)][, StateClass := paste0("Forest: ", StateClassName)]
cw <- cw[StateClass %in% sc$Name]; dens <- rd("growth", "merch-carbon-density.csv")[, StateClassId := as.integer(StateClassId)]; cbx <- rd("cbm", "species-crosswalk.csv")
dw <- readRDS(file.path(dm, "fia-deadwood.rds")); CAL <- list(mature_age = 60L, exclusion = 30L, min_dwm = 30L, mult_min = 0.05, mult_max = 20, soil_min = 0.02, soil_max = 50)
dat <- dwm_targets(dw, cw, CAL$mature_age, CAL$exclusion, NULL)
rows <- st[, .(Stratum, StateClass, sc = cw$StateClassId[match(StateClass, cw$StateClass)], ecodiv = ECODIV, ri = ReturnInterval, snag_fall = SnagFallRate, hist_cc = 0, burial_rate = 0, share = FireSnagShare,
               cbm_eco = cbx$EcoBoundaryId[match(StateClass, cbx$StateClassId)], cbm_species = cbx$SpeciesTypeId[match(StateClass, cbx$StateClassId)],
               s_snag = SnagDecayMultiplier, s_cwd = DownWoodDecayMultiplier, s_fwd = FineWoodyDecayMultiplier, s_litter = LitterDecayMultiplier, s_duff = DuffDecayMultiplier)]
rows[, mplots := dat$obs[rows, on = c("sc", "ecodiv"), .(n = sum(n)), by = .EACHI]$n]; rows <- rows[!is.na(sc) & mplots >= CAL$min_dwm]
cat(sprintf("%s, %d forest types: %s\n", ECO, nrow(rows), paste(sprintf("%s (return interval %d yr, %d mature plots, snag share %.2f)", sub("Forest: | Group", "", rows$StateClass), rows$ri, rows$mplots, rows$share), collapse = "; ")))

ev_new <- rd("stockflow", "event-pathways.csv")[, FromStratumId := as.character(FromStratumId)]
tf <- tempfile(fileext = ".csv"); writeLines(system2("git", c("-C", pkg, "show", paste0(base, ":defaults/stockflow/event-pathways.csv")), stdout = TRUE), tf)
ev_old <- fread(tf, colClasses = "character", na.strings = "")[, FromStratumId := as.character(FromStratumId)]
ev_old <- fire_snag_rows(ev_old, rows[!is.na(share), .(StateClass, Share = share)])   # no down wood rows in the old table: the rest burns, as it did
ctx0 <- list(cc = cc, cw = cw, dens = dens, cbm = file.path(pkg, "defaults", "cbm"), fo = fread(file.path(pkg, "defaults", "stockflow", "stsim_FlowOrder.csv")), dpt = NULL, cal = CAL)
M5 <- c("snag", "cwd", "fwd", "litter", "duff")
fit <- function(ev, temp) { r <- copy(rows)[, temp := temp]; f <- cal_fit_measured(r, c(ctx0, list(ev = ev)), dat); cbind(r, f) }
# temperature: the old table's refit closest to the stored multipliers
tt <- seq(4, 16, 1); d <- sapply(tt, function(t) { f <- fit(ev_old, t); sum((log(as.matrix(f[, ..M5])) - log(as.matrix(f[, paste0("s_", M5), with = FALSE])))^2) })
TEMP <- tt[which.min(d)]; cat(sprintf("Mean temperature taken as %d C (old table's refit closest to the library's stored multipliers; log distance %.3f; at +-2 C %.3f, %.3f)\n", TEMP, min(d), d[match(TEMP - 2, tt)], d[match(TEMP + 2, tt)]))
F <- list(old = fit(ev_old, TEMP), new = fit(ev_new, TEMP)); EV <- list(old = ev_old, new = ev_new)
options(width = 220); short <- function(x) sub("Forest: | Group", "", sub(" Group$", "", x))
cat("\nA. Decay multipliers (1 = CBM): the library's, the old table refitted here, the new table; loss = misfit to FIA's mature-stand pools after the fit\n")
A <- rbindlist(lapply(seq_len(nrow(rows)), function(i) rbind(
  data.table(type = short(rows$StateClass[i]), table = "library (stored)", t(unlist(rows[i, paste0("s_", M5), with = FALSE])))[, setnames(.SD, paste0("s_", M5), M5)][, loss := NA_real_],
  data.table(type = short(rows$StateClass[i]), table = "old, refitted", F$old[i, ..M5], loss = F$old$loss1[i]), data.table(type = short(rows$StateClass[i]), table = "new, refitted", F$new[i, ..M5], loss = F$new$loss1[i]))))
print(A[, lapply(.SD, function(z) if (is.numeric(z)) round(z, 2) else z)])
lim <- c(CAL$mult_min, CAL$mult_max); atb <- A[table == "new, refitted", sapply(.SD, function(z) any(z <= lim[1] * 1.01 | z >= lim[2] * 0.99)), .SDcols = M5]
cat(sprintf("New fit at a search limit (%.2f or %.0f): %s\n", lim[1], lim[2], if (any(atb)) paste(names(atb)[atb], collapse = ", ") else "none"))

# pools by age since a high-severity fire, with each table's own refitted multipliers
pools <- function(w, i) { k <- F[[w]][i]; S <- cal_setup(k, c(ctx0, list(ev = EV[[w]]))); list(S = S, k = k, dom = cal_dom(S, ctx0$fo, as.list(k[, ..M5]), 0)) }
P <- lapply(c(old = "old", new = "new"), function(w) lapply(seq_len(nrow(rows)), function(i) pools(w, i)))
SIM <- c(MEAS_SIM, list(dead_roots = "BGF"))
cat("\nB. Mature stands (the calibration's target plots), Mg C/ha: FIA mean / old table / new table\n")
B <- rbindlist(lapply(seq_len(nrow(rows)), function(i) { ag <- dat$ages[sc == rows$sc[i] & ecodiv == ECODIV]; ob <- dat$obs[sc == rows$sc[i] & ecodiv == ECODIV]
  m <- function(w, p) { s <- rowSums(P[[w]][[i]]$dom[, MEAS_SIM[[p]], drop = FALSE]); sum(ag$N * s[ag$stdage + 1]) / sum(ag$N) }
  data.table(type = short(rows$StateClass[i]), pool = MEAS_POOLS, FIA = sapply(MEAS_POOLS, function(p) weighted.mean(ob[[p]], ob$n)), old = sapply(MEAS_POOLS, function(p) m("old", p)), new = sapply(MEAS_POOLS, function(p) m("new", p))) }))
print(dcast(B[, .(type, pool, v = sprintf("%.1f / %.1f / %.1f", FIA, old, new))], type ~ factor(pool, MEAS_POOLS), value.var = "v"))

cat("\nC. After a high-severity fire of the stand at the return interval, Mg C/ha: snags and down logs, old table -> new table; FIA = plots after high-severity fire (07-young-stand-replacing.R, where the file exists)\n")
yf <- file.path(pkg, "dev/fia/out-cal-share/young-stand-replacing.csv"); obs07 <- if (file.exists(yf)) fread(yf)[kind == "fire"] else NULL
C <- rbindlist(lapply(seq_len(nrow(rows)), function(i) rbindlist(lapply(list(c(0, 5), c(6, 10), c(11, 20)), function(b) { a <- (b[1]:b[2]) + 1
  g <- function(w, p) mean(rowSums(P[[w]][[i]]$dom[a, p, drop = FALSE]))
  data.table(type = short(rows$StateClass[i]), years = sprintf("%d-%d", b[1], b[2]), snags_old = g("old", c("SnagStem", "SnagBranch")), snags_new = g("new", c("SnagStem", "SnagBranch")), logs_old = g("old", "AGM"), logs_new = g("new", "AGM")) }))))
if (!is.null(obs07)) { o <- obs07[, .(sc, years = c("(-1,5]" = "0-5", "(5,10]" = "6-10", "(10,20]" = "11-20")[as.character(years)], snags_FIA = standing, logs_FIA = cwd, plots = n)]
  C <- merge(C[, sc := rows$sc[match(type, short(rows$StateClass))]], o, by = c("sc", "years"), all.x = TRUE)[, sc := NULL] }
print(C[order(type, as.integer(sub("-.*", "", years)))][, lapply(.SD, function(z) if (is.numeric(z)) round(z, 1) else z)])

# carbon a high-severity fire emits: every flow to the atmosphere x the stock it leaves
emit <- function(w, i, age) { p <- P[[w]][[i]]; S <- p$S; e <- event_rows(EV[[w]], FIRE_GROUP, rows$StateClass[i], rows$Stratum[i])
  e[, amin := suppressWarnings(as.numeric(FromAgeMin))][is.na(amin), amin := 0]; e <- e[amin <= age][, .SD[amin == max(amin)], by = .(FromStockTypeId, ToStockTypeId)][grepl("^Atmosphere", ToStockTypeId)]
  live <- S$live[min(age, nrow(S$live) - 1) + 1, ]; names(live) <- LIVE_POOLS[names(live)]
  dom <- if (age >= rows$ri[i]) { m <- dom_matrices(S$vals, ctx0$fo, as.list(p$k[, ..M5]), S$fixed); x <- p$dom[1, ]   # the stand just before the fire that started the cycle: run the cycle to its end
           la <- function(a) S$live[min(a, nrow(S$live) - 1) + 1, ]; for (a in 0:(rows$ri[i] - 1)) x <- as.vector(m$A %*% x + m$Apost %*% (m$Tm %*% la(a))); setNames(x, colnames(p$dom)) } else p$dom[age + 1, ]
  names(dom) <- DOM_POOLS[names(dom)]; stock <- c(live, dom); v <- as.numeric(e$Multiplier) * stock[e$FromStockTypeId]
  c(live_wood = sum(v[e$FromStockTypeId %in% c("Biomass: Merchantable", "Biomass: Other Wood")]), live_other = sum(v[e$FromStockTypeId %in% setdiff(LIVE_POOLS, c("Biomass: Merchantable", "Biomass: Other Wood"))]),
    dead = sum(v[e$FromStockTypeId %in% DOM_POOLS]), total = sum(v), live_agwood_stock = sum(live[c("Biomass: Merchantable", "Biomass: Other Wood")])) }
cat("\nD. Carbon emitted by one high-severity fire, Mg C/ha (live wood = stems and branches; other live = foliage and roots; dead = every dead pool)\n")
D <- rbindlist(lapply(seq_len(nrow(rows)), function(i) rbindlist(lapply(c(60L, rows$ri[i]), function(a) rbindlist(lapply(c("old", "new"), function(w) data.table(type = short(rows$StateClass[i]), stand_age = a, table = w, t(emit(w, i, a)))))))))
print(D[, lapply(.SD, function(z) if (is.numeric(z)) round(z, 1) else z)])
cat(sprintf("\nEmission of a fire in the stand at the return interval, new / old: %s\n", paste(sprintf("%s %.2f", unique(D$type), D[stand_age != 60 & table == "new", total] / D[stand_age != 60 & table == "old", total]), collapse = "; ")))
dir.create(file.path(pkg, "dev/fia/out-fire-budget"), showWarnings = FALSE)
fwrite(rbind(cbind(part = "A", A), cbind(part = "B", B), cbind(part = "C", C), cbind(part = "D", D), fill = TRUE), file.path(pkg, "dev/fia/out-fire-budget/cell-test.csv"))
