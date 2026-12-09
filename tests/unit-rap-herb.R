# Unit test of src/rap-herb.R: the RAP herbaceous + shrub mean by bands of rows gives the pixel values of the whole-window sums it
# replaced. Plain R with terra; no SyncroSim.
#   Rscript tests/unit-rap-herb.R
suppressPackageStartupMessages(library(terra))
args <- commandArgs(FALSE); pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", args, value = TRUE)[1])), ".."))
pass <- 0; fail <- 0
expect <- function(what, ok) { if (isTRUE(ok)) { pass <<- pass + 1; cat("ok    ", what, "\n") } else { fail <<- fail + 1; cat("FAIL  ", what, "\n") } }
source(file.path(pkg, "src", "rap-herb.R"))
# the same pixels without a value (terra writes them NaN, R NA) and the same value everywhere else
same <- function(a, b) { a <- values(a, mat = FALSE); b <- values(b, mat = FALSE); identical(is.na(a), is.na(b)) && identical(a[!is.na(a)], b[!is.na(b)]) }

# three made-up years on a lon/lat grid: four bands of whole numbers, some pixels no data, some where trees lead
d <- tempfile("rap"); dir.create(d); set.seed(4); nr <- 60; nc <- 47
files <- vapply(2014:2016, function(y) { r <- rast(nrows = nr, ncols = nc, nlyrs = 4, xmin = -123, xmax = -123 + nc * 0.00027, ymin = 47, ymax = 47 + nr * 0.00027, crs = "EPSG:4326")
  v <- matrix(sample(0:3000, nr * nc * 4, TRUE), ncol = 4); v[, 4] <- v[, 4] * 3; v[sample(nr * nc, 150), ] <- 65535; v[sample(nr * nc, 40), 2] <- 65535
  f <- file.path(d, sprintf("rap-npp-v3-%d.tif", y)); writeRaster(setValues(r, v), f, datatype = "INT2U", NAflag = 65535); f }, "")
r0 <- rast(files[1]); e <- ext(r0); win <- ext(e$xmin + 7.3 * 0.00027, e$xmax - 5.6 * 0.00027, e$ymin + 9.2 * 0.00027, e$ymax - 3.4 * 0.00027)

# as stage 8 did it until 2026-12-08
acc <- NULL; for (f in files) { r <- classify(crop(rast(f), win, snap = "out"), cbind(65535, NA)); acc <- if (is.null(acc)) r else acc + r }
acc <- acc / length(files) / 1000; old <- acc[[1]] + acc[[2]] + acc[[3]]; old <- mask(old, acc[[4]] > old, maskvalues = 1)

w <- rap_window(files, win, cells = 500); new <- rap_herb(w)
expect("the window is cut into several bands that cover its rows once", length(w$bands) > 3 && identical(as.integer(unlist(lapply(w$bands, function(b) seq(b[1], length.out = b[2])))), seq_len(nrow(old))))
expect("the bands' raster is the cropped window's grid", compareGeom(new, old, stopOnError = FALSE) && all(as.vector(ext(new)) == as.vector(ext(old))))
expect("every pixel has the value of the whole-window sums", same(new, old))
expect("pixels without data and pixels where trees lead are left out", sum(is.na(values(new))) > 150 && sum(!is.na(values(new))) > 500)
expect("one band gives the same", same(rap_herb(rap_window(files, win, cells = 1e9)), old))
expect("the whole file as the window gives the same", { a <- NULL; for (f in files) { r <- classify(rast(f), cbind(65535, NA)); a <- if (is.null(a)) r else a + r }; a <- a / 3 / 1000; o <- a[[1]] + a[[2]] + a[[3]]; o <- mask(o, a[[4]] > o, maskvalues = 1)
  same(rap_herb(rap_window(files, ext(r0), cells = 700)), o) })
s8 <- paste(readLines(file.path(pkg, "src", "8-initial-stocks-spatial.R"), warn = FALSE), collapse = "\n")
expect("stage 8 runs the bands on parallel workers", grepl("rap_window(rf, win)", s8, fixed = TRUE) && grepl("rap_herb_band(b, a)", s8, fixed = TRUE) && !grepl("classify(crop(rast(f), win, snap = \"out\"), cbind(65535, NA))", s8, fixed = TRUE))

cat(sprintf("\n%d pass, %d fail\n", pass, fail)); if (fail) quit(status = 1)
