# =============================================================================
# 6-historical-transitions.R - stage 6: historical transition pathways and annual transition spatial multipliers
# =============================================================================
# Replaces the transition pathway chunk (L1153-1240) and the Urbanization, Ag Expansion, Ag Contraction, Natural Vegetation,
# Intensification, Wildfire, Forest Clearcut and Forest Selection chunks (L1272-2180) of "Build LUCAS Model CONUS Annual NLCD FIA
# Update.Rmd", and the clearcut minimum-age part of its StandAgeCMS chunk (L2376-2392). defaults/transitions/sources.csv says where each
# transition group's multiplier comes from:
#   NlcdGain / NlcdLoss / NlcdChange  the annual NLCD on the model grid (stage 5): a cell is on (1) when its class pair from the year before
#                        belongs to the group in the transition pathways, where each pair has one group (src/transition-pairs.R)
#   NaturalVeg           each type of the group may only reach the nearest natural state class of the start year (ag contraction)
#   Mtbs                 MTBS burn severity
#   NlcdClearcut         the modal annual NLCD goes from forest to shrub or grass and most of the cell did not burn (MTBS) that year or
#                        the year before. Same 1 km NLCD as the state class map, so every clearcut cell is a forest class (user
#                        decision 2026-10-20: coherence between the maps comes before matching the 30 m area)
#   Landfire             LANDFIRE annual disturbance, by the disturbance type of each year's attribute table
#   Lcms                 USFS LCMS annual cause of change (user decision 2026-10-23: one harvest record for 1985 on; LANDFIRE starts
#                        in 1999): Tree Removal (class 9) on a pixel that was forest (NLCD 41-43) the year before, split by what NLCD
#                        shows next - "standrep" (shrub or grass that year or within the two after: clearcut) or "partial" (still forest:
#                        selection). Classes "9>standrep" / "9>partial"; fractions of 30 m pixels, as for LANDFIRE
# Changes from the CONUS 1km build:
#   * MTBS and LANDFIRE give each cell the fraction of its 30 m pixels that had the disturbance, so the expected area equals the 30 m
#     area (the build sampled one 30 m pixel per cell). Both have pathways on every class they occur on, so this keeps the maps coherent.
#     The cell's whole burned fraction goes to its most common severity, so the severities never compete for a cell (ST-Sim allows one
#     transition per cell per timestep)
#   * clearcut and selection come from LCMS Tree Removal (sources.csv; 2026-10-23). In P26 it is ~63 km2/yr with no break at 1999,
#     where the NLCD clearcut rule was half fire, drought and pixel noise and LANDFIRE Thinning (fuels treatments, mostly invisible to
#     Landsat) overlapped LCMS on 9% of its area (dev/harvest). If LANDFIRE is used, its type names cover codes the build's ranges
#     (441-443, 741-743, 941) missed (940, 942-948, the 4-digit codes from 2024)
#   * a stand clearcut between the start year and the age map's year takes its start age from the Stand Age rules (src/stand-age.R),
#     as a burned one does in stage 5: the age map only shows what grew back
#   * harvested cells get at least their pathway's minimum age at their first cut, clearcut or selection (to-do 34: the minimum ages are
#     FIA's 10th percentile of age at the cut, defaults/transitions/harvest-age.csv and the Minimum Harvest Age page; the build
#     required the minimum age in the start year)
#   * every pathway type with no spatial multiplier gets a zero target, so no type runs everywhere by default
#   * drought and insect mortality (to-do 3, lucasCore 2.0; src/mortality.R): source CanopyLcms. A 30 m rule on LCMS stress classes and
#     tree canopy loss gives each cell's flagged share; cells are chosen by rank so the year's area matches and written as 1 / 0, so
#     the historical run has the same die-off in every iteration (the Mortality page can switch it off, or to fractions as chances)
#   * change among water, wetland and barren (to-do 2; src/water-change.R): source WaterChange. A 30 m rule on USGS DSWE annual open
#     water and the annual NLCD gives each cell the share of its pixels that became water, wetland or barren each year; the six
#     Wetland Change types, which had no pathway, carry it (pathways/wetland-change.csv). Left out when there is no DSWE
# Needs stage 5 (same pipeline, or a dependency on its result).
# =============================================================================
source(file.path(rsyncrosim::ssimEnvironment()$PackageDirectory, "src", "shared.R"))
suppressPackageStartupMessages({ library(terra); library(sf); library(parallel) })
STAGE <- "6 Historical Transitions"; stage_begin()
progressBar(type = "begin", totalSteps = 9)

src <- read_data_sources(c("EcodivisionFile", "NlcdFolder", "MtbsSeverityFolder", "LandfireDisturbanceFolder", "LcmsFolder"))
opt <- read_ds("BuildOptions", cols = c("StartYear", "EndYear", "StandAgeSource")); y0 <- opt$StartYear[1]; y1 <- opt$EndYear[1]; yrs <- (y0 + 1):y1
ic <- as.data.table(datasheet(scn, "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE))
if (!nrow(ic) || is.na(ic$StateClassFileName[1]) || is.na(ic$AgeFileName[1])) fail("no state class or age map: run stage 5 first (same pipeline, or depend on a stage 5 result)")
P <- rast(ic$StratumFileName[1]); S <- rast(ic$StateClassFileName[1]); A <- rast(ic$AgeFileName[1]); m <- !is.na(P)
home_coverage(P)   # Data Sources read from the home folder must hold the study area (shared.R)
res_m <- res(P)[1]; cell_km2 <- (res_m / 1000)^2
nl <- read_ds("OutputNlcdAnnual"); miss <- setdiff(y0:y1, nl$Year)
if (length(miss)) fail("annual NLCD on the model grid is missing for %s: run stage 5 with the same years", paste(miss, collapse = ", "))
N <- rast(nl$FileName[match(y0:y1, nl$Year)]); names(N) <- y0:y1
L <- model_lattice(st_transform(read_sf(src$EcodivisionFile), MODEL_CRS), res_m)
scl <- stsim_list("StateClass"); ttl <- stsim_list("TransitionType"); tgl <- stsim_list("TransitionGroup"); ttg <- stsim_list("TransitionTypeGroup")
sid <- function(nm) as.integer(scl$Id[match(nm, scl$Name)])
vS <- values(S, mat = FALSE); vA <- values(A, mat = FALSE); land <- !is.na(values(P, mat = FALSE))
say("Grid: %d land cells of %d m; transitions %d-%d", sum(land), res_m, min(yrs), max(yrs))
progressBar()

# Mortality page (to-do 3): off, or a library made before the type existed, leaves the pathways and the source out, so the Build is as before
source(pkg_file("src", "mortality.R"))
mo6 <- tryCatch(mortality_options(tryCatch(read_ds("MortalityOptions"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
mort_on <- mo6$enabled && MORT_TYPE %in% ttl$Name
if (!mort_on) say("Drought and insect mortality: off (%s)", if (!mo6$enabled) "the Mortality page" else "this library has no Mortality: Drought and Insects type; update the library to add it")
tm_part("pathways")
# ---- pathways ---------------------------------------------------------------------------------------------------------
pf <- list.files(pkg_file("defaults", "transitions", "pathways"), "[.]csv$", full.names = TRUE)
pw <- rbindlist(lapply(pf, function(f) { x <- fread(f, colClasses = "character", na.strings = ""); setnames(x, gsub("ID", "Id", names(x)))
  x[, Set := tools::file_path_sans_ext(basename(f))] }), fill = TRUE)
if (!mort_on) pw <- pw[TransitionTypeId != MORT_TYPE]
badc <- setdiff(c(pw$StateClassIdSource, pw$StateClassIdDest), scl$Name); badt <- setdiff(pw$TransitionTypeId, ttl$Name)
check(STAGE, "pathway state classes and transition types are in the stsim lists", !length(badc) && !length(badt),
      paste(c(if (length(badc)) paste("classes:", paste(badc, collapse = "; ")), if (length(badt)) paste("types:", paste(badt, collapse = "; ")),
              if (length(badc) || length(badt)) "a library made before they were added needs tools/sync-library.R"), collapse = " | "))
if (length(badc) || length(badt)) finish_checks()
num <- function(x) suppressWarnings(as.numeric(x))
if (!"StratumIdSource" %in% names(pw)) pw[, StratumIdSource := NA_character_]
tr <- pw[, .(Eco = StratumIdSource, StateClassIdSource, StateClassIdDest, TransitionTypeId, Probability = num(Probability), Proportion = num(Proportion), AgeMin = num(AgeMin),
             AgeMax = num(AgeMax), AgeRelative = num(AgeRelative), AgeReset = ifelse(is.na(AgeReset), NA, toupper(AgeReset) %in% c("YES", "TRUE")),
             TSTMin = num(TSTMin), TSTMax = num(TSTMax), TSTRelative = num(TSTRelative))]
if (mort_on && !is.na(mo6$min_age)) tr[TransitionTypeId == MORT_TYPE, AgeMin := mo6$min_age]   # (the Mortality page's minimum stand age)
# minimum harvest ages (to-do 34): the package's FIA values (defaults/transitions/harvest-age.csv, tools/calibrate-harvest-age.R: the
# 10th percentile of FIA stand age at the cut, per forest type and, where FIA has enough cuts, per ecodivision), lowered to the study
# area's own (LCMS cuts x the stand age map, below) and the Minimum Harvest Age page's rows; settled once the cut maps are made
stl <- stsim_list("Stratum"); vP <- values(P, mat = FALSE); eco_here <- stl$Name[as.numeric(stl$Id) %in% unique(vP)]
CC <- "Forest Harvest: Forest Clearcut"; SEL <- "Forest Harvest: Forest Selection"
ha <- read_default("transitions", "harvest-age.csv")[, .(Ecodivision, StateClassId, TransitionTypeId, FIA = num(AgeMin), Source)]
mh <- as.data.table(datasheet(scn, ds("MinimumHarvestAge"), optional = TRUE, lookupsAsFactors = FALSE))
mh <- if (nrow(mh)) mh[!is.na(StateClassId) & !is.na(TransitionTypeId) & !is.na(AgeMin), .(Ecodivision = as.character(StratumId), StateClassId = as.character(StateClassId),
                        TransitionTypeId = as.character(TransitionTypeId), AgeMin = num(AgeMin))] else data.table()
hopt <- read_ds("HarvestAgeOptions"); hv <- function(k, d) if (nrow(hopt) && k %in% names(hopt) && !is.na(hopt[[k]][1])) hopt[[k]][1] else d
H_MAPS <- as.logical(hv("UseStudyArea", TRUE)); H_MAP_KM2 <- num(hv("MinMapArea", 1)); H_OFFSET <- num(hv("SelectionOffset", 10)); H_FLOOR <- num(hv("SelectionFloor", 5))
badh <- rbind(ha[, .(StateClassId, TransitionTypeId)], if (nrow(mh)) mh[, .(StateClassId, TransitionTypeId)])[!paste(StateClassId, TransitionTypeId) %in% pw[, paste(StateClassIdSource, TransitionTypeId)]]
check(STAGE, "every minimum harvest age has a pathway", !nrow(badh), paste(unique(badh[, paste(StateClassId, TransitionTypeId)]), collapse = "; "))
# pathway rows by ecodivision (fire.csv and post-disturbance.csv: reburn proportions, return window and conversion by ecodivision,
# to-do 57): only the study area's ecodivisions' rows are kept. They used to lose their ecodivision here, so every ecodivision's rows
# applied everywhere (Lassen chain 2026-11-12: 19 return rows per disturbed class, conversion from the earliest window)
tr <- tr[is.na(Eco) | Eco %in% eco_here]
tr[, StratumIdSource := NA_character_]
loc <- read_default("transitions", "state-locations.csv")[StateClassIdSource %in% scl$Name, .(StateClassIdSource, StateClassIdDest, Location)]
say("Pathways: %d rows in %d sets (%s); %d transition types", nrow(tr), uniqueN(pw$Set), paste(unique(pw$Set), collapse = ", "), uniqueN(pw$TransitionTypeId))

# a transition group's types, and the start-year state classes any of them can leave
TYPE_SUFFIX <- " [Type]"
grp_types <- function(g) if (endsWith(g, TYPE_SUFFIX)) substr(g, 1, nchar(g) - nchar(TYPE_SUFFIX)) else ttg[TransitionGroupId == g, TransitionTypeId]
elig_cells <- function(g) vS %in% sid(unique(pw[TransitionTypeId %in% grp_types(g), StateClassIdSource]))
so <- read_default("transitions", "sources.csv")
source(pkg_file("src", "reforestation.R")); ro6 <- reforest_options(read_ds("ReforestationOptions"))   # (to-do 57: off = no Reforestation maps, so a zero target)
if (!ro6$enabled) { so <- so[TransitionGroupId != "Reforestation"]; say("Reforestation: off (Reforestation Options)") }
if (!mort_on) so <- so[TransitionGroupId != MORT_GROUP]
ok_g <- vapply(so$TransitionGroupId, function(g) if (endsWith(g, TYPE_SUFFIX)) grp_types(g) %in% ttl$Name else g %in% tgl$Name, TRUE)
check(STAGE, "every transition group in sources.csv exists", all(ok_g), paste(so$TransitionGroupId[!ok_g], collapse = "; "))
nopw <- so$TransitionGroupId[vapply(so$TransitionGroupId, function(g) !any(grp_types(g) %in% pw$TransitionTypeId), TRUE)]
if (length(nopw)) say("Sources with no pathway (skipped): %s", paste(nopw, collapse = "; "))
so <- so[ok_g & !TransitionGroupId %in% nopw]
codes <- function(x) as.integer(strsplit(x, "|", fixed = TRUE)[[1]])
progressBar()

tm_part("land-use change from the modal annual NL")
# ---- land-use change from the modal annual NLCD (stage 5) ----------------------------------------------------------------
off_file <- write_raster(mask(init(P, 0), P), "Off.tif", "INT1U")
# Each class pair belongs to one group, as in the pathways (user rule 2026-11-05: a map built from the class reached or left alone counted
# Puget's cells going to developed or between pasture and cropland as Ag Contraction, ten times its real area)
source(pkg_file("src", "transition-pairs.R")); source(pkg_file("src", "recover-area.R")); source(pkg_file("src", "post-disturbance.R"))
lu <- so[Source %in% c("NlcdGain", "NlcdLoss", "NlcdChange")]
pairs <- transition_pairs(pw, lu$TransitionGroupId, grp_types); clash <- transition_pair_clashes(pairs)
check(STAGE, "every land-use class pair belongs to one transition group", !nrow(clash), paste(clash[, sprintf("%d to %d: %s", From, To, Groups)], collapse = "; "))
layers <- list()   # one row per group and year: the multiplier file (NA when nothing happened) and its source
lu_on <- list(); lu_twice <- 0L; land0 <- !is.na(values(P, mat = FALSE))
held <- as.integer(values(N[[as.character(y0)]], mat = FALSE))   # the class the model holds: pairs start from it (transition-pairs.R held_next)
NV <- setNames(lapply(as.character(y0:y1), function(k) as.integer(values(N[[k]], mat = FALSE))), y0:y1); lu_brief <- 0
# The yearly 1 / 0 maps of this part and the next are listed as they are worked out and written side by side afterwards (2026-12-08:
# a Puget Lowlands Build wrote some 500 of them one after another, and asked each group's pair codes of the table for every year)
cell_jobs <- list(); cell_map <- function(on, name) { p <- file.path(TD(), name); cell_jobs[[length(cell_jobs) + 1]] <<- list(p = p, i = which(on)); p }
cell_map_write <- function(j, a) { library(terra); a$clear(); v <- a$base; v[j$i] <- 1L; a$write(setValues(rast(rast(a$pf)), v), j$p, "INT1U"); NULL }
lu_keys <- lapply(lu$TransitionGroupId, function(g) pairs[Group == g, From * 1000L + To])
for (y in yrs) { a <- held; b <- NV[[as.character(y)]]; hits <- integer(length(a))
  later <- NV[as.character(intersect((y + 1):(y + LU_PERSIST), y0:y1))]; brief <- reverts(a, later)   # 3-year persistence (transition-pairs.R)
  key <- a * 1000L + b; okk <- land0 & !is.na(key)   # (pair_cells of transition-pairs.R, with the year's pair codes worked out once for its groups)
  for (i in seq_len(nrow(lu))) { g <- lu$TransitionGroupId[i]; on0 <- okk & key %in% lu_keys[[i]]; on <- on0 & !brief; lu_brief <- lu_brief + sum(on0 & brief); hits <- hits + on
    f <- NA_character_
    if (any(on)) f <- cell_map(on, sprintf("%s-%s_%d.tif", lu$Source[i], gsub("[^A-Za-z0-9]+", "-", sub(TYPE_SUFFIX, "", g, fixed = TRUE)), y))
    layers[[length(layers) + 1]] <- data.table(Timestep = y, TransitionGroupId = g, Source = lu$Source[i], File = f) }
  lu_twice <- lu_twice + sum(hits > 1L); lu_on[[as.character(y)]] <- which(hits > 0L); held <- held_next(held, b, hits > 0L) }
say("Land-use change: cells whose held class differs from the %d map (changes with no pathway): %.1f km2", y1, sum(held != as.integer(values(N[[as.character(y1)]], mat = FALSE)), na.rm = TRUE) * cell_km2)
check(STAGE, "no cell is on in two land-use groups in one year", lu_twice == 0L, sprintf("%d cell-years", lu_twice))
say("Land-use change: %d groups from the annual NLCD's class pairs (%d cell changes); %.1f km2 of change left out as it reversed within %d years", nrow(lu), sum(lengths(lu_on)), lu_brief * cell_km2, LU_PERSIST)
progressBar()

tm_part("post-disturbance return and conversion")
# ---- post-disturbance return and conversion (to-do 57, user 2026-11-11: historical runs follow NLCD) ----------------------------
# NlcdPersist: on in year y where the modal NLCD shows one of the group's classes in y - 1 and y, so a disturbed cell returns to its type
# in the year NLCD shows it back for the second year running (the pathways allow it at any age in the window). All: on everywhere,
# so a disturbed cell still waiting converts at the end of its window (the pathways' age limit)
pdg <- so[Source %in% c("NlcdPersist", "All")]
if (nrow(pdg)) { on_file <- NULL; pd_n <- list()
  for (i in seq_len(nrow(pdg))) { g <- pdg$TransitionGroupId[i]
    if (pdg$Source[i] == "All") {
      if (is.null(on_file)) on_file <- write_raster(mask(init(P, 1), P), "On.tif", "INT1U")
      for (y in yrs) layers[[length(layers) + 1]] <- data.table(Timestep = y, TransitionGroupId = g, Source = "All", File = on_file)
    } else { cl <- codes(pdg$Classes[i]); n <- 0
      for (y in yrs) { on <- land0 & NV[[as.character(y - 1)]] %in% cl & NV[[as.character(y)]] %in% cl; f <- NA_character_
        if (any(on)) { n <- n + 1; f <- cell_map(on, sprintf("Persist-%s_%d.tif", gsub("[^A-Za-z0-9]+", "-", sub(TYPE_SUFFIX, "", g, fixed = TRUE)), y)) }
        layers[[length(layers) + 1]] <- data.table(Timestep = y, TransitionGroupId = g, Source = "NlcdPersist", File = f) }
      pd_n[[g]] <- n } }
  say("Post-disturbance: %s", paste(c(sprintf("%s on NLCD %s two years running (%d yearly maps)", names(pd_n), pdg[match(names(pd_n), TransitionGroupId), Classes], unlist(pd_n)),
                                      if (!is.null(on_file)) sprintf("%s on everywhere (the window's end decides)", paste(pdg[Source == "All", TransitionGroupId], collapse = ", "))), collapse = "; ")) }
if (length(cell_jobs)) { base0 <- integer(length(land0)); base0[!land0] <- NA_integer_
  par_lapply_mem(cell_jobs, cell_map_write, "Land-use and return maps", cap = max(1L, min(20L, detectCores() - 2L)),
                 args = function(nw) list(a = list(clear = clear_syncrosim_proj, write = write_raster_at, base = base0, pf = ic$StratumFileName[1])))
  rm(cell_jobs, base0) }

tm_part("30 m disturbances")
# ---- 30 m disturbances: fraction of each cell's 30 m pixels, one year per worker ------------------------------------------
fire <- so[Source == "Mtbs"]; ncc <- so[Source == "NlcdClearcut"]; lfg <- so[Source == "Landfire"]; lcg <- so[Source == "Lcms"]
# the clearcut group (for the minimum-age rule): the NLCD clearcut source, or LCMS stand-replacing tree removal
ccs <- rbind(ncc, lcg[grepl("standrep", Classes)])
if (nrow(ccs) > 1) fail("sources.csv: only one clearcut group (NlcdClearcut or Lcms standrep) is supported")
cc_ft <- if (nrow(ncc)) lapply(strsplit(ncc$Classes, ">", fixed = TRUE)[[1]], codes) else list(integer(), integer())
lc_code <- as.integer(sub(">.*", "", lcg$Classes)); lc_kind <- sub(".*>", "", lcg$Classes)
if (any(!lc_kind %in% c("standrep", "partial"))) fail("sources.csv: Lcms classes must be <code>>standrep or <code>>partial")
lc <- setNames(vapply(yrs, function(y) { f <- Sys.glob(file.path(src$LcmsFolder, y, sprintf("*Change_%d.tif", y))); if (length(f)) f[1] else NA_character_ }, ""), yrs)
if (nrow(lcg) && anyNA(lc)) say("LCMS missing for %s: no %s in those years", paste(yrs[is.na(lc)], collapse = ", "), paste(lcg$TransitionGroupId, collapse = ", "))
lf_types <- strsplit(lfg$Classes, "|", fixed = TRUE)
nf <- setNames(nlcd_file(src$NlcdFolder, (y0):y1), y0:y1)
mt <- setNames(vapply((y0):y1, function(y) { f <- file.path(src$MtbsSeverityFolder, sprintf("mtbs_CONUS_%d.tif", y)); if (file.exists(f)) f else NA_character_ }, ""), y0:y1)
lf <- setNames(lapply(yrs, function(y) {
  d <- file.path(src$LandfireDisturbanceFolder, sprintf("US_DIST%d", y)); tif <- Sys.glob(file.path(d, "*", "Tif", "*.tif")); csv <- Sys.glob(file.path(d, "*", "CSV_Data", "*.csv"))
  if (!nrow(lfg) || !length(tif) || !length(csv)) return(NULL)
  a <- fread(csv[1]); setnames(a, toupper(names(a)))
  list(tif = tif[1], codes = lapply(lf_types, function(t) as.integer(a[DIST_TYPE %in% t, VALUE]))) }), yrs)
if (nrow(fire) && any(is.na(mt[as.character(yrs)]))) say("MTBS missing for %s: no fire in those years", paste(yrs[is.na(mt[as.character(yrs)])], collapse = ", "))
if (nrow(lfg)) { nolf <- yrs[vapply(lf, is.null, TRUE)]; if (length(nolf)) say("LANDFIRE disturbance missing for %s: no %s in those years", paste(range(nolf), collapse = "-"), paste(lfg$TransitionGroupId, collapse = ", ")) }

# per-year worker: reads the 30 m layers over the aggregation blocks of the model grid (shared.R, grid_blocks), flags each pixel, and
# writes one fraction raster per group
year_layers <- function(y, a) {
  library(terra); library(data.table); a$clear(); terraOptions(memfrac = a$memfrac, progress = 0)
  P <- rast(a$pf); E <- ext(a$E)
  # a file that does not reach the model area is all no data there (an MTBS mosaic is only as large as its year's fires: the clip of
  # a region can be a strip along its edge, Olympic 1991, 2026-11-19); crop() stops on extents that do not overlap
  rd <- function(f, ref = NULL) { r <- rast(f)
    r <- if (is.null(intersect(ext(r), E))) init(rast(ext = align(E, r, snap = "near"), resolution = res(r), crs = crs(r)), NA) else crop(r, E, snap = "near", extend = TRUE)
    levels(r) <- NULL
    if (!is.null(ref)) { if (any(dim(r)[1:2] != dim(ref)[1:2])) stop("30 m grid of ", f, " does not match the NLCD grid")
      ext(r) <- ext(ref); crs(r) <- crs(ref) }
    r }
  ref <- rd(a$nf[[as.character(y)]]); lay <- list(); col <- c()
  f <- a$mt[[as.character(y)]]; if (!is.na(f)) { lay[[length(lay) + 1]] <- rd(f, ref); col["m"] <- length(lay) }
  li <- a$lf[[as.character(y)]]
  if (!is.null(li)) { lay[[length(lay) + 1]] <- rd(li$tif, ref); col["lf"] <- length(lay) }
  # LCMS: the change layer, last year's NLCD (forest?) and this and the next two years' (shrub or grass?)
  lci <- if (length(a$lc_groups) && y > a$y0) a$lc[[as.character(y)]] else NA_character_
  has_lc <- !is.na(lci)
  if (has_lc) { lay[[length(lay) + 1]] <- rd(lci, ref); col["lc"] <- length(lay); lay[[length(lay) + 1]] <- rd(a$nf[[as.character(y - 1)]], ref); col["p"] <- length(lay)
    nk <- c(); for (k in y:min(y + 2, a$y1)) { lay[[length(lay) + 1]] <- if (k == y) ref else rd(a$nf[[as.character(k)]], ref); nk <- c(nk, length(lay)) } }
  has_fire <- length(a$fire_groups) && "m" %in% names(col)
  grp <- c(if (has_fire) a$fire_groups, if (!is.null(li)) a$lf_groups, if (has_lc) a$lc_groups)
  part <- c(if (has_fire) rep("fire", length(a$fire_groups)), if (!is.null(li)) rep("lf", length(a$lf_groups)), if (has_lc) rep("lc", length(a$lc_groups)))
  if (!length(grp)) return(NULL)
  flag <- function(v) { v <- as.matrix(v); out <- matrix(0L, nrow(v), length(grp)); j <- 0
    if (has_fire) for (cc in a$fire_codes) { j <- j + 1; out[, j] <- v[, col[["m"]]] %in% cc }
    if (!is.null(li)) for (cc in li$codes) { j <- j + 1; out[, j] <- v[, col[["lf"]]] %in% cc }
    if (has_lc) { sr <- rowSums(matrix(v[, nk] %in% c(52, 71), nrow(v))) > 0; fo <- v[, col[["p"]]] %in% 41:43
      for (i in seq_along(a$lc_groups)) { j <- j + 1; t <- v[, col[["lc"]]] %in% a$lc_code[i] & fo; out[, j] <- if (a$lc_kind[i] == "standrep") t & sr else t & !sr } }
    out }
  ind <- app(rast(lay), flag, wopt = list(datatype = "INT1U", gdal = "COMPRESS=DEFLATE"))
  fr <- mask(project(aggregate(ind, a$fact, "mean"), P, method = "near"), P)
  # within a source with several groups (fire severities), the cell's total fraction goes to its most common group
  for (p in intersect(unique(part), "fire")) { i <- which(part == p); if (length(i) < 2) next   # (LCMS clearcut and selection are disjoint already)
    tot <- sum(fr[[i]]); w <- which.max(fr[[i]]); for (j in seq_along(i)) fr[[i[j]]] <- ifel(w == j, tot, 0) }
  out <- rbindlist(lapply(seq_along(grp), function(j) { r <- fr[[j]]; s <- global(r, "sum", na.rm = TRUE)[[1]]
    f <- if (s > 0) { p <- file.path(a$td, sprintf("%s_%d.tif", gsub("[^A-Za-z0-9]+", "-", sub(" [Type]", "", grp[j], fixed = TRUE)), y))
      writeRaster(r, p, overwrite = TRUE, datatype = "FLT4S", gdal = c("COMPRESS=DEFLATE", "TILED=YES")); p } else NA_character_
    data.table(Timestep = y, TransitionGroupId = grp[j], Source = c(fire = "Mtbs", lf = "Landfire", lc = "Lcms")[[part[j]]], File = f,
               Max = global(r, "max", na.rm = TRUE)[[1]]) }))
  tmpFiles(remove = TRUE); out }

dl <- data.table(Timestep = integer(), TransitionGroupId = character(), Source = character(), File = character(), Max = numeric())
if (nrow(fire) || nrow(lfg) || nrow(lcg)) {
  b <- grid_blocks(rast(nf[[1]]), L, P)
  wy <- c(y0, yrs)   # the start year's fire is needed for the first year's clearcut burn test
  args <- list(clear = clear_syncrosim_proj, pf = ic$StratumFileName[1], E = as.vector(b$ext), fact = b$fact, td = TD(),
               nf = as.list(nf), mt = as.list(mt), lf = lf, fire_groups = fire$TransitionGroupId, fire_codes = lapply(fire$Classes, codes), lf_groups = lfg$TransitionGroupId,
               lc = as.list(lc), lc_groups = lcg$TransitionGroupId, lc_code = lc_code, lc_kind = lc_kind, y0 = y0, y1 = y1)
  say("30 m disturbances: %d years (blocks of %d x %d pixels)", length(wy), b$fact, b$fact)
  # terra's memory share split among the workers; a step that runs out of memory runs again on half the workers (src/shared.R)
  t0 <- Sys.time()
  res <- par_lapply_mem(wy, function(y, a) tryCatch(year_layers(y, a), error = function(e) stop(sprintf("year %d: %s", y, conditionMessage(e)), call. = FALSE)),
                        "30 m disturbances", cap = max(1L, min(40L, detectCores() - 2L)),
                        init = function(cl, nw) parallel::clusterExport(cl, "year_layers", envir = environment(year_layers)),
                        args = function(nw) list(a = utils::modifyList(args, list(memfrac = 0.6 / nw))))
  dl <- rbindlist(res)
  layers[[length(layers) + 1]] <- dl[Timestep %in% yrs, .(Timestep, TransitionGroupId, Source, File)]
  say("30 m disturbances done in %.1f min", as.numeric(Sys.time() - t0, units = "mins"))
  check(STAGE, "30 m disturbance multipliers are between 0 and 1", nrow(dl) > 0 && max(dl$Max, na.rm = TRUE) <= 1 + 1e-6, sprintf("max %.4f", max(dl$Max, na.rm = TRUE)))
}

tm_part("clearcut from the modal annual NLCD")
# ---- clearcut from the modal annual NLCD: the cell's class goes from forest to shrub or grass, and most of the cell did not burn
# that year or the year before. Mapped on the same 1 km NLCD as the state class map, so a clearcut cell was forest in some year and
# the any-year forest rule has made it a forest class: only the pathway minimum age can stop it.
burn_frac <- function(y) { f <- dl[Timestep == y & Source == "Mtbs" & !is.na(File), File]
  if (!length(f)) return(init(P, 0)); sum(rast(f)) }   # one severity layer holds each cell's total burned fraction, the rest are 0
if (nrow(ncc)) {
  for (y in yrs) { r <- (N[[as.character(y - 1)]] %in% cc_ft[[1]]) & (N[[as.character(y)]] %in% cc_ft[[2]]) & (burn_frac(y - 1) < 0.5) & (burn_frac(y) < 0.5)
    r <- mask(r, P)
    f <- if (global(r, "sum", na.rm = TRUE)[[1]] > 0) write_raster(r, sprintf("NlcdClearcut_%d.tif", y), "INT1U") else NA_character_
    layers[[length(layers) + 1]] <- data.table(Timestep = y, TransitionGroupId = ncc$TransitionGroupId, Source = "NlcdClearcut", File = f) }
}
layers <- rbindlist(layers)

tm_part("forest return")
# ---- forest return, the second witness: LANDFIRE 2016 shows trees where NLCD does not (src/post-disturbance.R, user 2026-11-15) -----
# A cell most of whose LANDFIRE 2016 pixels are a tree type, and whose forest loss (the last year NLCD shows forest, or a later
# high-severity fire on most of the cell) came at least PD_WITNESS$min_years before 2016, is on in the Forest Return map of the year
# min_years after the loss. Only a cell in a disturbed forest class then has a pathway, so nothing else is touched.
FRG <- paste0("Post-disturbance: Forest Return", TYPE_SUFFIX); HSG <- paste0("Fire: High Severity", TYPE_SUFFIX)
if (FRG %in% pdg$TransitionGroupId && y0 + 1L <= PD_WITNESS$year) {
  wy1 <- min(y1, PD_WITNESS$year); fcl <- codes(pdg[TransitionGroupId == FRG, Classes])
  e16 <- rast(read_data_sources("Evt2016File")$Evt2016File); levels(e16) <- NULL
  e16 <- crop(e16, project(as.polygons(ext(P) + 3000, crs = crs(P)), crs(e16)))
  tcode <- as.integer(read_default("transitions", "evt2016-tree-classes.csv")$Code)
  tsh <- values(mask(project(classify(e16, cbind(tcode, 1), others = 0), P, method = "average"), P), mat = FALSE)
  lastf <- rep(NA_integer_, length(land0)); for (y in y0:wy1) lastf[NV[[as.character(y)]] %in% fcl] <- y
  lastb <- rep(NA_integer_, length(land0)); hsf <- dl[TransitionGroupId == HSG & !is.na(File) & Timestep <= wy1][order(Timestep)]
  for (i in seq_len(nrow(hsf))) lastb[which(values(rast(hsf$File[i]), mat = FALSE) >= 0.5)] <- hsf$Timestep[i]
  wyr <- pd_witness_year(tsh, lastf, lastb, y0); wyr[!land0 | !(wyr %in% yrs)] <- NA_integer_
  for (y in sort(unique(stats::na.omit(wyr)))) { i <- which(layers$TransitionGroupId == FRG & layers$Timestep == y)
    on <- !is.na(wyr) & wyr == y; if (!is.na(layers$File[i])) on <- on | (values(rast(layers$File[i]), mat = FALSE) %in% 1L)
    v <- as.integer(on); v[!land0] <- NA_integer_
    set(layers, i, "File", write_raster(setValues(rast(P), v), sprintf("Return-Post-disturbance-Forest-Return_%d.tif", y), "INT1U")) }
  n_w <- sum(!is.na(wyr)); n_nl <- sum(!is.na(wyr) & !is.na(lastf) & lastf >= y0)
  say("Forest return, LANDFIRE 2016 as a second witness: %d cells (%.1f km2) are mostly a tree type in LANDFIRE 2016 with no forest in NLCD since at least %d (%d of them forest earlier in the record)%s",
      n_w, n_w * cell_km2, PD_WITNESS$year - PD_WITNESS$min_years, n_nl,
      if (n_w) sprintf("; on in the Forest Return map %d years after the loss, %d-%d (a cell returns only from a disturbed forest class)", PD_WITNESS$min_years, min(wyr, na.rm = TRUE), max(wyr, na.rm = TRUE)) else "")
  check(STAGE, "forest return witness: years fall in the run and no cell has forest in NLCD within the guard", all(is.na(wyr) | (wyr %in% yrs & wyr <= PD_WITNESS$year)) &&
        !any(!is.na(wyr) & !is.na(lastf) & lastf > PD_WITNESS$year - PD_WITNESS$min_years), sprintf("%d cells", n_w))
}
tm_part("forest return by tree canopy cover")
# ---- forest return by tree canopy cover (Forest Cover page; src/forest-cover.R; user 2026-11-18) ------------------------------------
# With Forest in the Start Year = Annual NLCD and tree canopy cover, a disturbed forest cell is also on in the Forest Return map of the
# year its share of pixels at the recovery threshold (the page's; with its BpS gate) has been at or over the cell share for two years
# running. The recovery threshold is higher than the start-year one (40% against 10%): the canopy product reads about 20% on a
# stand that has just burned at high severity, so 10% would return it the next year. NLCD and the LANDFIRE witness still
# count. Only a cell in a disturbed forest class has the pathway, and the pathway holds it for its minimum return age.
source(pkg_file("src", "forest-cover.R")); source(pkg_file("src", "reforestation.R"))
fo6 <- tryCatch(forest_cover_options(tryCatch(read_ds("ForestCoverOptions"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
if (fo6$definition == "canopy" && fo6$recovery == "canopy" && FRG %in% pdg$TransitionGroupId) {
  tcd <- read_data_sources("TreeCanopyFolder")$TreeCanopyFolder
  cy <- intersect(y0:y1, TCC_YEARS); tf <- setNames(file.path(tcd, sprintf(TCC_FILE, cy)), cy); miss <- cy[!file.exists(tf)]
  if (length(miss)) fail("Forest Cover: recovery by tree canopy cover reads the canopy of every year %d-%d, and %d %s missing in %s (%s): tick USFS Tree Canopy Cover on the Data Download page and run it for those years, or set Recovery to NLCD forest only on the Forest Cover page",
                         min(cy), max(cy), length(miss), if (length(miss) == 1) "is" else "are", tcd, paste(utils::head(miss, 12), collapse = ", "))
  if (y1 > max(TCC_YEARS)) say("Forest Cover: tree canopy cover ends in %d; %d-%d return by NLCD alone", max(TCC_YEARS), max(TCC_YEARS) + 1L, y1)
  t1 <- rast(tf[1]); Ec <- ext(project(as.polygons(ext(P) + 3000, crs = crs(P)), crs(t1))); potf <- NA_character_
  if (fo6$gate == "bps") { bf <- read_data_sources("BpsFile", optional = TRUE)$BpsFile
    if (is.na(bf)) fail("Forest Cover: the canopy rule is set to forest BpS only and needs LANDFIRE BpS (Data Sources: BpsFile; a Data Download fetches it), or set it to Anywhere")
    b30 <- rast(bf); b30 <- crop(b30, project(as.polygons(ext(P) + 3000, crs = crs(P)), crs(b30))); levels(b30) <- NULL; lk <- bps_lookup(); rip <- reforest_options(read_ds("ReforestationOptions"))$riparian_as
    potf <- file.path(TD(), "CanopyPotential.tif")
    writeRaster(project(classify(b30, cbind(lk$VALUE, as.integer(bps_potential(lk$VALUE, lk, rip) == "forest")), others = 0L), crop(t1, Ec), method = "near"), potf, overwrite = TRUE, datatype = "INT1U", gdal = "COMPRESS=DEFLATE") }
  # per-year worker: the share of each cell's 30 m pixels that pass the rule in that year
  canopy_year <- function(y, a) { library(terra); a$clear(); terraOptions(memfrac = a$memfrac, progress = 0); P <- rast(a$pf)
    t <- crop(rast(a$tf[[as.character(y)]]), ext(a$E)); p <- subst(classify(t, rbind(c(-Inf, a$th, 0), c(a$th, 100.5, 1), c(100.5, Inf, 0)), right = FALSE), NA, 0)
    if (!is.na(a$pot)) { g <- rast(a$pot); if (!compareGeom(p, g, stopOnError = FALSE)) stop("the canopy grid of ", y, " differs from the first year's: download the years again for one region"); p <- p * g }
    f <- file.path(a$td, sprintf("CanopyShare_%d.tif", y)); writeRaster(mask(project(p, P, method = "average"), P), f, overwrite = TRUE, datatype = "FLT4S", gdal = "COMPRESS=DEFLATE"); f }
  t0 <- Sys.time()
  cs <- par_lapply_mem(cy, function(y, a) tryCatch(canopy_year(y, a), error = function(e) stop(sprintf("tree canopy cover %d: %s", y, conditionMessage(e)), call. = FALSE)), "Tree canopy cover",
                       cap = max(1L, min(40L, detectCores() - 2L)), init = function(cl, nw) parallel::clusterExport(cl, "canopy_year", envir = environment(canopy_year)),
                       args = function(nw) list(a = list(clear = clear_syncrosim_proj, pf = ic$StratumFileName[1], E = as.vector(Ec), th = fo6$recovery_threshold, pot = potf, td = TD(), tf = as.list(tf), memfrac = 0.6 / nw)))
  sh <- setNames(lapply(cs, function(f) values(rast(unlist(f)), mat = FALSE)), cy); ry <- intersect(yrs, cy[cy - 1L >= min(cy)]); n_new <- 0L; n_maps <- 0L
  # the years a cell lost its forest: a high-severity fire or a clearcut on half or more of it. Neither of the two passing years may be one
  lossf <- rbind(dl[TransitionGroupId %in% c(HSG, ncc$TransitionGroupId) & !is.na(File), .(Timestep, File, cut = 0.5)], layers[Source == "NlcdClearcut" & !is.na(File), .(Timestep, File, cut = 1)])
  lost_in <- function(y) { o <- rep(FALSE, length(land0)); for (i in which(lossf$Timestep == y)) o <- o | (values(rast(lossf$File[i]), mat = FALSE) >= lossf$cut[i]) %in% TRUE; o }
  lostp <- lost_in(min(ry) - 1L); n_held <- 0L
  onC <- matrix(FALSE, length(land0), length(ry)); onN <- onC
  for (j in seq_along(ry)) { y <- ry[j]; lostc <- lost_in(y); raw <- land0 & canopy_return_on(sh[[as.character(y - 1L)]], sh[[as.character(y)]], fo6$share)
    on_c <- raw & !(lostp | lostc); n_held <- n_held + sum(raw & !on_c); lostp <- lostc
    i <- which(layers$TransitionGroupId == FRG & layers$Timestep == y); had <- if (!is.na(layers$File[i])) values(rast(layers$File[i]), mat = FALSE) %in% 1L else rep(FALSE, length(land0))
    onC[, j] <- on_c; onN[, j] <- had; add <- on_c & !had; n_new <- n_new + sum(add)
    if (any(add)) { v <- as.integer(on_c | had); v[!land0] <- NA_integer_; n_maps <- n_maps + 1L
      set(layers, i, "File", write_raster(setValues(rast(P), v), sprintf("Canopy-Post-disturbance-Forest-Return_%d.tif", y), "INT1U")) } }
  say("Forest return by tree canopy cover: canopy at or over %g%%%s on at least %g of a cell's pixels two years running, both after any high-severity fire or clearcut of the cell (%d years read in %.1f min); it adds %d cell-years to the Forest Return maps of %d years (%d cell-years held back for a loss in one of the two years)",
      fo6$recovery_threshold, if (fo6$gate == "bps") " where LANDFIRE BpS is forest" else "", fo6$share, length(cy), as.numeric(Sys.time() - t0, units = "mins"), n_new, n_maps, n_held)
  # what it changes where it matters: cells most of which burned at high severity, by how soon each record shows them back
  hb <- rep(NA_integer_, length(land0)); hsf <- dl[TransitionGroupId == HSG & !is.na(File) & Timestep %in% yrs][order(Timestep)]
  for (i in seq_len(nrow(hsf))) { k <- which(values(rast(hsf$File[i]), mat = FALSE) >= 0.5); hb[k[is.na(hb[k])]] <- hsf$Timestep[i] }
  if (any(!is.na(hb))) { k <- which(!is.na(hb)); lc6 <- return_lag(onC[k, , drop = FALSE], ry, hb[k]); ln6 <- return_lag(onN[k, , drop = FALSE], ry, hb[k]); lb6 <- pmin(lc6, ln6, na.rm = TRUE)
    md <- function(v) if (any(!is.na(v))) as.integer(stats::median(v, na.rm = TRUE)) else NA_integer_
    say("  cells burned at high severity over most of their area, %d-%d: %d; back by %d by NLCD or LANDFIRE %.0f%% (median %s years after the fire), by canopy %.0f%% (median %s), by either %.0f%% (median %s)",
        min(hb[k]), max(hb[k]), length(k), y1, 100 * mean(!is.na(ln6)), md(ln6), 100 * mean(!is.na(lc6)), md(lc6), 100 * mean(!is.na(lb6)), md(lb6)) }
  check(STAGE, "forest return by canopy: every map year is in the run", all(ry %in% yrs), sprintf("%d years", length(ry)))
} else if (fo6$definition == "canopy") say("Forest return: by NLCD%s (Forest Cover: Recovery is set to NLCD forest only)", if (FRG %in% pdg$TransitionGroupId) " and the LANDFIRE witness" else "")
progressBar()

tm_part("minimum harvest ages")
# ---- minimum harvest ages, settled (user decisions 2026-10-30) -------------------------------------------------------------------
# 1. the study area's own value: each forest type's 10th percentile of stand age at a cell's first cut (stage 5's age map, weighted by
#    the cut share of the cell), where the type has at least Minimum Harvest Age > Minimum mapped area of such cuts (LCMS in P26 cut
#    10-30 years younger at the 10th percentile than FIA's few plots show, dev/harvest/05-lcms-cut-age.R)
# 2. every package (FIA) row is lowered to it; 3. the page's rows replace or add; 4. selection is at most the clearcut minimum minus
#    the offset (the same ecodivision's clearcut, else the type's) and never below the floor, unless the page sets that selection row:
#    thinning comes before final harvest, while FIA and the maps put partial cuts' young tail at or above clearcut's
hg <- rbind(if (nrow(ccs)) data.table(TransitionGroupId = ccs$TransitionGroupId, kind = "clearcut"),
            if (nrow(lcg)) data.table(TransitionGroupId = lcg[grepl("partial", Classes), TransitionGroupId], kind = "selection"))
if (is.null(hg)) hg <- data.table(TransitionGroupId = character(), kind = character())
hg[, TransitionTypeId := vapply(TransitionGroupId, function(g) grp_types(g)[1], "")]
cn <- scl$Name[match(vS, as.integer(scl$Id))]; en <- stl$Name[match(vP, as.integer(stl$Id))]
hl <- layers[TransitionGroupId %in% hg$TransitionGroupId & !is.na(File)][, kind := hg$kind[match(TransitionGroupId, hg$TransitionGroupId)]]
setorder(hl, Timestep, -kind)   # within a year: selection, then clearcut
wq <- function(x, w, p) { o <- order(x); x <- x[o]; w <- w[o]; x[which(cumsum(w) / sum(w) >= p)[1]] }
smap <- data.table(StateClassId = character(), TransitionTypeId = character(), Map = numeric(), MapArea = numeric())
if (isTRUE(H_MAPS) && nrow(hl)) {
  # each harvest's first cut on a cell not yet clearcut (selection leaves the stand age; found 2026-10-30: taking only a cell's first
  # cut of any kind left Placer's clearcut almost unsampled, 1,860 of 2,051 cut cells being first cut by selection)
  # Only cuts after the age map's own year count (found 2026-10-30): the map already shows a stand cut before then as young (CMS 1990
  # moved back to 1985 puts a 1988 clearcut at about 0), so its cut would look like the cut of a very young stand. P26's fir/spruce
  # clearcut value was 10 yr with them, against 34 yr from the 30 m maps with cuts after 1990 only (dev/harvest/05-lcms-cut-age.R).
  asv <- opt$StandAgeSource[1]; AGE_YEAR <- if (!is.null(asv) && !is.na(asv) && (identical(suppressWarnings(as.integer(asv)), 2L) || startsWith(as.character(asv), "TreeMap"))) 2016L else 1990L
  seen <- list(clearcut = rep(FALSE, length(vS)), selection = rep(FALSE, length(vS))); pr <- rep(0, length(vS))
  fc <- rbindlist(lapply(seq_len(nrow(hl)), function(i) { v <- values(rast(hl$File[i]), mat = FALSE); y <- hl$Timestep[i]; k <- hl$kind[i]
    any_cut <- !is.na(v) & v > 0
    on <- any_cut & !seen[[k]] & pr < 0.5 & is_forest_class(cn) & !is.na(vA) & y > AGE_YEAR; seen[[k]] <<- seen[[k]] | any_cut
    if (k == "clearcut") pr[any_cut] <<- 1 - (1 - pr[any_cut]) * (1 - v[any_cut])
    data.table(StateClassId = cn[on], TransitionTypeId = hg$TransitionTypeId[match(hl$TransitionGroupId[i], hg$TransitionGroupId)], age = vA[on] + (y - y0 - 1), w = v[on]) }))
  if (nrow(fc)) smap <- fc[, .(Map = round(wq(age, w, 0.1)), MapArea = sum(w) * cell_km2), by = .(StateClassId, TransitionTypeId)] }
ha[smap[MapArea >= H_MAP_KM2], on = .(StateClassId, TransitionTypeId), `:=`(Map = i.Map, MapArea = i.MapArea)]
if (!"Map" %in% names(ha)) ha[, `:=`(Map = NA_real_, MapArea = NA_real_)]
ha[, AgeMin := pmin(FIA, Map, na.rm = TRUE)][, Basis := fifelse(!is.na(Map) & Map < FIA, "study area maps", "FIA")]
if (nrow(mh)) {
  ha <- rbind(ha[!paste(Ecodivision, StateClassId, TransitionTypeId) %in% mh[, paste(Ecodivision, StateClassId, TransitionTypeId)]], mh[, Basis := "Minimum Harvest Age page"], fill = TRUE)
  say("Minimum Harvest Age page: %d rows replace or add to the package's (%s)", nrow(mh),
      paste(mh[, sprintf("%s %s%s %g", sub("^Forest: ", "", StateClassId), sub("^.*: Forest ", "", TransitionTypeId), ifelse(is.na(Ecodivision), "", paste0(" in ", Ecodivision)), AgeMin)], collapse = "; ")) }
# selection under clearcut: an ecodivision with its own clearcut row gets its own selection row (from the type's) so the cap can follow it
cce <- ha[TransitionTypeId == CC & !is.na(Ecodivision) & Ecodivision %in% eco_here]
add <- cce[!paste(Ecodivision, StateClassId) %in% ha[TransitionTypeId == SEL & !is.na(Ecodivision), paste(Ecodivision, StateClassId)]]
if (nrow(add)) ha <- rbind(ha, ha[TransitionTypeId == SEL & is.na(Ecodivision)][add[, .(StateClassId, E = Ecodivision)], on = "StateClassId", nomatch = 0][, Ecodivision := E][, E := NULL])
ccap <- function(e, t) { k <- match(paste(e, t), ha[TransitionTypeId == CC, paste(Ecodivision, StateClassId)])
  k0 <- match(t, ha[TransitionTypeId == CC & is.na(Ecodivision), StateClassId]); ifelse(is.na(k), ha[TransitionTypeId == CC & is.na(Ecodivision)]$AgeMin[k0], ha[TransitionTypeId == CC]$AgeMin[k]) }
s <- ha$TransitionTypeId == SEL & !ha$Basis %in% "Minimum Harvest Age page"
if (any(s)) { cap <- ccap(ha$Ecodivision[s], ha$StateClassId[s]) - H_OFFSET; new <- pmax(H_FLOOR, pmin(ha$AgeMin[s], cap, na.rm = TRUE))
  ch <- !is.na(new) & new != ha$AgeMin[s]; ha[which(s)[ch], `:=`(AgeMin = new[ch], Basis = sprintf("clearcut minimum - %g yr", H_OFFSET))] }
# light selection (Forest Selection 20%, the Forest Management page's lighter selection; user 2026-11-13): selection's minimum ages,
# where the page gives none of its own (it had none, so it could cut a stand of any age)
LIGHT <- "Forest Harvest: Forest Selection 20%"
lt <- ha[TransitionTypeId == SEL & !paste(Ecodivision, StateClassId) %in% ha[TransitionTypeId == LIGHT, paste(Ecodivision, StateClassId)]]
if (nrow(lt)) ha <- rbind(ha, copy(lt)[, `:=`(TransitionTypeId = LIGHT, Basis = "as Forest Selection")], fill = TRUE)
hb <- ha[is.na(Ecodivision)]; he <- ha[!is.na(Ecodivision) & Ecodivision %in% eco_here]
tr[hb, on = .(StateClassIdSource = StateClassId, TransitionTypeId), AgeMin := i.AgeMin]
sp <- unique(he[, .(StateClassIdSource = StateClassId, TransitionTypeId)])
# Strata are used everywhere or nowhere: with any ecodivision harvest-age row, every pathway (probabilistic and deterministic) is written
# once per ecodivision here and none is blank-stratum. ST-Sim takes a cell's stratum rows IN PLACE OF the blank-stratum rows, so a mix
# hides pathways: P26 Build 50 had harvest rows by ecodivision for two types and its historical run lost half its fire and urbanization.
# An ecodivision's own rows for a class and type replace the blank rows for that class and type there.
if (nrow(sp) || any(!is.na(tr$Eco))) {
  tr <- rbindlist(lapply(eco_here, function(e) { own <- tr[Eco %in% e]; k <- paste(own$StateClassIdSource, own$TransitionTypeId)
    rbind(own, tr[is.na(Eco) & !paste(StateClassIdSource, TransitionTypeId) %in% k])[, StratumIdSource := e] }))
  tr[he, on = .(StratumIdSource = Ecodivision, StateClassIdSource = StateClassId, TransitionTypeId), AgeMin := i.AgeMin]
  loc <- rbindlist(lapply(eco_here, function(e) copy(loc)[, StratumIdSource := e])) }
tr[, Eco := NULL]; setcolorder(tr, "StratumIdSource")
tr <- tr[, names(tr)[vapply(tr, function(v) !all(is.na(v)), TRUE)], with = FALSE]
by_eco <- "StratumIdSource" %in% names(tr)
pset <- function(x, e) x[StratumIdSource == e, sort(unique(paste(StateClassIdSource, TransitionTypeId)))]   # (an ecodivision's own rows may number differently)
check(STAGE, "pathways use strata consistently (every row blank, or every ecodivision has every pathway)", !by_eco ||
      (!anyNA(tr$StratumIdSource) && setequal(unique(tr$StratumIdSource), eco_here) && all(vapply(eco_here, function(e) identical(pset(tr, e), pset(tr, eco_here[1])), TRUE)) &&
       "StratumIdSource" %in% names(loc) && !anyNA(loc$StratumIdSource) && setequal(unique(loc$StratumIdSource), eco_here)),
      if (by_eco) sprintf("%d pathway rows over %d ecodivisions", nrow(tr), length(eco_here)) else "no ecodivision rows")
dup <- tr[, .N, by = c(intersect(c("StratumIdSource", "StateClassIdSource", "StateClassIdDest", "TransitionTypeId"), names(tr)))][N > 1]
check(STAGE, "no pathway is written twice (same stratum, classes and type)", !nrow(dup), paste(head(dup[, paste(StateClassIdSource, TransitionTypeId, N, sep = " / ")], 5), collapse = "; "))
if (by_eco) say("Pathways by ecodivision (an ecodivision harvest age): %d rows, %d deterministic, in each of %s", nrow(tr) / length(eco_here), nrow(loc) / length(eco_here), paste(eco_here, collapse = ", "))
here <-ha[(is.na(Ecodivision) | Ecodivision %in% eco_here) & StateClassId %in% unique(cn) & TransitionTypeId %in% c(CC, SEL)][order(StateClassId, TransitionTypeId, Ecodivision)]
say("Minimum harvest ages (study area maps %s, cuts after %s, at least %g km2; selection at most clearcut - %g yr, at least %g yr):", if (isTRUE(H_MAPS)) "on" else "off", if (exists("AGE_YEAR")) AGE_YEAR else "-", H_MAP_KM2, H_OFFSET, H_FLOOR)
for (i in seq_len(nrow(here))) with(here[i], say("  %s %s%s: %g yr (FIA %s, study area %s; %s)", sub("^Forest: ", "", StateClassId), sub("^.*: Forest ", "", TransitionTypeId),
  if (is.na(Ecodivision)) "" else paste0(" in ", Ecodivision), AgeMin, if (is.na(FIA)) "-" else format(FIA), if (is.na(Map)) "-" else sprintf("%g over %.1f km2", Map, MapArea), Basis))
check(STAGE, "selection minimum ages are not above clearcut's", { cs <- here[TransitionTypeId == SEL & Basis != "Minimum Harvest Age page"]
  all(is.na(cs$AgeMin) | cs$AgeMin <= pmax(H_FLOOR, ccap(cs$Ecodivision, cs$StateClassId) - H_OFFSET) + 1e-9, na.rm = TRUE) })

tm_part("stand age of stands clearcut between the")
# ---- stand age of stands clearcut between the start year and the age map's year (src/stand-age.R; user 2026-11-18) ----------------
# The age map shows such a stand as what grew back (CMS 1990 moved back to 1985 puts a 1988 clearcut at about 0), as it does a stand
# that burned, which stage 5 handles from the fire perimeters. A forest cell counts as cut once its chance of a clearcut reaches one
# half (as below), in a year up to the age map's. Where stage 5 left it at the age map's value it takes, in order: the user's age for
# its forest type (the Stand Age page's manual ages), NASA CMS 1990 where the cut came after 1990 (a TreeMap Build), else the percentile of the
# ages of forest of its type in its ecodivision that neither burned nor was cut (stage 5's one pixel a cell). The harvest minimum age
# below then still applies, so a cut stand is at least its pathway's minimum age at its cut.
source(pkg_file("src", "stand-age.R")); age_cut <- NULL
ao6 <- tryCatch(age_options(tryCatch(read_ds("StandAgeOptions"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
asv6 <- opt$StandAgeSource[1]; tm6 <- !is.null(asv6) && !is.na(asv6) && (identical(suppressWarnings(as.integer(asv6)), 2L) || startsWith(as.character(asv6), "TreeMap")); amy6 <- if (tm6) 2016L else 1990L
cl6 <- if (nrow(hl)) hl[kind == "clearcut" & Timestep <= amy6][order(Timestep)] else hl
if (ao6$unknown == "default" && nrow(cl6)) {
  prc <- rep(0, length(vS)); cut_yr <- rep(NA_integer_, length(vS))
  for (i in seq_len(nrow(cl6))) { v <- values(rast(cl6$File[i]), mat = FALSE); on <- !is.na(v) & v > 0; prc[on] <- 1 - (1 - prc[on]) * (1 - v[on])
    k <- is.na(cut_yr) & prc >= 0.5; cut_yr[k] <- as.integer(cl6$Timestep[i]) }
  sam <- tryCatch(read_ds("OutputStandAgeMap"), error = function(e) data.table()); rf <- function(k) if (nrow(sam) && k %in% names(sam)) dependency_file(sam[[k]][1], ds("OutputStandAgeMap")) else NA_character_
  rule5 <- if (!is.na(rf("RuleFileName"))) values(rast(rf("RuleFileName")), mat = FALSE) else rep(5L, length(vS))   # (no map: a stage 5 result made before lucasCore 1.6.0)
  px5 <- if (!is.na(rf("PixelAgeFileName"))) values(rast(rf("PixelAgeFileName")), mat = FALSE) else vA
  fc6 <- land & is_forest_class(cn) & !is.na(vA) & vA >= 1; todo <- fc6 & !is.na(cut_yr) & rule5 %in% 5L
  if (any(todo)) {
    early <- rep(NA_real_, length(vS)); early_yr <- NA_integer_
    if (tm6 && any(todo & cut_yr > 1990)) { cmsf <- read_data_sources("StandAgeFile", optional = TRUE)$StandAgeFile
      if (!is.na(cmsf)) { cr <- rast(cmsf); early <- values(project(crop(cr, project(as.polygons(ext(P) + 3000, crs = crs(P)), crs(cr))), P, method = "near"), mat = FALSE) - (1990 - y0)
        early[!is.na(early) & early < 1] <- NA; early_yr <- 1990L } }
    utab6 <- tryCatch(age_type_table(tryCatch(read_ds("StandAgeUnknown"), error = function(e) data.table())), error = function(e) fail("%s", conditionMessage(e)))
    pct6 <- age_percentiles(en, cn, px5, fc6 & is.na(cut_yr) & rule5 %in% 5L, ao6$percentile)
    a6 <- age_assign(todo, en, cn, vA, cut_yr, NA, early, early_yr, utab6, pct6, "default")
    age_cut <- age_summary(cn[todo], a6$rule[todo], a6$age[todo], vA[todo]); was <- vA[todo]; vA[todo] <- a6$age[todo]
    say("Stand age of stands clearcut in %d-%d (before the age map's year): %d forest cells, mean age %.0f (the age map gave %.0f)", y0 + 1, amy6, sum(todo), mean(vA[todo]), mean(was))
    for (r in unique(a6$rule[todo])) say("  %s: %d cells, mean age %.0f", AGE_RULES[[r]], sum(a6$rule[todo] == r), mean(a6$age[todo][a6$rule[todo] == r]))
  } else say("Stand age: no forest cell was clearcut in %d-%d with its age still the age map's", y0 + 1, amy6)
}
tm_part("harvest minimum age")
# ---- harvest minimum age: a harvested cell is at least its pathway's minimum age at its first cut -------------------------------
# Clearcut and selection (LCMS standrep / partial). The start age is raised so the first cut before any clearcut meets the minimum
# (a clearcut resets the age; a later cut on the regrowing stand cannot be helped by the start age and counts as blocked if young).
# Each cell's minimum is its own ecodivision's where the table has one (as the pathways).
age_blocked <- NULL
if (nrow(hg)) {
  min_age <- function(g) { v <- rep(NA_real_, length(vS))
    for (tt in grp_types(g)) { b <- hb[TransitionTypeId == tt]; e <- he[TransitionTypeId == tt]
      x <- b$AgeMin[match(cn, b$StateClassId)]
      if (nrow(e)) { k <- match(paste(en, cn), paste(e$Ecodivision, e$StateClassId)); x[!is.na(k)] <- e$AgeMin[k[!is.na(k)]] }
      v <- pmax(v, x, na.rm = TRUE) }
    v }
  vMin <- setNames(lapply(hg$TransitionGroupId, min_age), hg$TransitionGroupId)
  # ST-Sim ages cells at the end of each timestep, so a cell has aged (y - y0 - 1) years when the year-y transitions run. Any cut counts
  # (LCMS gives fractions of 30 m pixels: on a 1 km grid few cells are half cut, and at >= 0.5 43% of Placer's clearcut was age-blocked).
  # The multiplier is the chance the cell is cut that year, so a cell counts as reset once its chance of an earlier clearcut, pr, reaches
  # one half (found 2026-10-30: counting any clearcut fraction as a reset put 66% of Placer's clearcut area on regrowing stands)
  req <- rep(NA_real_, length(vS)); cut <- rep(FALSE, length(vS)); pr <- rep(0, length(vS)); first <- setNames(rep(0L, 2), c("clearcut", "selection"))
  for (i in seq_len(nrow(hl))) { v <- values(rast(hl$File[i]), mat = FALSE); y <- hl$Timestep[i]; vm <- vMin[[hl$TransitionGroupId[i]]]
    on <- !is.na(v) & v > 0
    hit <- on & pr < 0.5 & !is.na(vm); r <- vm[hit] - (y - y0 - 1); req[hit] <- pmax(req[hit], r, na.rm = TRUE)
    first[hl$kind[i]] <- first[hl$kind[i]] + sum(on & !cut); cut <- cut | on
    if (hl$kind[i] == "clearcut") pr[on] <- 1 - (1 - pr[on]) * (1 - v[on]) }
  raise <- !is.na(req) & !is.na(vA) & vA < req
  vA2 <- vA; vA2[raise] <- req[raise]
  say("Harvest minimum age: %d cells cut (first cut: %d selection, %d clearcut); %d start ages raised, by %.0f years on average (median %.0f)",
      sum(cut), first[["selection"]], first[["clearcut"]], sum(raise), if (any(raise)) mean(req[raise] - vA[raise]) else 0, if (any(raise)) median(req[raise] - vA[raise]) else 0)
  for (t in unique(cn[raise])) say("  %s: %d cells raised by %.0f years on average", sub("^Forest: ", "", t), sum(raise & cn == t), mean((req - vA)[raise & cn == t]))
}

tm_part("30 m disturbances on cells that cannot t")
# ---- 30 m disturbances on cells that cannot take them: masked, then placed nearby (user decision 2026-11-05) ------------------------
# The initial state class map sets which cells a transition can leave. A fraction of a cell with no pathway for the group is taken off it and
# put on the nearest cells of the same secondary stratum unit that have a pathway, room in the year (one transition per cell per timestep) and
# the minimum age. Land cover and the state class map do not change. Harvest only (clearcut, then selection): fire keeps the MTBS perimeters and
# severities where they are (user decision 2026-11-05), burning open space and low intensity developed land through their own pathways and
# leaving the little that falls on other classes unburned. The fire's share of each cell still takes up the cell's room for harvest.
frac <- layers[Source %in% c("Landfire", "Lcms") & !is.na(File) & Timestep %in% yrs]
fire_room <- layers[Source == "Mtbs" & !is.na(File) & Timestep %in% yrs]
moved <- data.table(Timestep = integer(), TransitionGroupId = character(), Lost = numeric(), Placed = numeric(), Unplaced = numeric())
if (nrow(frac)) {
  vU <- if ("SecondaryStratumFileName" %in% names(ic) && !is.na(ic$SecondaryStratumFileName[1])) values(rast(ic$SecondaryStratumFileName[1]), mat = FALSE) else ifelse(land, 1, NA)
  vU[!land] <- NA; offs <- recover_offsets(res_m / 1000); can_g <- setNames(lapply(unique(frac$TransitionGroupId), elig_cells), unique(frac$TransitionGroupId))
  vAge0 <- if (exists("vA2")) vA2 else vA; prR <- rep(0, length(vS)); lastR <- rep(NA_real_, length(vS)); kms <- list(); amts <- list()
  frac[, kind := hg$kind[match(TransitionGroupId, hg$TransitionGroupId)]]; frac[, ord := fifelse(is.na(kind), 1L, fifelse(kind == "clearcut", 2L, 3L))]
  for (y in yrs) { fy <- frac[Timestep == y][order(ord)]; if (!nrow(fy)) next
    vals <- lapply(fy$File, function(p) values(rast(p), mat = FALSE))
    tot <- rep(0, length(vS)); for (i in seq_len(nrow(fy))) { w <- vals[[i]]; w[is.na(w) | !can_g[[fy$TransitionGroupId[i]]]] <- 0; tot <- tot + w }
    for (p in fire_room[Timestep == y, File]) { w <- values(rast(p), mat = FALSE); w[is.na(w)] <- 0; tot <- tot + w }
    room <- pmax(0, 1 - tot); room[!land] <- 0; room[lu_on[[as.character(y)]]] <- 0
    age <- vAge0 + (y - y0 - 1); rs <- !is.na(lastR) & prR >= 0.5; age[rs] <- (y - lastR - 1)[rs]
    for (i in seq_len(nrow(fy))) { g <- fy$TransitionGroupId[i]; ok <- can_g[[g]]
      if (!is.na(fy$kind[i])) { vm <- vMin[[g]]; ok <- ok & !is.na(vm) & !is.na(age) & age >= vm }
      r <- recover_area(vals[[i]], can_g[[g]], ok, vU, room, nrow(P), ncol(P), offs); room <- r$room; vals[[i]] <- r$v
      if (r$lost > 0) { writeRaster(setValues(rast(P), r$v), fy$File[i], overwrite = TRUE, datatype = "FLT4S", gdal = c("COMPRESS=DEFLATE", "TILED=YES"))
        moved <- rbind(moved, data.table(Timestep = y, TransitionGroupId = g, Lost = r$lost * cell_km2, Placed = r$placed * cell_km2, Unplaced = r$unplaced * cell_km2))
        kms[[length(kms) + 1]] <- r$km; amts[[length(amts) + 1]] <- r$amount }
      if (identical(fy$kind[i], "clearcut")) { w <- vals[[i]]; on <- !is.na(w) & w > 0; prR[on] <- 1 - (1 - prR[on]) * (1 - w[on]); lastR[on] <- y } } }
  if (nrow(moved)) { for (x in split(moved, by = "TransitionGroupId")) say("%s: %.1f km2 on cells with no pathway, %.1f km2 placed nearby, %.1f km2 not placed", x$TransitionGroupId[1], sum(x$Lost), sum(x$Placed), sum(x$Unplaced))
    d <- data.table(km = unlist(kms), a = unlist(amts))[order(km)][, cum := cumsum(a) / sum(a)]
    if (nrow(d)) say("Placed within: median %.2f km, 90%% %.2f km, farthest %.2f km", d[cum >= 0.5, km][1], d[cum >= 0.9, km][1], max(d$km)) }
  check(STAGE, "area taken off cells with no pathway is placed or reported", abs(sum(moved$Lost) - sum(moved$Placed) - sum(moved$Unplaced)) < 1e-6, sprintf("%.2f km2 lost, %.2f placed, %.2f not placed", sum(moved$Lost), sum(moved$Placed), sum(moved$Unplaced)))
  bad <- frac[, { w <- values(rast(File), mat = FALSE); .(left = sum(w[!can_g[[TransitionGroupId]]], na.rm = TRUE), top = max(w, na.rm = TRUE)) }, by = .(Timestep, TransitionGroupId, File)]
  check(STAGE, "no 30 m disturbance is left on a cell with no pathway", sum(bad$left) == 0, sprintf("%.3f cell units", sum(bad$left)))
  check(STAGE, "30 m disturbance multipliers are still between 0 and 1", max(bad$top) <= 1 + 1e-6, sprintf("max %.4f", max(bad$top)))
}
progressBar()

if (nrow(hg)) {
  # blocked, expected area: a cut on a cell not yet reset (chance 1 - pr) is blocked if the raised start age has not reached the minimum;
  # one on a reset cell (chance pr) if the years since its last clearcut have not
  last <- rep(NA_real_, length(vS)); pr <- rep(0, length(vS)); after <- 0
  # (a study area with no harvest at all, e.g. Hart Mountain 2026-11-14: no layers, so an empty table with the columns)
  age_blocked <- if (!nrow(hl)) data.table(Timestep = integer(), TransitionGroupId = character(), AgeBlockedArea = numeric()) else rbindlist(lapply(seq_len(nrow(hl)), function(i) { v <- values(rast(hl$File[i]), mat = FALSE); y <- hl$Timestep[i]; vm <- vMin[[hl$TransitionGroupId[i]]]
    on <- !is.na(v) & v > 0 & !is.na(vm)
    b0 <- (vA2 + (y - y0 - 1)) < vm; b1 <- !is.na(last) & (y - last - 1) < vm
    e0 <- v * (1 - pr) * b0; e1 <- v * pr * b1; after <<- after + sum(e1[on]) * cell_km2
    if (hl$kind[i] == "clearcut") { pr[on] <<- 1 - (1 - pr[on]) * (1 - v[on]); last[on] <<- y }
    data.table(Timestep = y, TransitionGroupId = hl$TransitionGroupId[i], AgeBlockedArea = sum((e0 + e1)[on]) * cell_km2) }))[, .(AgeBlockedArea = sum(AgeBlockedArea)), by = .(Timestep, TransitionGroupId)]
  say("Harvest minimum age: %.1f km2 of cuts expected below the minimum, %.1f km2 of them on stands regrowing after a clearcut", sum(age_blocked$AgeBlockedArea), after)
  check(STAGE, "stand age after the harvest age rule is set on every land cell", !any(land & is.na(vA2)), sprintf("%d land cells without an age", sum(land & is.na(vA2))))
  A <- setValues(A, vA2)
}
progressBar()

tm_part("drought and insect mortality")
# ---- drought and insect mortality (to-do 3; src/mortality.R) ---------------------------------------------------------------------
# The 30 m rule runs from 1990 whatever the start year (a pixel has the event once), over the same aggregation blocks as the other
# 30 m disturbances. Each cell's flagged share is then placed: by rank (cells from the top until the year's area is met, written as
# 1 / 0; the default) or as the share itself. A cell takes the event only where its start-year class has the pathway, it is at least
# the pathway's minimum age, it has not had the event, and no fire, harvest or land-use change is on it that year (ST-Sim allows one
# transition per cell per timestep, and a multiplier of 1 beside another group's fraction would no longer be certain).
# In fraction-as-probability placement the area on cells with no pathway is dropped and reported (there is no ranking to place it by).
mort_sum <- NULL
if (mort_on && MORT_GROUP %in% so$TransitionGroupId) {
  eco6 <- st_transform(read_sf(src$EcodivisionFile), MODEL_CRS)
  ml <- mortality_lines(read_default("transitions", "mortality-lines.csv"), data.table(ecodiv = eco6$ecodiv, StrtmId = eco6$StrtmId), mo6)
  ml_here <- ml[StrtmId %in% unique(vP[land])]
  layers <- rbind(layers, data.table(Timestep = yrs, TransitionGroupId = MORT_GROUP, Source = MORT_SOURCE, File = NA_character_))   # (a row a year: Off unless filled below)
  if (!nrow(ml_here)) say("Drought and insect mortality: none of the study area's ecodivisions (%s) has a canopy-loss line (the event is mapped in the western ecodivisions only): no events", paste(eco_here, collapse = ", ")) else {
    ms <- read_data_sources(c("TreeCanopyFolder", "ForestTypeGroupFolder"))
    ex <- function(f) if (length(f) && !is.na(f[1]) && file.exists(f[1])) f[1] else NULL
    f_tc <- function(y) ex(file.path(ms$TreeCanopyFolder, sprintf(TCC_FILE, y))); f_nl <- function(y) ex(nlcd_file(src$NlcdFolder, y))
    f_lc <- function(y) ex(Sys.glob(file.path(src$LcmsFolder, y, sprintf("*Change_%d.tif", y)))); f_mt <- function(y) ex(file.path(src$MtbsSeverityFolder, sprintf("mtbs_CONUS_%d.tif", y)))
    cand <- MORT$first:min(y1, max(TCC_YEARS)); ey <- mortality_years(cand, function(y) !is.null(f_tc(y)), function(y) !is.null(f_nl(y)), function(y) !is.null(f_lc(y))); oy <- intersect(ey, yrs)
    if (!length(oy)) fail("Drought and insect mortality: no year of %d-%d can be judged: the rule reads tree canopy cover and LCMS for the year and the five before, and Annual NLCD five years before. Tick USFS Tree Canopy Cover, LCMS and Annual NLCD on the Data Download page for %d on, or switch the event off on the Mortality page",
                         max(MORT$first, y0 + 1L), y1, MORT$first - MORT$span)
    if (length(setdiff(intersect(cand, yrs), oy))) say("Drought and insect mortality: %s cannot be judged (a year of tree canopy cover, LCMS or Annual NLCD is missing): no events in those years", paste(setdiff(intersect(cand, yrs), oy), collapse = ", "))
    if (y0 + 1L <= MORT$first - MORT$span) say("Drought and insect mortality: the record starts in %d (tree canopy cover starts in %d and the rule looks %d years back): no events in %d-%d",
                                  MORT$first, min(TCC_YEARS), MORT$span, y0 + 1L, MORT$first - MORT$span)
    if (y1 > max(cand)) say("Drought and insect mortality: tree canopy cover ends in %d: no events in %d-%d", max(TCC_YEARS), max(TCC_YEARS) + 1L, y1)
    all_y <- (min(ey) - MORT$span):(max(ey) + 1L); nm <- function(fn, yy) { l <- setNames(lapply(yy, fn), yy); l[!vapply(l, is.null, TRUE)] }
    if (length(nm(f_mt, all_y)) < length(all_y)) say("Drought and insect mortality: MTBS is missing for %s: LCMS alone rules fire out in those years", paste(setdiff(all_y, as.integer(names(nm(f_mt, all_y)))), collapse = ", "))
    n30 <- rast(nf[[1]]); b6 <- grid_blocks(n30, L, P); E6 <- as.vector(b6$ext); nr6 <- round((E6[4] - E6[3]) / 30); nc6 <- round((E6[2] - E6[1]) / 30)
    tiles <- list.files(ms$ForestTypeGroupFolder, "_ForestType[.]tif$", full.names = TRUE); tiles <- Filter(function(f) !is.null(intersect(ext(rast(f)), b6$ext)), tiles)
    if (!length(tiles)) fail("Drought and insect mortality: no USFS forest type group tile covers the study area (%s): tick USFS forest type groups on the Data Download page, or switch the event off on the Mortality page", ms$ForestTypeGroupFolder)
    bt <- rast(b6$ext, resolution = 30 * b6$fact, crs = MODEL_CRS); ebv <- as.integer(values(rasterize(vect(eco6), bt, "StrtmId"), mat = FALSE))
    step6 <- max(b6$fact, (floor(4e6 / nc6) %/% b6$fact) * b6$fact)
    # bands no taller than gives every worker one (2026-12-09: a Puget Lowlands Build had 15 bands for 40 workers); a pixel is judged
    # on its own, so the bands' height changes nothing in the counts
    step6 <- max(b6$fact, min(step6, ceiling(nr6 / max(1L, min(40L, detectCores() - 2L)) / b6$fact) * b6$fact)); rows6 <- seq(0, nr6 - 1, by = step6)
    a6m <- list(clear = clear_syncrosim_proj, E = E6, fact = b6$fact, nr = nr6, nc = nc6, step = step6, rows = rows6, ft = tiles, eco = ebv, lines = as.data.frame(ml), pj = MORT$pj, all = all_y,
                lc = nm(f_lc, all_y), mt = nm(f_mt, all_y), tc = nm(f_tc, all_y), nl = nm(f_nl, ey - MORT$span), years = ey, out = oy, span = MORT$span, floor = MORT$floor,
                named = MORT$named, stress = MORT$stress, burn = MORT$burn)
    t0 <- Sys.time()
    r6 <- par_lapply_mem(seq_along(rows6), function(i, a) tryCatch(mortality_band(i, a), error = function(e) stop(sprintf("mortality rows from %d: %s", a$rows[i], conditionMessage(e)), call. = FALSE)),
                         "Drought and insect mortality", cap = max(1L, min(40L, detectCores() - 2L)), init = function(cl, nw) parallel::clusterExport(cl, "mortality_band", envir = environment(mortality_band)),
                         args = function(nw) list(a = a6m))
    px <- Reduce(`+`, lapply(r6, `[[`, "total")); br <- rast(bt, nlyrs = length(oy)); values(br) <- do.call(rbind, lapply(r6, `[[`, "counts")) / b6$fact^2
    SH <- values(mask(project(br, P, method = "near"), P)); if (is.null(dim(SH))) SH <- matrix(SH, ncol = length(oy))
    # The first year of the record (1990) also holds the pixels that crossed the line in the look-back years before it, about five
    # years of die-off in one. Its cells are dealt by rank over those years (1986-1990, where they are in the run), so each takes
    # about a fifth: the area and the carbon are kept and 1990 has no pulse; the year a cell gets within them is assigned, not
    # observed (user 2026-11-24).
    oy2 <- oy; lead <- intersect((MORT$first - MORT$span + 1L):MORT$first, yrs)
    if (MORT$first %in% oy && length(lead) > 1L) { j0 <- match(MORT$first, oy); s0 <- SH[, j0]; s0[is.na(s0)] <- 0; k0 <- which(s0 > 0); k0 <- k0[order(-s0[k0], k0)]
      add <- matrix(0, nrow(SH), length(lead)); add[cbind(k0, (seq_along(k0) - 1L) %% length(lead) + 1L)] <- s0[k0]
      SH <- cbind(add, SH[, -j0, drop = FALSE]); px <- c(rep(px[j0] / length(lead), length(lead)), px[-j0]); oy2 <- c(lead, oy[-j0])
      say("Drought and insect mortality: %d is the first year the rule can judge and also holds the die-off of the %d years before it (%.1f km2 on the model grid); its cells are dealt by rank over %d-%d, about a %s each (the year within them is assigned, not observed)",
          MORT$first, MORT$span - 1L, sum(s0) * cell_km2, min(lead), max(lead), c("half", "third", "quarter", "fifth")[length(lead) - 1L]) }
    say("Drought and insect mortality: the 30 m rule over %d-%d (%d x %d pixels, %d forest type tile%s, lines %s) in %.1f min: %.1f km2 of 30 m pixels flagged in %d-%d",
        min(ey), max(ey), nr6, nc6, length(tiles), if (length(tiles) == 1) "" else "s",
        paste(sprintf("%s %s%s", ml_here$ecodiv, ifelse(is.na(ml_here$line), "-", format(ml_here$line)), ifelse(is.na(ml_here$pj_line), "", sprintf(" (pinyon/juniper %s)", format(ml_here$pj_line)))), collapse = ", "),
        as.numeric(Sys.time() - t0, units = "mins"), sum(px) * 9e-4, min(oy), max(oy))
    # each cell's class, minimum age and resets (a high-severity fire or a clearcut on half or more of the cell puts it in a young or disturbed stand)
    canS <- land & elig_cells(MORT_GROUP); mage <- num(pw[TransitionTypeId == MORT_TYPE, AgeMin][match(cn, pw[TransitionTypeId == MORT_TYPE, StateClassIdSource])])
    if (!is.na(mo6$min_age)) mage[!is.na(mage)] <- mo6$min_age
    mage[is.na(mage)] <- 0
    age0 <- if (exists("vA2")) vA2 else vA; rs_f <- layers[TransitionGroupId %in% c(HSG, ccs$TransitionGroupId) & !is.na(File) & Timestep %in% yrs]
    other <- layers[Source %in% c("Mtbs", "Landfire", "Lcms", "NlcdClearcut") & !is.na(File) & Timestep %in% yrs]
    taken <- rep(FALSE, length(vS)); lastR <- rep(NA_real_, length(vS)); carry <- 0; ms6 <- list(); bad_sel <- 0L
    for (y in yrs) { j <- match(y, oy2)
      if (!is.na(j)) { room <- rep(1, length(vS)); for (p in other[Timestep == y, File]) { w <- values(rast(p), mat = FALSE); w[is.na(w)] <- 0; room <- room - w }
        room <- pmax(0, room); room[!land] <- 0; room[lu_on[[as.character(y)]]] <- 0
        age <- age0 + (y - y0 - 1); k <- !is.na(lastR); age[k] <- (y - lastR - 1)[k]; can <- canS & !taken; old <- !is.na(age) & age >= mage; sh <- SH[, j]; sh[is.na(sh)] <- 0
        if (mo6$placement == "ranked") { s <- mortality_select(sh, can, old, room, carry, canS); carry <- s$carry; taken[s$sel] <- TRUE; v <- integer(length(vS)); v[s$sel] <- 1L
          bad_sel <- bad_sel + sum(!(can & old & room >= 1 - 1e-9)[s$sel]); v[!land] <- NA_integer_; nsel <- length(s$sel)
          fo <- if (nsel) write_raster(setValues(rast(P), v), sprintf("Mortality-Drought-and-Insects_%d.tif", y), "INT1U") else NA_character_
        } else { s <- mortality_select(sh, can, old, room, 0, canS); v <- pmin(sh, room); v[!(can & old)] <- 0; nsel <- sum(v); v[!land] <- NA_real_; s$carry <- 0; s$sel <- integer()
          fo <- if (nsel > 0) write_raster(setValues(rast(P), v), sprintf("Mortality-Drought-and-Insects_%d.tif", y), "FLT4S") else NA_character_ }
        layers[TransitionGroupId == MORT_GROUP & Timestep == y, File := fo]
        ms6[[length(ms6) + 1]] <- data.table(Timestep = y, TransitionGroupId = MORT_GROUP, Pixels = px[j] * 9e-4, Flagged = s$flagged * cell_km2, NoPathway = s$moved * cell_km2, Again = s$again * cell_km2, Young = s$young * cell_km2,
                                             Held = s$held * cell_km2, Placed = nsel * cell_km2, Carry = s$carry * cell_km2) }
      for (p in rs_f[Timestep == y, File]) { w <- values(rast(p), mat = FALSE); lastR[!is.na(w) & w >= 0.5] <- y }
      if (!is.na(j) && length(s$sel)) lastR[s$sel] <- y }
    mort_sum <- rbindlist(ms6); tm <- mort_sum[, lapply(.SD, sum), .SDcols = c("Pixels", "Flagged", "NoPathway", "Again", "Young", "Held", "Placed")]
    say("Drought and insect mortality (%s): %.1f km2 flagged on the model grid; %.1f km2 of it on cells whose class has no pathway (30 m softwood pixels in a cell of another class: that area is placed on the next-ranked cells), %.1f km2 on cells that already had the event (not counted again), %.1f km2 on stands under the minimum age, %.1f km2 held back for fire, harvest or land-use change in the cell that year; %.1f km2 placed in %d of %d years%s",
        if (mo6$placement == "ranked") "ranked selection: whole cells, the same in every iteration" else "fraction as probability", tm$Flagged, tm$NoPathway, tm$Again, tm$Young, tm$Held, tm$Placed, mort_sum[Placed > 0, .N], nrow(mort_sum),
        if (mo6$placement == "ranked") sprintf("; %.2f km2 left over at the end (less than a cell, or no cell free to take it)", carry * cell_km2) else "")
    top <- mort_sum[Placed > 0][order(-Placed)]; top <- top[seq_len(min(5L, nrow(top)))]
    if (nrow(top)) say("  highest years: %s", paste(sprintf("%d (%.1f km2)", top$Timestep, top$Placed), collapse = ", "))
    check(STAGE, "mortality: flagged shares are between 0 and 1", all(is.na(SH) | (SH >= 0 & SH <= 1 + 1e-6)), sprintf("max %.4f", max(SH, na.rm = TRUE)))
    check(STAGE, "mortality: the area placed and left over equals the area that could be placed", mo6$placement != "ranked" || abs(tm$Placed + carry * cell_km2 - (tm$Flagged - tm$Again - tm$Young - tm$Held)) < 1e-6 * max(1, tm$Flagged) + 1e-6,
          sprintf("%.2f km2 placed + %.2f left over against %.2f", tm$Placed, carry * cell_km2, tm$Flagged - tm$Again - tm$Young - tm$Held))
    check(STAGE, "mortality: every chosen cell has the pathway, the minimum age and no other transition that year, and none is chosen twice", bad_sel == 0L, sprintf("%d cells", bad_sel))
  }
}

tm_part("change among water")
# ---- change among water, wetland and barren (to-do 2; src/water-change.R) ---------------------------------------------------------
# Source WaterChange. The rule runs at 30 m over the same aggregation blocks as the other 30 m sources: USGS DSWE open water says
# whether a pixel is water each year, the annual NLCD what the land side is (and, away from wetland, the NLCD alone decides whether a pixel is water). Each cell gets the share of its pixels with each change
# that year, and whole cells are then chosen by rank until the year's area is met (below); the chosen cell's own class picks the
# pathway. New wetland is emergent, estuarine or palustrine by stage 5's nearest wetland type. With no DSWE files the source is left
# out and the types keep a zero target.
wcg <- so[Source == "WaterChange"]; wc_sum <- NULL
if (nrow(wcg)) {
  source(pkg_file("src", "water-change.R")); source(pkg_file("src", "wetland-change-carbon.R"))
  dsw <- tryCatch(read_data_sources("DsweFolder", optional = TRUE)$DsweFolder, error = function(e) NA_character_)
  nly <- (y0 - WATER_LEAD):(y1 + 4L); nly <- nly[file.exists(nlcd_file(src$NlcdFolder, nly))]; wall <- water_rule_years(y0, y1, nly)
  f_dw <- function(y) { f <- file.path(dsw, sprintf(WATER_DSWE_FILE, y)); if (file.exists(f)) f else NULL }
  dwf <- if (is.null(dsw) || is.na(dsw)) list() else { l <- setNames(lapply(wall, f_dw), wall); l[!vapply(l, is.null, TRUE)] }
  wout <- intersect(yrs, wall)
  if (length(dwf) < 2L || !length(wout)) say("Water, wetland and barren change: off (%s). Tick USGS DSWE annual open water on the Data Download page to map it", if (is.null(dsw) || is.na(dsw)) "no DSWE annual open water in Data Sources" else sprintf("%d yearly DSWE files for %d-%d in %s", length(dwf), min(wall), max(wall), dsw)) else {
    nody <- setdiff(wall, as.integer(names(dwf))); if (length(nody)) say("Water, wetland and barren change: no DSWE file for %s: those years change nothing", paste(nody, collapse = ", "))
    conf <- max(wall) - 4L
    if (y1 > conf) say("Water, wetland and barren change: the record read ends in %d, so changes next to wetland (which must hold 5 years) are mapped to %d; water against other land is mapped to %d", max(wall), conf, max(wout))
    b7 <- grid_blocks(rast(nf[[1]]), L, P); E7 <- as.vector(b7$ext); nr7 <- round((E7[4] - E7[3]) / 30); nc7 <- round((E7[2] - E7[1]) / 30)
    step7 <- max(b7$fact, (floor(2e6 / nc7) %/% b7$fact) * b7$fact); rows7 <- seq(0, nr7 - 1, by = step7)
    a7 <- list(clear = clear_syncrosim_proj, E = E7, fact = b7$fact, nr = nr7, nc = nc7, step = step7, rows = rows7, all = wall, out = wout, dswe = dwf,
               nlcd = setNames(as.list(nlcd_file(src$NlcdFolder, wall)), wall), hi = 70, lo = 30, line = 50, hold = 5L)
    t0 <- Sys.time()
    r7 <- par_lapply_mem(seq_along(rows7), function(i, a) tryCatch(water_band(i, a), error = function(e) stop(sprintf("water change rows from %d: %s", a$rows[i], conditionMessage(e)), call. = FALSE)),
                         "Water, wetland and barren change", cap = max(1L, min(40L, detectCores() - 2L)),
                         init = function(cl, nw) parallel::clusterExport(cl, c("water_band", "water_change", "WATER_CHANGE"), envir = environment(water_band)), args = function(nw) list(a = a7))
    cnt <- do.call(rbind, lapply(r7, function(x) matrix(x, nrow = dim(x)[1])))   # block cells x (year, code): column (code - 1) * years + year
    J <- length(wout); px <- matrix(colSums(cnt), J, length(WATER_CHANGE), dimnames = list(wout, names(WATER_CHANGE))) * 9e-4
    say("Water, wetland and barren change: the 30 m rule over %d-%d (%d x %d pixels, %d DSWE years) in %.1f min. 30 m area in %d-%d, km2: %s", min(wall), max(wall), nr7, nc7, length(dwf),
        as.numeric(Sys.time() - t0, units = "mins"), min(wout), max(wout), paste(sprintf("%s %.1f", tolower(colnames(px)), colSums(px)), collapse = ", "))
    lcl7 <- read_ds("OutputLandCoverLayers"); wtf <- if (nrow(lcl7) && "WetlandFileName" %in% names(lcl7)) lcl7$WetlandFileName[1] else NA_character_
    est <- if (!is.na(wtf) && file.exists(wtf)) values(rast(wtf), mat = FALSE) %in% c(91L, 96L) else { say("Water, wetland and barren change: no wetland type map from stage 5, so every new wetland cell is palustrine"); rep(FALSE, length(vS)) }
    bt7 <- rast(b7$ext, resolution = 30 * b7$fact, crs = MODEL_CRS); wc_top <- 0; wc_area <- list(); FRs <- list()
    for (cs in unique(wcg$Classes)) { cd <- codes(cs); bc <- Reduce(`+`, lapply(cd, function(k) cnt[, (k - 1L) * J + seq_len(J), drop = FALSE]))
      br <- rast(bt7, nlyrs = J); values(br) <- bc / b7$fact^2
      FR <- values(mask(project(br, P, method = "near"), P)); if (is.null(dim(FR))) FR <- matrix(FR, ncol = J)
      wc_top <- max(wc_top, max(FR, na.rm = TRUE)); wc_area[[cs]] <- c(pixels = sum(px[, cd]), grid = sum(FR, na.rm = TRUE) * cell_km2); FRs[[cs]] <- FR }
    # Ranked placement (user 2026-11-25: "use the ranked approach"), as drought and insect mortality: each year and transition, whole
    # cells are taken from the largest share down until the year's 30 m area is met, and written as 1 / 0, so the area matches the 30 m
    # rule and the historical run is the same in every iteration. A cell takes a change only where its class has the pathway and no
    # fire, harvest, mortality, land-use change or other water change is on it that year; the area flagged on cells whose class has no
    # pathway (a water pixel that becomes marsh inside a marsh cell) lands on the next-ranked cells that have one; but area flagged on a
    # cell of a class outside these transitions (cropland, grassland: no pathway of any of them starts or ends there) is dropped, as
    # change in and out of agriculture is handled by the land-use sources (user 2026-11-25). What is left over
    # (less than a cell, or no cell free) carries to the next year. The class each cell holds is followed through the years, so a
    # reservoir bed that went to Barren can go back to Water.
    # An upland forest, shrub or grass cell (up7) can become water too (user 2026-11-26, a new reservoir), but only in a year at least
    # WATER_UPLAND_SHARE of its pixels turned to water: a strip of shoreline in a mostly-forest cell is still dropped, or the ranking
    # would turn whole forest cells to water for a lake's yearly rise and fall. Such a cell is Barren if the water later leaves.
    # New marsh in the record comes from Water and Barren only: the pathways from dry land, farmland and wetland to the emergent classes
    # are marsh migration under sea-level rise (2.5), which stage 11 places in projections
    gi <- lapply(seq_len(nrow(wcg)), function(i) { g <- wcg$TransitionGroupId[i]; p <- unique(pw[TransitionTypeId %in% grp_types(g), .(StateClassIdSource, StateClassIdDest)])
      if (any(grepl("Emergent$", p$StateClassIdDest))) p <- p[grepl("^(Water|Barren): ", StateClassIdSource)]; dest <- unique(p$StateClassIdDest)
      list(g = g, cs = wcg$Classes[i], from = sid(p$StateClassIdSource), to = sid(p$StateClassIdDest),
           gate = if (identical(dest, "Wetland: Estuarine Emergent")) est else if (identical(dest, "Wetland: Palustrine Emergent")) !est else rep(TRUE, length(vS))) })
    other7 <- layers[(Source %in% c("Mtbs", "Landfire", "Lcms", "NlcdClearcut") | TransitionGroupId == MORT_GROUP) & !is.na(File) & Timestep %in% wout]
    cur7 <- vS; carry7 <- setNames(numeric(nrow(wcg)), wcg$TransitionGroupId); ws7 <- list(); mv7 <- list(); bad7 <- 0L; all7 <- rep(TRUE, length(vS)); up7 <- scl$Id[grepl(WCC_UPLAND, scl$Name) & !grepl("Wetland", scl$Name)]; fam7 <- setdiff(unique(unlist(lapply(gi, function(k) c(k$from, k$to)))), up7)
    for (j in seq_len(J)) { y <- wout[j]; room <- rep(1, length(vS)); for (p in other7[Timestep == y, File]) { w <- values(rast(p), mat = FALSE); w[is.na(w)] <- 0; room <- room - w }
      room <- pmax(0, room); room[!land] <- 0; room[lu_on[[as.character(y)]]] <- 0; nxt <- cur7
      for (k in gi) { sh <- FRs[[k$cs]][, j]; sh[is.na(sh) | !k$gate] <- 0; out <- !(cur7 %in% fam7) & !(cur7 %in% k$from & sh >= WATER_UPLAND_SHARE); drop <- sum(sh[out]); sh[out] <- 0; can <- land & cur7 %in% k$from
        s <- mortality_select(sh, can, all7, room, carry7[[k$g]], can); carry7[[k$g]] <- s$carry; f <- NA_character_
        o <- which(sh > 0 & !can); if (length(o)) mv7[[length(mv7) + 1]] <- data.table(TransitionGroupId = k$g, Class = cur7[o], Area = sh[o] * cell_km2)
        if (length(s$sel)) { bad7 <- bad7 + sum(!(can & room >= 1 - 1e-9)[s$sel]); v <- integer(length(vS)); v[s$sel] <- 1L; v[!land] <- NA_integer_
          f <- write_raster(setValues(rast(P), v), sprintf("WaterChange-%s_%d.tif", gsub("[^A-Za-z0-9]+", "-", sub(TYPE_SUFFIX, "", k$g, fixed = TRUE)), y), "INT1U")
          nxt[s$sel] <- k$to[match(cur7[s$sel], k$from)]; room[s$sel] <- 0 }
        layers <- rbind(layers, data.table(Timestep = y, TransitionGroupId = k$g, Source = "WaterChange", File = f))
        ws7[[length(ws7) + 1]] <- data.table(Timestep = y, TransitionGroupId = k$g, Flagged = (s$flagged + drop) * cell_km2, Dropped = drop * cell_km2, NoPathway = s$moved * cell_km2, Held = s$held * cell_km2, Placed = length(s$sel) * cell_km2) }
      cur7 <- nxt }
    wc_sum <- rbindlist(ws7); tw <- wc_sum[, lapply(.SD, sum), by = TransitionGroupId, .SDcols = c("Flagged", "Dropped", "NoPathway", "Held", "Placed")]
    say("Water, wetland and barren change on the model grid (%.1f km2 of 30 m pixels in the blocks read, %.1f km2 inside the study area), placed by rank as whole cells:", sum(vapply(wc_area, `[[`, 0, "pixels")), sum(vapply(wc_area, `[[`, 0, "grid")))
    for (i in seq_len(nrow(tw))) with(tw[i], say("  %s: %.1f km2 flagged, %.1f km2 of it dropped (on cells of classes outside these transitions, such as cropland), %.1f km2 on cells whose class has no pathway (placed on the next-ranked cells), %.1f km2 held back for another transition in the cell that year; %.1f km2 placed, %.2f km2 left over at the end",
                                                  sub(TYPE_SUFFIX, "", TransitionGroupId, fixed = TRUE), Flagged, Dropped, NoPathway, Held, Placed, carry7[[TransitionGroupId]] * cell_km2))
    if (length(mv7)) { mv <- rbindlist(mv7)[, .(Area = sum(Area)), by = .(TransitionGroupId, Class)][order(TransitionGroupId, -Area)]
      for (g in unique(mv$TransitionGroupId)) say("  %s, the classes of the cells with no pathway: %s", sub(TYPE_SUFFIX, "", g, fixed = TRUE),
                                                  paste(mv[TransitionGroupId == g][seq_len(min(5L, .N)), sprintf("%s %.1f km2", scl$Name[match(Class, scl$Id)], Area)], collapse = ", ")) }
    say("  Pixels with a change to other land beside wetland (%.1f km2) have no transition", sum(px[, "Water to Other Land"]))
    check(STAGE, "water change: each cell's shares are between 0 and 1", wc_top <= 1 + 1e-6, sprintf("max %.4f", wc_top))
    check(STAGE, "water change: the area on the model grid is no more than the 30 m area read", all(vapply(wc_area, function(z) z[["grid"]] <= z[["pixels"]] * (1 + 1e-6) + 1e-6, TRUE)),
          paste(sprintf("%s: %.2f against %.2f km2", names(wc_area), vapply(wc_area, `[[`, 0, "grid"), vapply(wc_area, `[[`, 0, "pixels")), collapse = "; "))
    check(STAGE, "water change: the area placed and left over equals the area flagged less the area dropped and held back", all(abs(tw$Placed + carry7[tw$TransitionGroupId] * cell_km2 - (tw$Flagged - tw$Dropped - tw$Held)) < 1e-6 * pmax(1, tw$Flagged) + 1e-6),
          paste(sprintf("%s: %.2f placed + %.2f left over against %.2f", sub(TYPE_SUFFIX, "", tw$TransitionGroupId, fixed = TRUE), tw$Placed, carry7[tw$TransitionGroupId] * cell_km2, tw$Flagged - tw$Dropped - tw$Held), collapse = "; "))
    check(STAGE, "water change: every chosen cell has the pathway and no other transition that year", bad7 == 0L, sprintf("%d cells", bad7))
  }
}

tm_part("ag contraction destinations")
# ---- ag contraction destinations: the nearest natural state class of the start year --------------------------------------
gates <- NULL; nv <- so[Source == "NaturalVeg"]
if (nrow(nv)) {
  Nat <- fill_modal(mask(ifel(S >= 40 & S < 1000 & !(S %in% c(81, 82)), S, NA), m), m, 71)
  check(STAGE, "every land cell has a natural class for ag contraction", !any(land & is.na(values(Nat, mat = FALSE))))
  gt <- unique(pw[TransitionTypeId %in% unlist(lapply(nv$TransitionGroupId, grp_types)), .(TransitionTypeId, StateClassIdDest)])
  multi <- gt[, .N, by = TransitionTypeId][N > 1]
  check(STAGE, "each ag contraction type leads to a single state class", !nrow(multi), paste(multi$TransitionTypeId, collapse = "; "))
  gfile <- list()
  for (d in unique(gt$StateClassIdDest)) { id <- sid(d); r <- mask(Nat == id, P)
    gfile[[d]] <- if (global(r, "sum", na.rm = TRUE)[[1]] > 0) write_raster(r, sprintf("NaturalVeg-%d.tif", id), "INT1U") else off_file }
  gates <- gt[, .(Timestep = y0, TransitionGroupId = paste0(TransitionTypeId, TYPE_SUFFIX), MultiplierFileName = unlist(gfile[StateClassIdDest]))]
  say("Ag contraction: %d types gated to %d natural classes (%d present in the study area)", nrow(gt), length(gfile), sum(unlist(gfile) != off_file))
}

tm_part("reforestation destinations")
# ---- reforestation destinations (to-do 57 step 7): each "Reforestation: <type>" only where stage 5's ReforestType map holds that type -
# (the group's yearly maps are the NlcdPersist ones above: on where NLCD shows forest two years running; only cells in a natural
# non-forest class have a pathway, so these are the cells stage 5 started as their start-year class and those a fire converted)
if ("Reforestation" %in% so$TransitionGroupId) {
  lcl <- read_ds("OutputLandCoverLayers"); rtf <- if (nrow(lcl) && "ReforestTypeFileName" %in% names(lcl)) lcl$ReforestTypeFileName[1] else NA_character_
  if (is.na(rtf) || !file.exists(rtf)) fail("Reforestation needs stage 5's ReforestType map (Land Cover Layers): rerun stage 5 with this version")
  RTm <- rast(rtf); rgt <- unique(pw[TransitionTypeId %in% grp_types("Reforestation"), .(TransitionTypeId, StateClassIdDest)])
  multi <- rgt[, .N, by = TransitionTypeId][N > 1]
  check(STAGE, "each Reforestation type leads to a single forest class", !nrow(multi), paste(multi$TransitionTypeId, collapse = "; "))
  rfile <- list()
  for (d in unique(rgt$StateClassIdDest)) { r <- mask(RTm == sid(d), P)
    rfile[[d]] <- if (global(r, "sum", na.rm = TRUE)[[1]] > 0) write_raster(r, sprintf("ReforestType-%d.tif", sid(d)), "INT1U") else off_file }
  gates <- rbind(gates, rgt[, .(Timestep = y0, TransitionGroupId = paste0(TransitionTypeId, TYPE_SUFFIX), MultiplierFileName = unlist(rfile[StateClassIdDest]))])
  say("Reforestation: %d types gated to their destination forest class (%d present in the study area)", nrow(rgt), sum(unlist(rfile) != off_file))
}
progressBar()

tm_part("spatial multipliers")
# ---- spatial multipliers, zero targets, checks ---------------------------------------------------------------------------
# every group with a time-varying source has a row in every year (Off when nothing happened), Off in the start year, and Off after
# the end year so that a projection does not inherit the last historical year
dyn <- unique(layers$TransitionGroupId)
grid_rows <- CJ(TransitionGroupId = dyn, Timestep = c(y0, yrs, y1 + 1))
sm <- merge(grid_rows, layers[, .(TransitionGroupId, Timestep, File)], by = c("TransitionGroupId", "Timestep"), all.x = TRUE)
sm[is.na(File), File := off_file]
sm <- rbind(sm[, .(Timestep, TransitionGroupId, MultiplierFileName = File)], gates)
full <- sm[TransitionGroupId %in% dyn & Timestep %in% c(y0, yrs, y1 + 1) & !is.na(MultiplierFileName), .(N = uniqueN(Timestep)), by = TransitionGroupId][N == length(yrs) + 2]
check(STAGE, "every time-varying group has a multiplier in every year", setequal(full$TransitionGroupId, dyn), paste(setdiff(dyn, full$TransitionGroupId), collapse = "; "))

covered <- unique(unlist(lapply(dyn, grp_types)))
zero <- setdiff(unique(pw$TransitionTypeId), covered)
tt0 <- data.table(Timestep = y0, TransitionGroupId = paste0(zero, TYPE_SUFFIX), Amount = 0)
check(STAGE, "every pathway type has a time-varying multiplier or a zero target", length(covered) + length(zero) >= uniqueN(pw$TransitionTypeId),
      sprintf("%d with multipliers, %d with zero targets (%s)", length(intersect(covered, pw$TransitionTypeId)), length(zero), paste(zero, collapse = "; ")))

# expected area per group and year; the area on start-year classes no type of the group can leave (land use moves on, so later-year
# figures are indicative)
# several land-use groups share one NLCD map (a cell becoming 22 is Urbanization: Low from natural or agricultural land, Intensification:
# Open to Low from 21), and the pathways split its cells by their class the year before; a group's area counts only the cells whose
# prior-year modal NLCD class fits its source classes, as stage 9 does (found 2026-10-24: each sharing group was given the whole map, so
# the summary's urbanization and intensification overstated the change by up to 3x)
LU <- c(21:24, 81L, 82L)
src_ids <- function(g) sid(unique(pw[TransitionTypeId %in% grp_types(g), StateClassIdSource]))
# a year's maps a worker (2026-12-08: every map was read back one after another, with the year before's NLCD read from its file for
# each land-use map: 143 of the stage's 608 seconds in a Puget Lowlands Build)
summ_year <- function(K, a) { library(terra); library(data.table); a$clear(); n <- NULL
  rbindlist(lapply(seq_len(nrow(K)), function(i) { g <- K$TransitionGroupId[i]; s <- a$src[[g]]; v <- values(rast(K$File[[i]]), mat = FALSE); v[is.na(v)] <- 0
    if (K$Source[i] %in% c("NlcdGain", "NlcdLoss", "NlcdChange")) { if (is.null(n)) n <<- values(rast(a$nf[[as.character(K$Timestep[i] - 1)]]), mat = FALSE)
      v[!((n %in% intersect(s, a$LU)) | (any(!s %in% a$LU) & !(n %in% a$LU)))] <- 0 }
    data.table(Area = sum(v) * a$cell_km2, Cells = sum(v > 0), IneligibleArea = sum(v[!(a$vS %in% s)]) * a$cell_km2) })) }
K <- layers[!is.na(File), .(File = list(File)), by = .(Timestep, TransitionGroupId, Source)]
summ <- if (!nrow(K)) cbind(K[, .(Timestep, TransitionGroupId, Source)], data.table(Area = numeric(), Cells = integer(), IneligibleArea = numeric())) else {
  ky <- split(seq_len(nrow(K)), K$Timestep); gs <- unique(K$TransitionGroupId)
  sa <- list(clear = clear_syncrosim_proj, nf = as.list(setNames(nl$FileName[match(y0:y1, nl$Year)], y0:y1)), LU = LU, vS = vS, cell_km2 = cell_km2,
             src = setNames(lapply(gs, src_ids), gs))
  r <- par_lapply_mem(lapply(ky, function(i) K[i]), summ_year, "Transition summary", cap = max(1L, min(20L, detectCores() - 2L)), args = function(nw) list(a = sa))
  cbind(K[unlist(ky), .(Timestep, TransitionGroupId, Source)], rbindlist(r))[order(unlist(ky))] }
# a 30 m disturbance's cells with no pathway were emptied above, so the column holds what they carried before it was moved
if (nrow(moved)) summ[moved, on = .(Timestep, TransitionGroupId), IneligibleArea := i.Lost]
if (!is.null(age_blocked)) summ <- merge(summ, age_blocked, by = c("Timestep", "TransitionGroupId"), all.x = TRUE) else summ[, AgeBlockedArea := NA_real_]
if (!is.null(mort_sum)) summ[mort_sum, on = .(Timestep, TransitionGroupId), `:=`(IneligibleArea = i.NoPathway, AgeBlockedArea = i.Young)]   # (mortality: the area flagged on cells with no pathway, which was placed on other cells, and on stands too young)
if (!is.null(wc_sum)) summ[wc_sum, on = .(Timestep, TransitionGroupId), IneligibleArea := i.NoPathway]   # (water change: the area flagged on cells with no pathway, which was placed on other cells)
tot <- summ[, .(Area = sum(Area), Inel = sum(IneligibleArea), Blocked = sum(AgeBlockedArea, na.rm = TRUE), Years = .N), by = .(TransitionGroupId, Source)][order(Source, TransitionGroupId)]
for (i in seq_len(nrow(tot))) with(tot[i], say("%s (%s): %.0f km2 over %d years with any; %.1f%% on classes with no pathway%s", TransitionGroupId, Source, Area, Years,
                                               100 * Inel / max(Area, 1e-9), if (Blocked > 0) sprintf("; %.1f%% below the minimum age", 100 * Blocked / Area) else ""))
progressBar()

tm_part("outputs")
# ---- outputs ----------------------------------------------------------------------------------------------------------
write_stsim(tr, "Transition")
write_stsim(loc, "DeterministicTransition")
write_stsim(sm, "TransitionSpatialMultiplier")
if (nrow(tt0)) write_stsim(tt0, "TransitionTarget")
if (!is.null(age_blocked)) { row <- ic[1]; row$AgeFileName <- write_raster(A, "StandAge.tif"); saveDatasheet(scn, as.data.frame(row), "stsim_InitialConditionsSpatial") }
if (!is.null(age_cut) && nrow(age_cut)) tryCatch(write_ds(age_cut, "OutputStandAgeCut"), error = function(e) say("Stand Age Summary: Cut Stands not written (%s): reopen the library in SyncroSim Studio so it adds the table", conditionMessage(e)))
write_ds(summ[order(Timestep, Source, TransitionGroupId), .(Timestep, TransitionGroup = TransitionGroupId, Source, Area, Cells, IneligibleArea, AgeBlockedArea)], "OutputTransitionSummary")
write_ds(here[, .(StratumId = Ecodivision, StateClassId, TransitionTypeId, FiaAge = FIA, StudyAreaAge = Map, StudyAreaKm2 = round(MapArea, 2), AgeMin, Basis)], "OutputHarvestAge")
progressBar()
finish_checks()
stage_done()
progressBar(type = "end")
