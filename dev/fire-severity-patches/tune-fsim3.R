# FSim design, offline on result 46's iteration-1 fires: a static surface z = terrain + g x (state class + age effects at 2023) +
# random field, split at the long-run mix by quantiles weighted by the FSim pattern (soft edge 0.2), so the static weights leave burned
# area unchanged in every cell; plus one multiplier type by time since fire, m_k = P_k(gF x bF) / sbar_k. No per-type correction.
src <- readLines("tune-dyn.R"); i <- grep("^base <- readRDS", src); eval(parse(text = src[1:(i - 1)]))
con <- dbConnect(RSQLite::SQLite(), L, flags = RSQLite::SQLITE_RO); q <- function(s) as.data.table(dbGetQuery(con, s))
f38 <- function(tab) file.path(paste0(L, ".data"), "Scenario-38", tab, basename(q(sprintf("SELECT Filename FROM %s WHERE ScenarioId = 38 AND Timestep = 2023", tab))$Filename))
cls23 <- sc$Name[match(values(rast(f38("stsim_OutputSpatialState")), mat = FALSE), sc$Id)]; age23 <- values(rast(f38("stsim_OutputSpatialAge")), mat = FALSE); dbDisconnect(con)
veg23 <- beta_type(cls23) + (unname(bA[age_cls(age23)]) %|% 0); veg23[is.na(veg23)] <- 0
static_f <- function(r, g, soft = .2, fl = 0) { z <- eta_ter + g * veg23 + (.5 * one(r, 32) + one(r, 6) + .3 * rnorm(ncell(r))) / sqrt(1.34); k <- which(pb > 0 & !is.na(z))
  qH <- wq(z[k], pb[k], 1 - sbar[["H"]]); qM <- wq(z[k], pb[k], 1 - sbar[["H"]] - sbar[["M"]]); s_ <- soft * sd(z[k])
  pH <- plogis((z - qH) / s_); pGeM <- plogis((z - qM) / s_); (1 - fl) * cbind(H = pH / sbar[["H"]], M = pmax(pGeM - pH, 0) / sbar[["M"]], L = (1 - pGeM) / sbar[["L"]]) + fl }
tsfm <- function(y, last, gF) { tsf <- ifelse(is.na(last), 40L, y - last); mult(gF * unname(bF[tsf_cls(tsf)])) }
runf <- function(g, gF, lab, soft = .2, fl = 0) { set.seed(7); last <- last0; out <- list(); C <- list(); ar <- 0
  for (y in sort(as.integer(names(Pf)))) { r <- rast(Pf[[as.character(y)]]); v <- values(r, mat = FALSE); i <- which(v %in% c(300, 301, 302))
    if (length(i)) { e <- c(H = mean(v[i] == 300), M = mean(v[i] == 302), L = mean(v[i] == 301)); W <- static_f(r, g, soft, fl)[i, , drop = FALSE] * tsfm(y, last, gF)[i, , drop = FALSE]
      ar <- ar + sum(W %*% e); W <- sweep(W, 2, e, "*"); W <- W / rowSums(W)
      u <- runif(length(i)); k <- ifelse(u < W[, 1], 300, ifelse(u < W[, 1] + W[, 2], 302, 301)); w <- v; w[i] <- k; out[[as.character(y)]] <- setValues(r, w)
      s <- S[[as.character(y)]]; C[[length(C) + 1]] <- data.table(H = k == 300, TSF = tsf_cls(ifelse(is.na(last[i]), 40L, y - last[i])), Cover = sub(":.*", "", s$cls[i]), Type = s$cls[i]) }
    last[v %in% c(300, 301, 302)] <- y }
  St <- rbindlist(lapply(names(out), function(y) stats_of(out[[y]])[, Year := as.integer(y)]))
  cat(sprintf("%s: severity weights' area effect on burned cells %.3f\n", lab, ar / sum(sapply(Pf, function(f) sum(values(rast(f), mat = FALSE) %in% c(300, 301, 302))))))
  list(s = summ(St, lab), c = rbindlist(C)[, Run := lab]) }
R <- list(runf(.7, 3, "floor .15, tsf x3", .2, .15), runf(.7, 4, "floor .15, tsf x4", .2, .15), runf(.7, 3, "floor .3, tsf x3", .2, .3), runf(.7, 4, "floor .3, tsf x4", .2, .3))
base <- readRDS("stats-base.rds"); FDd <- readRDS("fuels-data.rds"); rec <- FDd[, .(H = Sev == "High", TSF = as.character(TSFc), Cover, Type)][, Run := "Record"]
out <- rbind(summ(base$H, "Record"), rbindlist(lapply(R, `[[`, "s"))); w <- dcast(out, Source ~ Severity, value.var = c("SameNeighbour", "Share"))
print(w[, .(Source, SN_H = SameNeighbour_High, SN_M = SameNeighbour_Medium, Share_H = Share_High, Share_M = Share_Medium, Share_L = Share_Low)], digits = 3)
A <- rbind(rec, rbindlist(lapply(R, `[[`, "c")), fill = TRUE)
cat("\nhigh share by time since fire:\n"); print(dcast(A[, .(v = round(mean(H), 3)), by = .(Run, TSF)], TSF ~ Run, value.var = "v"))
cat("\nhigh share by cover:\n"); print(dcast(A[Cover %in% c("Forest", "Shrubland", "Grassland"), .(v = round(mean(H), 3)), by = .(Run, Cover)], Cover ~ Run, value.var = "v"))
top <- rec[Cover == "Forest", .N, by = Type][order(-N)][1:7, Type]; cat("\nhigh share, forest types:\n"); print(dcast(A[Type %in% top, .(v = round(mean(H), 3)), by = .(Run, Type = sub("Forest: | Group", "", Type))], Type ~ Run, value.var = "v"))
