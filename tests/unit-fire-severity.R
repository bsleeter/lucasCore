# Unit test: src/fire-severity.R, severity patches within projected fires and no high severity soon after high severity (to-do 2).
# The weights leave burned area unchanged at the long-run mix, the split hits the record's mix on the pattern-weighted cells, the record
# and fit on a synthetic landscape recover a planted terrain effect and class effect, the last high-severity year, the rule's rows and
# the years setting.
# Usage: Rscript tests/unit-fire-severity.R   (from the package folder)
suppressPackageStartupMessages({ library(data.table); library(terra) })
source(file.path("src", "fire-severity.R"))
n_ok <- 0; n_bad <- 0
check <- function(what, ok) { if (isTRUE(ok)) n_ok <<- n_ok + 1 else { n_bad <<- n_bad + 1; cat("FAIL", what, "\n") } }
sbar <- c(H = 0.16, M = 0.23, L = 0.61)

# ---- weights -------------------------------------------------------------------------------------------------------------------
m <- sev_mult(c(-3, -1, 0, 1, 3), sbar)
check("ordinal weights: sum_k sbar_k m_k = 1 at any predictor", max(abs(m %*% sbar - 1)) < 1e-12)
check("ordinal weights: eta = 0 gives 1 for every type", max(abs(m[3, ] - 1)) < 1e-12)
check("ordinal weights: high rises and low falls with eta", all(diff(m[, "H"]) > 0) && all(diff(m[, "L"]) < 0))
set.seed(1); z <- rnorm(20000); pb <- runif(20000)
W <- sev_split(z, pb, sbar[c("H", "M")], sbar, soft = 0.2)
check("static split: sum_k sbar_k w_k = 1 in every cell (burned area holds)", max(abs(W %*% sbar - 1)) < 1e-9)
Ws <- sev_split(z, pb, sbar[c("H", "M")], sbar, soft = 0.005); sh <- colSums(sweep(Ws, 2, sbar, "*") * pb) / sum(pb)
check("static split at the record's mix (near-sharp edge): the pattern-weighted shares are the mix", max(abs(sh - sbar)) < 0.01)
sh2 <- colSums(sweep(W, 2, sbar, "*") * pb) / sum(pb)
check("static split at the mix with a soft edge (0.2): high drifts up (why the split points are solved)", sh2[["H"]] - sbar[["H"]] > 0.01)
Wm <- sev_split_mix(z, pb, sbar); sh3 <- colSums(sweep(Wm, 2, sbar, "*") * pb) / sum(pb)
check("solved split (soft edge 0.2): the pattern-weighted shares are the mix", max(abs(sh3 - sbar)) < 0.002)
check("solved split: burned area holds in every cell", max(abs(Wm %*% sbar - 1)) < 1e-9)
grp <- ifelse(z + rnorm(length(z)) > 0, "Forest: Mixed", "Shrubland: Chaparral"); grp[1:2000] <- "Grassland: Rare"; grp[2001:2100] <- NA
mixes <- data.table(Type = c("Forest: Mixed", "Shrubland: Chaparral", "Grassland: Rare"), N = c(5000, 3000, 10), H = c(0.25, 0.05, 0.5), M = c(0.30, 0.20, 0.3), L = c(0.45, 0.75, 0.2))
SEVP$min_group <- 2500L; Wt <- sev_split_types(z, pb, grp, mixes, sbar)
tsh <- function(g) { i <- which(grp == g); colSums(sweep(Wt[i, ], 2, sbar, "*") * pb[i]) / sum(pb[i]) }
check("split by type: each large type's pattern-weighted shares are its record mix", max(abs(tsh("Forest: Mixed") - unlist(mixes[1, .(H, M, L)]))) < 0.003 && max(abs(tsh("Shrubland: Chaparral") - unlist(mixes[2, .(H, M, L)]))) < 0.003)
i0 <- which(!(grp %in% c("Forest: Mixed", "Shrubland: Chaparral"))); sh0 <- colSums(sweep(Wt[i0, ], 2, sbar, "*") * pb[i0]) / sum(pb[i0])
check("split by type: small and unknown types together at the overall mix", max(abs(sh0 - sbar)) < 0.003)
check("split by type: burned area holds in every cell", max(abs(Wt %*% sbar - 1)) < 1e-9)
SEVP$min_group <- 200L
check("record mix by type: shares of each type's burned cells", { tm <- sev_type_mix(data.table(Class = c("a", "a", "b", "b"), Sev = c("High", "Low", "Low", "Low")), list(type_of = c(a = "A", b = "B"))); isTRUE(all.equal(tm[Type == "A", H], 0.5)) && tm[Type == "B", L] == 1 })
check("static split: high on the top of z, low on the bottom", mean(W[z > 2, "H"]) > 5 && mean(W[z < -2, "L"]) > 1.5)

# ---- record and fit on a synthetic landscape: a planted terrain effect (elevation) and class effect --------------------------------
set.seed(2); nr <- 120; nc <- 120; P <- rast(nrows = nr, ncols = nc, xmin = 0, xmax = nc * 300, ymin = 0, ymax = nr * 300, crs = "EPSG:5070")
n <- ncell(P); X <- cbind(Elevation = rep(seq(500, 3000, length.out = nc), nr), Slope = runif(n, 0, 40), Northness = runif(n, -1, 1), Eastness = runif(n, -1, 1),
                          TPI1km = rnorm(n, 0, 20), TPI3km = rnorm(n, 0, 50))
cls <- ifelse(runif(n) < 0.5, "Forest: Pinyon/Juniper Group", "Shrubland: Sagebrush"); age <- sample(5:150, n, replace = TRUE)
eta_true <- 1.2 * scale(X[, "Elevation"])[, 1] + ifelse(cls == "Forest: Pinyon/Juniper Group", 1, -1)
yrs <- 2001:2010; burn <- lapply(yrs, function(y) runif(n) < 0.08); kk <- list()
sev <- function(y) { b <- burn[[y - 2000]]; if (is.null(kk[[as.character(y)]])) { p <- sev_probs(eta_true, sbar); u <- runif(n); kk[[as.character(y)]] <<- ifelse(u < p[, "H"], "H", ifelse(u < p[, "H"] + p[, "M"], "M", "L")) }
  k <- kk[[as.character(y)]]; list(H = as.numeric(b & k == "H"), M = as.numeric(b & k == "M"), L = as.numeric(b & k == "L")) }
R <- sev_record(yrs, sev, function(y) cls, function(y) age, n)
check("record: every burned cell-year is a row", nrow(R$D) == sum(vapply(burn, sum, 0)))
check("record: years since fire 40 when none, else the gap", all(R$D[Year == 2001, TSF] == 40) && all(R$D$TSF >= 1 & R$D$TSF <= 40))
check("record: last fire year is the latest burn", all(R$last[which(burn[[10]])] == 2010))
hiY <- vapply(seq_len(n), function(i) { y <- yrs[vapply(yrs, function(y) sev(y)$H[i] == 1, TRUE)]; if (length(y)) max(y) else NA_integer_ }, 0L)
check("record: last high-severity year is the latest high burn (NA when none)", identical(as.integer(R$lastH), as.integer(hiY)))
check("record: a cell's last high-severity year is never after its last fire", all(is.na(R$lastH) | R$lastH <= R$last))
fit <- sev_fit(R$D, X)
check("fit: runs on the synthetic record", !is.null(fit))
check("fit: terrain predictor rises with elevation", cor(fit$eta_ter, X[, "Elevation"]) > 0.9)
check("fit: pinyon-juniper above sagebrush by about the planted 2", abs(diff(fit$bT[c("Shrubland: Sagebrush", "Forest: Pinyon/Juniper Group")]) - 2) < 0.4)
check("fit: the record's mix", abs(fit$sbar[["H"]] - mean(R$D$Sev == "High")) < 1e-12)
v <- sev_veg(fit, cls, age); check("vegetation part: class effect on each cell, 0 for a class the fit did not see", abs(v[1] - (fit$bT[fit$type_of[cls[1]]] + fit$bA[sev_age_cls(age[1])])) < 1e-9 && sev_veg(fit, "Water", 50) == fit$bA[["31-60"]])
check("fit: too few cells gives a reason, not a fit", is.character(sev_fit(R$D[1:50], X)))
thin <- data.table::copy(R$D); thin[Sev != "Low", Sev := "Low"]; thin[1:31, Sev := "High"]; thin[32:130, Sev := "Medium"]
check("fit: a record nearly all low severity (Dorchester: 31 high, 99 medium) gives a reason, not a fit", is.character(r <- sev_fit(thin, X)) && grepl("31 high and 99 medium", r))
sep <- data.table::copy(R$D); sep[Year == 2001, Sev := "Low"]
check("fit: a year with one severity only (separates under year as a factor) still fits", is.list(sev_fit(sep, X)))

# ---- the high-severity rule ----------------------------------------------------------------------------------------------------
hr <- sev_high_rows("Fire: High Severity [Type]", c("Fire: High Severity", "Fire: High Severity Forest"), 5L, 2024L)
check("rule: one multiplier row, 0 on the high member at 0-5 years since its own last fire, under its own type",
      nrow(hr$tmv) == 1 && hr$tmv$Amount == 0 && hr$tmv$TSTMin == 0 && hr$tmv$TSTMax == 5 && hr$tmv$TSTGroupId == hr$tmv$TransitionGroupId && hr$tmv$TransitionMultiplierTypeId == SEV_HIGH_TYPE)
check("rule: the high member's types make its time-since-transition group", nrow(hr$tst) == 2 && all(hr$tst$TransitionGroupId == "Fire: High Severity [Type]"))
check("rule: the years setting carries to the row", sev_high_rows("H", "h", 10L, 2024L)$tmv$TSTMax == 10)
check("years setting: blank or missing = 5, a value as given", sev_gap(data.table()) == 5L && sev_gap(data.table(HighSeverityGap = NA)) == 5L && sev_gap(data.table(HighSeverityGap = 8L)) == 8L)
mem <- c("Fire: High Severity [Type]", "Fire: Medium Severity [Type]", "Fire: Low Severity [Type]")
check("severity keys", identical(unname(sev_key(c(mem, "Fire"))), c("H", "M", "L", NA)))
check("switches: blank, -1, TRUE, 0", !sev_on(data.table(), "SeverityPatches") && sev_on(data.table(SeverityPatches = -1L), "SeverityPatches") &&
      sev_on(data.table(HighSeverityRule = TRUE), "HighSeverityRule") && !sev_on(data.table(HighSeverityRule = 0L), "HighSeverityRule") && !sev_on(data.table(HighSeverityRule = NA), "HighSeverityRule"))

cat(sprintf("%d passed, %d failed\n", n_ok, n_bad)); if (n_bad) quit(status = 1)
