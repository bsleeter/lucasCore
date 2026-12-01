# FSim design inputs: (1) split targets tuned offline so the mix holds (weights stay P_k / sbar_k, so the static maps leave burned area
# unchanged in every cell whatever the targets); (2) static maps: terrain + 0.7 x vegetation at 2023 (state class and age effects) +
# random field, soft edge 0.2; (3) one multiplier type by time since fire, x3; (4) reburn rows 0.23 / 0.85 / 1 x c0, c0 from the
# cell-by-cell simulation (area-sim.R) so the expected burned area matches the original run
SRCF <- readLines("tune-fsim.R"); eval(parse(text = SRCF[1:(grep("^R <- list", SRCF) - 1)]))
G <- .7; GF <- 3; TG <- c(H = sbar[["H"]], M = sbar[["M"]])
static_f <- function(r, g, soft = .2, tg = TG) { z <- eta_ter + g * veg23 + (.5 * one(r, 32) + one(r, 6) + .3 * rnorm(ncell(r))) / sqrt(1.34); k <- which(pb > 0 & !is.na(z))
  qH <- wq(z[k], pb[k], 1 - tg[["H"]]); qM <- wq(z[k], pb[k], 1 - tg[["H"]] - tg[["M"]]); s_ <- soft * sd(z[k])
  pH <- plogis((z - qH) / s_); pGeM <- plogis((z - qM) / s_); cbind(H = pH / sbar[["H"]], M = pmax(pGeM - pH, 0) / sbar[["M"]], L = (1 - pGeM) / sbar[["L"]]) }
base <- readRDS("stats-base.rds"); tgt <- summ(base$P, "x")[match(c("High", "Medium", "Low"), Severity), Share]
for (pass in 1:3) { r <- runf(G, GF, sprintf("targets H %.3f M %.3f", TG[["H"]], TG[["M"]])); sh <- r$s[match(c("High", "Medium", "Low"), Severity), Share]
  cat(sprintf("pass %d: mix %.3f / %.3f / %.3f, high same-neighbour %.3f\n", pass, sh[1], sh[2], sh[3], r$s[Severity == "High", SameNeighbour]))
  t3 <- c(TG[["H"]], TG[["M"]], 1 - sum(TG)) * tgt / sh; t3 <- t3 / sum(t3); TG <- c(H = t3[1], M = t3[2]) }
cat(sprintf("split targets: H %.3f M %.3f\n", TG[["H"]], TG[["M"]])); saveRDS(TG, "fsim-targets.rds")
GRP <- c(H = "Fire: High Severity [Type]", M = "Fire: Medium Severity [Type]", L = "Fire: Low Severity [Type]")
sv <- rast(file.path(S40, "Projection-Fire-Severity.tif")); v1 <- values(sv, mat = FALSE); el <- which(!is.na(v1) & v1 > 0)
set.seed(2025); rows <- list(); WS1 <- NULL
for (it in 1:5) for (y in 2024:2050) { W <- static_f(sv, G); if (is.null(WS1)) WS1 <- W
  for (k in names(GRP)) { out <- v1; out[el] <- round(W[el, k], 3); f <- sprintf("stsim-fsim/Severity-Static-%s_it%d_%d.tif", k, it, y)
    writeRaster(setValues(sv, out), f, overwrite = TRUE, datatype = "FLT4S", gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3"))
    rows[[length(rows) + 1]] <- data.table(Iteration = it, Timestep = y, TransitionGroupId = GRP[[k]], File = normalizePath(f, winslash = "/")) } }
fwrite(rbindlist(rows), "stsim-fsim/spatial-rows.csv")
FB <- data.table(Lab = c("0-10", "11-20", "21-39", "none"), TSTMin = c(0, 11, 21, 40), TSTMax = c(10, 20, 39, 99999)); m <- mult(GF * unname(bF[FB$Lab])); colnames(m) <- c("H", "M", "L")
TM <- rbindlist(lapply(names(GRP), function(k) data.table(TransitionGroupId = GRP[[k]], TSTGroupId = "Fire", TSTMin = FB$TSTMin, TSTMax = FB$TSTMax, TransitionMultiplierTypeId = "Fire Severity: Time Since Fire", Amount = round(m[, k], 4))))
print(TM)
# reburn compensation: cell-by-cell expected area, the time-since-fire rows' area effect with the static weights of one map
t0 <- pmin(values(rast("stsim-dyn/Fire-YearsSince_2023.tif"), mat = FALSE), 40L); ok <- which(pb > 0 & !is.na(t0)); p0 <- pmin(1, pb[ok]); ws <- WS1[ok, ]
TC <- FB$Lab; tcls <- function(t) as.character(cut(pmin(t, 40), c(-1, 10, 20, 39, 40), labels = TC))
S <- sapply(TC, function(c) drop((ws * matrix(m[match(c, TC), ], length(ok), 3, byrow = TRUE)) %*% c(sbar[["H"]], sbar[["M"]], sbar[["L"]])))
sim <- function(S, rb, yrs = 27) { n <- length(ok); D <- matrix(0, n, 40); D[cbind(seq_len(n), pmin(40L, pmax(1L, t0[ok] + 1L)))] <- 1
  tc <- match(tcls(1:40), TC); rr <- ifelse(1:40 <= 5, rb[1], ifelse(1:40 <= 10, rb[2], rb[3])); A <- numeric(yrs)
  for (y in seq_len(yrs)) { P <- pmin(1, p0 * S[, tc] * rep(rr, each = n)); B <- D * P; b <- rowSums(B); A[y] <- sum(b) / sum(p0)
    N <- matrix(0, n, 40); N[, 2:40] <- (D - B)[, 1:39]; N[, 40] <- N[, 40] + (D - B)[, 40]; N[, 1] <- b; D <- N }
  A }
base <- sim(matrix(1, length(ok), 4), c(1, 1, 1)); sh <- c(.23, .85, 1)
cat(sprintf("area: time-since-fire rows alone %.3f; with the reburn rule (c0 = 1) %.3f\n", mean(sim(S, c(1, 1, 1)) / base), mean(sim(S, sh) / base)))
c0 <- uniroot(function(c) mean(sim(S, sh * c) / base) - 1, c(1, 2), tol = 1e-3)$root; cat(sprintf("c0 = %.3f\n", c0))
RB <- data.table(TransitionGroupId = "Fire", TSTGroupId = "Fire", TSTMin = c(0, 6, 11), TSTMax = c(5, 10, 99999), TransitionMultiplierTypeId = "Fire: Reburn", Amount = round(sh * c0, 4))
fwrite(TM, "stsim-fsim/multiplier-rows.csv"); fwrite(RB, "stsim-fsim/reburn-rows.csv"); print(RB)
