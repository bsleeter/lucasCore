# shared by tune-dyn.R and stsim-dyn.R: the fitted model (fit-dyn.R), the static score (terrain + random field) and the per-class
# multipliers ST-Sim applies as the run goes (state class, age class, time-since-fire class)
source("patch-stats.R"); suppressPackageStartupMessages({ library(splines); library(DBI) })
FD <- readRDS("fit-dyn.rds"); fit <- FD$fit; b <- coef(fit); D <- FD$D; AGEB <- FD$AGEB
Hs <- rbindlist(lapply(maps(38), function(f) { v <- values(rast(f), mat = FALSE); data.table(H = sum(v == 300, na.rm = TRUE), M = sum(v == 302, na.rm = TRUE), L = sum(v == 301, na.rm = TRUE)) }))
sbar <- colSums(Hs) / sum(Hs)                                     # the long-run mix: H, M, L
zeta <- c(qlogis(sbar[["L"]]), qlogis(sbar[["L"]] + sbar[["M"]]))  # cutpoints giving that mix at eta = 0
probs <- function(eta) { pL <- plogis(zeta[1] - eta); pLM <- plogis(zeta[2] - eta); cbind(H = 1 - pLM, M = pLM - pL, L = pL) }
mult <- function(beta) { P <- probs(beta); sweep(P, 2, c(sbar[["H"]], sbar[["M"]], sbar[["L"]]), "/") }   # m_k = P_k(beta) / sbar_k
# the classed effects, centred on the record's burned cells (so the record's mix holds on average)
coefv <- function(pfx, lev) { v <- b[paste0(pfx, lev)]; v[is.na(v)] <- 0; setNames(v, lev) }
TL <- levels(D$Type); bT <- coefv("Type", TL); bT <- bT - mean(bT[as.character(D$Type)])
AL <- levels(D$AgeC); bA <- coefv("AgeC", AL); bA <- bA - mean(bA[as.character(D$AgeC)])
FL <- levels(D$TSFc); bF <- coefv("TSFc", FL); bF <- bF - mean(bF[as.character(D$TSFc)])
type_of <- function(cls) { cv <- paste(sub(":.*", "", cls), "(other)"); ifelse(cls %in% TL, cls, ifelse(cv %in% TL, cv, NA_character_)) }
beta_type <- function(cls) { t <- type_of(cls); x <- bT[t]; x[is.na(x)] <- 0; unname(x) }
age_cls <- function(a) as.character(cut(a, AGEB, labels = AL)); tsf_cls <- function(t) as.character(cut(pmin(t, 40), c(-1, 10, 20, 39, 40), labels = c("0-10", "11-20", "21-39", "none")))
# terrain part of the predictor on the grid (centred on the record's burned cells)
T <- rast("terrain-p27.tif"); X <- as.data.frame(values(T, mat = TRUE)); tt <- delete.response(terms(fit))
tnames <- names(b)[!(startsWith(names(b), "factor(Year)") | startsWith(names(b), "Type") | startsWith(names(b), "AgeC") | startsWith(names(b), "TSFc"))]
Xd <- X; Xd$Year <- D$Year[1]; Xd$Type <- factor(TL[1], levels = TL); Xd$AgeC <- factor(AL[1], levels = AL); Xd$TSFc <- factor(FL[1], levels = FL)
mf <- model.frame(tt, Xd, na.action = na.pass, xlev = fit$xlevels); mm <- model.matrix(tt, mf, xlev = fit$xlevels)
eta_ter <- drop(mm[, tnames, drop = FALSE] %*% b[tnames]); eta_ter <- eta_ter - mean(eta_ter[D$Cell], na.rm = TRUE); eta_ter[is.na(eta_ter)] <- 0
one <- function(r, Lc) { g <- rast(ext(r), resolution = res(r) * Lc, crs = crs(r)); g <- extend(g, 2); values(g) <- rnorm(ncell(g))
  f <- values(resample(g, r, method = "cubicspline"), mat = FALSE); f / sd(f, na.rm = TRUE) }
# the static weights of one iteration and year: w_k = P_k(eta_terrain + lambda x field) / sbar_k, P_k by the ordinal link
static_w <- function(r, lambda) { z <- eta_ter + lambda * (.5 * one(r, 32) + one(r, 6) + .3 * rnorm(ncell(r))) / sqrt(1.34); mult(z) }
# (2nd version) the static split at the long-run mix: z = terrain predictor + lambda x field, cut at the quantiles of z weighted by the
# setup's fire pattern map, with a soft edge of soft x sd(z); w_k = P_k / sbar_k, so sum_k sbar_k w_k = 1 in every cell
S40 <- file.path(paste0(L, ".data"), "Scenario-40", "stsim_TransitionSpatialMultiplier")
pb <- values(rast(file.path(S40, "Projection-Fire-Pattern.tif")), mat = FALSE); pb[is.na(pb)] <- 0
wq <- function(z, w, p) { o <- order(z); cw <- cumsum(w[o]) / sum(w[o]); z[o][which(cw >= p)[1]] }
static_w <- function(r, lambda, soft = .15) { z <- eta_ter + lambda * (.5 * one(r, 32) + one(r, 6) + .3 * rnorm(ncell(r))) / sqrt(1.34); k <- which(pb > 0 & !is.na(z))
  qH <- wq(z[k], pb[k], 1 - sbar[["H"]]); qM <- wq(z[k], pb[k], 1 - sbar[["H"]] - sbar[["M"]]); s_ <- soft * sd(z[k])
  pH <- plogis((z - qH) / s_); pGeM <- plogis((z - qM) / s_); cbind(H = pH / sbar[["H"]], M = pmax(pGeM - pH, 0) / sbar[["M"]], L = (1 - pGeM) / sbar[["L"]]) }
