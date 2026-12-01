# the reburn rule: a Fire-group multiplier by time since fire (record, 2000-2023: 0.23 at 1-5 years, 0.85 at 6-10, 1 after), times a
# constant c so the expected burned area (sum of pattern x multiplier) at the run's start equals the pattern's alone
suppressPackageStartupMessages({ library(terra); library(data.table) })
S40 <- "F:/lucasCore/dev/libs/Pyrome 27.ssim.data/Scenario-40/stsim_TransitionSpatialMultiplier"
pb <- values(rast(file.path(S40, "Projection-Fire-Pattern.tif")), mat = FALSE); tst <- values(rast("stsim-dyn/Fire-YearsSince_2023.tif"), mat = FALSE) + 1L   # in 2024
m <- ifelse(tst <= 5, .23, ifelse(tst <= 10, .85, 1)); ok <- !is.na(pb) & !is.na(m)
c0 <- sum(pb[ok]) / sum(pb[ok] * m[ok]); cat(sprintf("share of the pattern's expected fire on land burned 0-5 / 6-10 years before 2024: %.2f / %.2f; compensation c = %.3f\n",
  sum(pb[ok & tst <= 5]) / sum(pb[ok]), sum(pb[ok & tst > 5 & tst <= 10]) / sum(pb[ok]), c0))
RB <- data.table(TransitionGroupId = "Fire", TSTGroupId = "Fire", TSTMin = c(0, 6, 11), TSTMax = c(5, 10, 99999), TransitionMultiplierTypeId = "Fire: Reburn", Amount = round(c(.23, .85, 1) * c0, 4))
print(RB); fwrite(RB, "stsim-dyn/reburn-rows.csv")
