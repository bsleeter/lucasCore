# =============================================================================
# make_rap_climate_coefficients.R - defaults/climate/rap-climate-coefficients.csv from the RAP climate fit (to-do 39 step 7)
# =============================================================================
# Climate Options: Non-Forest Growth = RAP fit, the seasonal + aridity response fitted to RAP NPP 1986-2023 at the grass and shrub
# sample windows (dev/nonforest/04-rap-climate-sample.R, 07-rap-climate-seasonal-fit.R), half variance-scaled:
#   multiplier = 1 + sum over seasons k of (Coef_k + AridCoef_k ar) s_k + (PrecipLagCoef + PrecipLagAridCoef ar) pl + TempCoef ta
#   seasons Oct-Dec (Ond), Jan-Mar (Jfm), Apr-Jun (Amj), Jul-Sep (Jas, no aridity term) of the water year ending in the year;
#   s_k = (season k's rain - its 1991-2020 normal) / the water year's normal; pl = last water year / normal - 1; ta = T - T normal;
#   ar = log(water-year normal / 500 mm), clamped to [AridMin, AridMax], the range the ecodivision's fit saw
# One fit over every life form per ecodivision: a climate flow multiplier is one map per flow group and year, every grass and shrub
# class grows through Net Growth Non Forest: Total, and separate life-form fits predicted no better (06-rap-climate-explore.R).
# An ecodivision the fit lacks (fewer than 30 windows) takes the CONUS row (Source says which). Every stratum of
# defaults/stsim/stsim_Stratum.csv gets a row.
# Usage: Rscript tools/make_rap_climate_coefficients.R   (after dev/nonforest/07-rap-climate-seasonal-fit.R)
# =============================================================================
suppressPackageStartupMessages(library(data.table))
fit <- fread("dev/nonforest/07-rap-climate-seasonal-fit.csv")
num <- c("OndCoef", "JfmCoef", "AmjCoef", "JasCoef", "PrecipLagCoef", "TempCoef", "OndAridCoef", "JfmAridCoef", "AmjAridCoef", "PrecipLagAridCoef", "AridMin", "AridMax", "Scale")
st <- fread("defaults/stsim/stsim_Stratum.csv")[, .(StratumId = Name, Id)]
out <- merge(st, fit[StratumId != "CONUS", c("StratumId", "Windows", num), with = FALSE], by = "StratumId", all.x = TRUE)
out[, Source := fifelse(is.na(Windows), "CONUS", "ecodivision")]
cf <- fit[StratumId == "CONUS"]; for (k in num) out[Source == "CONUS", (k) := cf[[k]]]
out[is.na(Windows), Windows := 0L]
out[, (num) := lapply(.SD, function(v) round(v, 4)), .SDcols = num]
setcolorder(out, c("StratumId", "Id", "Windows", "Source", num)); setorder(out, StratumId)
ARGS <- commandArgs(TRUE)
if (!"--draws-only" %in% ARGS) { fwrite(out, "defaults/climate/rap-climate-coefficients.csv"); print(out) }   # --draws-only: leave the package table as it is

# ---- draws (--draws=N): the package's table of draws of the coefficients, for Climate response draws in the run -------------------
# From dev/nonforest/07-rap-climate-seasonal-fit-draws.csv (07-rap-climate-seasonal-fit.R --draws=N: the sample windows drawn again
# with replacement inside each ecodivision and fitted the same way). A stratum keeps the package table's choice of its own fit or
# the CONUS fit. A draw is written as the package table's value plus the draw's departure from the fit of the same sample (`out`
# above), so the draws sit about the table the model uses even when the sample has been made again since. AridMin and AridMax are
# the package's: the model clamps aridity to the range the package fit saw.
# Writes defaults/climate/draws/rap-climate-coefficients.csv (Draw, StratumId, Id, the coefficients, Scale).
nd <- suppressWarnings(as.integer(sub("^--draws=", "", grep("^--draws=", ARGS, value = TRUE)[1])))
if (!is.na(nd) && nd > 0) {
  dr <- fread("dev/nonforest/07-rap-climate-seasonal-fit-draws.csv"); if (max(dr$Draw) < nd) stop(sprintf("the fit holds %d draws: run dev/nonforest/07-rap-climate-seasonal-fit.R --draws=%d first", max(dr$Draw), nd))
  pk <- fread("defaults/climate/rap-climate-coefficients.csv"); cf <- setdiff(num, c("AridMin", "AridMax"))
  stopifnot(setequal(pk$StratumId, out$StratumId)); out <- out[match(pk$StratumId, StratumId)]
  if (any(out$Source != pk$Source)) stop("the fit on disk gives ", paste(pk$StratumId[out$Source != pk$Source], collapse = ", "), " another source than the package table: make the table again first")
  D <- rbindlist(lapply(seq_len(nd), function(k) { x <- dr[Draw == k]; i <- match(ifelse(pk$Source == "CONUS", "CONUS", pk$StratumId), x$StratumId); stopifnot(!anyNA(i))
    r <- data.table(Draw = k, StratumId = pk$StratumId, Id = pk$Id); for (c in cf) set(r, j = c, value = round(pk[[c]] + x[[c]][i] - out[[c]], 4)); r }))
  dir.create("defaults/climate/draws", recursive = TRUE, showWarnings = FALSE); fwrite(D, "defaults/climate/draws/rap-climate-coefficients.csv")
  cat(sprintf("%d draws written to defaults/climate/draws/rap-climate-coefficients.csv; the fit on disk differs from the package table by at most %.4f (a coefficient)\n", nd,
              max(abs(as.matrix(out[, cf, with = FALSE]) - as.matrix(pk[, cf, with = FALSE]))))) }
