# =============================================================================
# 7-climate-multipliers.R - stage 7: annual climate flow spatial multipliers for the historical years (PRISM)
# =============================================================================
# Replaces the GrowthMultipliers, Q10Multipliers and FlowSpatialMultipliers chunks of "Build LUCAS Model CONUS Annual NLCD FIA
# Update.Rmd" (L905-1110). Climate Options picks the model of each effect (user decision 2026-10-20); the models are in src/climate.R.
# Historical years (start-end year): PRISM, current release, on the grid Climate Options picks (800 m, or the 4 km grid every Build
# before lucasCore 1.9 read; src/prism.R), each year an anomaly against PRISM's own 1991-2020 normal.
# Projection years are not here (user decision 2026-10-24): a Projection Climate scenario (stage 11) computes them from a LOCA2 run on
# this Build's result, so one Build serves any number of climate futures.
# Changes from the CONUS 1km build: true multipliers written as floats (the build stored integers x 100 and undid them with 0.01
# "scalar" flow multipliers, removed from stage 3); PRISM projected once (bilinear) to the model grid; coastal gaps filled from
# neighbouring cells (the build set them to 1); files matched to years by name; a constant 1.0 after the last year.
# Needs stage 1 (same pipeline, or a dependency on its result).
# =============================================================================
source(file.path(rsyncrosim::ssimEnvironment()$PackageDirectory, "src", "shared.R"))
source(pkg_file("src", "climate.R")); source(pkg_file("src", "prism.R"))
suppressPackageStartupMessages({ library(terra) })
STAGE <- "7 Climate Multipliers"; stage_begin()
progressBar(type = "begin", totalSteps = 5)

src <- read_data_sources(c("PrismFolder"))
opt <- read_ds("BuildOptions", cols = c("StartYear", "EndYear")); y0 <- opt$StartYear[1]; y1 <- opt$EndYear[1]; years <- y0:y1
ic <- as.data.table(datasheet(scn, "stsim_InitialConditionsSpatial", optional = TRUE, lookupsAsFactors = FALSE, cols = c("StratumFileName", "StateClassFileName")))   # (not the age map: a Build that differs in stand age alone copies this stage)
if (!nrow(ic) || is.na(ic$StratumFileName[1])) fail("no strata rasters: run stage 1 first (same pipeline, or depend on a stage 1 result)")
P <- rast(ic$StratumFileName[1])
home_coverage(P)   # Data Sources read from the home folder must hold the study area (shared.R)

wopt <- wetland_settings(); fm <- climate_flows(read_ds("ClimateOptions", cols = CLIMATE_EFFECT_COLS), STAGE, wetland_q10s(wopt))   # (Carbon Assumptions: Wetland Methane)
if (!nrow(fm)) { say("Every climate effect is None: no climate multipliers written (every flow runs at normal climate)"); finish_checks(); stage_done(); progressBar(type = "end"); quit(save = "no") }
# Climate response draws in the run number iterations as the FIA draws and the non-forest draws do: with more than one set, the same number
local({ nd <- getOption("lucas.climate.draws", NA_integer_); if (is.na(nd)) return(invisible())
  oth <- c("FIA draws in the run (Growth Options)" = suppressWarnings(as.integer(read_ds("GrowthOptions", cols = "RunDraws")$RunDraws[1])),
           "non-forest draws in the run (Carbon Method)" = suppressWarnings(as.integer(read_ds("CarbonOptions", cols = "NonForestDraws")$NonForestDraws[1])))
  bad <- oth[!is.na(oth) & oth != nd]
  if (length(bad)) fail("Climate response draws in the run is %d, but %s: iteration k uses draw k of each, so give the same number in each (or leave one blank)", nd, paste(sprintf("%s is %d", names(bad), bad), collapse = " and ")) })
prm <- climate_params(fm, P, STAGE, ic$StateClassFileName[1])
if (any(vapply(.checks, function(x) x$Status != "Pass", TRUE))) finish_checks()
progressBar()

# ---- historical: PRISM (current release, annual GeoTIFFs), one release and one grid for the years and the normal ------------------
pres <- tryCatch(prism_pick(src$PrismFolder, prism_choice(read_ds("ClimateOptions", cols = "PrismGrid")$PrismGrid)), error = function(e) fail("%s", conditionMessage(e))); source_note("PrismFolder", sprintf("PRISM %s grid", pres))
pf <- function(var, y) prism_annual(src$PrismFolder, pres, var, y); pdir <- basename(dirname(dirname(pf("tmean", y0))))
need <- unique(c(y0 - 1, years, 1991:2020))
miss <- need[!file.exists(pf("tmean", need)) | !file.exists(pf("ppt", need))]
if (length(miss)) fail("PRISM %s annual tmean or ppt missing under %s/%s for %s: rerun the Data Download with PrismFolder", pres, src$PrismFolder, pdir, paste(miss, collapse = ", "))
win <- climate_window(P)
say("PRISM: %s grid (%s) %d-%d; normal = mean of 1991-2020 of the same files", pres, pdir, y0 - 1, y1)
em <- climate_emitter(fm, P, prm)
# the files a worker reads (src/climate.R prism_year_fields): the annual fields by year and, for RAP fit, the October-September water
# year's months by season, from PRISM monthly precipitation on the same grid (the Data Download fetches them)
ally <- unique(c(y0 - 1, years, 1991:2020)); rap <- "RAP fit" %in% fm$Model
pfl <- list(read = "prism", win = as.vector(win), tmean = setNames(pf("tmean", ally), ally), ppt = setNames(pf("ppt", ally), ally), sea = NULL)
if (rap) {
  mf <- function(y, m) prism_monthly(src$PrismFolder, pres, "ppt", y, m)
  wy_files <- function(y) c(mf(y - 1, 10:12), mf(y, 1:9))
  sea_files <- function(y, k) if (k == "ond") mf(y - 1, RAP_SEASONS[[k]]) else mf(y, RAP_SEASONS[[k]])
  wneed <- unique(c(y0 - 1, years, 1991:2020)); wmiss <- unlist(lapply(wneed, function(y) { f <- wy_files(y); basename(f[!file.exists(f)]) }))
  if (length(wmiss)) fail("RAP fit: PRISM %s monthly precipitation missing under %s/%s (%d files, e.g. %s): rerun the Data Download with PrismFolder", pres, src$PrismFolder, sub("^annual", "monthly", pdir), length(wmiss), paste(head(wmiss, 3), collapse = ", "))
  pfl$sea <- sapply(names(RAP_SEASONS), function(k) setNames(lapply(ally, sea_files, k = k), ally), simplify = FALSE) }
# the 1991-2020 normals, a year a worker (2026-12-08: the normal's 420 files were read one after another, then each year's fields and
# maps one year after another: 572 of the stage's 600 seconds in a Puget Lowlands Build), and the years' maps a year a worker
tm_part("normals")
nres <- par_lapply_mem(as.list(1991:2020), prism_normal_year, "PRISM normals", init = function(cl, nw) { parallel::clusterCall(cl, function(f) { f(); NULL }, clear_syncrosim_proj); NULL }, args = function(nw) list(pfl))
Tn <- mean(rast(lapply(nres, function(r) unwrap(r$T)))); Pn <- mean(rast(lapply(nres, function(r) unwrap(r$P))))
Sn <- if (rap) sapply(names(RAP_SEASONS), function(k) mean(rast(lapply(nres, function(r) unwrap(r$S[[k]])))), simplify = FALSE); rm(nres)
nrm <- climate_normals(Tn, Pn)
if (rap) say("RAP fit: water-year precipitation (October-September) by season from PRISM monthly, %d-%d; normals = water years 1991-2020", y0 - 1, y1)
tm_part("the years' maps")
climate_emit_years(em, fm, P, prm, years, c(pfl, list(Sn = Sn, Tn = Tn, Pn = Pn, nrm = nrm, climate = "PRISM")), "Historical climate maps")
tm_part("checks and outputs")
progressBar()

# ---- checks ---------------------------------------------------------------------------------------------------------
out <- climate_finish(em, fm, P, STAGE); summ <- out$summ
# the PRISM anomalies average about 1 over the normal's own years (1991-2020): a large departure means the normal and the series disagree
nm <- summ[Timestep %between% c(1991, 2020), .(Mean = mean(Mean)), by = FlowGroup]
if (nrow(nm)) check(STAGE, "mean PRISM multiplier over 1991-2020 is within 5% of 1", all(abs(nm$Mean - 1) < 0.05), paste(sprintf("%s %.3f", nm$FlowGroup, nm$Mean), collapse = "; "))
for (g in fm$FlowGroupId) with(summ[FlowGroup == g], say("%s (%s): PRISM study-area mean by year %.3f-%.3f; cell range %.2f-%.2f", g, Model[1], min(Mean), max(Mean), min(Min), max(Max)))
progressBar()

# ---- outputs ----------------------------------------------------------------------------------------------------------
if ("Climate" %in% stsim_list("FlowMultiplierType")$Name) out$rows[, FlowMultiplierTypeId := "Climate"]   # its own Flow Multiplier Type, so stage 8's Site Productivity multiplies with it (a library without the type: tools/sync-library.R)
# rerun on its own (tools/quick-test.R), this result's rows hide the Build's: bring its Site Productivity and Grass and Shrub
# Productivity multipliers (stage 8) along. In a Build the dependencies hold none, and stage 8 replaces its own types after this
spm <- dependency_multipliers(c("Site Productivity", "Grass and Shrub Productivity", "Cropland Productivity", "Crop Harvest", "Crop Mix", "Tidal Marsh Productivity", "Marsh Salinity"))
if (!is.null(spm)) { out$rows <- rbind(out$rows, spm[, intersect(names(spm), c("Iteration", "Timestep", "FlowGroupId", "FlowMultiplierTypeId", "MultiplierFileName")), with = FALSE], fill = TRUE)
  say("%s: the dependency's flow multiplier carried over (%s)", paste(unique(spm$FlowMultiplierTypeId), collapse = " and "), paste(unique(spm$FlowGroupId), collapse = ", ")) }
write_stsim(out$rows, "FlowSpatialMultiplier")
keep_ic_properties(scn, ic, 7)
write_ds(summ[, .(Timestep, FlowGroup, Model, Climate, Mean = round(Mean, 4), Min, Max)], "OutputClimateSummary")
progressBar()
finish_checks()
stage_done()
progressBar(type = "end")
