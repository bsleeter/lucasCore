# one multiplier type keyed by state class x age class x time-since-fire class, m_k = P_k(gT bT + gA bA + gF bF) / sbar_k: neutral on
# burned area at the long-run mix by construction; static surface = terrain + random field (soft edge 0.2), as in runs 59-70
SRCF <- readLines("tune-fsim.R"); eval(parse(text = SRCF[1:(grep("^runf <- ", SRCF) - 1)]))
jm <- function(y, last, gT, gA, gF) { s <- S[[as.character(y)]]; tsf <- ifelse(is.na(last), 40L, y - last)
  mult(gT * beta_type(s$cls) + gA * (unname(bA[age_cls(s$age)]) %|% 0) + gF * unname(bF[tsf_cls(tsf)])) }
src2 <- SRCF[grep("^runf <- ", SRCF):length(SRCF)]; src2 <- sub("W <- static_f(r, g)[i, , drop = FALSE] * tsfm(y, last, gF)[i, , drop = FALSE]", "W <- static_f(r, 0)[i, , drop = FALSE] * jm(y, last, g[1], g[2], g[3])[i, , drop = FALSE]", src2, fixed = TRUE)
src2 <- sub("^R <- list[(].*", 'R <- list(runf(c(1, 1, 1), 0, "joint x1"), runf(c(1.5, 1.5, 2), 0, "joint x1.5/1.5/2"), runf(c(2, 2, 3), 0, "joint x2/2/3"))', src2)
eval(parse(text = src2))
