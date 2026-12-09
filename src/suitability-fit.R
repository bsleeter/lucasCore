# =============================================================================
# suitability-fit.R - one surface of stage 10: its sample of a year, and its fit, out-of-sample test, response curves and map
# =============================================================================
# Stage 10 fitted its surfaces one after another: each sampled its years, fitted twice, mapped twice. Nothing of one surface is
# used by another, so (2026-12-08) the years are sampled once for every surface (a worker reads a year's layers once, not once a
# surface) and the surfaces are then fitted side by side, a process each (a Kitsap test library: 221 seconds of the stage one
# after another). The two functions here are what a worker runs; they take file paths and plain values, call nothing of
# SyncroSim, and give back what the stage logs and writes, so its log and tables are as they were.
# A worker is given lc_group(), covs() and OWNERS by the stage (src/10-transition-suitability.R).
# =============================================================================

# one surface's sample of year y: its events, a random draw of its controls (seeded by the year) and their covariates.
# a: the surface's settings and the files of the fitting grid's layers; v(f): a layer's values
suit_sample_year <- function(y, a, v) {
  inS <- function(x) if (length(a$sc)) x %in% a$sc else !(x %in% a$nots)
  p <- v(a$nl[[as.character(y - 1)]]); q <- v(a$nl[[as.character(y)]]); g <- v(a$gap); rg <- v(a$reg)
  burn <- Reduce(`|`, lapply((y - a$bw):y, function(k) { b <- v(a$bf[[as.character(k)]]); !is.na(b) & b > 0 }))
  el <- which(!is.na(rg) & !is.na(p) & inS(p) & !(g %in% a$exg) & !burn)
  # LCMS: Tree Removal, stand-replacing when NLCD shows shrub or grass that year or within two; no tree removal is a control
  tr <- if (!is.null(a$lc)) { e <- v(a$lc[[as.character(y)]])[el]; !is.na(e) & e > 0 } else rep(FALSE, length(el))
  isev <- if (!is.null(a$rfy)) { e <- v(a$rfy)[el]; !is.na(e) & e == y   # Reforestation: the stage 5 rule's year
  } else if (!is.null(a$lf)) { e <- v(a$lf[[as.character(y)]])[el]; !is.na(e) & e > 0
  } else if (!is.null(a$lc)) { sr <- Reduce(`|`, lapply(y:min(y + 2, a$y1), function(k) v(a$nl[[as.character(k)]])[el] %in% c(52, 71)))
    if (a$kind == "standrep") tr & sr else tr & !sr
  } else q[el] %in% a$to
  ks <- if (is.na(a$fk)) integer() else if (a$fk == "return") max(a$y0, y - 1 - a$fn):(y - 2) else if (y < a$y1) (y + 1):min(y + a$fn, a$y1) else integer()
  ks <- ks[ks >= a$y0 & ks <= a$y1 & (a$fk != "return" | ks <= y - 2)]
  fl <- if (length(ks)) Reduce(`|`, lapply(ks, function(k) v(a$nl[[as.character(k)]])[el] %in% (if (a$fk == "return") a$to else a$sc))) else rep(FALSE, length(el))
  ev <- el[isev & !fl]; ne <- el[!isev & !tr & inS(q[el])]   # controls: eligible cells that stayed within the source classes
  set.seed(y); ctrl <- if (length(ne)) sample(ne, min(a$nctrl, length(ne))) else integer(); cells <- c(ev, ctrl)
  d <- data.table::data.table(Year = y, Event = rep(c(1L, 0L), c(length(ev), length(ctrl))), W = rep(c(1, length(ne) / max(1, length(ctrl))), c(length(ev), length(ctrl))), LC = lc_group(p[cells]))
  for (k in names(a$lp[[as.character(y)]])) d[[k]] <- v(a$lp[[as.character(y)]][[k]])[cells]
  list(d = d, ps = data.table::data.table(Year = y, Cells = a$patch(ev, a$nc))) }
# year y for every surface of A (a list of such settings by surface): a layer the surfaces share is read once
suit_sample_surfaces <- function(y, A) { A[[1]]$clear(); terra::terraOptions(progress = 0, memfrac = 0.04)
  memo <- new.env(); v <- function(f) { if (is.null(memo[[f]])) memo[[f]] <- terra::values(terra::rast(f), mat = FALSE); memo[[f]] }
  lapply(A, function(a) suit_sample_year(y, a, v)) }

# a smooth's basis cannot be larger than its covariate's distinct values in the sample (mgcv stops: "fewer unique covariate
# combinations than specified maximum degrees of freedom"; Lassen 150 m, Reforestation): k shrinks to the distinct values - 1,
# and a covariate with fewer than 4 distinct values leaves the model. note(text): what to log
suit_fit_terms <- function(d, tm, sname, note) { out <- character(); for (t in tm) { m <- regmatches(t, regexec("^s\\(([A-Za-z0-9_]+), k = ([0-9]+)\\)$", t))[[1]]
    if (!length(m)) { out <- c(out, t); next }
    u <- data.table::uniqueN(d[[m[2]]][!is.na(d[[m[2]]])]); if (u < 4) { note(sprintf("%s: %s dropped (%d distinct values in the sample)", sname, m[2], u)); next }
    out <- c(out, if (u - 1 < as.integer(m[3])) sprintf("s(%s, k = %d)", m[2], u - 1L) else t) }
  out }

# One surface: the fit on the years before the test years, its map scored on the test years, then the fit on every year, the
# response curves and the map from the historical end year. j: smp (the sample), tm (the model terms), sname, the surface's settings
# (sc, nots, exg, lft, lck, to, adj, share_k), the years (y0, y1, test_y, bw), the layer files (nl by year, lp for the test year
# and the end year, lf, lc and bf by year, gap, reg, study), cont (the covariates with a curve) and nthreads.
# Gives notes1 (logged before the test), notes2 (logged with it), tm, test (NULL or ty, auc, top, n1), rnd, and when the fitted
# map is used dev, curves, pv (the map over the fitting grid's cells) and adj (NULL or xs, amt).
suit_fit_surface <- function(j) { suppressPackageStartupMessages({ library(terra); library(data.table); library(mgcv) })
  if (is.function(j$clear)) j$clear(); terraOptions(progress = 0)
  smp <- j$smp; sname <- j$sname; y0 <- j$y0; y1 <- j$y1; sc <- j$sc; exg <- j$exg; lft <- j$lft; lck <- j$lck; to <- j$to; share_k <- j$share_k
  notes <- character(); note <- function(s) notes <<- c(notes, s)
  v <- function(f) values(rast(f), mat = FALSE); inS <- function(x) if (length(sc)) x %in% sc else !(x %in% j$nots)
  gapv <- v(j$gap)
  tm <- j$tm; if (nlevels(smp$GAP) < 2) tm <- setdiff(tm, "GAP"); if (nlevels(smp$County) < 2) tm <- tm[!grepl("County", tm)]; if (nlevels(smp$LC) < 2) tm <- setdiff(tm, "LC")
  if ("Owner" %in% tm && nlevels(smp$Owner) < 2) tm <- setdiff(tm, "Owner")
  tm <- suit_fit_terms(smp, tm, sname, note); form <- as.formula(paste("Event ~", paste(tm, collapse = " + ")))
  notes1 <- notes; notes <- character()
  fitm <- function(d) { tt <- suit_fit_terms(d, tm, sname, note); f <- if (identical(tt, tm)) form else as.formula(paste("Event ~", paste(tt, collapse = " + ")))
    bam(f, family = binomial, data = d, weights = W / mean(W), discrete = TRUE, nthreads = j$nthreads) }
  lev <- list(LC = levels(smp$LC), GAP = levels(smp$GAP), County = levels(smp$County), Owner = if ("Owner" %in% names(smp)) levels(smp$Owner))
  # predict over chosen cells of the fitting grid from year y conditions; hold the share that adjacency carries in the run at a typical value
  hold <- if (j$adj && any(startsWith(tm, sprintf("s(%s,", share_k)))) median(smp[Event == 0][[share_k]], na.rm = TRUE) else NA_real_
  pred_g <- function(m, y, cells) { lp <- j$lp[[as.character(y)]]; n <- v(j$nl[[as.character(y)]])[cells]; p <- rep(0, length(cells))
    ok <- !is.na(n) & inS(n) & !(gapv[cells] %in% exg)
    d <- data.table(LC = lc_group(n)); for (k in names(lp)) d[[k]] <- v(lp[[k]])[cells]
    ok <- ok & !is.na(d$LC) & !is.na(d$Slope) & (as.character(d$County) %in% lev$County | !any(grepl("County", tm)))
    d <- covs(d[ok]); if (!is.na(hold)) d[[share_k]] <- hold
    d[, `:=`(LC = factor(LC, lev$LC), GAP = factor(GAP, lev$GAP), County = factor(County, lev$County))]
    if ("Owner" %in% names(d)) d[, Owner := factor(Owner, lev$Owner)]
    if (nrow(d)) p[ok] <- predict(m, d, type = "response", block.size = 5e5); p[is.na(p)] <- 0; p }
  out <- list(notes1 = notes1, tm = tm, test = NULL, rnd = FALSE)
  if (j$test_y > 0 && y1 - j$test_y > y0 + 5) { ty <- y1 - j$test_y
    m1 <- fitm(smp[Year <= ty]); cells <- which(!is.na(v(j$reg)))
    pr <- pred_g(m1, ty, cells); a0 <- v(j$nl[[as.character(ty)]])[cells]
    hit <- if (!is.na(lft)) Reduce(`|`, lapply((ty + 1):y1, function(k) { e <- v(j$lf[[as.character(k)]])[cells]; !is.na(e) & e > 0 }))
      else if (!is.na(lck)) Reduce(`|`, lapply((ty + 1):y1, function(k) { e <- v(j$lc[[as.character(k)]])[cells]; t <- !is.na(e) & e > 0
        sr <- Reduce(`|`, lapply(k:min(k + 2, y1), function(i) v(j$nl[[as.character(i)]])[cells] %in% c(52, 71))); if (lck == "standrep") t & sr else t & !sr }))
      else v(j$nl[[as.character(y1)]])[cells] %in% to
    burn <- Reduce(`|`, lapply((ty - j$bw):y1, function(k) { b <- v(j$bf[[as.character(k)]])[cells]; !is.na(b) & b > 0 }))
    el <- !is.na(a0) & inS(a0) & !(gapv[cells] %in% exg) & !burn
    s <- data.table(p = pr[el], n = hit[el])[order(-p)][, `:=`(land = seq_len(.N) / .N, got = cumsum(n) / max(1, sum(n)))]
    top <- vapply(c(0.01, 0.10), function(q) s[which(land >= q)[1], got], 0)
    r <- frank(s$p); n1 <- as.numeric(sum(s$n)); n0 <- as.numeric(sum(!s$n)); aucv <- (sum(r[s$n]) - n1 * (n1 + 1) / 2) / (n1 * n0)
    out$test <- list(ty = ty, auc = aucv, top = top, n1 = n1)
    # a map no better than random (AUC 0.5 or below, or no change in the test years to score it on): the surface is placed at random
    out$rnd <- !(is.finite(aucv) && aucv > 0.5); rm(m1, pr, s, r) }
  out$notes2 <- notes; if (out$rnd) return(out)
  m <- fitm(smp); out$dev <- summary(m)$dev.expl
  # response curves (others at typical unchanged-land values)
  ctl0 <- smp[Event == 0]; base <- ctl0[1][rep(1, 60)]; vs <- intersect(j$cont, all.vars(form)); med0 <- lapply(setNames(vs, vs), function(k) median(ctl0[[k]], na.rm = TRUE))
  out$curves <- lapply(setNames(vs, vs), function(k) {
    xs <- seq(quantile(smp[[k]], 0.01, na.rm = TRUE), quantile(smp[[k]], 0.99, na.rm = TRUE), length.out = 60); nd <- copy(base)
    for (i in vs) nd[[i]] <- med0[[i]]
    nd[[k]] <- xs; ef <- predict(m, nd, type = "link", exclude = grep("County", tm, value = TRUE))
    data.table(Covariate = k, X = if (grepl("^l", k)) expm1(xs) else xs, Effect = ef - max(ef)) })
  # the surface from the historical end year over the study area
  std <- v(j$study); cells <- which(!is.na(std)); pv <- rep(NA_real_, length(std)); pv[cells] <- pred_g(m, y1, cells); out$pv <- pv
  # adjacency: the fitted share curve, scaled to 1 at its highest
  if (j$adj && any(startsWith(tm, sprintf("s(%s,", share_k)))) { xs <- seq(0, 1, 0.05); nd <- ctl0[1][rep(1, length(xs))]
    for (i in setdiff(vs, share_k)) nd[[i]] <- med0[[i]]
    nd[[share_k]] <- xs; ef <- predict(m, nd, type = "link", exclude = grep("County", tm, value = TRUE)); out$adj <- list(xs = xs, amt = exp(ef - max(ef))) }
  out }
