# =============================================================================
# 26-fire-budget.R - where the live aboveground carbon of a burned stand is found at the next FIA visit: a tree-by-tree budget
# =============================================================================
# The model's high-severity fire sent to the atmosphere whatever 14-fire-snag-share.R did not find standing (50-67% of stem carbon in
# the Sierra Nevada types); field studies measure 1-3% of live wood consumed (Harmon and others, 2022). 08 and 25 compared condition
# totals (snags after / live before) and left over 40% of the wood in no pool. This follows each tree instead. Eleven western states,
# remeasured conditions with a recorded fire (DSTRBCD 30-32) between the two visits. Every tree alive at the visit before the fire
# (PREV_STATUS_CD 1, linked by PREV_TRE_CN, diameter >= 5 in) is given its carbon then (C0 = CARBON_AG x TPA_UNADJ at the previous
# visit) and its fate now:
#   live           STATUSCD 1
#   standing dead  STATUSCD 2, STANDING_DEAD_CD 1; its carbon now (C1) over C0 is what FIA still counts of it (decay class, broken top,
#                  bark and branch loss, and whatever the fire consumed)
#   dead and down  STATUSCD 2, STANDING_DEAD_CD 0: fallen or consumed, no carbon recorded
#   cut            STATUSCD 3: removed (salvage)
#   other          no status / not relocated
# Fire severity of a condition is taken from the trees: the share of C0 (cut trees left out) not alive now - high >= 0.75, medium
# 0.25-0.75, low < 0.25. Also: down logs and fine woody debris gained (conditions with down woody material at both visits) and the
# pre-fire carbon in saplings (1-5 in), which FIA does not tally once dead. Writes dev/fia/out-fire-budget/. Read-only.
# Usage: Rscript dev/fia/26-fire-budget.R
# =============================================================================
pkg <- local({ d <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); while (!file.exists(file.path(d, "package.xml")) && dirname(d) != d) d <- dirname(d); d })   # the package folder
suppressPackageStartupMessages(library(data.table))
dm <- file.path(Sys.getenv("LUCAS_DATA_HOME", "F:/lucas-master/Data Sources"), "FIA/DataMart"); out <- file.path(pkg, "dev/fia/out-fire-budget"); dir.create(out, showWarnings = FALSE)
STATES <- c("CA", "OR", "WA", "ID", "MT", "NV", "AZ", "NM", "UT", "CO", "WY"); MG <- 0.000453592 * 2.471   # lb/acre -> Mg/ha
SIERRA <- c(`370` = "California Mixed Conifer", `260` = "Fir/Spruce/Mountain Hemlock", `220` = "Ponderosa Pine", `920` = "Western Oak")
rd <- function(tab, sel, chr) rbindlist(lapply(STATES, function(s) { f <- file.path(dm, sprintf("%s_%s.csv", s, tab)); if (file.exists(f)) fread(f, select = sel, colClasses = list(character = chr))[, st := s] }))
pl <- rd("PLOT", c("CN", "PREV_PLT_CN", "MEASYEAR"), c("CN", "PREV_PLT_CN"))
cd <- rd("COND", c("PLT_CN", "CONDID", "COND_STATUS_CD", "CONDPROP_UNADJ", "STDAGE", "FORTYPCD", paste0("DSTRBCD", 1:3), paste0("DSTRBYR", 1:3), paste0("TRTCD", 1:3), paste0("TRTYR", 1:3)), "PLT_CN")
ft <- fread(file.path(dm, "REFERENCE", "REF_FOREST_TYPE.csv"), select = c("VALUE", "TYPGRPCD", "MEANING"))

# conditions with a fire between the previous visit and this one
h <- merge(cd, pl[, .(PLT_CN = CN, prev = PREV_PLT_CN, year = MEASYEAR)], by = "PLT_CN")[!is.na(prev) & nzchar(prev)]
h <- merge(h, pl[, .(prev = CN, prev_year = MEASYEAR)], by = "prev")
fy <- rbindlist(lapply(1:3, function(i) h[get(paste0("DSTRBCD", i)) %in% 30:32, .(PLT_CN, CONDID, fire_year = get(paste0("DSTRBYR", i)), code = get(paste0("DSTRBCD", i)))]))
fy <- merge(fy, h[, .(PLT_CN, CONDID, prev, year, prev_year, st)], by = c("PLT_CN", "CONDID"))[!is.na(fire_year) & fire_year > prev_year & fire_year <= year]
fy <- fy[, .(fire_year = max(fire_year), crown = any(code == 32)), by = .(PLT_CN, CONDID, prev, year, prev_year, st)]
cut <- rbindlist(lapply(1:3, function(i) h[get(paste0("TRTCD", i)) %in% 10, .(PLT_CN, CONDID, cut_year = get(paste0("TRTYR", i)))]))
fy <- merge(fy, cut[, .(cut_year = max(cut_year, na.rm = TRUE)), by = .(PLT_CN, CONDID)], by = c("PLT_CN", "CONDID"), all.x = TRUE)
fy[, `:=`(salvage = !is.na(cut_year) & cut_year >= fire_year & cut_year <= year, since = year - fire_year)]
eco <- unique(readRDS(file.path(dm, "fia-conditions.rds"))$cond[, .(plt_cn, ecodiv)], by = "plt_cn")
fy[, ecodiv := eco$ecodiv[match(PLT_CN, eco$plt_cn)]]
pc <- cd[, .(prev = PLT_CN, CONDID, ftype0 = FORTYPCD)]   # forest type before the fire (same condition number at the previous visit)
fy <- merge(fy, pc, by = c("prev", "CONDID"), all.x = TRUE)[, grp := ft$TYPGRPCD[match(ftype0, ft$VALUE)]]
cat(sprintf("Remeasured conditions with a fire between visits: %d (%d states); with a cutting recorded after the fire: %d\n", nrow(fy), uniqueN(fy$st), sum(fy$salvage)))

# trees: now, and at the previous visit
tr <- rd("TREE", c("CN", "PLT_CN", "PREV_TRE_CN", "CONDID", "STATUSCD", "DIA", "STANDING_DEAD_CD", "PREV_STATUS_CD", "TPA_UNADJ", "CARBON_AG", "DECAYCD", "AGENTCD"), c("CN", "PLT_CN", "PREV_TRE_CN"))
now <- tr[PLT_CN %in% fy$PLT_CN & !is.na(PREV_TRE_CN) & nzchar(PREV_TRE_CN)]
bef <- tr[PLT_CN %in% fy$prev, .(PREV_TRE_CN = CN, dia0 = DIA, status0 = STATUSCD, c0 = CARBON_AG * TPA_UNADJ * MG, tpa0 = TPA_UNADJ)]
t <- merge(now, bef, by = "PREV_TRE_CN")[status0 == 1 & !is.na(c0) & c0 > 0]
t <- merge(t, fy, by = c("PLT_CN", "CONDID"))
t[, fate := fifelse(STATUSCD == 1, "live", fifelse(STATUSCD == 2 & STANDING_DEAD_CD %in% 1, "standing dead", fifelse(STATUSCD == 2, "dead and down", fifelse(STATUSCD == 3, "cut", "other"))))]
t[, c1 := fifelse(fate %in% c("live", "standing dead") & !is.na(CARBON_AG), CARBON_AG * fifelse(is.na(TPA_UNADJ), tpa0, TPA_UNADJ) * MG, 0)]
sap <- t[dia0 < 5, .(sap0 = sum(c0)), by = .(PLT_CN, CONDID)]; t5 <- t[dia0 >= 5]
# severity of the condition from its trees
cs <- t5[, .(C0 = sum(c0), dead = sum(c0[fate %in% c("standing dead", "dead and down", "other")]) / max(sum(c0[fate != "cut"]), 1e-9), cutshare = sum(c0[fate == "cut"]) / sum(c0), trees = .N), by = .(PLT_CN, CONDID)]
cs <- merge(cs, sap, by = c("PLT_CN", "CONDID"), all.x = TRUE)[is.na(sap0), sap0 := 0][C0 > 5]
cs[, sev := cut(dead, c(-1, 0.25, 0.75, 1.01), c("low (<25% killed)", "medium (25-75%)", "high (>=75%)"))]
t5 <- merge(t5, cs[, .(PLT_CN, CONDID, sev, dead, C0)], by = c("PLT_CN", "CONDID"))
saveRDS(list(trees = t5, cond = merge(cs, fy, by = c("PLT_CN", "CONDID"))), file.path(out, "fire-budget.rds"))
C <- merge(cs, fy, by = c("PLT_CN", "CONDID"))

budget <- function(d, by) { b <- d[, .(c0 = sum(c0), c1 = sum(c1), trees = .N), by = c(by, "fate")]
  tot <- d[, .(conds = uniqueN(paste(PLT_CN, CONDID)), trees_all = .N, C0_total = sum(c0)), by = by]; b <- merge(b, tot, by = by)[, share := c0 / C0_total]
  w <- dcast(b, as.formula(paste(paste(by, collapse = "+"), "+conds+trees_all~fate")), value.var = "share", fill = 0)
  for (k in c("live", "standing dead", "dead and down", "cut", "other")) if (!k %in% names(w)) w[, (k) := 0]
  sn <- b[fate == "standing dead", .(snag_kept = c1 / c0), by = by]; w <- merge(w, sn, by = by, all.x = TRUE)
  w[, snag_carbon_now := `standing dead` * snag_kept][] }
show <- function(w, by) { v <- c(by, "conds", "trees_all", "live", "standing dead", "dead and down", "cut", "other", "snag_kept", "snag_carbon_now")
  x <- copy(w)[, ..v]; for (k in setdiff(v, c(by, "conds", "trees_all"))) x[, (k) := round(get(k), 2)]; print(x) }
options(width = 240)
cat("\nA. All western conditions, by severity class: share of the pre-fire live carbon (trees >= 5 in) by fate at the next visit;\n   snag_kept = carbon FIA records for the standing dead now / their carbon before; snag_carbon_now = standing dead x snag_kept\n")
A <- budget(t5, "sev"); show(A[order(sev)], "sev")
cat("\nB. High severity, by whether a cutting was recorded after the fire\n"); B <- budget(t5[sev == "high (>=75%)"], "salvage"); show(B, "salvage")
cat("\nC. High severity, no cutting recorded, by years since the fire\n")
t5[, yrs := cut(since, c(-1, 2, 5, 10, 30), c("0-2", "3-5", "6-10", ">10"))]; Cy <- budget(t5[sev == "high (>=75%)" & !salvage], "yrs"); show(Cy[order(yrs)], "yrs")
cat("\nD. High severity, no cutting recorded, by diameter before the fire (in)\n")
t5[, dcl := cut(dia0, c(4.9, 10, 20, 30, 200), c("5-10", "10-20", "20-30", ">30"))]; Dd <- budget(t5[sev == "high (>=75%)" & !salvage], "dcl"); show(Dd[order(dcl)], "dcl")
cat("\nE. High severity, no cutting recorded, Sierra Nevada types in the Mediterranean Mountains (M260) and each type over the West\n")
t5[, type := SIERRA[as.character(grp)]]
E1 <- budget(t5[sev == "high (>=75%)" & !salvage & ecodiv == "M260" & !is.na(type)], "type")[, region := "M260"]; E2 <- budget(t5[sev == "high (>=75%)" & !salvage & !is.na(type)], "type")[, region := "West"]
E <- rbind(E1, E2, fill = TRUE); show(E[order(region, type)], c("region", "type"))
cat("\nF. High severity, no cutting recorded, by forest type group over the West (20 conditions or more)\n")
t5[, gname := sub(" group$", "", ft$MEANING[match(grp * 1L, ft$VALUE)])][is.na(gname), gname := as.character(grp)]
Fg <- budget(t5[sev == "high (>=75%)" & !salvage], c("grp"))[conds >= 20]; show(Fg[order(-conds)], "grp")
cat("\nG. Medium and low severity, no cutting recorded, Sierra Nevada types over the West\n")
G <- budget(t5[sev != "high (>=75%)" & !salvage & !is.na(type)], c("sev", "type")); show(G[order(sev, type)], c("sev", "type"))

# saplings, and down wood gained
cat("\nH. Pre-fire live carbon in saplings (1-5 in; not tallied once dead) as a share of all pre-fire live tree carbon, by severity\n")
print(C[, .(conds = .N, mean_C0 = round(mean(C0), 1), sapling_share = round(sum(sap0) / sum(C0 + sap0), 3), cut_share = round(sum(cutshare * C0) / sum(C0), 3)), by = sev][order(sev)])
dw <- readRDS(file.path(dm, "fia-deadwood.rds"))$dwm[, .(plt_cn, condid, cwd, fwd, floor = litter + duff)]
D <- merge(C, dw[, .(PLT_CN = plt_cn, CONDID = condid, cwd, fwd, floor)], by = c("PLT_CN", "CONDID"))
D <- merge(D, dw[, .(prev = plt_cn, CONDID = condid, cwd_b = cwd, fwd_b = fwd, floor_b = floor)], by = c("prev", "CONDID"))
dws <- function(d, by) d[!is.na(cwd) & !is.na(cwd_b) & !is.na(fwd) & !is.na(fwd_b)][, .(conds = .N, C0 = round(mean(C0), 1), logs_before = round(mean(cwd_b), 1), logs_after = round(mean(cwd), 1), logs_gained_share = round(sum(cwd - cwd_b) / sum(C0), 3),
                             fwd_gained_share = round(sum(fwd - fwd_b) / sum(C0), 3), floor_kept = round(sum(floor, na.rm = TRUE) / sum(floor_b, na.rm = TRUE), 2),
                             tree_down_share = round(sum(C0 * 0 + 1 * 0), 2)), by = by][, tree_down_share := NULL][]
cat("\nI. Down wood at both visits (Mg C/ha; shares of the pre-fire live carbon of trees >= 5 in), no cutting recorded, by severity and years since the fire\n")
D[, yrs := cut(since, c(-1, 5, 30), c("0-5", "6+"))]; I <- dws(D[salvage == FALSE], c("sev", "yrs")); print(I[order(sev, yrs)])
fwrite(rbind(cbind(table = "A", A), cbind(table = "B", B), cbind(table = "C", Cy), cbind(table = "D", Dd), cbind(table = "E", E), cbind(table = "F", Fg), cbind(table = "G", G), fill = TRUE), file.path(out, "fire-budget.csv"))
fwrite(I, file.path(out, "fire-budget-downwood.csv"))
