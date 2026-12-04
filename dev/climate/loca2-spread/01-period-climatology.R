# =============================================================================
# 01-period-climatology.R - LOCA2 model spread: each run's monthly climate by period, on a 0.5 degree grid and by NOAA climate region
# =============================================================================
# For every model (first member) and SSP whose monthly pr, tasmax and tasmin are in the LOCA2 folder: the monthly series is averaged
# to 0.5 degrees (8 x 8 LOCA2 cells, land cells only), then
#   - region-month series: the mean of each of the 9 NOAA climate regions and CONUS, every month 1950-2100 (cell-area weighted)
#   - period climatologies: the mean of each calendar month over 1991-2020 (historical 1991-2014 + the SSP's 2015-2020, as stage 7's
#     normal), 2041-2070 and 2071-2100, as grids
# pr in mm per month, T = (tasmax + tasmin) / 2 in C. One rds per run in <out>/runs; 02-spread.R reads them.
# Usage: Rscript dev/climate/loca2-spread/01-period-climatology.R [--loca2=<folder>] [--out=<folder>] [--workers=16]
# =============================================================================
suppressPackageStartupMessages({ library(data.table); library(terra); library(sf); library(parallel) })
a <- commandArgs(TRUE); opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), a, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
L2 <- opt("loca2", "F:/lucas-master/Data Sources/Climate/LOCA2"); OUT <- opt("out", "dev/climate/loca2-spread/out"); NW <- as.integer(opt("workers", 16))
dir.create(file.path(OUT, "runs"), recursive = TRUE, showWarnings = FALSE)
source("src/loca2.R")

# NOAA's nine climate regions of the contiguous US (Karl and Koss 1984), by state
NOAA <- list(Northwest = c("WA", "OR", "ID"), West = c("CA", "NV"), Southwest = c("UT", "CO", "AZ", "NM"),
  `Northern Rockies and Plains` = c("MT", "WY", "ND", "SD", "NE"), `Upper Midwest` = c("MN", "WI", "MI", "IA"),
  South = c("KS", "OK", "TX", "AR", "LA", "MS"), `Ohio Valley` = c("MO", "IL", "IN", "OH", "KY", "TN", "WV"),
  Southeast = c("AL", "GA", "FL", "SC", "NC", "VA"), Northeast = c("ME", "NH", "VT", "MA", "RI", "CT", "NY", "NJ", "PA", "DE", "MD", "DC"))
st <- st_read("E:/lucasData/study-area/states/tl_2009_us_state.shp", quiet = TRUE)
st$region <- NA_character_; for (r in names(NOAA)) st$region[st$STUSPS %in% NOAA[[r]]] <- r
s9 <- st[!is.na(st$region), ]
reg <- st_transform(rbind(do.call(rbind, lapply(names(NOAA), function(r) st_sf(region = r, geometry = st_union(s9[s9$region == r, ])))),
  st_sf(region = "CONUS", geometry = st_union(s9))), 4326)
saveRDS(reg, file.path(OUT, "noaa-regions.rds"))

# runs: first member of each model (lowest-numbered) with historical + the SSP
runs <- rbindlist(lapply(list.dirs(L2, recursive = FALSE, full.names = FALSE), function(g) {
  mem <- list.dirs(file.path(L2, g), recursive = FALSE, full.names = FALSE); mem <- mem[order(as.integer(sub("^r([0-9]+).*", "\\1", mem)))]
  rbindlist(lapply(c("ssp245", "ssp370", "ssp585"), function(s) { ok <- mem[vapply(mem, function(m) loca2_has_run(L2, g, m, s), TRUE)]
    if (length(ok)) data.table(gcm = g, member = ok[1], ssp = s) })) }))
fwrite(runs, file.path(OUT, "runs.csv")); cat(nrow(runs), "runs of", uniqueN(runs$gcm), "models\n")
if (length(grep("^--test", a))) runs <- runs[1]

one_run <- function(i) {
  suppressPackageStartupMessages({ library(data.table); library(terra) }); source("src/loca2.R"); terraOptions(memfrac = 0.05, progress = 0)
  g <- runs$gcm[i]; m <- runs$member[i]; s <- runs$ssp[i]; f_out <- file.path(OUT, "runs", sprintf("%s_%s_%s.rds", g, m, s))
  if (file.exists(f_out)) return(f_out)
  win <- ext(-125, -66.5, 24.3, 49.5); zones <- vect(readRDS(file.path(OUT, "noaa-regions.rds")))
  ser <- list(); clim <- list()
  for (v in c("pr", "tasmax", "tasmin")) { parts <- list()
    for (run in c("historical", s)) { fs <- loca2_best(loca2_files(L2, g, m, run, v), win)
      for (k in seq_len(nrow(fs))) { r <- crop(loca2_rast(fs$file[k]), win); tm <- time(r)
        r <- aggregate(r, 8, mean, na.rm = TRUE); time(r) <- tm; parts[[length(parts) + 1]] <- r } }
    r <- rast(parts); tm <- time(r); yy <- as.integer(format(tm, "%Y")); mo <- as.integer(format(tm, "%m")); keep <- !duplicated(paste(yy, mo))
    r <- r[[which(keep)]]; yy <- yy[keep]; mo <- mo[keep]
    if (v == "pr") { days <- as.integer(format(as.Date(paste(yy + (mo == 12), mo %% 12 + 1, 1, sep = "-")) - 1, "%d")); r <- r * (days * 86400) } else r <- r - 273.15
    # region means, cell-area weighted; CONUS = all regions together
    M <- as.matrix(extract(r, zones, fun = mean, na.rm = TRUE, weights = TRUE, ID = FALSE)); rn <- zones$region
    ser[[v]] <- data.table(region = rep(rn, ncol(M)), y = rep(yy, each = length(rn)), m = rep(mo, each = length(rn)), value = as.vector(M))
    clim[[v]] <- sapply(c(base = "1991-2020", mid = "2041-2070", late = "2071-2100"), function(p) { y0 <- as.integer(substr(p, 1, 4)); y1 <- as.integer(substr(p, 6, 9))
      w <- which(yy >= y0 & yy <= y1); x <- tapp(r[[w]], index = mo[w], fun = "mean"); names(x) <- month.abb; wrap(x) }, simplify = FALSE) }
  S <- dcast(rbindlist(ser, idcol = "var"), region + y + m ~ var, value.var = "value"); S[, T := (tasmax + tasmin) / 2]
  saveRDS(list(gcm = g, member = m, ssp = s, series = S, clim = clim), f_out); f_out }

cl <- makeCluster(NW); clusterExport(cl, c("runs", "L2", "OUT", "one_run")); clusterEvalQ(cl, setwd("F:/lucasCore"))
t0 <- Sys.time(); res <- parLapplyLB(cl, seq_len(nrow(runs)), function(i) tryCatch(one_run(i), error = function(e) paste("ERROR", runs$gcm[i], runs$ssp[i], conditionMessage(e))))
stopCluster(cl); print(unlist(res)); cat(sprintf("done in %.0f min\n", as.numeric(difftime(Sys.time(), t0, units = "mins"))))
