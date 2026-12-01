# =============================================================================
# make_sea_level.R - defaults/sea-level/sweet-2022-rsl.csv: relative sea level by decade on the coastal 1-degree grid (to-do 2)
# =============================================================================
# Source: Sweet, W.V., et al., 2022, Global and Regional Sea Level Rise Scenarios for the United States: Updated Mean Projections and
# Extreme Water Level Probabilities Along U.S. Coastlines. NOAA Technical Report NOS 01. Data: Sea_Level_Rise_Datasets_2022.zip
# (https://oceanservice.noaa.gov/hazards/sealevelrise/Sea_Level_Rise_Datasets_2022.zip), file "SLR_TF U.S. Sea Level Projections.csv".
# Public domain (NOAA). Kept: the 1-degree grid points that meet the U.S. coastline, the five scenarios at their low, median and high
# percentiles, the land-motion rate, the offsets 1992-2000 and 2000-2005 (cm) and relative sea level (cm above 2005) for 2005 and every
# decade 2020-2150. Longitude as -180 to 180.
# Usage: Rscript tools/make_sea_level.R "<path to SLR_TF U.S. Sea Level Projections.csv>"
# =============================================================================
suppressPackageStartupMessages(library(data.table))
f <- commandArgs(TRUE)[1]; if (is.na(f) || !file.exists(f)) stop("give the path of 'SLR_TF U.S. Sea Level Projections.csv'")
d <- fread(f, skip = "PSMSL Site", fill = TRUE)
d <- d[grepl("^grid", `PSMSL Site`) & `US Coastline Intersect (1 = yes)` == 1]
yc <- grep("^RSL(2005|20[2-9]0|21[0-5]0) \\(cm\\)$", names(d), value = TRUE)
out <- d[, c(list(Site = `PSMSL Site`, Lat = Lat, Lon = Long - 360 * (Long > 180), Scenario = Scenario,
                  VlmCmYr = `RSL contribution from VLM (trend: cm/year)`, Off1992to2000 = `Offset 1992 to 2000 (cm)`, Off2000to2005 = `Offset 2000 to 2005 (cm)`),
             setNames(lapply(yc, function(k) get(k)), sub("^RSL([0-9]{4}).*", "RSL\\1", yc)))]
dir.create(file.path("defaults", "sea-level"), showWarnings = FALSE)
o <- file.path("defaults", "sea-level", "sweet-2022-rsl.csv"); fwrite(out, o)
cat(sprintf("%s: %d grid points x %d scenarios, %d rows, %.0f KB\n", o, uniqueN(out$Site), uniqueN(out$Scenario), nrow(out), file.size(o) / 1024))
