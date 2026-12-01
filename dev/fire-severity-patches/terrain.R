# terrain covariates on the 300 m model grid from LANDFIRE 30 m elevation: elevation, slope and aspect (from a 90 m DEM, averaged to
# 300 m), topographic position (elevation minus the mean within 1 km and within 3 km)
suppressPackageStartupMessages({ library(terra) })
g <- rast("F:/lucasCore/dev/libs/Pyrome 27.ssim.data/Scenario-38/stsim_OutputSpatialTransition/tg_353.it1.ts2020.tif")
d <- rast("E:/lucasData/regions/Pyrome-P27-Southern-Sierra-Nevada/soils-terrain/elevation/LC20_Elev_220.tif")
d <- crop(d, ext(g) + 6000); d90 <- aggregate(d, 3, "mean", na.rm = TRUE)
sl <- terrain(d90, "slope", unit = "degrees"); as <- terrain(d90, "aspect", unit = "radians")
rs <- function(x) resample(x, g, method = "average")
el <- resample(aggregate(d, 10, "mean", na.rm = TRUE), g, method = "bilinear")
cw <- function(rad) { n <- ceiling(rad / 300); w <- focalMat(el, rad, "circle"); w[w > 0] <- 1; w }
T <- c(el, rs(sl), rs(cos(as)), rs(sin(as)), el - focal(el, cw(1000), "mean", na.rm = TRUE), el - focal(el, cw(3000), "mean", na.rm = TRUE))
names(T) <- c("Elevation", "Slope", "Northness", "Eastness", "TPI1km", "TPI3km")
writeRaster(T, "terrain-p27.tif", overwrite = TRUE); print(global(T, c("mean", "sd"), na.rm = TRUE))
