# =============================================================================
# 29-burned-stand-size.R - why the model's snags after high-severity fire run about twice FIA's: the size of the stand that burns
# =============================================================================
# 28-fire-flow-cell-test.R: with 92% of stem carbon left standing, mixed conifer holds 107 Mg C/ha of snags 0-5 years after a fire of the
# stand at its return interval; FIA's plots after high-severity fire hold 38. From the tree budget (26-fire-budget.R), per forest type in
# the Mediterranean Mountains (M260), conditions burned at high severity (>= 75% of live carbon killed): the live aboveground carbon
# before the fire (trees >= 5 in, per hectare of the condition: TPA / CONDPROP_UNADJ), its distribution, the stand age before the fire,
# the carbon standing dead after, with and without a cutting recorded after the fire. Against the model's stand at the return interval
# (dev/fia/out-fire-budget/cell-test.csv). Read-only.
# Usage: Rscript dev/fia/29-burned-stand-size.R
# =============================================================================
pkg <- local({ d <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); while (!file.exists(file.path(d, "package.xml")) && dirname(d) != d) d <- dirname(d); d })
suppressPackageStartupMessages(library(data.table)); out <- file.path(pkg, "dev/fia/out-fire-budget")
dm <- file.path(Sys.getenv("LUCAS_DATA_HOME", "F:/lucas-master/Data Sources"), "FIA/DataMart")
b <- readRDS(file.path(out, "fire-budget.rds")); t <- b$trees[ecodiv == "M260" & sev == "high (>=75%)"]
TYPES <- c(`370` = "California Mixed Conifer", `260` = "Fir/Spruce/Mountain Hemlock", `220` = "Ponderosa Pine", `920` = "Western Oak")
cd <- rbindlist(lapply(c("CA", "OR", "NV"), function(s) fread(file.path(dm, paste0(s, "_COND.csv")), select = c("PLT_CN", "CONDID", "CONDPROP_UNADJ", "STDAGE", "COND_STATUS_CD"), colClasses = list(character = "PLT_CN"))))
t <- merge(t, cd[, .(PLT_CN, CONDID, prop = CONDPROP_UNADJ)], by = c("PLT_CN", "CONDID"), all.x = TRUE)
t <- merge(t, cd[, .(prev = PLT_CN, CONDID, age0 = STDAGE, prop0 = CONDPROP_UNADJ)], by = c("prev", "CONDID"), all.x = TRUE)
k <- t[!is.na(prop) & prop > 0, .(C0 = sum(c0) / prop[1], snag = sum(c1[fate == "standing dead"]) / prop[1], stand = sum(c0[fate == "standing dead"]) / sum(c0), age0 = age0[1], prop = prop[1], prop0 = prop0[1]),
       by = .(PLT_CN, CONDID, grp, since, salvage)][, type := TYPES[as.character(grp)]][!is.na(type)]
k[, yrs := cut(since, c(-1, 5, 10, 30), c("0-5", "6-10", "11+"))]
m <- fread(file.path(out, "cell-test.csv"))
mod <- m[part == "D" & table == "new" & stand_age != 60, .(type, model_age = stand_age, model_C0 = live_agwood_stock)]
ms <- m[part == "C", .(type, yrs = years, model_snags_new = snags_new, plots07 = plots, FIA07 = snags_FIA)]
options(width = 220)
cat("A. The stand that burned (M260, high severity): live aboveground carbon before the fire, Mg C/ha, FIA conditions against the model's stand at its return interval\n")
A <- k[, .(conds = .N, salvaged = sum(salvage), mean_C0 = mean(C0), median_C0 = median(C0), q25 = quantile(C0, .25), q75 = quantile(C0, .75), median_age = as.numeric(median(age0[age0 > 0], na.rm = TRUE)), share_whole_cond = mean(prop > 0.95)), by = type]
A <- merge(A, mod, by = "type"); A[, model_over_FIA := model_C0 / mean_C0]; print(A[, lapply(.SD, function(z) if (is.numeric(z)) round(z, 2) else z)])
cat("\nB. Snags after the fire, Mg C/ha: FIA tree tally (no cutting / cutting recorded) against the model (new flows) and against the model scaled to FIA's burned stand\n")
B <- k[, .(conds = .N, FIA_snags = mean(snag), FIA_C0 = mean(C0), snag_over_C0 = sum(snag) / sum(C0)), by = .(type, yrs, salvage)]
B <- dcast(B, type + yrs ~ ifelse(salvage, "cut", "nocut"), value.var = c("conds", "FIA_snags", "FIA_C0", "snag_over_C0"))
B <- merge(B, ms, by = c("type", "yrs"), all.x = TRUE); B <- merge(B, mod, by = "type")
B[, `:=`(model_over_own_C0 = model_snags_new / model_C0, model_scaled = model_snags_new / model_C0 * FIA_C0_nocut)]
print(B[order(type, yrs), .(type, yrs, conds_nocut, conds_cut, FIA_C0_nocut = round(FIA_C0_nocut), FIA_snags_nocut = round(FIA_snags_nocut, 1), FIA_snags_cut = round(FIA_snags_cut, 1), FIA07 = round(FIA07, 1), model_snags_new = round(model_snags_new, 1),
                                snag_share_FIA = round(snag_over_C0_nocut, 2), snag_share_model = round(model_over_own_C0, 2), model_scaled_to_FIA_stand = round(model_scaled, 1))])
fwrite(A, file.path(out, "burned-stand-size.csv")); fwrite(B, file.path(out, "burned-stand-snags.csv"))
