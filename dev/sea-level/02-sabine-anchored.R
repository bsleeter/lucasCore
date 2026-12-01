# 02-sabine-anchored.R - sea-level rise from NOAA's marsh migration maps over a refuge, measured from the start year, with a hindcast
# =============================================================================
# Revision of 01 (2026-12-01). 01 read each map at sea level above the tidal datum (1983-2001 MHHW); over Sabine NWR that put the 2024
# start on the 0.5 ft map, about 45 km2 of marsh short of the record, which shows no loss since 1985 (annual NLCD). NOAA's land surface
# is lidar flown well after the datum years and already reflects the marsh's accretion until then, so the offset from the datum is not
# the right start. Here:
#   - the start year's landscape is the 0 ft map, and each later year is read at the rise since the start, less accretion since then;
#   - areas between half-foot maps are interpolated linearly (in the model, the change between two maps would be spread over the years
#     it takes to reach the next one, not applied in one step);
#   - a hindcast applies the same rule from 1992 to 2024 (start = the record year, rise from the Sweet table) for accretion rates 0-12
#     mm a year, against the record's change in emergent wetland and open water over the same years (annual NLCD, linear trend).
# Usage: SWEET_CSV=<'SLR_TF U.S. Sea Level Projections.csv'> Rscript dev/sea-level/02-sabine-anchored.R [refuge name] [state=LA]
# =============================================================================
suppressPackageStartupMessages({ library(terra); library(sf); library(data.table) })
args <- commandArgs(TRUE); REFUGE <- if (length(args) >= 1) args[1] else "Sabine National Wildlife Refuge"; ST <- if (length(args) >= 2) args[2] else "LA"
HOME <- Sys.getenv("LUCAS_DATA_HOME", "E:/lucasData"); SWEET <- Sys.getenv("SWEET_CSV", "")
OUT <- file.path("dev", "sea-level", "out"); dir.create(OUT, showWarnings = FALSE, recursive = TRUE); TAG <- gsub("[^A-Za-z]", "", REFUGE)
START <- 2024L; YEARS <- c(START, seq(2030L, 2100L, 10L)); FT <- 0.3048; H0 <- 1992L
SCEN <- c("0.5 - MED", "1.0 - MED"); ACC_H <- seq(0, 12, 2)
NOAA <- "/vsicurl/https://chs.coast.noaa.gov/htdata/Inundation/SLR/BulkDownload/Marsh_Migration/Regional/%s/%s_MarshMigration_%02d.tif"
CLS <- c(`2` = "Developed", `3` = "Developed", `4` = "Developed", `5` = "Developed", `8` = "Upland", `13` = "Fresh woody", `14` = "Fresh woody",
         `15` = "Fresh emergent", `17` = "Salt/brackish", `18` = "Salt/brackish", `19` = "Shore", `21` = "Water")
K <- unique(CLS)

# ---- refuge, Sweet grid point ------------------------------------------------------------------------------------------------------
ref <- st_read(file.path(HOME, "study-area", "padus-units", "padus4-units.gpkg"), quiet = TRUE,
               query = sprintf("SELECT * FROM \"fws_units\" WHERE Unit_Nm = '%s'", REFUGE))
if (!nrow(ref)) stop("no PAD-US unit named ", REFUGE)
ref <- st_union(st_make_valid(ref)); ll <- st_coordinates(st_centroid(st_transform(ref, 4326)))
if (!nzchar(SWEET) || !file.exists(SWEET)) stop("set SWEET_CSV to 'SLR_TF U.S. Sea Level Projections.csv' from Sea_Level_Rise_Datasets_2022.zip")
sw <- fread(SWEET, skip = "PSMSL Site", fill = TRUE)[grepl("^grid", `PSMSL Site`) & `US Coastline Intersect (1 = yes)` == 1]
sw[, lon := Long - 360 * (Long > 180)]
gid <- sw[Scenario == SCEN[1]][which.min((Lat - ll[2])^2 + ((lon - ll[1]) * cos(ll[2] * pi / 180))^2), `PSMSL Site`]
level <- function(scen, yrs) {   # metres above the 1992 level; 1992-2005 from the table's offsets, then its decadal values
  r <- sw[`PSMSL Site` == gid & Scenario == scen]
  yc <- grep("^RSL(2005|20[2-9]0|21[0-5]0) \\(cm\\)$", names(r), value = TRUE)
  x <- c(1992L, 2000L, as.integer(substr(yc, 4, 7)))
  y <- c(0, r$`Offset 1992 to 2000 (cm)`, r$`Offset 1992 to 2000 (cm)` + r$`Offset 2000 to 2005 (cm)` + as.numeric(r[, ..yc]))
  approx(x, y, xout = yrs)$y / 100 }
cat(sprintf("%s: %.0f km2; Sweet point %s; rise 1992-2024 %.0f cm (median 0.5 m scenario)\n", REFUGE, as.numeric(st_area(ref)) / 1e6, gid,
            100 * level(SCEN[1], 2024)))

# ---- the maps: class areas at each half foot, cached ------------------------------------------------------------------------------
r0 <- rast(sprintf(NOAA, ST, ST, 0)); rp <- vect(st_transform(ref, crs(r0)))
read_step <- function(s) { f <- file.path(OUT, sprintf("%s-%03d.tif", TAG, round(s * 10)))
  if (!file.exists(f)) writeRaster(mask(crop(rast(sprintf(NOAA, ST, ST, round(s * 10))), rp), rp), f, datatype = "INT1U")
  rast(f) }
area_of <- function(r) { v <- values(r, mat = FALSE); v <- v[!is.na(v)]; k <- factor(CLS[as.character(v)], levels = K)
  as.numeric(table(k)) * prod(res(r)) / 1e6 }
need <- function(net_m) { s <- pmax(net_m, 0) / FT; unique(c(floor(s * 2) / 2, ceiling(s * 2) / 2)) }
A <- matrix(numeric(), 0, length(K), dimnames = list(NULL, K))
ensure <- function(steps) { steps <- setdiff(sort(unique(pmin(steps, 10))), as.numeric(rownames(A)))
  for (s in steps) A <<- rbind(A, `rownames<-`(matrix(area_of(read_step(s)), 1), s)); A <<- A[order(as.numeric(rownames(A))), , drop = FALSE] }
at <- function(net_m) {   # areas at a net rise (m) above the start, linear between half-foot maps
  s <- pmin(pmax(net_m, 0) / FT, 10); lo <- floor(s * 2) / 2; hi <- ceiling(s * 2) / 2; ensure(c(lo, hi)); w <- (s - lo) / 0.5
  t(vapply(seq_along(s), function(i) { a <- A[as.character(lo[i]), ]; if (hi[i] > lo[i]) a + w[i] * (A[as.character(hi[i]), ] - a) else a }, numeric(length(K)))) }
t0 <- Sys.time(); ensure(0)

# ---- hindcast: 1992-2024 by the same rule, against the record ---------------------------------------------------------------------
rise_h <- level(SCEN[1], 2024) - level(SCEN[1], H0)                              # the scenarios share the past
hc <- data.table(Accretion_mm_yr = ACC_H, Net_cm = 100 * (rise_h - ACC_H / 1000 * (2024 - H0)))
P <- at(hc$Net_cm / 100) - matrix(A["0", ], nrow(hc), length(K), byrow = TRUE)
hc[, `:=`(Marsh_change = round(P[, "Salt/brackish"] + P[, "Fresh emergent"], 1), Water_change = round(P[, "Water"], 1))]
reg <- list.dirs(file.path(HOME, "regions"), recursive = FALSE); reg <- reg[grepl(sub(" National.*", "", REFUGE), reg)][1]
nd <- if (!is.na(reg) && dir.exists(file.path(reg, "land-cover", "nlcd-annual"))) file.path(reg, "land-cover", "nlcd-annual") else file.path(HOME, "land-cover", "nlcd-annual")
nf <- list.files(nd, "LndCov_[0-9]{4}.*[.]tif$", full.names = TRUE)
yr <- as.integer(regmatches(basename(nf), regexpr("[0-9]{4}", basename(nf)))); rn <- vect(st_transform(ref, crs(rast(nf[1]))))
R <- rbindlist(lapply(seq_along(nf), function(i) { v <- values(mask(crop(rast(nf[i]), rn), rn), mat = FALSE); v <- v[!is.na(v)]
  data.table(Year = yr[i], Emergent = sum(v == 95) * 900 / 1e6, Water = sum(v == 11) * 900 / 1e6) }))
tr <- function(y) { f <- lm(y ~ Year, R); unname(predict(f, data.frame(Year = 2024)) - predict(f, data.frame(Year = H0))) }
rec <- c(Marsh = tr(R$Emergent), Water = tr(R$Water))
cat(sprintf("\nHindcast %d-2024 (rise %.0f cm): change implied by the maps against the record (annual NLCD trend: emergent wetland %+.1f km2, open water %+.1f km2)\n",
            H0, 100 * rise_h, rec[["Marsh"]], rec[["Water"]]))
print(hc)
# the lowest rate whose implied marsh change is no worse than the record's (a record gain: the rate that cancels the whole rise)
acc_keep <- 1000 * rise_h / (2024 - H0)
fit_acc <- if (rec[["Marsh"]] >= 0) acc_keep else approx(hc$Marsh_change, hc$Accretion_mm_yr, xout = rec[["Marsh"]], ties = min, rule = 2)$y
cat(sprintf("Accretion consistent with the record's marsh change: %s%.1f mm a year (%.1f mm a year cancels the whole rise)\n",
            if (rec[["Marsh"]] >= 0) "at least " else "about ", fit_acc, acc_keep))

# ---- the future: from the start year ----------------------------------------------------------------------------------------------
ACC_F <- sort(unique(c(0, 4, round(fit_acc))))
fu <- CJ(Scenario = SCEN, Accretion_mm_yr = ACC_F, Year = YEARS)
fu[, Rise_cm := 100 * (level(Scenario[1], Year) - level(Scenario[1], START)), by = Scenario]
fu[, Net_cm := Rise_cm - Accretion_mm_yr / 10 * (Year - START)]
F <- at(fu$Net_cm / 100); fu[, `:=`(Marsh = round(F[, "Salt/brackish"] + F[, "Fresh emergent"], 1), Salt_brackish = round(F[, "Salt/brackish"], 1),
                                     Shore = round(F[, "Shore"], 1), Water = round(F[, "Water"], 1))]
fwrite(hc, file.path(OUT, paste0(TAG, "-hindcast.csv"))); fwrite(fu, file.path(OUT, paste0(TAG, "-from-start.csv"))); fwrite(R, file.path(OUT, paste0(TAG, "-nlcd-record.csv")))
cat(sprintf("\nFrom %d (start = the 0 ft map: marsh %.0f km2, water %.0f km2); maps read %s ft, %.0f s in all\n", START, sum(A["0", c("Salt/brackish", "Fresh emergent")]),
            A["0", "Water"], paste(rownames(A), collapse = ", "), as.numeric(difftime(Sys.time(), t0, units = "secs"))))
print(dcast(fu[Year %in% c(2030, 2050, 2075, 2100) | Year %% 25 == 0], Scenario + Accretion_mm_yr ~ Year, value.var = "Marsh"))
