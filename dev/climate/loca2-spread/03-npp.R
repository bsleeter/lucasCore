# =============================================================================
# 03-npp.R - LOCA2 model spread in estimated growth: stage 7's climate growth models on each run's period climate
# =============================================================================
# For each run (01-period-climatology.R) and 0.5 degree cell, the growth multiplier of 2041-2070 and 2071-2100 against the run's own
# 1991-2020, with stage 7's models and coefficients (src/climate.R):
#   Miami NPP, forest      min(f(T), g(P)) / the same of 1991-2020
#   Miami NPP, non-forest  6116 (1 - exp(-6.05e-5 P)) / the same of 1991-2020
#   Tree ring (forest)     1 + PrecipCoef (P/Pn - 1) + PrecipLagCoef (P/Pn - 1) + TempCoef (T - Tn), floored at 0, coefficients by
#                          ecodivision (defaults/climate/tree-ring-coefficients.csv)
#   RAP fit (non-forest)   1 + sum_k (Coef_k + AridCoef_k ar) s_k + (PrecipLagCoef + PrecipLagAridCoef ar) pl + TempCoef (T - Tn),
#                          floored at 0, s_k = the change in season k's rain over the water-year normal, pl = P/Pn - 1,
#                          ar = log(Pn / 500) clamped to the ecodivision's AridMin-AridMax (defaults/climate/rap-climate-coefficients.csv)
# from period means: the tree-ring and RAP terms are linear, so the period mean of the yearly multiplier is the multiplier of the period's
# mean climate (last year's rain averages to this year's); Miami NPP of the period mean differs from the mean of yearly Miami NPP by a
# little (it is concave in rain). Region values: cell-area weighted means over every land cell of the region, forest or not.
# Usage: Rscript dev/climate/loca2-spread/03-npp.R [--out=dev/climate/loca2-spread/out]   Writes <out>/npp.csv
# =============================================================================
suppressPackageStartupMessages({ library(data.table); library(terra); library(sf) }); options(width = 200)
a <- commandArgs(TRUE); OUT <- { m <- grep("^--out=", a, value = TRUE); if (length(m)) sub("^--out=", "", m) else "dev/climate/loca2-spread/out" }
source("src/climate.R", local = TRUE)   # miami(), RAP_COEF, RAP_SEASONS
tr <- fread("defaults/climate/tree-ring-coefficients.csv"); rp <- fread("defaults/climate/rap-climate-coefficients.csv")
zones <- vect(readRDS(file.path(OUT, "noaa-regions.rds")))
files <- list.files(file.path(OUT, "runs"), "[.]rds$", full.names = TRUE)
g0 <- unwrap(readRDS(files[1])$clim$pr$base)[[1]]
eco <- rasterize(vect(st_read("defaults/strata/ecodivisions/EcoDivisions_Dissolve.shp", quiet = TRUE)), g0, field = "StrtmId", touches = FALSE)
coef_r <- function(tab, col) classify(eco, cbind(as.numeric(tab$Id), as.numeric(tab[[col]])), others = NA)
TRc <- lapply(c(bp = "PrecipCoef", bl = "PrecipLagCoef", bt = "TempCoef"), function(k) coef_r(tr, k))
RPc <- lapply(RAP_COEF, function(k) coef_r(rp, k))
mi_f <- function(t, p) min(2540 / (1 + exp(1.584 - 0.0622 * t)), (0.551 * p^1.055) / exp(0.000306 * p))   # miami(forest = TRUE), on rasters
mi_n <- function(p) 6116 * (1 - exp(-6.05e-5 * p))

one <- function(f) { x <- readRDS(f); cl <- lapply(x$clim, function(v) lapply(v, unwrap))
  per <- function(p) { T <- mean((cl$tasmax[[p]] + cl$tasmin[[p]]) / 2); M <- cl$pr[[p]]
    S <- lapply(RAP_SEASONS, function(mo) sum(M[[mo]])); list(T = T, P = sum(M), S = S) }
  b <- per("base"); Pn <- b$P; Tn <- b$T
  ar <- clamp(log(Pn / 500), lower = -Inf, upper = Inf); ar <- max(min(ar, RPc$amax), RPc$amin)
  rbindlist(lapply(c("mid", "late"), function(p) { f <- per(p)
    m <- c(`Miami NPP, forest` = mi_f(f$T, f$P) / mi_f(Tn, Pn),
           `Tree ring` = max(1 + (TRc$bp + TRc$bl) * (f$P / Pn - 1) + TRc$bt * (f$T - Tn), 0),
           `Miami NPP, non-forest` = mi_n(f$P) / mi_n(Pn),
           `RAP fit` = { s <- lapply(names(RAP_SEASONS), function(k) (f$S[[k]] - b$S[[k]]) / Pn); names(s) <- names(RAP_SEASONS)
             max(1 + (RPc$ond + RPc$ond_a * ar) * s$ond + (RPc$jfm + RPc$jfm_a * ar) * s$jfm + (RPc$amj + RPc$amj_a * ar) * s$amj + RPc$jas * s$jas +
                 (RPc$bl + RPc$bl_a * ar) * (f$P / Pn - 1) + RPc$bt * (f$T - Tn), 0) })
    rbindlist(lapply(names(m), function(k) { v <- extract(m[[k]], zones, fun = mean, na.rm = TRUE, weights = TRUE, ID = FALSE)[[1]]
      data.table(gcm = x$gcm, member = x$member, ssp = x$ssp, region = zones$region, period = p, model = k, mult = v) })) })) }
N <- rbindlist(lapply(files, one))
N[, change := round(100 * (mult - 1), 2)][, mult := round(mult, 4)]
fwrite(N, file.path(OUT, "npp.csv"))
cat("Growth change (%), CONUS, 2071-2100:\n")
print(dcast(N[region == "CONUS" & period == "late"], gcm + ssp ~ model, value.var = "change"))
cat("\nRange across models by region, SSP5-8.5 2071-2100:\n")
print(dcast(N[ssp == "ssp585" & period == "late", .(r = sprintf("%+.0f to %+.0f", min(change), max(change))), by = .(region, model)], region ~ model, value.var = "r"))
