# the prototype with the full model (terrain + forest type + age + carbon pools + time since fire), recomputed each year from the
# projection's own state in the year before (result 46, iteration 1; its carbon maps are the mean of its iterations), plus the
# random field; the split weighted by the chance of burning. The model is refitted on all the record's burned cells.
source("patch-stats.R"); suppressPackageStartupMessages({ library(splines); library(DBI) })
D <- readRDS("fuels-data.rds"); lg <- function(x) log1p(pmax(x, 0))
FM <- "ns(Elevation, 3) + ns(Slope, 3) + Northness + Eastness + ns(TPI1km, 3) + ns(TPI3km, 3) + Type + ns(Age, 3) + ns(lg(Biomass), 3) + ns(lg(Deadwood), 3) + ns(lg(Litter), 3) + ns(lg(Snags), 3) + TSFc"
fit <- MASS::polr(as.formula(paste("Sev ~ factor(Year) +", FM)), data = D); b <- coef(fit); tt <- delete.response(terms(fit)); lv <- fit$xlevels
eta_of <- function(nd) { nd <- as.data.frame(nd); nd$Year <- factor(lv[["factor(Year)"]][1], levels = lv[["factor(Year)"]])
  nd$Type <- factor(ifelse(nd$Type %in% lv$Type, nd$Type, ifelse(paste(sub(":.*", "", nd$Type), "(other)") %in% lv$Type, paste(sub(":.*", "", nd$Type), "(other)"), lv$Type[1])), levels = lv$Type)
  nd$TSFc <- factor(nd$TSFc, levels = lv$TSFc); mf <- model.frame(tt, nd, na.action = na.pass, xlev = lv); mm <- model.matrix(tt, mf, xlev = lv)
  k <- intersect(colnames(mm), names(b)); k <- k[!startsWith(k, "factor(Year)")]; drop(mm[, k, drop = FALSE] %*% b[k]) }
D[, e := eta_of(D)]; auc <- function(pos, neg) { r <- rank(c(pos, neg)); (sum(r[seq_along(pos)]) - length(pos) * (length(pos) + 1) / 2) / (length(pos) * as.numeric(length(neg))) }
cat(sprintf("record, full model in sample: AUC %.3f\n", D[, auc(e[Sev == "High"], e[Sev != "High"])]))
con <- dbConnect(RSQLite::SQLite(), L, flags = RSQLite::SQLITE_RO); sc <- as.data.table(dbGetQuery(con, "SELECT Id, Name FROM stsim_StateClass"))
q <- function(s) as.data.table(dbGetQuery(con, s))
st <- q("SELECT Timestep, Filename FROM stsim_OutputSpatialState WHERE ScenarioId = 46 AND Iteration = 1"); ag <- q("SELECT Timestep, Filename FROM stsim_OutputSpatialAge WHERE ScenarioId = 46 AND Iteration = 1")
sg <- q("SELECT o.Timestep, o.Filename, g.Name FROM stsim_OutputAverageSpatialStockGroup o JOIN stsim_StockGroup g USING(StockGroupId) WHERE o.ScenarioId = 46"); dbDisconnect(con)
pth <- function(folder, f) file.path(paste0(L, ".data"), "Scenario-46", folder, basename(f))
POOLS <- c(Biomass = "Biomass: Total", Deadwood = "DOM: Deadwood", Litter = "DOM: Litter", SnagStem = "DOM: Snag Stem [Type]", SnagBranch = "DOM: Snag Branch [Type]")
T <- rast("terrain-p27.tif"); X <- as.data.table(values(T, mat = TRUE)); Hf <- maps(38); Pf <- maps(46)
last <- rep(NA_integer_, ncell(T)); for (y in sort(as.integer(names(Hf)))) last[values(rast(Hf[[as.character(y)]]), mat = FALSE) %in% c(300, 301, 302)] <- y
# each projection year: the full model's predictor on every cell, from the year before
ETA <- list()
for (y in sort(as.integer(names(Pf)))) { p <- y - 1L
  s <- values(rast(pth("stsim_OutputSpatialState", st[Timestep == p, Filename])), mat = FALSE); a <- values(rast(pth("stsim_OutputSpatialAge", ag[Timestep == p, Filename])), mat = FALSE)
  P <- as.data.table(lapply(POOLS, function(g) values(rast(pth("stsim_OutputAverageSpatialStockGroup", sg[Timestep == p & Name == g, Filename])), mat = FALSE)))
  tsf <- pmin(ifelse(is.na(last), 40L, y - last), 40L)
  nd <- cbind(X, P)[, `:=`(Snags = SnagStem + SnagBranch, Age = a, Type = sc$Name[match(s, sc$Id)], TSFc = as.character(cut(tsf, c(0, 10, 20, 39, 40), labels = c("0-10", "11-20", "21-39", "none"))))]
  ok <- complete.cases(nd[, .(Elevation, Slope, TPI1km, TPI3km, Age, Biomass, Deadwood, Litter, Snags)]) & !is.na(nd$Type); e <- rep(NA_real_, nrow(nd)); e[ok] <- eta_of(nd[ok])
  ETA[[as.character(y)]] <- (e - mean(e, na.rm = TRUE)) / sd(e, na.rm = TRUE)
  last[values(rast(Pf[[as.character(y)]]), mat = FALSE) %in% c(300, 301, 302)] <- y }
saveRDS(list(ETA = ETA, recordAUC = D[, auc(e[Sev == "High"], e[Sev != "High"])]), "proto-fuels-eta.rds")
cat("predictor maps:", length(ETA), "years\n")
