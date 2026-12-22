# =============================================================================
# 27-fire-flow-fit.R - fire flows of live wood fitted to the tree budget of 26-fire-budget.R, in the order they apply
# =============================================================================
# 1  killed    share of the pre-fire live carbon (trees >= 5 in) not alive at the next visit, by severity class and forest type
# 2  standing  of the killed carbon, the share in trees still standing t years after the fire: s0 x exp(-f t), fitted by year since
#              the fire (weighted by carbon); s0 = standing at the fire, f = fall rate of fire-killed trees (1/yr)
#    kept      carbon FIA records in a standing dead tree over its carbon alive: k0 x exp(-r t); r = loss while standing
# 3  down      1 - s0 of the killed carbon is down at the fire; the rest arrives at the rate f
# Conditions with a cutting recorded after the fire are left out. Emission is not fitted here: FIA cannot see it (field studies).
# Reads dev/fia/out-fire-budget/fire-budget.rds; writes fire-flow-fit.csv there. Read-only.
# Usage: Rscript dev/fia/27-fire-flow-fit.R
# =============================================================================
pkg <- local({ d <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); while (!file.exists(file.path(d, "package.xml")) && dirname(d) != d) d <- dirname(d); d })
suppressPackageStartupMessages(library(data.table)); out <- file.path(pkg, "dev/fia/out-fire-budget")
t <- readRDS(file.path(out, "fire-budget.rds"))$trees[salvage == FALSE & since <= 10]
TYPES <- c(`370` = "California Mixed Conifer", `260` = "Fir/Spruce/Mountain Hemlock", `220` = "Ponderosa Pine", `920` = "Western Oak", `200` = "Douglas-fir", `280` = "Lodgepole Pine", `180` = "Pinyon/Juniper")
t[, type := TYPES[as.character(grp)]]; t[, killed := fate %in% c("standing dead", "dead and down", "other")]
fit1 <- function(d) { y <- d[killed == TRUE, .(C = sum(c0), stand = sum(c0[fate == "standing dead"]) / sum(c0), kept = sum(c1[fate == "standing dead"]) / sum(c0[fate == "standing dead"]), conds = uniqueN(paste(PLT_CN, CONDID))), by = since][C > 0 & stand > 0]
  if (nrow(y) < 4) return(NULL)
  a <- coef(lm(log(stand) ~ since, y, weights = C)); b <- coef(lm(log(kept) ~ since, y[is.finite(log(kept))], weights = C))
  data.table(conds = uniqueN(paste(d$PLT_CN, d$CONDID)), trees = nrow(d), killed = sum(d$c0[d$killed]) / sum(d$c0), s0 = min(1, exp(a[1])), fall = -a[2], k0 = min(1, exp(b[1])), loss = -b[2]) }
r <- rbind(t[, fit1(.SD), by = sev][, type := "All types, West"], t[!is.na(type), fit1(.SD), by = .(sev, type)], t[ecodiv == "M260", fit1(.SD), by = sev][, type := "All types, Mediterranean Mountains"], fill = TRUE)
r <- r[conds >= 40][order(sev, -conds)]
options(width = 200); x <- copy(r); for (k in c("killed", "s0", "fall", "k0", "loss")) x[, (k) := round(get(k), 3)]
cat("killed = share of live carbon killed; s0 = share of killed carbon standing at the fire; fall = fall rate (1/yr); k0, loss = carbon kept in a standing dead tree at the fire and its loss rate (1/yr)\n"); print(x)
cat("\nBy year since the fire, high severity, all types, West: share of killed carbon standing, and carbon kept in the standing dead\n")
print(t[sev == "high (>=75%)" & killed == TRUE, .(conds = uniqueN(paste(PLT_CN, CONDID)), standing = round(sum(c0[fate == "standing dead"]) / sum(c0), 2), kept = round(sum(c1[fate == "standing dead"]) / sum(c0[fate == "standing dead"]), 2)), by = since][order(since)])
cat("\nKilled share by year since the fire (delayed mortality), medium and low\n")
print(dcast(t[sev != "high (>=75%)", .(killed = round(sum(c0[killed]) / sum(c0), 2)), by = .(sev, yrs = cut(since, c(-1, 2, 5, 10)))], sev ~ yrs, value.var = "killed"))
fwrite(r, file.path(out, "fire-flow-fit.csv"))
