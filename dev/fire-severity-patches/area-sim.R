# expected burned area relative to the original run, simulated cell by cell (no spread): each cell's annual burn probability is the
# FSim pattern x the severity multipliers' area effect for its time-since-fire class (state class and age held at 2023) x the reburn
# rule; the distribution of years since fire is carried forward 2024-2050 from the 2023 map. Checked against runs 59, 64, 67, 70.
src <- readLines("area-factor.R"); eval(parse(text = src[!startsWith(src, "cat(") & !startsWith(src, "CF64")]))
t0 <- pmin(values(rast("stsim-dyn/Fire-YearsSince_2023.tif"), mat = FALSE), 40L)
set.seed(1); WS <- static_w(sv, 1, .2); ok <- which(pb > 0 & !is.na(cls) & !is.na(t0)); p0 <- pmin(1, pb[ok]); ws <- WS[ok, ]
TC <- c("0-10", "11-20", "21-39", "none"); tcls <- function(t) as.character(cut(pmin(t, 40), c(-1, 10, 20, 39, 40), labels = TC))
S_of <- function(gT, gA, gF, CF) { a <- ws * mult(gT * beta_type(cls[ok])) * mult(gA * (unname(bA[age_cls(age[ok])]) %|% 0))
  sapply(TC, function(c) drop((a * sweep(mult(gF * rep(unname(bF[c]), length(ok))), 2, CF, "*")) %*% c(sbar[["H"]], sbar[["M"]], sbar[["L"]]))) }
sim <- function(S, rb, yrs = 27) { n <- length(ok); D <- matrix(0, n, 40); D[cbind(seq_len(n), pmin(40L, pmax(1L, t0[ok] + 1L)))] <- 1   # years since fire in 2024
  tc <- match(tcls(1:40), TC); rr <- ifelse(1:40 <= 5, rb[1], ifelse(1:40 <= 10, rb[2], rb[3])); A <- numeric(yrs)
  for (y in seq_len(yrs)) { P <- pmin(1, p0 * S[, tc] * rep(rr, each = n)); B <- D * P; b <- rowSums(B); A[y] <- sum(b) / sum(p0)
    N <- matrix(0, n, 40); N[, 2:40] <- (D - B)[, 1:39]; N[, 40] <- N[, 40] + (D - B)[, 40]; N[, 1] <- b; D <- N }
  A }
runs <- list(`59` = list(3, 3, 3, c(H = .872, M = 1.759, L = .752), c(1, 1, 1), .846),
             `64` = list(3, 3, 3, c(H = .872, M = 1.759, L = .752), c(.2669, .9863, 1.1604), .861),
             `67` = list(1.5, 1.5, 2, c(H = .985, M = 1.412, L = .851), c(.3036, 1.1219, 1.3198), 1.002),
             `70` = list(1.5, 1.5, 2, c(H = 1.050, M = 1.394, L = .841), c(.1623, .9201, 1.3498), .980))
base <- sim(matrix(1, length(ok), 4), c(1, 1, 1))
for (r in names(runs)) { x <- runs[[r]]; a <- sim(S_of(x[[1]], x[[2]], x[[3]], x[[4]]), x[[5]]) / base
  cat(sprintf("run %s: predicted %.3f (2024 %.3f, 2050 %.3f), observed %.3f, ratio %.3f\n", r, mean(a), a[1], a[27], x[[6]], x[[6]] / mean(a))) }
