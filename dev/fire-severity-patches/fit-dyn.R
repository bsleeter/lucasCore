# the record's severity against terrain (static) and three classed covariates ST-Sim can apply as a run goes: state class, age class,
# time-since-fire class; against the same plus carbon pools (what Transition Multipliers by Stock would add)
suppressPackageStartupMessages({ library(data.table); library(splines) })
D <- readRDS("fuels-data.rds"); lg <- function(x) log1p(pmax(x, 0))
AGEB <- c(-1, 10, 30, 60, 100, 1e4); D[, AgeC := cut(Age, AGEB, labels = c("0-10", "11-30", "31-60", "61-100", "101+"))]
D[, TSFc := factor(TSFc, levels = c("none", "0-10", "11-20", "21-39"))]
D[, Type := relevel(factor(Type), ref = names(sort(-table(Type)))[1])]
TER <- "ns(Elevation, 3) + ns(Slope, 3) + Northness + Eastness + ns(TPI1km, 3) + ns(TPI3km, 3)"
M <- list(`Terrain + state class + age class + time-since-fire class` = paste(TER, "+ Type + AgeC + TSFc"),
          `... + carbon pools` = paste(TER, "+ Type + AgeC + TSFc + ns(lg(Biomass), 3) + ns(lg(Deadwood), 3) + ns(lg(Litter), 3) + ns(lg(Snags), 3)"))
auc <- function(pos, neg) { r <- rank(c(pos, neg)); (sum(r[seq_along(pos)]) - length(pos) * (length(pos) + 1) / 2) / (length(pos) * as.numeric(length(neg))) }
set.seed(1); D[, Fold := sample(rep(1:2, length.out = .N))]
for (nm in names(M)) { f <- MASS::polr(as.formula(paste("Sev ~ factor(Year) +", M[[nm]])), data = D[Fold == 1]); b <- coef(f)
  mm <- model.matrix(as.formula(paste("~ factor(Year) +", M[[nm]])), D[Fold == 2]); k <- intersect(colnames(mm), names(b)); k <- k[!startsWith(k, "factor(Year)")]
  e <- drop(mm[, k, drop = FALSE] %*% b[k]); d <- D[Fold == 2]; cat(sprintf("%-60s held-out AUC high %.3f\n", nm, auc(e[d$Sev == "High"], e[d$Sev != "High"]))) }
# the model used: fitted on every cell
fit <- MASS::polr(as.formula(paste("Sev ~ factor(Year) +", M[[1]])), data = D, Hess = TRUE); b <- coef(fit)
saveRDS(list(fit = fit, D = D, AGEB = AGEB), "fit-dyn.rds")
cat("state class effects (largest):\n"); bt <- b[startsWith(names(b), "Type")]; print(round(sort(bt), 2)[c(1:4, (length(bt) - 3):length(bt))])
cat("age class:", round(b[startsWith(names(b), "AgeC")], 2), "\n"); cat("time since fire:", round(b[startsWith(names(b), "TSFc")], 2), "\n")
