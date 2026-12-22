# =============================================================================
# 32-library-fire-compare.R - the Yellowstone copy: old fire flows (Build 14, Historical 15) against new (Build 17, Historical 19)
# =============================================================================
# Decay calibration, flows by group and year (emission, NPP, NEP, NBP) and stocks by group and year, 1985-1995. Read-only.
# Usage: Rscript dev/fia/32-library-fire-compare.R [old historical] [new historical] [old build] [new build]
# =============================================================================
suppressPackageStartupMessages({ library(DBI); library(data.table) })
pkg <- local({ d <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); while (!file.exists(file.path(d, "package.xml")) && dirname(d) != d) d <- dirname(d); d })
a <- as.integer(commandArgs(TRUE)); a <- c(a, c(15L, 19L, 14L, 17L)[(length(a) + 1):4]); HO <- a[1]; HN <- a[2]; BO <- a[3]; BN <- a[4]
con <- dbConnect(RSQLite::SQLite(), sprintf("file:%s?mode=ro&immutable=1", file.path(pkg, "dev/libs/Yellowstone fire test.ssim")), flags = RSQLite::SQLITE_RO); q <- function(s) as.data.table(dbGetQuery(con, s))
options(width = 220)
cal <- q(sprintf("SELECT o.ScenarioId, c.Name type, o.ReturnInterval ri, o.SnagDecayMultiplier snag, o.DownWoodDecayMultiplier cwd, o.FineWoodyDecayMultiplier fwd, o.LitterDecayMultiplier litter, o.DuffDecayMultiplier duff, o.SoilDecayMultiplier soil, o.MeasuredPlots mp FROM lucasCore_OutputDecayCalibration o JOIN stsim_StateClass c ON c.StateClassId = o.StateClassId WHERE o.ScenarioId IN (%d, %d)", BO, BN))
cat("A. Decay multipliers, old -> new (forest types with measured plots)\n")
w <- dcast(melt(cal[mp > 0], id.vars = c("ScenarioId", "type", "ri", "mp")), type + ri + mp + variable ~ ScenarioId, value.var = "value"); setnames(w, as.character(c(BO, BN)), c("old", "new"))
print(dcast(w[, .(type = sub("Forest: | Group", "", sub(" Group", "", type)), variable, v = sprintf("%.2f -> %.2f", old, new))], type ~ variable, value.var = "v"))
tb <- q("SELECT name FROM sqlite_master WHERE name LIKE 'stsim_Output%'")$name
fl <- q(sprintf("SELECT f.ScenarioId, f.Timestep, g.Name grp, SUM(f.Amount) amt FROM stsim_OutputFlow f JOIN stsim_FlowGroup g ON g.FlowGroupId = f.FlowGroupId WHERE f.ScenarioId IN (%d, %d) AND f.Timestep <= 1995 GROUP BY f.ScenarioId, f.Timestep, g.Name", HO, HN))
st <- q(sprintf("SELECT s.ScenarioId, s.Timestep, g.Name grp, SUM(s.Amount) amt FROM stsim_OutputStock s JOIN stsim_StockGroup g ON g.StockGroupId = s.StockGroupId WHERE s.ScenarioId IN (%d, %d) AND s.Timestep <= 1995 GROUP BY s.ScenarioId, s.Timestep, g.Name", HO, HN))
dbDisconnect(con)
cat("\nFlow groups:", paste(sort(unique(fl$grp)), collapse = " | "), "\n\nStock groups:", paste(sort(unique(st$grp)), collapse = " | "), "\n")
tab <- function(d, g, scale = 1e6) { x <- dcast(d[grp == g], Timestep ~ ScenarioId, value.var = "amt"); setnames(x, as.character(c(HO, HN)), c("old", "new")); x[, .(year = Timestep, old = round(old / scale, 3), new = round(new / scale, 3), new_over_old = round(new / old, 2))] }
for (g in intersect(c("LULC: Emission", "LULC: Emission [Type]", "NPP", "NEP", "NBP", "Rh"), unique(fl$grp))) { cat("\nB. Flow,", g, "(Tg C per year)\n"); print(tab(fl, g)) }
for (g in grep("Live|Standing|Down|Litter|Soil|Total|DOM$|Ecosystem", sort(unique(st$grp)), value = TRUE)) { cat("\nC. Stock,", g, "(Tg C)\n"); print(tab(st, g)[year %in% c(1985, 1987, 1988, 1989, 1992, 1995)]) }
