# severity patch maps for an ST-Sim test of P27 (setup result 40, SSP2-4.5 projection): one map per severity type, iteration and year
# (2024-2050, 5 iterations). Each cell's weights keep sum_k sbar_k w_k = 1 (sbar: the record's long-run mix), so the cell's chance of
# burning is unchanged when the year's mix is the long-run one and the year's mix holds on average; the type ST-Sim picks in a burned
# cell follows w_k. w_k = P_k(z) / sbar_k, P_k from z split at the long-run mix (weighted by the setup's fire pattern map) with a soft
# edge; z = 0.85 x the full model (terrain, forest type, age, carbon pools, time since fire; the state at 2023, the history's end) +
# 0.5 x broad (9.6 km) + fine (1.8 km) + 0.3 x cell noise.
source("patch-stats.R"); suppressPackageStartupMessages({ library(splines); library(DBI) })
D <- readRDS("fuels-data.rds"); lg <- function(x) log1p(pmax(x, 0))
FM <- "ns(Elevation, 3) + ns(Slope, 3) + Northness + Eastness + ns(TPI1km, 3) + ns(TPI3km, 3) + Type + ns(Age, 3) + ns(lg(Biomass), 3) + ns(lg(Deadwood), 3) + ns(lg(Litter), 3) + ns(lg(Snags), 3) + TSFc"
fit <- MASS::polr(as.formula(paste("Sev ~ factor(Year) +", FM)), data = D); b <- coef(fit); tt <- delete.response(terms(fit)); lv <- fit$xlevels
eta_of <- function(nd) { nd <- as.data.frame(nd); nd$Year <- factor(lv[["factor(Year)"]][1], levels = lv[["factor(Year)"]])
  nd$Type <- factor(ifelse(nd$Type %in% lv$Type, nd$Type, ifelse(paste(sub(":.*", "", nd$Type), "(other)") %in% lv$Type, paste(sub(":.*", "", nd$Type), "(other)"), lv$Type[1])), levels = lv$Type)
  nd$TSFc <- factor(nd$TSFc, levels = lv$TSFc); mf <- model.frame(tt, nd, na.action = na.pass, xlev = lv); mm <- model.matrix(tt, mf, xlev = lv)
  k <- intersect(colnames(mm), names(b)); k <- k[!startsWith(k, "factor(Year)")]; drop(mm[, k, drop = FALSE] %*% b[k]) }
con <- dbConnect(RSQLite::SQLite(), L, flags = RSQLite::SQLITE_RO); q <- function(s) as.data.table(dbGetQuery(con, s))
sc <- q("SELECT Id, Name FROM stsim_StateClass")
f38 <- function(tab, extra = "") q(sprintf("SELECT o.Filename FROM %s o %s WHERE o.ScenarioId = 38 AND o.Timestep = 2023 %s", tab, if (nzchar(extra)) "JOIN stsim_StockGroup g USING(StockGroupId)" else "", extra))$Filename
pth <- function(folder, f) file.path(paste0(L, ".data"), "Scenario-38", folder, basename(f))
POOLS <- c(Biomass = "Biomass: Total", Deadwood = "DOM: Deadwood", Litter = "DOM: Litter", SnagStem = "DOM: Snag Stem [Type]", SnagBranch = "DOM: Snag Branch [Type]")
sev <- q("SELECT Iteration, MultiplierFileName F FROM stsim_TransitionSpatialMultiplier m JOIN stsim_TransitionGroup g USING(TransitionGroupId) WHERE ScenarioId = 40 AND g.Name = 'Fire: High Severity [Type]' AND Timestep > 2023")
pat <- q("SELECT MultiplierFileName F FROM stsim_TransitionSpatialMultiplier m JOIN stsim_TransitionGroup g USING(TransitionGroupId) WHERE ScenarioId = 40 AND g.Name = 'Fire' AND Timestep > 2023")$F[1]
T <- rast("terrain-p27.tif"); X <- as.data.table(values(T, mat = TRUE))
s <- values(rast(pth("stsim_OutputSpatialState", f38("stsim_OutputSpatialState"))), mat = FALSE); a <- values(rast(pth("stsim_OutputSpatialAge", f38("stsim_OutputSpatialAge"))), mat = FALSE)
P <- as.data.table(lapply(POOLS, function(g) values(rast(pth("stsim_OutputAverageSpatialStockGroup", f38("stsim_OutputAverageSpatialStockGroup", sprintf("AND g.Name = '%s'", g)))), mat = FALSE)))
dbDisconnect(con); Hf <- maps(38); last <- rep(NA_integer_, ncell(T)); for (y in sort(as.integer(names(Hf)))) last[values(rast(Hf[[as.character(y)]]), mat = FALSE) %in% c(300, 301, 302)] <- y
tsf <- pmin(ifelse(is.na(last), 40L, 2024L - last), 40L)
nd <- cbind(X, P)[, `:=`(Snags = SnagStem + SnagBranch, Age = a, Type = sc$Name[match(s, sc$Id)], TSFc = as.character(cut(tsf, c(0, 10, 20, 39, 40), labels = c("0-10", "11-20", "21-39", "none"))))]
ok <- complete.cases(nd[, .(Elevation, Slope, TPI1km, TPI3km, Age, Biomass, Deadwood, Litter, Snags)]) & !is.na(nd$Type); eta <- rep(NA_real_, nrow(nd)); eta[ok] <- eta_of(nd[ok])
eta <- (eta - mean(eta, na.rm = TRUE)) / sd(eta, na.rm = TRUE); eta[is.na(eta)] <- 0
S40 <- file.path(paste0(L, ".data"), "Scenario-40", "stsim_TransitionSpatialMultiplier")
sv <- rast(file.path(S40, basename(sev$F[1]))); v1 <- values(sv, mat = FALSE); pb <- values(rast(file.path(S40, basename(pat))), mat = FALSE); pb[is.na(pb)] <- 0
Hs <- rbindlist(lapply(Hf, function(f) { v <- values(rast(f), mat = FALSE); data.table(H = sum(v == 300, na.rm = TRUE), M = sum(v == 302, na.rm = TRUE), L = sum(v == 301, na.rm = TRUE)) }))
sbar <- colSums(Hs) / sum(Hs); cat(sprintf("long-run mix: high %.3f medium %.3f low %.3f\n", sbar[["H"]], sbar[["M"]], sbar[["L"]]))
one <- function(r, Lc) { g <- rast(ext(r), resolution = res(r) * Lc, crs = crs(r)); g <- extend(g, 2); values(g) <- rnorm(ncell(g))
  f <- values(resample(g, r, method = "cubicspline"), mat = FALSE); f / sd(f, na.rm = TRUE) }
wq <- function(z, w, p) { o <- order(z); cw <- cumsum(w[o]) / sum(w[o]); z[o][which(cw >= p)[1]] }
el <- which(!is.na(v1) & v1 > 0); set.seed(2024); rows <- list()
for (it in 1:5) for (y in 2024:2050) {
  z <- .85 * eta + .5 * one(sv, 32) + one(sv, 6) + .3 * rnorm(ncell(sv)); zs <- sd(z[el]); k <- el[pb[el] > 0]
  qH <- wq(z[k], pb[k], 1 - sbar[["H"]]); qM <- wq(z[k], pb[k], 1 - sbar[["H"]] - sbar[["M"]]); s_ <- .15 * zs
  pH <- plogis((z - qH) / s_); pGeM <- plogis((z - qM) / s_); pM <- pmax(pGeM - pH, 0); pL <- 1 - pGeM
  for (k2 in c(H = "High", M = "Medium", L = "Low")) { w <- switch(k2, High = pH / sbar[["H"]], Medium = pM / sbar[["M"]], Low = pL / sbar[["L"]])
    out <- v1; out[el] <- round(w[el], 3); f <- sprintf("stsim-maps/Severity-Patch-%s_it%d_%d.tif", k2, it, y)
    writeRaster(setValues(sv, out), f, overwrite = TRUE, datatype = "FLT4S", gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3"))
    rows[[length(rows) + 1]] <- data.table(Iteration = it, Timestep = y, Group = sprintf("Fire: %s Severity [Type]", k2), File = normalizePath(f, winslash = "/")) } }
R <- rbindlist(rows); fwrite(R, "stsim-maps/rows.csv")
chk <- values(rast(R$File[1]), mat = FALSE) * sbar[["H"]] + values(rast(R$File[2]), mat = FALSE) * sbar[["M"]] + values(rast(R$File[3]), mat = FALSE) * sbar[["L"]]
cat(sprintf("%d maps, %.0f MB; sum_k sbar_k w_k on burnable cells: %.3f to %.3f\n", nrow(R), sum(file.size(R$File)) / 1e6, min(chk[el]), max(chk[el])))
