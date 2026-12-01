# the dynamic test (result given) against the record (38), the original run (46) and the static test (56): patch statistics, mix,
# burned area, and the high-severity share by time since fire and by cover in each run (every iteration, its own fire history)
# Usage: Rscript analyze-dyn.R <result id>
source("patch-stats.R"); suppressPackageStartupMessages(library(DBI)); rid <- as.integer(commandArgs(TRUE)[1])
mapsall <- function(s) { f <- list.files(dd(s), "^tg_353[.]it[0-9]+[.]ts[0-9]+[.]tif$", full.names = TRUE)
  data.table(File = f, It = as.integer(regmatches(basename(f), regexpr("(?<=[.]it)[0-9]+", basename(f), perl = TRUE))), Year = as.integer(regmatches(basename(f), regexpr("[0-9]{4}(?=[.]tif$)", basename(f), perl = TRUE))))[order(It, Year)] }
con <- dbConnect(RSQLite::SQLite(), L, flags = RSQLite::SQLITE_RO); sc <- as.data.table(dbGetQuery(con, "SELECT Id, Name FROM stsim_StateClass"))
stf <- function(s) as.data.table(dbGetQuery(con, sprintf("SELECT Iteration It, Timestep Year, Filename FROM stsim_OutputSpatialState WHERE ScenarioId = %d", s)))
Hf <- maps(38); last0 <- rep(NA_integer_, 598976); for (y in sort(as.integer(names(Hf)))) last0[values(rast(Hf[[as.character(y)]]), mat = FALSE) %in% c(300, 301, 302)] <- y
tsfc <- function(t) cut(pmin(t, 40), c(-1, 10, 20, 39, 40), labels = c("0-10", "11-20", "21-39", "none"))
one_run <- function(s, lab) { m <- mapsall(s); SF <- stf(s); P <- list(); C <- list()
  for (it in unique(m$It)) { last <- last0
    for (j in which(m$It == it)) { y <- m$Year[j]; r <- rast(m$File[j]); v <- values(r, mat = FALSE); i <- which(v %in% c(300, 301, 302))
      if (length(i)) { x <- stats_of(r); x[, `:=`(It = it, Year = y)]; P[[length(P) + 1]] <- x
        sf <- SF[It == it & Year == y - 1L, Filename]; cls <- if (length(sf)) sc$Name[match(values(rast(file.path(paste0(L, ".data"), sprintf("Scenario-%d", s), "stsim_OutputSpatialState", basename(sf))), mat = FALSE)[i], sc$Id)] else NA
        C[[length(C) + 1]] <- data.table(H = v[i] == 300, TSF = tsfc(ifelse(is.na(last[i]), 40L, y - last[i])), Cover = sub(":.*", "", cls), Type = cls) }
      last[v %in% c(300, 301, 302)] <- y } }
  list(s = summ(rbindlist(P), lab), c = rbindlist(C)[, Run := lab], p = rbindlist(P)) }
R46 <- one_run(46, "Original (46)"); R56 <- one_run(64, "Dynamic + reburn (64)"); RN <- one_run(rid, sprintf("Calibrated (%d)", rid)); dbDisconnect(con)
base <- readRDS("stats-base.rds"); FDd <- readRDS("fuels-data.rds")
rec <- FDd[, .(H = Sev == "High", TSF = TSFc, Cover, Type)][, Run := "Record (38)"]
out <- rbind(summ(base$H, "Record (38)"), R46$s, R56$s, RN$s)
w <- dcast(out, Source ~ Severity, value.var = c("SameNeighbour", "AWPatchHa", "Share"))
print(w[, .(Source, SN_H = SameNeighbour_High, SN_M = SameNeighbour_Medium, SN_L = SameNeighbour_Low, Patch_H = AWPatchHa_High, Patch_M = AWPatchHa_Medium, Share_H = Share_High, Share_M = Share_Medium, Share_L = Share_Low)], digits = 3)
ba <- function(p) p[, sum(Cells) * 9 / 100 / uniqueN(It) / uniqueN(Year)]
cat(sprintf("burned area per year: original %.0f km2, dynamic + reburn (64) %.0f, calibrated %.0f\n", ba(R46$p), ba(R56$p), ba(RN$p)))
A <- rbind(rec, R46$c, R56$c, RN$c, fill = TRUE)
cat("\nhigh-severity share by time since fire (share of burned area in that class):\n")
print(dcast(A[, .(v = round(mean(H), 3)), by = .(Run, TSF)], TSF ~ Run, value.var = "v"))
print(dcast(A[, .N, by = .(Run, TSF)][, p := round(100 * N / sum(N), 1), by = Run], TSF ~ Run, value.var = "p"))
cat("\nhigh-severity share by cover:\n"); print(dcast(A[Cover %in% c("Forest", "Shrubland", "Grassland", "Disturbed"), .(v = round(mean(H), 3)), by = .(Run, Cover)], Cover ~ Run, value.var = "v"))
cat("\nhigh-severity share, main forest types:\n"); top <- rec[Cover == "Forest", .N, by = Type][order(-N)][1:7, Type]
print(dcast(A[Type %in% top, .(v = round(mean(H), 3)), by = .(Run, Type)], Type ~ Run, value.var = "v"))
fwrite(out, sprintf("stsim-dyn-%d-stats.csv", rid)); saveRDS(A, sprintf("stsim-dyn-%d-classes.rds", rid))
