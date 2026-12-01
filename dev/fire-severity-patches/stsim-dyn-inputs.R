# inputs of the dynamic ST-Sim test: (1) static weight maps per severity type, iteration and year (terrain + random field, soft edge
# 0.2); (2) Transition Multipliers on the severity types by state class, age class and time-since-fire class (x3, with the
# per-type correction folded into the time-since-fire rows, normalized so sum_k sbar_k cf_k = 1); (3) the initial time since fire
source("dyn-common.R"); G <- 3; SOFT <- .2; CF <- c(H = 1.16, M = 2.34, L = 1); CF <- CF / sum(CF * c(sbar[["H"]], sbar[["M"]], sbar[["L"]]))
cat(sprintf("correction factors: H %.3f M %.3f L %.3f\n", CF[["H"]], CF[["M"]], CF[["L"]]))
GRP <- c(H = "Fire: High Severity [Type]", M = "Fire: Medium Severity [Type]", L = "Fire: Low Severity [Type]")
sv <- rast(file.path(S40, "Projection-Fire-Severity.tif")); v1 <- values(sv, mat = FALSE); el <- which(!is.na(v1) & v1 > 0)
set.seed(2025); rows <- list()
for (it in 1:5) for (y in 2024:2050) { W <- static_w(sv, 1, SOFT)
  for (k in names(GRP)) { out <- v1; out[el] <- round(W[el, k], 3); f <- sprintf("stsim-dyn/Severity-Static-%s_it%d_%d.tif", k, it, y)
    writeRaster(setValues(sv, out), f, overwrite = TRUE, datatype = "FLT4S", gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3"))
    rows[[length(rows) + 1]] <- data.table(Iteration = it, Timestep = y, TransitionGroupId = GRP[[k]], File = normalizePath(f, winslash = "/")) } }
fwrite(rbindlist(rows), "stsim-dyn/spatial-rows.csv")
# multipliers: m_k(class) = P_k(G x beta) / sbar_k
con <- dbConnect(RSQLite::SQLite(), L, flags = RSQLite::SQLITE_RO); scl <- as.data.table(dbGetQuery(con, "SELECT Name FROM stsim_StateClass"))$Name; dbDisconnect(con)
mk <- function(beta) { m <- mult(G * beta); colnames(m) <- c("H", "M", "L"); m }
TM <- list()
bs <- beta_type(scl); keep <- abs(bs) > 1e-9; m <- mk(bs[keep])
for (k in names(GRP)) TM[[length(TM) + 1]] <- data.table(TransitionGroupId = GRP[[k]], StateClassId = scl[keep], TransitionMultiplierTypeId = "Fire Severity: State Class", Amount = round(m[, k], 4))
AB <- data.table(Lab = AL, AgeMin = c(0, 11, 31, 61, 101), AgeMax = c(10, 30, 60, 100, 99999)); m <- mk(unname(bA[AB$Lab]))
for (k in names(GRP)) TM[[length(TM) + 1]] <- data.table(TransitionGroupId = GRP[[k]], AgeMin = AB$AgeMin, AgeMax = AB$AgeMax, TransitionMultiplierTypeId = "Fire Severity: Age", Amount = round(m[, k], 4))
FB <- data.table(Lab = c("0-10", "11-20", "21-39", "none"), TSTMin = c(0, 11, 21, 40), TSTMax = c(10, 20, 39, 99999)); m <- mk(unname(bF[FB$Lab]))
for (k in names(GRP)) TM[[length(TM) + 1]] <- data.table(TransitionGroupId = GRP[[k]], TSTGroupId = "Fire", TSTMin = FB$TSTMin, TSTMax = FB$TSTMax, TransitionMultiplierTypeId = "Fire Severity: Time Since Fire", Amount = round(m[, k] * CF[[k]], 4))
TM <- rbindlist(TM, fill = TRUE); fwrite(TM, "stsim-dyn/multiplier-rows.csv"); cat(nrow(TM), "multiplier rows\n"); print(TM[TransitionMultiplierTypeId != "Fire Severity: State Class"])
# initial time since fire (2023): years since the history's last fire in the cell, 99 where none since 1986
Hf <- maps(38); last <- rep(NA_integer_, ncell(T)); for (y in sort(as.integer(names(Hf)))) last[values(rast(Hf[[as.character(y)]]), mat = FALSE) %in% c(300, 301, 302)] <- y
tst <- ifelse(is.na(last), 99L, 2023L - last); tst[is.na(v1)] <- NA
writeRaster(setValues(sv, tst), "stsim-dyn/Fire-YearsSince_2023.tif", overwrite = TRUE, datatype = "INT2U", gdal = "COMPRESS=DEFLATE")
cat(sprintf("initial time since fire: %.1f%% of cells burned since 1986\n", 100 * mean(tst[!is.na(tst)] < 99)))
