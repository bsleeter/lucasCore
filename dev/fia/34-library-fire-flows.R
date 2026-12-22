# =============================================================================
# 34-library-fire-flows.R - the Yellowstone copy: where each pool's carbon went in the 1988 high-severity fires, old and new flows
# =============================================================================
# The old run (Historical 15) and the new (19) differ in forest area, stand age and starting stocks, so totals do not compare. The
# shares do: of the carbon that left each pool in forest cells burned at high severity in 1988, the part to each destination. Read-only.
# Usage: Rscript dev/fia/34-library-fire-flows.R
# =============================================================================
suppressPackageStartupMessages({ library(DBI); library(data.table) })
pkg <- local({ d <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); while (!file.exists(file.path(d, "package.xml")) && dirname(d) != d) d <- dirname(d); d })
con <- dbConnect(RSQLite::SQLite(), sprintf("file:%s?mode=ro&immutable=1", file.path(pkg, "dev/libs/Yellowstone fire test.ssim")), flags = RSQLite::SQLITE_RO); q <- function(s) as.data.table(dbGetQuery(con, s)); options(width = 220)
cat("stsim_OutputFlow columns:", paste(dbGetQuery(con, "PRAGMA table_info(stsim_OutputFlow)")$name, collapse = ", "), "\n")
f <- q("SELECT o.ScenarioId s, o.Timestep y, sc.Name cls, tt.Name fire, a.Name fr, b.Name tt, g.Name grp, SUM(o.Amount) amt FROM stsim_OutputFlow o
        JOIN stsim_FlowGroup g ON g.FlowGroupId = o.FlowGroupId LEFT JOIN stsim_StateClass sc ON sc.StateClassId = o.FromStateClassId LEFT JOIN stsim_TransitionType tt ON tt.TransitionTypeId = o.TransitionTypeId
        LEFT JOIN stsim_StockType a ON a.StockTypeId = o.FromStockTypeId LEFT JOIN stsim_StockType b ON b.StockTypeId = o.ToStockTypeId
        WHERE o.ScenarioId IN (15, 19) AND o.Timestep = 1988 AND tt.Name LIKE 'Fire%' GROUP BY 1, 2, 3, 4, 5, 6, 7"); dbDisconnect(con)
cat("rows", nrow(f), "; fire types:", paste(unique(f$fire), collapse = " | "), "\n"); f <- f[grepl("\\[Type\\]$", grp)]   # one flow type each, no group twice
f[, to := fifelse(grepl("^Atmosphere", tt), "Atmosphere", sub("^DOM: ", "", tt))][, from := sub("^Biomass: |^DOM: ", "", fr)]
for (sev in c("Fire: High Severity", "Fire: Medium Severity", "Fire: Low Severity")) { z <- f[fire == sev & grepl("^Forest: ", cls), .(TgC = sum(amt) / 1e6), by = .(s, from, to)]; if (!nrow(z)) next
  z[, share := round(TgC / sum(TgC), 3), by = .(s, from)]; w <- dcast(z, from + to ~ s, value.var = c("TgC", "share")); setnames(w, c("from", "to", "TgC_old", "TgC_new", "share_old", "share_new"))
  cat("\n", sev, ", forest classes, 1988: carbon leaving each pool by destination (share of what left the pool in the fire)\n", sep = ""); print(w[order(match(from, c("Merchantable", "Other Wood", "Foliage", "Coarse Root", "Fine Root")), from, to)][, .(from, to, TgC_old = round(TgC_old, 3), TgC_new = round(TgC_new, 3), share_old, share_new)], nrows = 200)
  t <- z[, .(TgC = sum(TgC)), by = .(s, live = from %in% c("Merchantable", "Other Wood", "Foliage", "Coarse Root", "Fine Root"), to = fifelse(to == "Atmosphere", "emitted", "moved"))]; cat("\nTotals (Tg C):\n"); print(dcast(t, live + to ~ s, value.var = "TgC")) }
