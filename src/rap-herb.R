# =============================================================================
# rap-herb.R - the mean herbaceous + shrub NPP of the RAP years on their 30 m grid, by bands of rows
# =============================================================================
# Used by stage 8 (Grass and Shrub Productivity). The 30 m mean over the years of herb + shrub NPP (bands 1 to 3; Mg C/ha/yr), pixels
# RAP sees as mostly trees (band 4 over their sum) left out. Until 2026-12-08 stage 8 cropped each year's four bands to the whole
# window and summed them one year after another: for a Kitsap test Build 148 million values a year and 57 of the stage's 160 seconds.
# Here the window is cut into bands of rows and each band reads its own rows of every year, so the bands run on parallel workers and
# only a band's result comes back. Every pixel takes the same sums in the same order: the values are the same.
# No SyncroSim calls.
#   rap_window()     where the window (a polygon in the files' projection) sits on the files' grid, and its bands of rows
#   rap_herb_band()  one band's pixel values, in row order
#   rap_herb()       the bands put together as a raster (lapply_fun: how the bands are run)
# =============================================================================

RAP_NODATA <- 65535

# win: a SpatVector or SpatExtent in the files' projection; cells: about how many pixels a band holds
rap_window <- function(files, win, cells = 2e6) {
  r <- terra::rast(files[1]); g <- terra::crop(terra::rast(r, nlyrs = 1), win, snap = "out")
  row0 <- terra::rowFromY(r, terra::yFromRow(g, 1)); col0 <- terra::colFromX(r, terra::xFromCol(g, 1))
  n <- max(1L, as.integer(floor(cells / terra::ncol(g)))); first <- seq(1L, terra::nrow(g), by = n)
  list(files = files, grid = g, row0 = row0, col0 = col0, ncols = terra::ncol(g), bands = lapply(first, function(i) c(i, min(n, terra::nrow(g) - i + 1L)))) }

# b: the band's first row in the window and its number of rows; a: rap_window()'s files, row0, col0 and ncols
rap_herb_band <- function(b, a) { acc <- NULL
  for (f in a$files) { v <- terra::values(terra::rast(f), row = a$row0 + b[1] - 1, nrows = b[2], col = a$col0, ncols = a$ncols, mat = TRUE)
    storage.mode(v) <- "double"; v[v == RAP_NODATA] <- NA; acc <- if (is.null(acc)) v else acc + v }
  acc <- acc / length(a$files) / 1000   # Mg C/ha/yr
  herb <- acc[, 1] + acc[, 2] + acc[, 3]; herb[which(acc[, 4] > herb)] <- NA; herb }

rap_herb <- function(w, lapply_fun = lapply) {
  a <- w[c("files", "row0", "col0", "ncols")]
  terra::setValues(w$grid, unlist(lapply_fun(w$bands, function(b) rap_herb_band(b, a)), use.names = FALSE)) }
