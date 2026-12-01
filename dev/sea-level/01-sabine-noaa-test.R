# 01-sabine-noaa-test.R - sea-level rise from NOAA's marsh migration maps over Sabine NWR, outside the model (to-do 2, 2026-12-01)
# =============================================================================
# The design (to-do 2 doc, "Sea-level rise in projections"): each decade's relative sea level from Sweet et al. 2022 (1-degree grid,
# land motion included) picks the NOAA Sea Level Rise Viewer marsh migration map (10 m, half-foot steps above MHHW of the 1983-2001
# tidal epoch) to read, after the start-year offset (sea level has risen since the epoch) and the accretion since the start year
# (NOAA raises the land evenly by rate x years; the downloaded maps are taken to carry none). This script reads the maps over the
# refuge, tabulates the classes by decade under two scenarios and two accretion rates, and sets the record's marsh loss beside them
# (annual NLCD 1985-2024, emergent herbaceous wetland and open water inside the refuge).
# Usage: Rscript dev/sea-level/01-sabine-noaa-test.R [refuge name = "Sabine National Wildlife Refuge"]
# Inputs: the Sweet 2022 table (defaults/sea-level/ if shipped, else the zip's CSV given by SWEET_CSV), PAD-US units in the data home,
#         the region's annual NLCD, NOAA's maps read by window over https.
# =============================================================================
suppressPackageStartupMessages({ library(terra); library(sf); library(data.table) })
args <- commandArgs(TRUE); REFUGE <- if (length(args)) args[1] else "Sabine National Wildlife Refuge"
HOME <- Sys.getenv("LUCAS_DATA_HOME", "E:/lucasData")
SWEET <- Sys.getenv("SWEET_CSV", "")
OUT <- file.path("dev", "sea-level", "out"); dir.create(OUT, showWarnings = FALSE, recursive = TRUE)
START <- 2024L; YEARS <- c(START, seq(2030L, 2100L, 10L)); FT <- 0.3048
SCEN <- c("0.5 - MED", "1.0 - MED"); ACC <- c(0, 4)   # mm a year
NOAA <- "/vsicurl/https://chs.coast.noaa.gov/htdata/Inundation/SLR/BulkDownload/Marsh_Migration/Regional/%s/%s_MarshMigration_%02d.tif"
CLS <- c(`2` = "Developed", `3` = "Developed", `4` = "Developed", `5` = "Developed", `8` = "Upland", `13` = "Fresh forested/scrub", `14` = "Fresh forested/scrub",
         `15` = "Fresh emergent", `17` = "Salt/brackish marsh", `18` = "Salt/brackish marsh", `19` = "Shore", `21` = "Water")

# ---- the refuge -----------------------------------------------------------------------------------------------------------------
gp <- file.path(HOME, "study-area", "padus-units", "padus4-units.gpkg")
ref <- st_read(gp, query = sprintf("SELECT * FROM \"fws_units\" WHERE Unit_Nm = '%s'", REFUGE), quiet = TRUE)
if (!nrow(ref)) stop("no PAD-US unit named ", REFUGE)
ref <- st_union(st_make_valid(ref)); a_ref <- as.numeric(st_area(ref)) / 1e6
ll <- st_coordinates(st_centroid(st_transform(ref, 4326)))
cat(sprintf("%s: %.0f km2, centroid %.3f N %.3f W\n", REFUGE, a_ref, ll[2], -ll[1]))

# ---- Sweet et al. 2022: the nearest coastal grid point ---------------------------------------------------------------------------
if (!nzchar(SWEET) || !file.exists(SWEET)) stop("set SWEET_CSV to 'SLR_TF U.S. Sea Level Projections.csv' from Sea_Level_Rise_Datasets_2022.zip")
sw <- fread(SWEET, skip = "PSMSL Site", fill = TRUE)
sw <- sw[grepl("^grid", `PSMSL Site`) & `US Coastline Intersect (1 = yes)` == 1]
sw[, lon := Long - 360 * (Long > 180)]
g <- sw[Scenario == SCEN[1]][which.min((Lat - ll[2])^2 + ((lon - ll[1]) * cos(ll[2] * pi / 180))^2)]
cat(sprintf("Sweet grid point %s (%.0f N, %.0f W); land motion %.2f cm a year\n", g$`PSMSL Site`, g$Lat, -g$lon, g$`RSL contribution from VLM (trend: cm/year)`))
rsl_at <- function(scen, yrs) {   # metres above the 1992 level (centre of the 1983-2001 tidal epoch)
  r <- sw[`PSMSL Site` == g$`PSMSL Site` & Scenario == scen]
  yc <- grep("^RSL(2005|20[2-9]0|21[0-5]0) \\(cm\\)$", names(r), value = TRUE); x <- as.integer(substr(yc, 4, 7))
  base <- r$`Offset 1992 to 2000 (cm)` + r$`Offset 2000 to 2005 (cm)`
  (approx(x, as.numeric(r[, ..yc]), xout = yrs)$y + base) / 100 }

# ---- the maps to read ------------------------------------------------------------------------------------------------------------
plan <- CJ(Scenario = SCEN, Acc = ACC, Year = YEARS)
plan[, Level := rsl_at(Scenario[1], Year), by = Scenario]                       # above the epoch's MHHW
plan[, Net := Level - Acc / 1000 * (Year - START)]                              # less the accretion since the start
plan[, Step := pmin(pmax(floor(Net / FT * 2) / 2, 0), 10)]                      # the half-foot map at or below
r0 <- rast(sprintf(NOAA, "LA", "LA", 0)); rp <- vect(st_transform(ref, crs(r0)))
read_step <- function(s) { f <- file.path(OUT, sprintf("%s-%03d.tif", gsub("[^A-Za-z]", "", REFUGE), round(s * 10)))
  if (!file.exists(f)) writeRaster(mask(crop(rast(sprintf(NOAA, "LA", "LA", round(s * 10))), rp), rp), f, datatype = "INT1U")
  rast(f) }
t0 <- Sys.time(); steps <- sort(unique(plan$Step)); M <- lapply(steps, read_step); names(M) <- steps
cat(sprintf("read %d maps (%s ft) in %.0f s\n", length(steps), paste(steps, collapse = ", "), as.numeric(difftime(Sys.time(), t0, units = "secs"))))
area_of <- function(r) { v <- values(r, mat = FALSE); v <- v[!is.na(v)]; k <- CLS[as.character(v)]
  tb <- tapply(rep(prod(res(r)) / 1e6, length(k)), k, sum); tb[setdiff(unique(CLS), names(tb))] <- 0; tb[unique(CLS)] }
A <- t(vapply(M, area_of, numeric(length(unique(CLS))))); dimnames(A) <- list(steps, unique(CLS))

res <- plan[, c(.(Level_cm = round(100 * Level), Net_cm = round(100 * Net), Step_ft = Step), as.list(round(A[as.character(Step), ], 1))), by = .(Scenario, Acc, Year)]
setnames(res, "Acc", "Accretion_mm_yr")
fwrite(res, file.path(OUT, "sabine-noaa-by-decade.csv"))
for (s in SCEN) for (a in ACC) { cat(sprintf("\n== %s m by 2100 (median), accretion %d mm a year: km2 inside the refuge\n", substr(s, 1, 3), a))
  print(res[Scenario == s & Accretion_mm_yr == a, .(Year, Level_cm, Net_cm, Step_ft, `Salt/brackish marsh`, `Fresh emergent`, Upland, Shore, Water)]) }

# ---- the record: annual NLCD inside the refuge -----------------------------------------------------------------------------------
reg <- list.dirs(file.path(HOME, "regions"), recursive = FALSE); reg <- reg[grepl("Sabine", reg)][1]
nf <- list.files(file.path(reg, "land-cover", "nlcd-annual"), "LndCov_[0-9]{4}.*[.]tif$", full.names = TRUE)
yr <- as.integer(regmatches(basename(nf), regexpr("[0-9]{4}", basename(nf))))
rn <- vect(st_transform(ref, crs(rast(nf[1]))))
H <- rbindlist(lapply(seq_along(nf), function(i) { v <- values(mask(crop(rast(nf[i]), rn), rn), mat = FALSE); v <- v[!is.na(v)]
  data.table(Year = yr[i], Emergent = sum(v == 95) * 900 / 1e6, Woody = sum(v == 90) * 900 / 1e6, Water = sum(v == 11) * 900 / 1e6) }))
fwrite(H, file.path(OUT, "sabine-nlcd-record.csv"))
fit <- function(y) coef(lm(y ~ H$Year))[[2]]
cat(sprintf("\nRecord (annual NLCD %d-%d, inside the refuge): emergent wetland %.0f to %.0f km2 (trend %+.2f km2 a year); open water %.0f to %.0f km2 (%+.2f)\n",
            min(H$Year), max(H$Year), H$Emergent[1], tail(H$Emergent, 1), fit(H$Emergent), H$Water[1], tail(H$Water, 1), fit(H$Water)))
