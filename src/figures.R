# =============================================================================
# figures.R - report figures of a Build result (sourced by stage 12, src/12-build-figures.R; no SyncroSim calls, so it can be
# tested on a result's files and tables directly: dev/figures/test_figures.R)
# =============================================================================
# The format of lucasFireC2F's report figures (its src/report.R): each figure is one PNG headed "Figure N. Title" with a note line
# (study area, years, grid), and lettered panels. Maps sit on shaded relief of the elevation data source that runs on, light grey,
# past the study area; inside it the classes are blended into the relief, each panel has its title and subtitle above it and a
# colour strip (classed values) or a key (named classes) below. Panels go side by side, or one under another when the study area is
# wide (height / width under 0.75). Charts are base R, lettered the same way. Each figure is drawn only when its inputs are present:
#   maps    study area and strata | initial land cover (state class, forest type, stand age) | initial carbon (total, live, soil) |
#           site productivity (multiplier, mean site class)
#   charts  area and carbon by state class | growth curves | decay calibration | land-use change | disturbance | climate | checks
# build_figures(I, outdir) returns one row per PNG (Figure, Title, Caption, FileName).
# I: strata (list of 3 SpatRasters: primary, secondary, tertiary), strata_names (list of 3 data.tables Id, Name), strata_sources
#    (secondary and tertiary source names), sc (SpatRaster), sc_list (Name, Id, Color "a,r,g,b"), age (SpatRaster), carbon_curves,
#    volume_curves, decay, stocks (named list of SpatRasters by stock type), site and site_class (SpatRasters: the site productivity
#    multiplier and mean site class, or NULL), trans, climate, validation (data.tables), dem; optional non-forest inputs (2026-11-09):
#    nf_maps (named list of SpatRasters: Grass and Shrub / Cropland / Tidal Marsh Productivity, Crop Harvest), crop_mix (Timestep, Kind,
#    File), nf_growth (StratumId, StateClassId, AgeMin, Value: Net Growth), crop_yield (Timestep, StratumId, StateClassId, Value),
#    fire_maps (Timestep, File: stage 6's yearly fire maps)
#    (elevation .tif), label (study area), years (start, end), result (result scenario id, for the note)
# =============================================================================
suppressPackageStartupMessages({ library(terra); library(sf); library(data.table) })
`%||%` <- function(a, b) if (is.null(a) || (length(a) == 1 && is.na(a))) b else a

INK <- "#20211f"; MUTED <- "#55534c"; GRID <- "#e3e1db"
RAMP_AGE <- colorRampPalette(c("#f5efe3", "#e9dfa6", "#b9cf86", "#6fae74", "#2f8a6f", "#1f5f63", "#22314f"))
# stand age classes of the age figures (as src/stand-age.R's AGE_CLASSES): AGE_BRK for cut() (right-closed), AGE_MAP_BRK for the maps' classed()
AGE_BRK <- c(0, 20, 40, 80, 120, 160, 200, 250, 300, Inf); AGE_MAP_BRK <- c(1, AGE_BRK[2:9] + 1, Inf)
AGE_LAB <- c("1-20", "21-40", "41-80", "81-120", "121-160", "161-200", "201-250", "251-300", "Over 300")
AGE_SRC_COLS <- c(`Age map` = "#a9a498", `FIA plots` = "#c8553d", `The Build` = "#2b8152")
# the two panels of an age figure: (a) the share of forest in each age class, one bar colour per series (M: series x age class, in %);
# (b) the median age of each group (rows of D: Group, then one column per series), the groups in the order given, a point per series
age_panels <- function(M, cols, D, ptitle, t1, t2, xlab2 = "Median stand age (years)") {
  par(mar = c(5, 5, 3, 1)); b <- barplot(M, beside = TRUE, col = cols[rownames(M)], border = NA, axisnames = FALSE, ylab = "Share of the forest (%)", xlab = "Stand age (years)", ylim = c(0, max(M, na.rm = TRUE) * 1.15))
  abline(h = axTicks(2), col = GRID, lwd = .6); barplot(M, beside = TRUE, col = cols[rownames(M)], border = NA, axes = FALSE, axisnames = FALSE, add = TRUE); ptitle(1, t1)
  mtext(AGE_LAB, side = 1, at = colMeans(b), line = .5, cex = .58, col = MUTED)   # (axis() drops labels that crowd)
  legend("bottomright", rownames(M), fill = cols[rownames(M)], border = NA, bty = "n", cex = .78, horiz = TRUE, inset = c(0, 1.01), xpd = NA)   # above the plot, clear of the bars
  s <- setdiff(names(D), "Group"); n <- nrow(D); yy <- rev(seq_len(n)); par(mar = c(5, 13, 3, 1))
  plot(NA, xlim = c(0, max(unlist(D[, s, with = FALSE]), na.rm = TRUE) * 1.08), ylim = c(0.5, n + 0.5), yaxt = "n", xlab = xlab2, ylab = "", bty = "l")
  abline(v = axTicks(1), col = GRID, lwd = .6); axis(2, at = yy, labels = short_class(D$Group), las = 1, tick = FALSE, cex.axis = .72)
  for (k in seq_len(n)) { v <- unlist(D[k, s, with = FALSE]); if (sum(!is.na(v)) > 1) segments(min(v, na.rm = TRUE), yy[k], max(v, na.rm = TRUE), yy[k], col = GRID, lwd = 3) }
  for (j in s) points(D[[j]], yy, pch = 19, cex = 1.25, col = cols[j])
  if ("FIA plots" %in% s) points(D[["FIA plots"]], yy, pch = 1, cex = 2, lwd = 1.8, col = cols[["FIA plots"]])   # a ring: seen when the Build sits on the plots
  ptitle(2, t2) }
RAMP_C <- colorRampPalette(c("#f5efe3", "#dfe6b4", "#a9cf86", "#62ab68", "#2b8152", "#195c3f", "#0f3a2b"))
RAMP_SOIL <- colorRampPalette(c("#f5efe3", "#ead7ab", "#d4ae73", "#b07f45", "#85572b", "#5a3a1c", "#33210f"))
RAMP_SITE <- colorRampPalette(c("#a6561c", "#d99a4e", "#f0d3a0", "#f5efe3", "#bcd9a4", "#6fae74", "#1f6f50"))   # below 1 brown, 1 cream, above green
QUAL <- c("#4e79a7", "#f28e2b", "#59a14f", "#e15759", "#b07aa1", "#76b7b2", "#edc948", "#9c755f", "#ff9da7", "#86bcb6", "#8cd17d", "#d4a6c8")
# n distinct colours for named units (counties, ...): Tableau's 20, the strong ten first and then their light tints (rotated, so unit k
# and unit k + 10 never share a hue), then generated hues
distinct <- function(n) { t20 <- c("#4e79a7", "#f28e2b", "#e15759", "#59a14f", "#b07aa1", "#9c755f", "#edc948", "#499894", "#d37295", "#79706e",
                                   "#8cd17d", "#d4a6c8", "#d7b5a6", "#f1ce63", "#86bcb6", "#fabfd2", "#bab0ac", "#a0cbe8", "#ffbe7d", "#ff9d9a")
  if (n <= 20) t20[seq_len(n)] else c(t20, hcl.colors(n - 20, "Dynamic")) }
argb <- function(s) vapply(strsplit(s, ","), function(v) { v <- as.integer(v); if (length(v) == 4) rgb(v[2], v[3], v[4], maxColorValue = 255) else "#999999" }, "")
short_class <- function(x) sub(" Group$", "", sub("^Forest: ", "", x))      # "Forest: Western Oak Group" -> "Western Oak"

# the figure toolkit shared by the Build figures (build_figures) and the run figures (src/run-figures.R): the map frame and relief of a
# model grid (sc), map_figure and chart_figure (numbered PNGs with the "Figure N" header and note), and their helpers. Returns its
# environment: the figures it has drawn are in $rows.
figure_kit <- function(sc, dem, outdir, NOTE) {
  I <- list(sc = sc, dem = dem)
  dir.create(outdir, showWarnings = FALSE, recursive = TRUE)
  rows <- list(); n <- 0L
  done <- function(f, title, caption) rows[[length(rows) + 1]] <<- data.table(Figure = n, Title = title, Caption = caption, FileName = f)
  file_of <- function(slug) file.path(outdir, sprintf("Fig%02d_%s.png", n, slug))
  cell_km2 <- prod(res(I$sc)) / 1e6

  # ---- the map frame: the study area plus 3% on each side, on a grid of ~1600 cells along its long side ------------------------
  zone <- { o <- as.polygons(!is.na(I$sc) * 1, dissolve = TRUE); st_as_sf(o[values(o)[[1]] == 1]) }
  bb <- st_bbox(zone); pad <- 0.03 * max(bb$xmax - bb$xmin, bb$ymax - bb$ymin)
  rr <- max(30, signif(max(bb$xmax - bb$xmin, bb$ymax - bb$ymin) / 1600, 2))
  el <- rast(ext(bb$xmin - pad, bb$xmax + pad, bb$ymin - pad, bb$ymax + pad), resolution = rr, crs = crs(I$sc))
  E <- ext(el); AR <- (E[4] - E[3]) / (E[2] - E[1]); WIDE <- AR < 0.75
  inz <- !is.na(values(rasterize(vect(zone), el, field = 1), mat = FALSE))
  # relief: the DEM averaged onto the frame, lit from three northerly directions; flat when there is no DEM
  hn <- rep(0.5, ncell(el))
  dem_ok <- !is.null(I$dem) && !is.na(I$dem) && file.exists(I$dem)
  if (dem_ok) { d <- rast(I$dem); d <- crop(d, project(as.polygons(E, crs = crs(el)), crs(d)))
    f <- floor(rr / res(d)[1]); if (f > 1) d <- aggregate(d, f, "mean", na.rm = TRUE); d <- project(d, el, method = "bilinear")
    slp <- terrain(d, "slope", unit = "radians"); asp <- terrain(d, "aspect", unit = "radians")
    hs <- Reduce(`+`, lapply(c(300, 337, 15), function(k) shade(slp, asp, angle = 42, direction = k))) / 3
    hv <- values(hs, mat = FALSE); qq <- quantile(hv, c(0.02, 0.98), na.rm = TRUE); hn <- pmin(pmax((hv - qq[1]) / (qq[2] - qq[1]), 0), 1); hn[is.na(hn)] <- 0.5 }
  it <- ifelse(inz, 0.58 + 0.64 * hn, 0.87 + 0.19 * hn)
  # a model-grid raster on the frame: each frame cell takes the value of the model cell under its centre (by position, so unit ids of
  # 9 digits stay exact; resampling stores them as 32-bit floats, which round them)
  at <- cellFromXY(I$sc, xyFromCell(el, seq_len(ncell(el))))
  cv <- function(r) values(r, mat = FALSE)[at]
  # an RGB image of class indices k (1..length(cols); NA = grey inside the study area) blended into the relief
  torgb <- function(k, cols) { cm <- col2rgb(cols) / 255
    R <- rep(0.925, length(k)); G <- rep(0.920, length(k)); B <- rep(0.909, length(k))
    g <- inz & is.na(k); R[g] <- 0.795; G[g] <- 0.805; B[g] <- 0.818
    s <- inz & !is.na(k); R[s] <- cm[1, k[s]]; G[s] <- cm[2, k[s]]; B[s] <- cm[3, k[s]]
    r <- rast(el, nlyr = 3); values(r) <- cbind(round(pmin(R * it, 1) * 255), round(pmin(G * it, 1) * 255), round(pmin(B * it, 1) * 255)); r }
  classed <- function(v, brk) cut(v, brk, include.lowest = TRUE, right = FALSE, labels = FALSE)
  # breaks for a continuous map: pretty steps between its 1st and 99.5th percentiles, both end classes open; each class is labelled
  # with its lower edge, as lucasFireC2F's strips are
  # equal = FALSE: equal-area classes instead (breaks at the 2nd, 10th, 20th ... 90th and 98th percentiles, rounded), for a map whose
  # values bunch, like soil carbon, where forest cells start at their type's calibrated mean
  steps <- function(v, equal = TRUE) { q <- quantile(v[inz], c(0.01, 0.995), na.rm = TRUE)
    b <- if (equal) pretty(q, n = 8) else { p <- quantile(v[inz], c(.02, seq(.1, .9, .1), .98), na.rm = TRUE); unique(ifelse(p >= 10, round(p), signif(p, 2))) }
    b <- b[b > q[1] & b < q[2]]
    if (!length(b)) b <- unique(signif(q, 2)); fm <- function(x) format(x, big.mark = ",", trim = TRUE)
    list(brk = c(-Inf, b, Inf), lab = c(paste0("<", fm(b[1])), if (length(b) > 1) fm(b[-length(b)]), paste0(">", fm(b[length(b)])))) }
  # a categorical map: the n largest classes of r named by lst (Id, Name), the rest "Other"; colours by name or a qualitative set
  cats <- function(r, lst, n = 10, colours = NULL, label = identity) {
    v <- cv(r); tab <- sort(table(v[inz & !is.na(v)]), decreasing = TRUE); top <- as.numeric(names(tab))[seq_len(min(n, length(tab)))]
    nm <- lst$Name[match(top, lst$Id)]; nm[is.na(nm)] <- paste("Id", top[is.na(nm)])
    other <- length(tab) > length(top); k <- match(v, top); if (other) k[!is.na(v) & is.na(k)] <- length(top) + 1L
    cols <- if (!is.null(colours)) unname(colours[nm]) else distinct(length(top)); cols[is.na(cols)] <- "#9a9a9a"
    list(k = k, cols = c(cols, if (other) "#bdbdbd"), lab = c(label(nm), if (other) "Other"), key = TRUE) }

  # ---- a map figure: panels = list(list(k, cols, lab, key, title, sub)) -----------------------------------------------------
  # (development: env RF_ONLY = comma-separated slugs draws only those figures, numbering the rest as if drawn)
  skip <- function(slug) { o <- Sys.getenv("RF_ONLY"); nzchar(o) && !slug %in% strsplit(o, ",")[[1]] }
  map_figure <- function(slug, title, panels, caption, note = NOTE, PW = if (WIDE) 1400 else if (length(panels) == 1) 900 else 520) {
    if (skip(slug)) { n <<- n + 1L; return(invisible()) }
    n <<- n + 1L; f <- file_of(slug); np <- length(panels); PH <- round(PW * AR)
    LM <- 40; GAP <- 40; TOP <- 150; RT <- 90
    # the legend's height: a strip, or a key of swatches flowing in columns of the widest label; a panel with a shared legend (glegend:
    # list(span = panels it spans, columns = list of columns, each a list of groups list(head, lab, cols))) takes its columns' height,
    # and a panel under another's shared legend (nokey) none
    gcol_h <- function(cl) sum(vapply(cl, function(g) (if (nzchar(g$head %||% "")) 30 else 0) + 28 * length(g$lab) + 12, 0))
    leg_h <- function(p) if (!is.null(p$edges)) 90 else if (!is.null(p$glegend)) 10 + max(vapply(p$glegend$columns, gcol_h, 0)) else if (isTRUE(p$nokey)) 0 else if (!isTRUE(p$key)) 90 else {
      cw <- 34 + 8.6 * max(nchar(p$lab)); nc <- max(1, floor(PW / cw)); 30 + 28 * ceiling(length(p$lab) / nc) }
    RB <- vapply(panels, leg_h, 0)
    if (WIDE) { W <- 2 * LM + PW; cellh <- RT + PH + RB; H <- TOP + sum(cellh) + GAP * (np - 1); x0s <- rep(LM, np); y0s <- H - TOP - cumsum(cellh) - GAP * (seq_len(np) - 1) + RB }
    else { W <- 2 * LM + np * PW + (np - 1) * GAP; H <- TOP + RT + PH + max(RB); x0s <- LM + (seq_len(np) - 1) * (PW + GAP); y0s <- rep(max(RB), np) }
    png(f, width = W, height = H, res = 150, bg = "white"); on.exit(dev.off())
    par(mar = c(0, 0, 0, 0), family = "sans"); plot.new(); plot.window(c(0, W), c(0, H), xaxs = "i", yaxs = "i")
    text(LM, H - 40, sprintf("Figure %d. %s", n, title), adj = c(0, .5), cex = 1.25, font = 2, col = INK)
    nt <- strwrap(note, floor((W - 2 * LM) / 9.5)); for (j in seq_along(nt)) text(LM, H - 80 - (j - 1) * 22, nt[j], adj = c(0, .5), cex = 0.72, col = MUTED)
    for (i in seq_len(np)) { p <- panels[[i]]; x0 <- x0s[i]; y0 <- y0s[i]
      par(fig = c(x0 / W, (x0 + PW) / W, y0 / H, (y0 + PH) / H), new = TRUE, mar = c(0, 0, 0, 0))
      plotRGB(torgb(p$k, p$cols), axes = FALSE, mar = NA, maxcell = Inf, smooth = TRUE)
      plot(st_geometry(zone), add = TRUE, border = INK, lwd = 1.1, col = NA)
      par(fig = c(0, 1, 0, 1), new = TRUE, mar = c(0, 0, 0, 0), xpd = NA); plot.new(); plot.window(c(0, W), c(0, H), xaxs = "i", yaxs = "i")
      tt <- strwrap(sprintf("(%s) %s", letters[i], p$title), floor(PW / 10.5)); for (j in seq_along(tt)) text(x0, y0 + PH + 60 + (length(tt) - j) * 24, tt[j], adj = c(0, .5), font = 2, cex = 0.9, col = INK)
      text(x0, y0 + PH + 30, p$sub %||% "", adj = c(0, .5), cex = 0.62, col = MUTED)
      nL <- length(p$cols)
      if (!is.null(p$glegend)) { G <- p$glegend; sw <- (G$span %||% 1) * PW + ((G$span %||% 1) - 1) * GAP; cw <- sw / length(G$columns)
        for (ci in seq_along(G$columns)) { cx <- x0 + (ci - 1) * cw; cy <- y0 - 20
          for (g in G$columns[[ci]]) { if (nzchar(g$head %||% "")) { text(cx, cy - 6, g$head, adj = c(0, .5), font = 2, cex = 0.66, col = INK); cy <- cy - 30 }
            for (j in seq_along(g$lab)) { rect(cx, cy - 9, cx + 22, cy + 9, col = g$cols[j], border = "white"); text(cx + 30, cy, g$lab[j], adj = c(0, .5), cex = 0.6, col = INK); cy <- cy - 28 }
            cy <- cy - 12 } }
      } else if (isTRUE(p$nokey)) {
      } else if (!is.null(p$edges)) { lw <- PW / nL   # a colour bar: contiguous classes labelled at their edges (and, where lab is not "", in the middle)
        for (j in seq_len(nL)) rect(x0 + (j - 1) * lw, y0 - 45, x0 + j * lw, y0 - 25, col = p$cols[j], border = NA)
        for (j in seq_along(p$edges)) if (nzchar(p$edges[j])) { xe <- x0 + (j - 1) * lw; segments(xe, y0 - 45, xe, y0 - 50, col = INK, lwd = .8); text(xe, y0 - 65, p$edges[j], cex = 0.55, col = INK) }
        for (j in seq_len(nL)) if (nzchar(p$lab[j] %||% "")) text(x0 + (j - .5) * lw, y0 - 65, p$lab[j], cex = 0.55, col = INK)
      } else if (!isTRUE(p$key)) { lw <- PW / nL
        for (j in seq_len(nL)) { rect(x0 + (j - 1) * lw, y0 - 45, x0 + j * lw, y0 - 25, col = p$cols[j], border = "white"); text(x0 + (j - .5) * lw, y0 - 65, p$lab[j], cex = 0.55, col = INK) }
      } else { cw <- 34 + 8.6 * max(nchar(p$lab)); nc <- max(1, floor(PW / cw)); cw <- PW / nc
        for (j in seq_len(nL)) { cx <- x0 + ((j - 1) %% nc) * cw; cy <- y0 - 30 - ((j - 1) %/% nc) * 28
          rect(cx, cy - 9, cx + 22, cy + 9, col = p$cols[j], border = "white"); text(cx + 30, cy, p$lab[j], adj = c(0, .5), cex = 0.6, col = INK) } } }
    done(f, title, caption) }

  # ---- a chart figure: the same header, base R panels drawn by draw() in an nr x nc layout -----------------------------------
  chart_figure <- function(slug, title, caption, nr, nc, draw, w = 2400, h = 700 * nr + 260, note = NOTE) {
    if (skip(slug)) { n <<- n + 1L; return(invisible()) }
    n <<- n + 1L; f <- file_of(slug)
    png(f, width = w, height = h, res = 200, bg = "white"); on.exit(dev.off())
    par(mfrow = c(nr, nc), oma = c(0, 0, 4.2, 0), mar = c(4.5, 5, 3, 1), family = "sans", col.axis = MUTED, col.lab = INK, las = 1, cex.axis = .8, tcl = -.25, mgp = c(2.6, .5, 0))
    draw()
    mtext(sprintf("Figure %d. %s", n, title), outer = TRUE, side = 3, line = 2.4, adj = 0.01, cex = 1.15, font = 2, col = INK)
    mtext(note, outer = TRUE, side = 3, line = 1, adj = 0.01, cex = .72, col = MUTED)
    done(f, title, caption) }
  ptitle <- function(i, s) title(main = sprintf("(%s) %s", letters[i], s), adj = 0, font.main = 2, cex.main = .95, col.main = INK)
  hgrid <- function() abline(h = axTicks(2), col = GRID, lwd = .6)
  # a legend just above the plot's top right corner, clear of the data: in one row when it fits beside the panel title (avoid, the
  # title's text), else in as few rows as it takes (2026-11-09: a long legend ran over the title in Figures 7 and 8)
  top_legend <- function(legend, ..., avoid = "") { u <- par("usr"); free <- (u[2] - u[1]) - strwidth(avoid, cex = .95, font = 2) * 1.1
    cw <- max(strwidth(legend, cex = .72)) + strwidth("MMMM", cex = .72); nr <- 1   # every column as wide as the widest key
    while (nr < length(legend) && ceiling(length(legend) / nr) * cw > free) nr <- nr + 1
    graphics::legend("bottomright", legend = legend, ..., ncol = ceiling(length(legend) / nr), inset = c(0, 1.01), xpd = NA, bty = "n", cex = .72, border = NA,
                     x.intersp = .6, text.width = NULL) }
  environment() }
# the kit's functions and frame values into the calling function's environment (the functions keep counting figures in the kit)
use_kit <- function(K, into) for (nm in setdiff(ls(K), c("I", "rows", "n"))) assign(nm, get(nm, envir = K), envir = into)

# the Build's stand age figure (build_figures): ad = stage 5's Stand Age by Age Class rows (Source, ForestType, Number, MedianAge,
# AgeClass, Percent); chart_figure and ptitle from the figure kit
stand_age_figure <- function(ad, year, chart_figure, ptitle) {
  ad <- as.data.table(ad); ad[, Percent := as.numeric(Percent)]; srcs <- names(AGE_SRC_COLS)[names(AGE_SRC_COLS) %in% ad$Source]
    al <- ad[ForestType == "All forest"]; M <- t(sapply(srcs, function(s) al[Source == s][match(AGE_LAB, AgeClass), Percent])); M[is.na(M)] <- 0; dimnames(M) <- list(srcs, AGE_LAB)
    md <- unique(ad[, .(Source, ForestType, MedianAge = as.numeric(MedianAge), Number = as.integer(Number))]); ft <- c("All forest", md[ForestType != "All forest" & Source == "The Build"][order(-Number), ForestType])
    D <- data.table(Group = ft); for (s in srcs) D[[s]] <- md[Source == s][match(ft, ForestType), MedianAge]
    hasF <- "FIA plots" %in% srcs; nF <- if (hasF) md[Source == "FIA plots" & ForestType == "All forest", Number] else 0L
    u80 <- function(s) sum(M[s, 1:3]); o250 <- function(s) sum(M[s, 8:9])
    chart_figure("stand_age", sprintf("Forest stand age, %s", year), paste0(
      sprintf("(a) The share of the forest in each stand age class in the start year (%s): the age map as read (Build Options: Stand Age Source), ", year),
      if (hasF) sprintf("the %d FIA forest conditions inside the study area (the newest visit of each plot, its stand age moved to %s; stands that started later are left out) ", nF, year) else "",
      "and the ages the Build starts with, after the Stand Age page's rules and the regrowth and reforestation rules. ",
      if (hasF) sprintf("Forest under 80 years: %.0f%% in the age map, %.0f%% on the plots, %.0f%% in the Build; over 250 years: %.0f%%, %.0f%% and %.0f%%. ", u80("Age map"), u80("FIA plots"), u80("The Build"), o250("Age map"), o250("FIA plots"), o250("The Build")) else
        sprintf("Forest under 80 years: %.0f%% in the age map, %.0f%% in the Build. No FIA plots were read. ", u80("Age map"), u80("The Build")),
      "(b) Median stand age of all forest and of each forest type with at least 10 plots. ",
      "Plot locations are public coordinates, moved by up to a mile, so the plots say how much forest of each age there is, not where it is. Stand age is the model's least certain input: a Build well below its carbon capacity may be reading its forest too young (Stand Age page: Match the age map to the FIA plots)."),
      1, 2, h = 1150, draw = function() age_panels(M, AGE_SRC_COLS, D, ptitle, "Forest by stand age class", "Median stand age"))
}

build_figures <- function(I, outdir) {
  scn <- I$sc_list; scol <- setNames(argb(scn$Color), scn$Name)
  cell_km2 <- prod(res(I$sc)) / 1e6; area <- cell_km2 * sum(!is.na(values(I$sc, mat = FALSE)))
  NOTE <- sprintf("%s, %s km2 on a %g m grid; Build %s-%s%s.", I$label %||% "Study area", format(round(area), big.mark = ","), res(I$sc)[1],
                  I$years[1], I$years[2], if (is.null(I$result)) "" else sprintf(" (result %s)", I$result))
  K <- figure_kit(I$sc, I$dem, outdir, NOTE); use_kit(K, environment())

  relief <- if (dem_ok) " Shaded relief from the elevation data source." else ""
  vS <- cv(I$sc)
  forest <- !is.na(vS) & vS >= 100 & vS < 1000

  # ---- maps: study area and strata ---------------------------------------------------------------------------------------------
  if (!is.null(I$strata)) {
    src <- I$strata_sources %||% c(NA, NA)
    tl <- c("FIA ecodivisions (primary strata)", sprintf("%s (secondary strata)", src[1] %||% "Secondary"), sprintf("%s (tertiary strata)", src[2] %||% "Tertiary"))
    P <- list()
    for (j in seq_along(I$strata)) { r <- I$strata[[j]]; if (is.null(r) || nrow(unique(r)) < 2) next
      p <- cats(r, I$strata_names[[j]], n = 40, label = function(x) sub("^[^:]*: ", "", x)); p$title <- tl[j]
      nu <- nrow(unique(r)); hid <- nu - length(p$lab)   # the frame samples the grid (about 1,600 points along its long side), so a unit of a few cells may fall between the points
      p$sub <- sprintf("%d units%s", nu, if ("Other" %in% p$lab) "; the 40 largest named" else if (hid > 0) sprintf("; %d too small to draw at this scale", hid) else ""); P[[length(P) + 1]] <- p }
    if (length(P)) map_figure("strata", "Study area and strata", P,
      sprintf("The strata levels of the model grid; a level with a single unit is not mapped. Each unit has its own colour; past 40 units a level's smallest are grouped as Other.%s", relief)) }

  # ---- maps: initial land cover ------------------------------------------------------------------------------------------------
  P <- list(c(cats(I$sc, scn, n = 12, colours = scol, label = short_class), list(title = sprintf("Initial state class, %s", I$years[1]), sub = "annual NLCD with forest, grassland, shrubland and wetland types")))
  if (any(forest)) { fr <- I$sc; fr[!(fr >= 100 & fr < 1000)] <- NA
    P[[2]] <- c(cats(fr, scn, n = 10, colours = scol, label = short_class), list(title = "Forest type group", sub = "forest cells; grey: not forest")) }
  if (!is.null(I$age)) { a <- cv(I$age); a[!forest] <- NA; ab <- c(0, 1, 20, 40, 60, 80, 100, 120, 150, Inf)
    P[[length(P) + 1]] <- list(k = classed(a, ab), cols = RAMP_AGE(length(ab) - 1), lab = c("0", "1-20", "20-40", "40-60", "60-80", "80-100", "100-120", "120-150", ">150"),
                               title = "Stand age (years)", sub = "NASA CMS forest age, updated by disturbance; grey: not forest") }
  # shrubland's age is its years since fire (stage 5: chaparral and non-sage from the fire perimeter history, the sage family the same),
  # which sets its growth and carbon by age (user, 2026-11-09: non-forest attributes in the Build figures)
  shrub <- !is.na(vS) & vS %in% scn$Id[grepl("^Shrubland:", scn$Name)]
  ysf_cap <- ""
  if (!is.null(I$age) && any(shrub)) { a <- cv(I$age); a[!shrub] <- NA
    if (any(!is.na(a) & a > 0)) { yb <- c(0, 5, 10, 20, 30, 50, 75, 100, Inf); as <- a[shrub & !is.na(a)]
      P[[length(P) + 1]] <- list(k = classed(a, yb), cols = RAMP_SITE(9)[c(1:4, 6:9)], lab = c("0-4", "5-9", "10-19", "20-29", "30-49", "50-74", "75-99", "100+"),
        title = "Shrubland years since fire", sub = sprintf("shrubland cells: median %.0f years; grey: not shrubland", median(as)))
      ysf_cap <- sprintf(" (%s) Years since fire of the shrubland cells, their age in the model: the last fire in the fire perimeter history, else the class's unburned age; it sets their growth and starting carbon.", letters[length(P)]) } }
  map_figure("land_cover", "Initial land cover", P,
    sprintf("(a) State class in the start year (%s), the twelve largest named. (b) Forest type groups of the forest cells. (c) Initial stand age of the forest cells.%s%s", I$years[1], ysf_cap, relief))

  # ---- maps: how forest starts (to-do 57 step 6) -------------------------------------------------------------------------------
  # stage 5's start rule for natural cells NLCD shows as forest only after the start year: regrowth (forest, its age from NLCD),
  # disturbed at the start (a fire perimeter dates it), reforests later (starts as its start-year class: slow recovery on BpS forest,
  # encroachment on BpS non-forest), or forest with its source age (flickers, late first forest on other potential, reforestation off)
  sm <- I$start_maps
  if (!is.null(sm$kind)) { kv <- cv(sm$kind); km <- values(sm$kind, mat = FALSE); nk <- tabulate(km[!is.na(km)], 6)   # (areas from the model grid; cv() samples the finer display grid)
    if (sum(nk) > 0) {
      SR_LAB <- c("Regrowth: forest, NLCD age", "Disturbed at the start", "Reforests: slow recovery", "Reforests: encroachment", "Forest, source age", "Forest by tree canopy cover")   # (6: Forest Cover page)
      SR_COL <- c("#6fae74", "#d9822b", "#c0392b", "#7b3294", "#9fb7c9", "#1b7837")
      if (!nk[6]) { SR_LAB <- SR_LAB[1:5]; SR_COL <- SR_COL[1:5]; nk <- nk[1:5] }
      P <- list(list(k = kv, cols = SR_COL, lab = sprintf("%s (%s km2)", SR_LAB, format(round(nk * cell_km2, 1), trim = TRUE)), key = TRUE,
                     title = "How natural cells NLCD shows as forest later start", sub = sprintf("%s km2 of barren, shrub, grass or emergent wetland in %s; grey: other cells", format(round(sum(nk) * cell_km2, 1), trim = TRUE), I$years[1])))
      if (!is.null(sm$first)) { fv <- cv(sm$first); fb <- c(I$years[1], seq(I$years[1] + 5, I$years[2], by = 5), I$years[2] + 1)
        P[[2]] <- list(k = classed(fv, fb), cols = RAMP_AGE(length(fb) - 1), lab = sprintf("%d-%d", fb[-length(fb)], fb[-1] - 1),
                       title = "Year NLCD first shows forest", sub = "the first of two forest years in a row; grey: other cells") }
      if (!is.null(sm$bpsf)) { bv <- cv(sm$bpsf); bb <- seq(0, 1, 0.2); bb[length(bb)] <- 1.0001
        P[[length(P) + 1]] <- list(k = classed(bv, bb), cols = RAMP_C(length(bb) - 1), lab = c("0-0.2", "0.2-0.4", "0.4-0.6", "0.6-0.8", "0.8-1"),
                                   title = "Forest potential (LANDFIRE BpS)", sub = "share of the cell's 30 m pixels whose potential vegetation is forest") }
      map_figure("forest_start", "How forest starts: regrowth and reforestation", P,
        sprintf("(a) Natural cells that are barren, shrub, grass or emergent wetland in %s and that NLCD shows as forest later. Cells that come back before their ecodivision's reforestation cutoff start as forest with their age from the NLCD record (regrowth), or in their type's disturbed class where a fire perimeter dates the disturbance. Cells that come back later on forest potential (slow recovery), or at any time on non-forest potential (encroachment), start as their %s class and reforest when NLCD shows forest. Cells that flicker between forest and shrub or grass start as forest with their CMS or TreeMap age.%s%s%s",
                I$years[1], I$years[1], if (length(P) > 1) " (b) The year NLCD first shows each of them as forest." else "",
                if (!is.null(sm$bpsf)) sprintf(" (%s) The share of each cell on forest potential (LANDFIRE BpS 2020), which decides between slow recovery and encroachment.", letters[length(P)]) else "", relief)) } }

  # ---- charts: forest stand age against the study area's FIA plots (stage 5's Stand Age by Age Class; user 2026-11-19) ---------
  # stand age is the model's least certain input: the age map, the FIA plots inside the study area (stand age moved to the start year)
  # and the ages the Build starts with, as shares of the forest by age class and as median ages by forest type
  if (!is.null(I$age_dist) && nrow(I$age_dist)) stand_age_figure(I$age_dist, I$years[1], chart_figure, ptitle)

  # ---- maps: initial carbon ----------------------------------------------------------------------------------------------------
  if (!is.null(I$stocks) && length(I$stocks)) {
    grp <- function(s) ifelse(grepl("^Biomass", s), "Live biomass", ifelse(grepl("Snag|Aboveground Medium|Belowground Fast", s), "Dead wood",
                        ifelse(grepl("Aboveground (Very Fast|Fast|Slow)", s), "Litter", "Soil")))
    sum_of <- function(k) { r <- Reduce(`+`, lapply(I$stocks[k], function(r) { r[is.na(r)] <- 0; r })); mask(r, I$sc) }
    pools <- grp(names(I$stocks)); tot <- sum_of(names(I$stocks))
    totTg <- global(tot * cell_km2 * 100, "sum", na.rm = TRUE)[[1]] / 1e6
    mp <- function(r, ramp, title, sub, equal = TRUE) { v <- cv(r); s <- steps(v, equal); list(k = classed(v, s$brk), cols = ramp(length(s$brk) - 1), lab = s$lab, title = title, sub = sub) }
    P <- list(mp(tot, RAMP_C, "Total ecosystem carbon (Mg C/ha)", sprintf("all %d carbon pools; %.1f Tg C", length(I$stocks), totTg)))
    if (any(pools == "Live biomass")) P[[2]] <- mp(sum_of(names(I$stocks)[pools == "Live biomass"]), RAMP_C, "Live biomass carbon (Mg C/ha)", "stem, foliage, other wood and roots")
    if (any(pools == "Soil")) P[[length(P) + 1]] <- mp(sum_of(names(I$stocks)[pools == "Soil"]), RAMP_SOIL, "Soil carbon (Mg C/ha)", "belowground pools and peat; classes of equal area", equal = FALSE)
    peat <- if ("DOM: Peat" %in% names(I$stocks)) { pr <- I$stocks[["DOM: Peat"]]; global(mask(ifel(is.na(pr), 0, pr), I$sc) * cell_km2 * 100, "sum", na.rm = TRUE)[[1]] / 1e6 } else 0
    map_figure("initial_carbon", sprintf("Initial carbon stocks, %s", I$years[1]), P,
      sprintf("Carbon in the start year (%s): %.1f Tg C in the study area. (a, b) Classes in even steps between each map's 1st and 99.5th percentiles; the end classes are open. (c) Classes of roughly equal area: each class's soil starts at its gNATSGO mean (stage 3 calibrates forest decay to it) and land with no soil of its own takes gNATSGO directly%s.%s", I$years[1], totTg,
              if (peat > 0) sprintf("; on organic soil the gNATSGO carbon above that is peat (%.1f Tg C), so soil varies within a class there", peat) else "", relief)) }

  # ---- maps: site productivity (to-do 35) ----------------------------------------------------------------------------------------
  # the non-forest multipliers (Build Options > Site Productivity, stage 8), each over its own classes' cells (user, 2026-11-09)
  NF_MAPS <- list(
    `Grass and Shrub Productivity` = list(re = "^(Grassland|Shrubland):", who = "grassland and shrubland",
      cap = "each grassland and shrubland cell's multiplier on non-forest growth: its RAP herbaceous and shrub NPP (2014-2023) over its ecodivision and class target"),
    `Cropland Productivity` = list(re = "^Agriculture:", who = "cropland and pasture",
      cap = "each cropland and pasture cell's multiplier on agriculture growth: its Cropland Data Layer crops (2014-2025) at their county's NASS growth, over its ecodivision and class growth"),
    `Crop Harvest` = list(re = "^Agriculture:", who = "cropland and pasture",
      cap = "each cropland and pasture cell's multiplier on agriculture harvest: its crops' harvested share of aboveground growth over its class's harvest rate"),
    `Tidal Marsh Productivity` = list(re = "^Wetland: .*Emergent", who = "emergent wetland",
      cap = "each emergent wetland cell's multiplier on wetland growth: the USGS tidal marsh NPP map (2015) over its ecodivision mean"))
  mb <- c(-Inf, 0.6, 0.7, 0.8, 0.9, 0.95, 1.05, 1.1, 1.2, 1.3, 1.5, Inf); mlab <- c("<0.6", "0.6", "0.7", "0.8", "0.9", "0.95-1.05", "1.05", "1.1", "1.2", "1.3", ">1.5")
  nf_maps <- I$nf_maps[intersect(names(NF_MAPS), names(I$nf_maps))]
  if (!is.null(I$site) || length(nf_maps)) {
    P <- list(); cap <- character(); flat <- character()
    if (!is.null(I$site)) { m <- cv(I$site); m[!forest] <- NA; mf <- m[forest & !is.na(m)]
      P[[1]] <- list(k = classed(m, mb), cols = RAMP_SITE(length(mb) - 1), lab = mlab,
                     title = "Site productivity multiplier", sub = sprintf("forest cells: mean %.2f, 10th-90th percentile %.2f-%.2f; grey: not forest", mean(mf), quantile(mf, .1), quantile(mf, .9)))
      cap <- sprintf("(a) Each forest cell's growth multiplier (stage 8): its TreeMap pixels' FIA site class mix, each class weighted by its forest type and ecodivision's multiplier (Build Results > Site Productivity). It multiplies the climate multipliers on forest growth and scaled the cell's starting live and dead carbon.")
      if (!is.null(I$site_class)) { s <- cv(I$site_class); s[!forest] <- NA
        P[[2]] <- list(k = classed(s, c(-Inf, 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, Inf)), cols = rev(RAMP_SITE(7)), lab = c("1: 225+", "2: 165", "3: 120", "4: 85", "5: 50", "6: 20", "7: 0-19"),
                       title = "FIA site class (mean of the cell's TreeMap plots)", sub = "potential growth, cubic feet per acre per year; grey: not forest or no TreeMap plot")
        cap <- c(cap, "(b) The cell's mean FIA site class, from the share of its TreeMap pixels in each class (stage 5); 1 is the most productive.") } }
    for (t in names(nf_maps)) { d <- NF_MAPS[[t]]; own <- !is.na(vS) & vS %in% scn$Id[grepl(d$re, scn$Name)]
      m <- cv(nf_maps[[t]]); m[!own] <- NA; mo <- m[own & !is.na(m)]
      if (!length(mo)) next
      if (all(abs(mo - 1) < 1e-6)) { flat <- c(flat, sprintf("%s is 1 on every %s cell here (no map data in the study area).", t, d$who)); next }
      P[[length(P) + 1]] <- list(k = classed(m, mb), cols = RAMP_SITE(length(mb) - 1), lab = mlab, title = sprintf("%s multiplier", t),
        sub = sprintf("%s cells: mean %.2f, 10th-90th percentile %.2f-%.2f; grey: other land", d$who, mean(mo), quantile(mo, .1), quantile(mo, .9)))
      cap <- c(cap, sprintf("(%s) %s%s.", letters[length(P)], toupper(substr(d$cap, 1, 1)), substring(d$cap, 2))) }
    if (length(P)) map_figure("site_productivity", "Site productivity", P,
      paste0(paste(c(cap, if (length(nf_maps)) "Each non-forest multiplier is capped at 0.3-2.5; the grass and shrub and the cropland ones are also passed to nearby land of other classes for when it changes class (not mapped), and the growth multipliers also scaled the cell's starting live and dead carbon (not its soil). Build Results > Non-Forest Productivity has them by ecodivision and class.",
                       flat), collapse = " "), relief)) }

  # ---- charts: area and carbon by state class ----------------------------------------------------------------------------------
  fq <- as.data.table(freq(I$sc))[, .(Id = value, km2 = count * cell_km2)][, Class := scn$Name[match(Id, scn$Id)]][order(-km2)]
  top <- head(fq, 15)
  zs <- NULL
  if (!is.null(I$stocks) && length(I$stocks)) {
    zs <- rbindlist(lapply(names(I$stocks), function(s) { z <- zonal(I$stocks[[s]], I$sc, fun = "mean", na.rm = TRUE); setnames(z, c("Id", "mean"))
      data.table(Id = z$Id, Pool = grp(s), mean = z$mean) }))[, .(mean = sum(mean, na.rm = TRUE)), by = .(Id, Pool)]
    zs <- dcast(zs[Id %in% top$Id], Id ~ Pool, value.var = "mean", fill = 0) }
  chart_figure("area_carbon_by_class", "Area and carbon by state class", sprintf("(a) Area of the 15 largest state classes in %s. (b) Their mean carbon density by pool.", I$years[1]),
    1, if (is.null(zs)) 1 else 2, h = 1150, draw = function() {
      par(mar = c(4.5, 15, 3, 1)); o <- rev(seq_len(nrow(top)))
      barplot(top$km2[o], names.arg = short_class(top$Class[o]), horiz = TRUE, col = scol[top$Class[o]], border = NA, cex.names = .7, xlab = "Area (km2)")
      abline(v = axTicks(1), col = GRID, lwd = .6); ptitle(1, "Area by state class")
      if (!is.null(zs)) { pc <- c(`Live biomass` = "#2b8152", `Dead wood` = "#a6611a", Litter = "#dfc27d", Soil = "#5a3a1c"); pc <- pc[names(pc) %in% names(zs)]
        z <- zs[match(top$Id, Id)]; m <- t(as.matrix(z[, names(pc), with = FALSE])); m[is.na(m)] <- 0
        barplot(m[, o, drop = FALSE], names.arg = short_class(top$Class[o]), horiz = TRUE, col = pc, border = NA, cex.names = .7, xlab = "Mean carbon density (Mg C/ha)")
        abline(v = axTicks(1), col = GRID, lwd = .6); ptitle(2, "Carbon density by pool")
        legend("bottomright", names(pc), fill = pc, border = NA, bty = "n", cex = .75) } })

  # ---- charts: growth curves ----------------------------------------------------------------------------------------------------
  # non-forest growth (user, 2026-11-09): the Net Growth state attribute of the study area's non-forest classes (forested wetlands grow
  # like forest and are left out): shrubland by years since fire, the classes with one rate as bars
  ng <- I$nf_growth; ng_age <- ng_flat <- NULL
  if (!is.null(ng) && nrow(ng)) { ng <- ng[!is.na(Value)]; ng[, AgeMin := ifelse(is.na(AgeMin), 0L, as.integer(AgeMin))]
    nage <- ng[, .(n = uniqueN(AgeMin)), by = StateClassId]
    ng_age <- ng[StateClassId %in% nage[n > 1, StateClassId]]; ng_flat <- ng[StateClassId %in% nage[n == 1, StateClassId], .(Value = mean(Value)), by = .(StratumId, StateClassId)] }
  if ((!is.null(I$carbon_curves) && nrow(I$carbon_curves)) || (!is.null(ng) && nrow(ng))) {
    cc <- I$carbon_curves %||% data.table(); vc <- I$volume_curves; hasC <- nrow(cc) > 0
    eco <- if (hasC) head(cc[, .N, by = StratumId][order(-N), StratumId], 3) else head(ng[, .N, by = StratumId][order(-N), StratumId], 3); ne <- length(eco)
    hasV <- hasC && !is.null(vc) && nrow(vc); hasA <- !is.null(ng_age) && nrow(ng_age[StratumId %in% eco]); hasF <- !is.null(ng_flat) && nrow(ng_flat[StratumId %in% eco])
    nr <- hasC + hasV + hasA + hasF
    types <- if (hasC) sort(unique(cc$StateClassId)) else character(); tc <- scol[types]; tc[is.na(tc)] <- "#777777"
    cap <- c(if (hasC) "Live tree carbon (CBM biomass pools) and merchantable volume by stand age for the forest types of each ecodivision, fitted to FIA.",
             if (hasA) "Net growth (NPP) of the shrubland classes by years since fire, which the model uses as their age, before the climate and productivity multipliers.",
             if (hasF) "Net growth of the other non-forest classes, one rate each (grassland, emergent wetland, cropland and pasture), before the climate and productivity multipliers.")
    chart_figure("growth_curves", "Growth curves", paste(cap, collapse = " "), nr, ne, h = 750 * nr + 160, draw = function() {
        i <- 0; panel <- function(d, y, ylab, lab) for (e in eco) { i <<- i + 1; x <- d[StratumId == e]
          plot(NA, xlim = range(d$Age), ylim = c(0, max(d[[y]], na.rm = TRUE) * 1.05), xlab = "Stand age (years)", ylab = ylab, bty = "l"); hgrid()
          for (t in types) { s <- x[StateClassId == t][order(Age)]; if (nrow(s)) lines(s$Age, s[[y]], col = tc[t], lwd = 1.6) }
          ptitle(i, sprintf("%s, %s", lab, e))
          if (i == 1) legend("bottomright", short_class(types), col = tc, lwd = 2, bty = "n", cex = .65) }
        if (hasC) panel(cc, "TotalLive", "Live tree carbon (Mg C/ha)", "Live tree carbon")
        if (hasV) panel(vc, "MerchantableVolume", "Merchantable volume (m3/ha)", "Merchantable volume")
        if (hasA) { at <- sort(unique(ng_age$StateClassId)); ac <- setNames(QUAL[(seq_along(at) - 1) %% length(QUAL) + 1], at)   # the shrub classes' own colours are near alike
          for (e in eco) { i <- i + 1; x <- ng_age[StratumId == e]
            if (!nrow(x)) { plot.new(); next }
            plot(NA, xlim = range(ng_age$AgeMin), ylim = c(0, max(ng_age$Value) * 1.05), xlab = "Years since fire", ylab = "Net growth (Mg C/ha/yr)", bty = "l"); hgrid()
            for (t in at) { s <- x[StateClassId == t][order(AgeMin)]; if (nrow(s)) lines(s$AgeMin, s$Value, col = ac[t], lwd = 1.8) }
            ptitle(i, sprintf("Shrubland net growth, %s", e))
            legend("topright", sub("^Shrubland: ", "", at), col = ac, lwd = 2, bty = "n", cex = .65) } }
        if (hasF) { ft <- sort(unique(ng_flat$StateClassId)); fc <- scol[ft]; fc[is.na(fc)] <- "#777777"; xm <- max(ng_flat$Value) * 1.1
          for (e in eco) { i <- i + 1; x <- ng_flat[StratumId == e][match(ft, StateClassId)]; v <- x$Value; v[is.na(v)] <- 0
            op <- par(mar = c(4.5, if (e == eco[1]) 13 else 2, 3, 1))
            barplot(rev(v), names.arg = if (e == eco[1]) rev(ft) else rep("", length(ft)), horiz = TRUE, col = rev(fc), border = NA, xlim = c(0, xm),
                    cex.names = .7, xlab = "Net growth (Mg C/ha/yr)")
            abline(v = axTicks(1), col = GRID, lwd = .6); ptitle(i, sprintf("Other non-forest net growth, %s", e)); par(op) } } }) }

  # ---- charts: decay calibration ------------------------------------------------------------------------------------------------
  if (!is.null(I$decay) && nrow(I$decay)) {
    dc <- I$decay; eco <- head(dc[, .N, by = StratumId][order(-N), StratumId], 3); ne <- length(eco)
    meas <- "LitterDecayMultiplier" %in% names(dc) && any(!is.na(dc$LitterDecayMultiplier))   # the measured calibration (to-do 19): five dead-wood pools
    if (meas) { pc <- c(Snag = "#8c510a", `Down logs` = "#bf812d", `Fine woody debris` = "#dfc27d", Litter = "#80cdc1", Duff = "#35978f", Soil = "#01665e")
      cols <- c(Snag = "SnagDecayMultiplier", `Down logs` = "DownWoodDecayMultiplier", `Fine woody debris` = "FineWoodyDecayMultiplier", Litter = "LitterDecayMultiplier",
                Duff = "DuffDecayMultiplier", Soil = "SoilDecayMultiplier")
    } else { pc <- c(Snag = "#8c510a", `Down wood` = "#d8b365", `Forest floor` = "#5ab4ac", Soil = "#01665e")
      cols <- c(Snag = "SnagDecayMultiplier", `Down wood` = "DownWoodDecayMultiplier", `Forest floor` = "ForestFloorDecayMultiplier", Soil = "SoilDecayMultiplier") }
    chart_figure("decay_calibration", "Dead organic matter calibration", if (meas) "Decay rate multipliers by forest type, calibrated in stage 3 to FIA's measured snags, down logs, fine woody debris, litter and duff in mature stands (snag, down log and fine woody debris rates shared by the ecodivision) and soil to gNATSGO; 1 = the CBM-CFS3 default. Snag fall is set separately from remeasured dead trees." else "Decay rate multipliers of the snag, down wood, forest floor and soil pools by forest type, calibrated in stage 3 so spin-up carbon matches FIA and gNATSGO; 1 = the CBM-CFS3 default.",
      1, ne, h = max(800, 300 + 70 * max(dc[, .N, by = StratumId]$N)), draw = function() {
        for (i in seq_along(eco)) { x <- dc[StratumId == eco[i]]; x <- x[order(x$SoilDecayMultiplier)]; ny <- nrow(x)
          par(mar = c(4.5, if (i == 1) 13 else 1, 3, 1))
          rg <- range(unlist(dc[, cols, with = FALSE]), 1, na.rm = TRUE)      # one scale for every panel
          plot(NA, xlim = rg, ylim = c(.5, ny + .5), log = "x", yaxt = "n", xlab = "Multiplier (log)", ylab = "", bty = "l")
          abline(v = 1, lty = 2, col = MUTED); abline(h = seq_len(ny), col = GRID, lwd = .6)
          for (k in names(cols)) points(x[[cols[k]]], seq_len(ny), pch = 16, col = pc[k], cex = 1.1)
          if (i == 1) axis(2, at = seq_len(ny), labels = short_class(x$StateClassId), cex.axis = .7, tick = FALSE)
          ptitle(i, eco[i]); if (i == ne) top_legend(names(pc), col = pc, pch = 16, avoid = sprintf("(%s) %s", letters[i], eco[i])) } }) }

  # ---- charts: historical land-use change and disturbance -----------------------------------------------------------------------
  if (!is.null(I$trans) && nrow(I$trans)) {
    tr <- copy(I$trans); tr[, Group := trimws(sub(" \\[Type\\]$", "", TransitionGroup))]; tr[, Family := sub(":.*$", "", Group)]
    tr[, Member := ifelse(grepl(":", Group), trimws(sub("^[^:]*:", "", Group)), Group)]
    yrs <- (I$years[1] + 1):I$years[2]
    stack <- function(d, fam, cols, i) { x <- d[Family == fam, .(Area = sum(Area)), by = .(Timestep, Member)]
      m <- dcast(x, Member ~ Timestep, value.var = "Area", fill = 0); mm <- matrix(0, nrow(m), length(yrs), dimnames = list(m$Member, yrs))
      k <- intersect(colnames(m)[-1], as.character(yrs)); mm[, k] <- as.matrix(m[, k, with = FALSE])
      mm <- mm[order(match(rownames(mm), names(cols)), rownames(mm)), , drop = FALSE]      # the colour list's order (low to high severity)
      # every member a colour: the list's, else the qualitative set (2026-11-09: with no list, cols[...] was NULL and the bars and keys grey)
      cl <- if (length(cols)) unname(cols[rownames(mm)]) else rep(NA_character_, nrow(mm)); cl[is.na(cl)] <- QUAL[(seq_len(sum(is.na(cl))) - 1) %% length(QUAL) + 1]
      b <- barplot(mm, col = cl, border = NA, space = .15, xaxt = "n", ylab = "Area per year (km2)"); hgrid()
      barplot(mm, col = cl, border = NA, space = .15, xaxt = "n", add = TRUE, axes = FALSE)
      at <- if (length(yrs) <= 15) seq_along(yrs) else which(yrs %% 5 == 0); axis(1, at = b[at], labels = yrs[at], cex.axis = .75)
      ptitle(i, fam); top_legend(rownames(mm), fill = cl, avoid = sprintf("(%s) %s", letters[i], fam)) }
    fams <- intersect(c("Urbanization", "Intensification", "Ag Expansion", "Ag Contraction", "Ag Change"), unique(tr$Family))
    if (length(fams)) chart_figure("land_use_change", "Historical land-use change", sprintf("Annual area of each land-use transition group, %s-%s, from annual NLCD (stage 6), by member type.", min(yrs), max(yrs)),
      ceiling(length(fams) / 2), min(2, length(fams)), draw = function() for (i in seq_along(fams)) stack(tr, fams[i], c(), i))
    dfam <- intersect(c("Fire", "Forest Harvest", "Mortality", "Insect"), unique(tr$Family))   # (Mortality: to-do 3; Insect: a library's own old types)
    # the burned area by land type (user, 2026-11-09): stage 6's yearly fire maps (all severities) over each cell's start-year class
    ft <- NULL
    if ("Fire" %in% dfam && !is.null(I$fire_maps) && nrow(I$fire_maps)) {
      sv <- values(I$sc, mat = FALSE); snm <- scn$Name[match(sv, as.numeric(scn$Id))]
      ty <- ifelse(!is.na(sv) & sv >= 100 & sv < 1000, "Forest", sub(":.*$", "", snm)); ty[!ty %in% c("Forest", "Disturbed", "Shrubland", "Grassland", "Wetland", "Agriculture")] <- "Other"; ty[is.na(sv)] <- NA
      ft <- rbindlist(lapply(seq_len(nrow(I$fire_maps)), function(j) { r <- rast(I$fire_maps$File[j])
        if (!compareGeom(r, I$sc, stopOnError = FALSE)) r <- resample(r, I$sc, method = "near")
        v <- values(r, mat = FALSE); b <- !is.na(v) & v > 0 & !is.na(ty)
        if (!any(b)) return(NULL); data.table(Timestep = I$fire_maps$Timestep[j], Member = ty[b])[, .(Area = .N * cell_km2), by = .(Timestep, Member)] }))
      if (nrow(ft)) ft <- ft[, .(Area = sum(Area)), by = .(Timestep, Member)][, Family := "Fire by land type"] else ft <- NULL }
    if (length(dfam)) { tr[Family %in% dfam, Member := sub("^Forest ", "", Member)]
      dcol <- c(`Low Severity` = "#fbe3a2", `Medium Severity` = "#ef8f2a", `High Severity` = "#a81d1a", Clearcut = "#3d3d3d", Selection = "#b5b5b5", `Drought and Insects` = "#7b4a8b",
                Forest = "#2b8152", Disturbed = "#b5651d", Shrubland = "#c08a3e", Grassland = "#e8d27a", Wetland = "#5aa5b4", Agriculture = "#b07aa1", Other = "#9a9a9a")
      np <- length(dfam) + !is.null(ft)
      chart_figure("disturbance", "Disturbance history", sprintf("Annual area burned by severity (MTBS)%s, harvested by clearcut and selection (LCMS tree removal)%s, %s-%s, as written by stage 6.",
          if (is.null(ft)) "" else ", burned area by the land type the cells had in the start year",
          if ("Mortality" %in% dfam) " and killed by drought and insects at high severity (LCMS stress classes with tree canopy loss over the ecodivision's line; whole cells chosen by rank)" else "", min(yrs), max(yrs)),
        np, 1, h = 640 * np + 260, draw = function() { i <- 0
          for (f in dfam) { i <- i + 1; stack(tr, f, dcol, i)
            if (f == "Fire" && !is.null(ft)) { i <- i + 1; stack(ft, "Fire by land type", dcol, i) } } }) } }

  # ---- charts: climate multipliers -----------------------------------------------------------------------------------------------
  # agriculture's yearly multipliers (user, 2026-11-09): Crop Yield (stage 3, NASS yields by ecodivision and class) and Crop Mix (stage 8,
  # a California county's crop mix by year: the mean of its yearly growth and harvest maps over the agriculture cells)
  ag <- NULL; yr0 <- I$years[1]; yr1 <- I$years[2]
  if (!is.null(I$crop_yield) && nrow(I$crop_yield)) ag <- I$crop_yield[Timestep >= yr0 & Timestep <= yr1, .(Mean = mean(Value), Min = min(Value), Max = max(Value), Effect = "Crop Yield (NASS)"), by = Timestep]
  if (!is.null(I$crop_mix) && nrow(I$crop_mix)) {
    agc <- !is.na(vS0 <- values(I$sc, mat = FALSE)) & vS0 %in% as.numeric(scn$Id[grepl("^Agriculture:", scn$Name)])
    if (any(agc)) ag <- rbind(ag, rbindlist(lapply(seq_len(nrow(I$crop_mix)), function(j) { r <- rast(I$crop_mix$File[j])
      if (!compareGeom(r, I$sc, stopOnError = FALSE)) r <- resample(r, I$sc, method = "near")
      v <- values(r, mat = FALSE)[agc]; v <- v[!is.na(v)]; if (!length(v)) return(NULL)
      data.table(Timestep = I$crop_mix$Timestep[j], Mean = mean(v), Min = quantile(v, .1, names = FALSE), Max = quantile(v, .9, names = FALSE), Effect = sprintf("Crop Mix %s", I$crop_mix$Kind[j])) }))[Timestep >= yr0 & Timestep <= yr1], fill = TRUE) }
  hasCl <- !is.null(I$climate) && nrow(I$climate); hasAg <- !is.null(ag) && nrow(ag)
  if (hasCl || hasAg) {
    cl <- if (hasCl) copy(I$climate)[, Effect := sprintf("%s (%s)", FlowGroup, Model)] else data.table(Climate = character(), Effect = character())
    cls <- unique(cl$Climate); eff <- unique(cl$Effect); ec <- setNames(QUAL[seq_along(eff)], eff)
    np <- length(cls) + hasAg
    chart_figure("climate", "Climate multipliers", paste(c(if (hasCl) "Year-to-year growth and decomposition multipliers against each cell's 1991-2020 normal (stage 7): the study-area mean, with the range across cells shaded.",
        if (hasAg) sprintf("(%s) Agriculture's yearly growth multipliers: Crop Yield (stage 3, NASS county yields against their mean; mean and range across ecodivisions and classes)%s.", letters[np],
          if (!is.null(I$crop_mix) && nrow(I$crop_mix)) " and Crop Mix (stage 8, the county's yearly crop mix against the Cropland Data Layer years; mean over the agriculture cells, 10th-90th percentile shaded)" else "")), collapse = " "),
      np, 1, h = 800 * np + 260, draw = function() {
        line_panel <- function(x, eff, ec, i, lab) { plot(NA, xlim = range(x$Timestep), ylim = range(c(x$Min, x$Max, 1), na.rm = TRUE), xlab = "", ylab = "Multiplier (1 = normal)", bty = "l"); hgrid(); abline(h = 1, lty = 2, col = MUTED)
          for (e in eff) { s <- x[Effect == e][order(Timestep)]; if (!nrow(s)) next
            polygon(c(s$Timestep, rev(s$Timestep)), c(s$Min, rev(s$Max)), col = adjustcolor(ec[e], .15), border = NA); lines(s$Timestep, s$Mean, col = ec[e], lwd = 1.6) }
          ptitle(i, lab); top_legend(eff, col = ec, lwd = 2, avoid = sprintf("(%s) %s", letters[i], lab)) }
        for (i in seq_along(cls)) line_panel(cl[Climate == cls[i]], eff, ec, i, cls[i])
        if (hasAg) { ae <- unique(ag$Effect); line_panel(ag, ae, setNames(c("#9c755f", "#59a14f", "#e15759")[seq_along(ae)], ae), np, "Agriculture") } }) }

  # ---- charts: build checks ------------------------------------------------------------------------------------------------------
  if (!is.null(I$validation) && nrow(I$validation)) {
    v <- I$validation[, .(Checks = .N, Failed = sum(Status != "Pass")), by = Stage][order(Stage)]
    chart_figure("checks", "Build checks", "The validation checks each stage ran on its own outputs; LUCAS Core > Validation lists each with its detail.",
      1, 1, h = max(800, 300 + 70 * nrow(v)), draw = function() { par(mar = c(4.5, 14, 3, 1)); o <- rev(seq_len(nrow(v)))
        barplot(rbind(v$Checks - v$Failed, v$Failed)[, o, drop = FALSE], names.arg = v$Stage[o], horiz = TRUE, col = c("#2b8152", "#a81d1a"), border = NA, cex.names = .75, xlab = "Checks")
        ptitle(1, sprintf("%d checks, %d failed", sum(v$Checks), sum(v$Failed)))
        legend("bottomright", c("Passed", "Failed"), fill = c("#2b8152", "#a81d1a"), border = NA, bty = "n", cex = .75) }) }

  rbindlist(K$rows) }
