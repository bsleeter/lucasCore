# the expected burned area relative to the original setup: ST-Sim's expected area is the sum over cells of the Fire types'
# probability x multipliers, so the factor is sum(pattern x sum_k sbar_k w_k m_k x reburn) / sum(pattern), at the run's start
# (state class and age at 2023, the initial time since fire); checked against result 64 (346 / 402 = 0.86)
source("dyn-common.R")
con <- dbConnect(RSQLite::SQLite(), L, flags = RSQLite::SQLITE_RO); q <- function(s) as.data.table(dbGetQuery(con, s)); sc <- q("SELECT Id, Name FROM stsim_StateClass")
f38 <- function(tab) file.path(paste0(L, ".data"), "Scenario-38", tab, basename(q(sprintf("SELECT Filename FROM %s WHERE ScenarioId = 38 AND Timestep = 2023", tab))$Filename))
cls <- sc$Name[match(values(rast(f38("stsim_OutputSpatialState")), mat = FALSE), sc$Id)]; age <- values(rast(f38("stsim_OutputSpatialAge")), mat = FALSE); dbDisconnect(con)
tst <- values(rast("stsim-dyn/Fire-YearsSince_2023.tif"), mat = FALSE) + 1L
`%|%` <- function(a, b) { a[is.na(a)] <- b; a }
dynm <- function(gT, gA, gF, CF) mult(gT * beta_type(cls)) * mult(gA * (unname(bA[age_cls(age)]) %|% 0)) * sweep(mult(gF * unname(bF[tsf_cls(tst)])), 2, CF, "*")
reb <- function(c0) ifelse(tst <= 5, .23, ifelse(tst <= 10, .85, 1)) * c0
sv <- rast(file.path(S40, "Projection-Fire-Severity.tif")); ok <- which(pb > 0 & !is.na(cls) & !is.na(tst))
factor_of <- function(gT, gA, gF, CF, c0, n = 3) mean(vapply(seq_len(n), function(s) { set.seed(s); W <- static_w(sv, 1, .2) * dynm(gT, gA, gF, CF)
  tot <- drop(W[ok, , drop = FALSE] %*% c(sbar[["H"]], sbar[["M"]], sbar[["L"]])) * reb(c0)[ok]; sum(pb[ok] * tot) / sum(pb[ok]) }, 0))
CF64 <- c(H = .872, M = 1.759, L = .752)
cat(sprintf("run 59 (no reburn rule): predicted %.3f, observed %.3f\n", factor_of(3, 3, 3, CF64, 1), 340 / 402))
cat(sprintf("run 64 (reburn rule):    predicted %.3f, observed %.3f\n", factor_of(3, 3, 3, CF64, 1.1604), 346 / 402))
