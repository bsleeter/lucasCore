# tune-dyn.R with a constant factor per severity type (cf), set so the simulated mix matches the original run's (46)
src <- readLines("tune-dyn.R"); i <- grep("^base <- readRDS", src); eval(parse(text = src[1:(i - 1)]))
dyn_m <- function(y, last, g = 0) { s <- S[[as.character(y)]]; tsf <- ifelse(is.na(last), 40L, y - last)
  mult(1.5 * beta_type(s$cls)) * mult(1.5 * (unname(bA[age_cls(s$age)]) %|% 0)) * mult(2 * unname(bF[tsf_cls(tsf)])) }
run2 <- function(lambda, soft, g, cf, lab) { set.seed(7); last <- last0; out <- list(); A <- list()
  for (y in sort(as.integer(names(Pf)))) { r <- rast(Pf[[as.character(y)]]); v <- values(r, mat = FALSE); i <- which(v %in% c(300, 301, 302))
    if (length(i)) { e <- c(H = mean(v[i] == 300), M = mean(v[i] == 302), L = mean(v[i] == 301)) * cf
      W <- static_w(r, lambda, soft)[i, , drop = FALSE] * dyn_m(y, last, g)[i, , drop = FALSE]; W <- sweep(W, 2, e, "*"); W <- W / rowSums(W)
      u <- runif(length(i)); k <- ifelse(u < W[, 1], 300, ifelse(u < W[, 1] + W[, 2], 302, 301)); w <- v; w[i] <- k
      out[[as.character(y)]] <- setValues(r, w); A[[length(A) + 1]] <- data.table(H = k == 300, e = model_eta(y, last)[i]) }
    last[v %in% c(300, 301, 302)] <- y }
  St <- rbindlist(lapply(names(out), function(y) stats_of(out[[y]])[, Year := as.integer(y)])); a <- rbindlist(A)
  list(s = summ(St, lab)[, AUC := auc(a[H == TRUE, e], a[H == FALSE, e])], maps = out) }
base <- readRDS("stats-base.rds"); tgt <- summ(base$P, "x")[match(c("High", "Medium", "Low"), Severity), Share]
res <- list(); for (cfg in list(c(.2, 0))) { cf <- c(H = 1, M = 1, L = 1)
  for (pass in 1:3) { r <- run2(1, cfg[1], 0, cf, sprintf("soft edge %g, type and age x1.5, time since fire x2, pass %d", cfg[1], pass)); sh <- r$s[match(c("High", "Medium", "Low"), Severity), Share]
    cf <- cf * tgt / sh; cf <- cf / cf[["L"]] }
  res[[length(res) + 1]] <- r$s; cat(sprintf("soft %g x%g: factors H %.2f M %.2f L %.2f\n", cfg[1], cfg[2], cf[["H"]], cf[["M"]], cf[["L"]])) }
out <- rbind(summ(base$H, "Record"), summ(base$P, "Projection now"), rbindlist(res), fill = TRUE)
w <- dcast(out, Source + AUC ~ Severity, value.var = c("SameNeighbour", "AWPatchHa", "Share"))
print(w[, .(Source, ModelAUC = AUC, SN_H = SameNeighbour_High, SN_M = SameNeighbour_Medium, SN_L = SameNeighbour_Low, Patch_H = AWPatchHa_High, Patch_M = AWPatchHa_Medium, Share_H = Share_High, Share_M = Share_Medium)], digits = 3)
saveRDS(cf, "cf-calib.rds")
