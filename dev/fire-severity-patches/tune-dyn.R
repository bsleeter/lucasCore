# offline: ST-Sim's severity draw on result 46's iteration-1 fires, each cell's type drawn with probability proportional to
# e_k (the year's mix) x static w_k x the state, age and time-since-fire multipliers of the cell in the year before
source("dyn-common.R")
con <- dbConnect(RSQLite::SQLite(), L, flags = RSQLite::SQLITE_RO); q <- function(s) as.data.table(dbGetQuery(con, s))
sc <- q("SELECT Id, Name FROM stsim_StateClass"); st <- q("SELECT Timestep, Filename FROM stsim_OutputSpatialState WHERE ScenarioId = 46 AND Iteration = 1")
ag <- q("SELECT Timestep, Filename FROM stsim_OutputSpatialAge WHERE ScenarioId = 46 AND Iteration = 1"); dbDisconnect(con)
pth <- function(folder, f) file.path(paste0(L, ".data"), "Scenario-46", folder, basename(f))
Pf <- maps(46); Hf <- maps(38); last0 <- rep(NA_integer_, ncell(T)); for (y in sort(as.integer(names(Hf)))) last0[values(rast(Hf[[as.character(y)]]), mat = FALSE) %in% c(300, 301, 302)] <- y
S <- list(); for (y in sort(as.integer(names(Pf)))) { p <- y - 1L
  S[[as.character(y)]] <- list(cls = sc$Name[match(values(rast(pth("stsim_OutputSpatialState", st[Timestep == p, Filename])), mat = FALSE), sc$Id)],
                               age = values(rast(pth("stsim_OutputSpatialAge", ag[Timestep == p, Filename])), mat = FALSE)) }
dyn_m <- function(y, last, g = 1) { s <- S[[as.character(y)]]; tsf <- ifelse(is.na(last), 40L, y - last)
  mult(g * beta_type(s$cls)) * mult(g * (unname(bA[age_cls(s$age)]) %|% 0)) * mult(g * unname(bF[tsf_cls(tsf)])) }
`%|%` <- function(a, b) { a[is.na(a)] <- b; a }
model_eta <- function(y, last) { s <- S[[as.character(y)]]; tsf <- ifelse(is.na(last), 40L, y - last); eta_ter + beta_type(s$cls) + (unname(bA[age_cls(s$age)]) %|% 0) + unname(bF[tsf_cls(tsf)]) }
auc <- function(pos, neg) { r <- rank(c(pos, neg)); (sum(r[seq_along(pos)]) - length(pos) * (length(pos) + 1) / 2) / (length(pos) * as.numeric(length(neg))) }
run <- function(lambda, soft = .15, g = 1) { set.seed(7); last <- last0; out <- list(); A <- list()
  for (y in sort(as.integer(names(Pf)))) { r <- rast(Pf[[as.character(y)]]); v <- values(r, mat = FALSE); i <- which(v %in% c(300, 301, 302))
    if (length(i)) { e <- c(H = mean(v[i] == 300), M = mean(v[i] == 302), L = mean(v[i] == 301))
      W <- static_w(r, lambda, soft)[i, , drop = FALSE] * dyn_m(y, last, g)[i, , drop = FALSE]; W <- sweep(W, 2, e, "*"); W <- W / rowSums(W)
      u <- runif(length(i)); k <- ifelse(u < W[, 1], 300, ifelse(u < W[, 1] + W[, 2], 302, 301)); w <- v; w[i] <- k
      out[[as.character(y)]] <- setValues(r, w); A[[length(A) + 1]] <- data.table(H = k == 300, e = model_eta(y, last)[i]) }
    last[v %in% c(300, 301, 302)] <- y }
  St <- rbindlist(lapply(names(out), function(y) stats_of(out[[y]])[, Year := as.integer(y)])); a <- rbindlist(A)
  summ(St, sprintf("field %g, soft edge %g, multipliers x%g", lambda, soft, g))[, AUC := auc(a[H == TRUE, e], a[H == FALSE, e])] }
base <- readRDS("stats-base.rds"); G <- CJ(l = 1, s = c(.15, .2), g = c(2, 3)); res <- rbindlist(lapply(seq_len(nrow(G)), function(j) run(G$l[j], G$s[j], G$g[j])))
out <- rbind(summ(base$H, "Record"), summ(base$P, "Projection now"), res, fill = TRUE)
w <- dcast(out, Source + AUC ~ Severity, value.var = c("SameNeighbour", "AWPatchHa", "Share"))
print(w[, .(Source, ModelAUC = AUC, SN_H = SameNeighbour_High, SN_M = SameNeighbour_Medium, SN_L = SameNeighbour_Low, Patch_H = AWPatchHa_High, Patch_M = AWPatchHa_Medium, Share_H = Share_High, Share_L = Share_Low)], digits = 3)
