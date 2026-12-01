# severity patch statistics of the Fire group's yearly maps (cell value = transition type id: 300 High, 302 Medium, 301 Low)
suppressPackageStartupMessages({ library(terra); library(data.table) })
L <- "F:/lucasCore/dev/libs/Pyrome 27.ssim"; dd <- function(s) file.path(paste0(L, ".data"), sprintf("Scenario-%d", s), "stsim_OutputSpatialTransition")
SEV <- c(`300` = "High", `302` = "Medium", `301` = "Low")
maps <- function(s) { f <- list.files(dd(s), "^tg_353[.]it1[.]ts[0-9]+[.]tif$", full.names = TRUE); setNames(f, regmatches(basename(f), regexpr("[0-9]{4}", basename(f)))) }
# per map: area by class, the share of a class cell's burned neighbours (8) of the same class, and area-weighted mean patch size (8-connected)
stats_of <- function(r) { v <- values(r, mat = FALSE); v[!(v %in% c(300, 301, 302))] <- NA; if (all(is.na(v))) return(NULL)
  r <- setValues(r, v); W <- matrix(1, 3, 3); W[2, 2] <- 0; burned <- !is.na(r); nb_b <- focal(burned * 1, W, fun = "sum", na.rm = TRUE)
  ha <- prod(res(r)) / 1e4
  rbindlist(lapply(names(SEV), function(k) { m <- r == as.numeric(k); m[is.na(m)] <- 0; nb_k <- focal(m, W, fun = "sum", na.rm = TRUE)
    mv <- values(m, mat = FALSE) == 1; if (!any(mv)) return(NULL)
    p <- patches(classify(m, cbind(0, NA)), directions = 8); ps <- as.data.table(freq(p))$count * ha
    data.table(Severity = SEV[[k]], Cells = sum(mv), SameNb = sum(values(nb_k, mat = FALSE)[mv]), BurnedNb = sum(values(nb_b, mat = FALSE)[mv]),
               PatchAW = sum(ps^2), PatchN = length(ps), PatchArea = sum(ps)) })) }
run_stats <- function(files) rbindlist(lapply(names(files), function(y) { s <- stats_of(rast(files[[y]])); if (!is.null(s)) s[, Year := as.integer(y)]; s }))
summ <- function(S, lab) S[, .(Source = lab, Share = sum(Cells), SameNeighbour = sum(SameNb) / sum(BurnedNb), AWPatchHa = sum(PatchAW) / sum(PatchArea), MedianPatches = sum(PatchN)), by = Severity][, Share := Share / sum(Share)][]
if (sys.nframe() == 0) {
  H <- run_stats(maps(38)); P <- run_stats(maps(46))
  out <- rbind(summ(H, "Record (history 38)"), summ(P, "Projection now (46, it 1)"))
  print(out, digits = 3); saveRDS(list(H = H, P = P), file.path(dirname(sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE))), "stats-base.rds")) }
