# =============================================================================
# 30-postfire-type-bias.R - why 07-young-stand-replacing.R found so few snags after high-severity fire: it classed plots by the forest
# type AFTER the fire. Rebuilds 07's selection (M260, 0-5 years after) and looks at each condition's visit before the fire: of 132
# mixed conifer stands that burned, 36 are still typed mixed conifer afterwards (the ones with survivors: 84 Mg C/ha live, 50 snags);
# 61 became nonstocked (79 snags). By the type before the fire the mean is 70 Mg C/ha, not 38. Read-only.
# Usage: Rscript dev/fia/30-postfire-type-bias.R
# =============================================================================
suppressPackageStartupMessages(library(data.table)); dm <- "F:/lucas-master/Data Sources/FIA/DataMart"
w <- unique(fread(file.path(dm, "CA_COND_DWM_CALC.csv"), select = c("PLT_CN", "CONDID"), colClasses = list(character = "PLT_CN")))
cd <- fread(file.path(dm, "CA_COND.csv"), select = c("PLT_CN", "CONDID", "COND_STATUS_CD", "CONDPROP_UNADJ", "STDAGE", "FORTYPCD", paste0("DSTRBCD", 1:3), paste0("DSTRBYR", 1:3), paste0("TRTCD", 1:3), paste0("TRTYR", 1:3)), colClasses = list(character = "PLT_CN"))
pl <- fread(file.path(dm, "CA_PLOT.csv"), select = c("CN", "PREV_PLT_CN", "MEASYEAR", "STATECD", "UNITCD", "COUNTYCD", "PLOT"), colClasses = list(character = c("CN", "PREV_PLT_CN")))[, loc := paste(STATECD, UNITCD, COUNTYCD, PLOT)]
ft <- fread(file.path(dm, "REFERENCE", "REF_FOREST_TYPE.csv"), select = c("VALUE", "TYPGRPCD"))
cache <- readRDS(file.path(dm, "fia-conditions.rds"))$cond[statecd == 6, .(plt_cn, condid, ecodiv, standing = c_ag_standing_dead_trees_short_tons_per_acre * 2.2417, live = c_ag_all_live_trees_short_tons_per_acre * 2.2417)]
h <- merge(cd, pl[, .(CN, loc, MEASYEAR, PREV_PLT_CN)], by.x = "PLT_CN", by.y = "CN")
ev <- unique(rbindlist(lapply(1:3, function(i) rbind(h[get(paste0("DSTRBCD", i)) %in% 30:32 & get(paste0("DSTRBYR", i)) %between% c(1900, 2030), .(loc, year = get(paste0("DSTRBYR", i)), kind = "fire", crown = get(paste0("DSTRBCD", i)) == 32)],
  h[get(paste0("TRTCD", i)) %in% 10 & get(paste0("TRTYR", i)) %between% c(1900, 2030), .(loc, year = get(paste0("TRTYR", i)), kind = "cut", crown = FALSE)]))))
x <- merge(merge(w, h[COND_STATUS_CD == 1], by = c("PLT_CN", "CONDID")), cache, by.x = c("PLT_CN", "CONDID"), by.y = c("plt_cn", "condid"))
x[, grp := ft$TYPGRPCD[match(FORTYPCD, ft$VALUE)]]; x <- x[ecodiv == "M260"]
m <- merge(x[, .(PLT_CN, CONDID, loc, MEASYEAR)], ev[kind == "fire"], by = "loc", allow.cartesian = TRUE)[year <= MEASYEAR][, ys := MEASYEAR - year][, .SD[ys == min(ys)][, .(since = ys[1], crown = any(crown), fy = year[1])], by = .(PLT_CN, CONDID)]
x <- merge(x, m, by = c("PLT_CN", "CONDID")); mc <- merge(x[, .(PLT_CN, CONDID, loc, MEASYEAR)], ev[kind == "cut"], by = "loc", allow.cartesian = TRUE)[, .(cut_after = any(year <= MEASYEAR)), by = .(PLT_CN, CONDID)]
x <- merge(x, mc, by = c("PLT_CN", "CONDID"), all.x = TRUE)
x[, hs := since <= 5 & (crown %in% TRUE | (!is.na(STDAGE) & STDAGE <= since + 5))]; s <- x[hs == TRUE]
# the visit before: live carbon and forest type then
pc <- cache[, .(PREV_PLT_CN = plt_cn, CONDID = condid, live0 = live, stand0 = standing)]; s <- merge(s, pc, by = c("PREV_PLT_CN", "CONDID"), all.x = TRUE)
s <- merge(s, cd[, .(PREV_PLT_CN = PLT_CN, CONDID, grp0 = ft$TYPGRPCD[match(FORTYPCD, ft$VALUE)])], by = c("PREV_PLT_CN", "CONDID"), all.x = TRUE)
s <- merge(s, pl[, .(PREV_PLT_CN = CN, y0 = MEASYEAR)], by = "PREV_PLT_CN", all.x = TRUE)[, prefire := !is.na(y0) & y0 < fy]
cat("07's selection, M260, 0-5 yr after high-severity fire, by the forest type AFTER the fire:\n")
print(s[grp %in% c(370, 260, 220, 920), .(conds = .N, snags = round(mean(standing), 1), live_now = round(mean(live), 1), with_prefire_visit = sum(prefire), live_before = round(mean(live0[prefire]), 1),
        snags_where_prefire = round(mean(standing[prefire]), 1), snags_no_prefire = round(mean(standing[!prefire]), 1), cut_recorded = sum(cut_after %in% TRUE)), by = grp])
cat("\nThe same conditions with a pre-fire visit, by the forest type BEFORE the fire (and what type they are after):\n")
print(s[prefire == TRUE & grp0 %in% c(370, 260, 220, 920), .(conds = .N, live_before = round(mean(live0), 1), snags = round(mean(standing), 1), still_same_type = round(mean(grp == grp0), 2), nonstocked_or_other = sum(grp != grp0)), by = grp0])
cat("\nMixed conifer after the fire: where its conditions came from\n"); print(s[grp == 370 & prefire == TRUE, .N, by = grp0][order(-N)])
cat("\nAll hs conditions 0-5 yr with a pre-fire visit, pre-fire type 370: post-fire type\n"); print(s[prefire == TRUE & grp0 == 370, .(.N, snags = round(mean(standing), 1), live0 = round(mean(live0), 1)), by = grp][order(-N)])
