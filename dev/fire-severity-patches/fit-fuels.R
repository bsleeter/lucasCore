# severity against terrain, vegetation and fuels in the record (historical run 38): each burned cell's state class, stand age and
# carbon pools in the year before its fire, and years since its last fire (from the run's own fire maps; none since 1986: 40)
source("patch-stats.R"); suppressPackageStartupMessages({ library(splines); library(DBI) })
con <- dbConnect(RSQLite::SQLite(), L, flags = RSQLite::SQLITE_RO)
sc <- as.data.table(dbGetQuery(con, "SELECT Id, Name FROM stsim_StateClass"))
fl <- function(tab, extra = "") as.data.table(dbGetQuery(con, sprintf("SELECT o.Timestep, o.Filename%s FROM %s o %s WHERE o.ScenarioId = 38 AND o.Iteration = 1", if (nzchar(extra)) ", g.Name" else "", tab, extra)))
st <- fl("stsim_OutputSpatialState"); ag <- fl("stsim_OutputSpatialAge")
sg <- as.data.table(dbGetQuery(con, "SELECT o.Timestep, o.Filename, g.Name FROM stsim_OutputAverageSpatialStockGroup o JOIN stsim_StockGroup g USING(StockGroupId) WHERE o.ScenarioId = 38"))
dbDisconnect(con)
pth <- function(folder, f) file.path(paste0(L, ".data"), "Scenario-38", folder, basename(f))
POOLS <- c(Biomass = "Biomass: Total", Foliage = "Biomass: Foliage [Type]", Deadwood = "DOM: Deadwood", Litter = "DOM: Litter", SnagStem = "DOM: Snag Stem [Type]", SnagBranch = "DOM: Snag Branch [Type]")
T <- rast("terrain-p27.tif"); X <- as.data.table(values(T, mat = TRUE)); Hf <- maps(38); yrs <- sort(as.integer(names(Hf)))
last <- rep(NA_integer_, ncell(T)); rows <- list()
for (y in yrs) { v <- values(rast(Hf[[as.character(y)]]), mat = FALSE); i <- which(v %in% c(300, 301, 302))
  if (length(i)) { p <- y - 1L
    s <- values(rast(pth("stsim_OutputSpatialState", st[Timestep == p, Filename])), mat = FALSE)[i]; a <- values(rast(pth("stsim_OutputSpatialAge", ag[Timestep == p, Filename])), mat = FALSE)[i]
    P <- vapply(POOLS, function(g) values(rast(pth("stsim_OutputAverageSpatialStockGroup", sg[Timestep == p & Name == g, Filename])), mat = FALSE)[i], numeric(length(i)))
    if (length(i) == 1) P <- matrix(P, 1, dimnames = list(NULL, names(POOLS)))
    rows[[length(rows) + 1]] <- data.table(Year = y, Cell = i, Sev = factor(c(`301` = "Low", `302` = "Medium", `300` = "High")[as.character(v[i])], levels = c("Low", "Medium", "High")),
      Class = sc$Name[match(s, sc$Id)], Age = a, TSF = pmin(ifelse(is.na(last[i]), 40L, y - last[i]), 40L), P) }
  last[v %in% c(300, 301, 302)] <- y }
D <- rbindlist(rows); D <- cbind(D, X[D$Cell]); D[, Snags := SnagStem + SnagBranch]; D[, TSFc := cut(TSF, c(0, 10, 20, 39, 40), labels = c("0-10", "11-20", "21-39", "none"))]; print(D[, .(N = .N, High = mean(Sev == "High")), keyby = TSFc])
D[, Cover := sub(":.*", "", Class)]; D[, Type := Class]; tc <- D[, .N, by = Type][N < 300, Type]; D[Type %in% tc, Type := paste(Cover, "(other)")]
D <- D[complete.cases(D[, .(Elevation, Slope, Northness, Eastness, TPI1km, TPI3km, Age, Biomass, Deadwood, Litter, Snags)])]
cat(sprintf("%d burned cell-years; covers: %s\n", nrow(D), paste(D[, .N, by = Cover][order(-N), sprintf("%s %d", Cover, N)], collapse = ", ")))
cat("high severity share by cover:", paste(D[, .(H = mean(Sev == "High"), N = .N), by = Cover][N > 500][order(-H), sprintf("%s %.2f", Cover, H)], collapse = "; "), "\n")
for (k in c("Age", "Biomass", "Deadwood", "Litter", "Snags", "TSF")) { D[, cls := cut(get(k), unique(quantile(get(k), 0:5 / 5)), include.lowest = TRUE)]
  cat(sprintf("%-9s high share by quintile: %s\n", k, paste(sprintf("%.2f", D[, mean(Sev == "High"), keyby = cls]$V1), collapse = " "))) }
lg <- function(x) log1p(pmax(x, 0))
TER <- "ns(Elevation, 3) + ns(Slope, 3) + Northness + Eastness + ns(TPI1km, 3) + ns(TPI3km, 3)"
M <- list(Terrain = TER, `Terrain + vegetation (type, age)` = paste(TER, "+ Type + ns(Age, 3)"),
          `Terrain + fuels (carbon pools)` = paste(TER, "+ ns(lg(Biomass), 3) + ns(lg(Deadwood), 3) + ns(lg(Litter), 3) + ns(lg(Snags), 3)"),
          `Terrain + vegetation + fuels + time since fire` = paste(TER, "+ Type + ns(Age, 3) + ns(lg(Biomass), 3) + ns(lg(Deadwood), 3) + ns(lg(Litter), 3) + ns(lg(Snags), 3) + TSFc"),
          `Vegetation + fuels + time since fire (no terrain)` = "Type + ns(Age, 3) + ns(lg(Biomass), 3) + ns(lg(Deadwood), 3) + ns(lg(Litter), 3) + ns(lg(Snags), 3) + TSFc")
auc <- function(pos, neg) { r <- rank(c(pos, neg)); (sum(r[seq_along(pos)]) - length(pos) * (length(pos) + 1) / 2) / (length(pos) * as.numeric(length(neg))) }
set.seed(1); D[, Fold := sample(rep(1:2, length.out = .N))]   # fit on half the cells, test on the other half
res <- rbindlist(lapply(names(M), function(nm) { f <- MASS::polr(as.formula(paste("Sev ~ factor(Year) +", M[[nm]])), data = D[Fold == 1])
  b <- coef(f); mm <- model.matrix(as.formula(paste("~ factor(Year) +", M[[nm]])), D[Fold == 2]); mm <- mm[, intersect(colnames(mm), names(b)), drop = FALSE]
  yb <- startsWith(colnames(mm), "factor(Year)"); e <- drop(mm[, !yb, drop = FALSE] %*% b[colnames(mm)[!yb]]); d <- D[Fold == 2]
  data.table(Model = nm, AUC_High = auc(e[d$Sev == "High"], e[d$Sev != "High"]), AUC_MedLow = auc(e[d$Sev == "Medium"], e[d$Sev == "Low"]), AIC = AIC(f)) }))
print(res, digits = 3); saveRDS(D, "fuels-data.rds")
