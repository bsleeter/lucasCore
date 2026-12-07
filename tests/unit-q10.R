# =============================================================================
# unit-q10.R - the Q10 base values of Climate Options and the upland soil's temperature response (work package 5; no SyncroSim)
# =============================================================================
# Checks that Climate Options, the update method, the page and the ensemble catalogue know the three settings; that each replaces the
# Q10 of its pools in the dead pool table, in every ecodivision, and nothing else; that the pools of each climate flow group take one
# setting; and that the upland soil's CO2 flow gets a yearly multiplier only when the soil's Q10 is not 1.
# Usage: Rscript tests/unit-q10.R
# =============================================================================
suppressPackageStartupMessages({ library(data.table); library(terra) })
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
ok <- 0; bad <- 0
expect <- function(what, cond, detail = "") { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, detail, "\n") } }
rd <- function(...) paste(readLines(file.path(pkg, ...)), collapse = "\n")
px <- rd("package.xml"); ui <- rd("ui/ClimateOptionsView.cs"); up <- rd("ui/LucasCoreUpdates.cs"); KEYS <- c("LitterQ10", "DeadWoodQ10", "SoilQ10")
expect("package.xml: Climate Options has the three Q10s, optional numbers from 1 to 5", all(vapply(KEYS, function(k)
       grepl(sprintf('<column name="%s"[^>]*dataType="Double"[^>]*isOptional="True"[^>]*formula1="1" formula2="5"', k), strsplit(px, '<dataSheet name="WetlandOptions"')[[1]][1]), TRUE)))
expect("an update method adds the columns, the soil flow group and its membership", all(vapply(KEYS, function(k) grepl(sprintf('"lucasCore_ClimateOptions", "%s", "DOUBLE"', k), up, fixed = TRUE), TRUE)) &&
       grepl('AddNamed(store, "stsim_FlowGroup", "FlowGroupId", "Q10 Soil Flows"', up, fixed = TRUE) && grepl('AddMembership(store, "Emission: BG Slow -> Atmosphere", "Q10 Soil Flows", "1")', up, fixed = TRUE))
expect("the Climate Options page shows and writes the three", all(vapply(KEYS, function(k) grepl(sprintf('"%s"', k), ui, fixed = TRUE), TRUE)) && grepl("Write(Q10Cols[k], v)", ui, fixed = TRUE) && grepl("Value(Q10Cols[i])", ui, fixed = TRUE))
st <- fread(file.path(pkg, "defaults/ensemble/settings.csv")); ms <- fread(file.path(pkg, "defaults/ensemble/member-sets.csv"))
expect("the three are settings an ensemble member can change, and the set Decomposition response uses them", all(KEYS %in% st$Key) && all(st[Key %in% KEYS, Sheet == "ClimateOptions" & Type == "number"]) &&
       setequal(ms[Set == "Decomposition response", Setting], KEYS) && ms[Set == "Decomposition response", uniqueN(Member)] == 3)
memb <- fread(file.path(pkg, "defaults/stockflow/stsim_FlowTypeGroupMembership.csv")); fg <- fread(file.path(pkg, "defaults/stsim/stsim_FlowGroup.csv"))
fmt <- fread(file.path(pkg, "defaults/climate/flow-multipliers.csv"), colClasses = "character", na.strings = "")
expect("the definitions hold Q10 Soil Flows with the upland soil's CO2 flow alone, and the climate flow table gives it the soil pool", "Q10 Soil Flows" %in% fg[[1]] &&
       identical(memb[FlowGroupId == "Q10 Soil Flows", FlowTypeId], "Emission: BG Slow -> Atmosphere") && fmt[FlowGroupId == "Q10 Soil Flows", CbmPools == "6" && Role == "Decomposition" && is.na(Q10)])

# the functions of src/shared.R, without SyncroSim
ex <- parse(file.path(pkg, "src/shared.R")); e <- new.env(); said <- character(); opts <- list(); sheet <- data.table()
for (x in ex) if (is.call(x) && identical(x[[1]], as.name("<-")) && as.character(x[[2]])[1] %in% c("DOM_Q10_SETTINGS", "dom_q10_override", "read_dom_parameters")) eval(x, e)
def <- fread(file.path(pkg, "defaults/cbm/dom-parameters.csv"), na.strings = "")
stubs <- list(read_default = function(...) fread(file.path(pkg, "defaults", ...), na.strings = ""), datasheet = function(...) sheet, ds = function(x) x, scn = NULL,
              say = function(...) said <<- c(said, sprintf(...)), fail = function(...) stop(sprintf(...), call. = FALSE), read_ds = function(name, cols = NULL) as.data.table(opts)[, intersect(cols, names(opts)), with = FALSE])
for (n in names(stubs)) assign(n, stubs[[n]], envir = e)
expect("blank: none; a value is read; outside 1 to 5 stops", !length(e$dom_q10_override(list())) && !length(e$dom_q10_override(list(LitterQ10 = NA))) && identical(e$dom_q10_override(list(SoilQ10 = 2)), list(SoilQ10 = 2)) &&
       inherits(try(e$dom_q10_override(list(SoilQ10 = 0.5)), silent = TRUE), "try-error") && inherits(try(e$dom_q10_override(list(DeadWoodQ10 = 6)), silent = TRUE), "try-error"))
pools <- unlist(lapply(e$DOM_Q10_SETTINGS, `[[`, "pools"))
expect("the three settings cover every dead pool once", setequal(pools, def$Pool) && !anyDuplicated(pools))
pool_of <- c(`0` = "AG Very Fast", `1` = "BG Very Fast", `2` = "AG Fast", `3` = "BG Fast", `4` = "AG Medium", `5` = "AG Slow", `6` = "BG Slow", `7` = "Snag Stem", `8` = "Snag Branch", `9` = "Snag Stem", `10` = "Snag Branch")
expect("the pools of each climate flow group take one setting, so a group keeps one Q10", all(vapply(fmt[!is.na(CbmPools), CbmPools], function(p) { pl <- unique(pool_of[strsplit(p, "|", fixed = TRUE)[[1]]])
       sum(vapply(e$DOM_Q10_SETTINGS, function(s) any(pl %in% s$pools), TRUE)) == 1 }, TRUE)))
opts <- list(); t0 <- e$read_dom_parameters()
expect("no setting: the package table as it is", isTRUE(all.equal(t0$Q10, def$Q10)) && t0[Pool == "BG Slow", Q10] == 1)
opts <- list(LitterQ10 = 1.4, DeadWoodQ10 = NA, SoilQ10 = 2); said <- character(); t1 <- e$read_dom_parameters()
expect("litter 1.4 and soil 2: those pools change, dead wood and every other column do not, and the log says so", all(t1[Pool %in% c("AG Very Fast", "AG Slow"), Q10] == 1.4) && t1[Pool == "BG Slow", Q10] == 2 &&
       isTRUE(all.equal(t1[!Pool %in% c("AG Very Fast", "AG Slow", "BG Slow"), Q10], def[!Pool %in% c("AG Very Fast", "AG Slow", "BG Slow"), Q10])) && isTRUE(all.equal(t1$BaseDecayRate, def$BaseDecayRate)) &&
       any(grepl("litter and duff Q10 1.4", said)) && any(grepl("soil Q10 2", said)))
# a scenario's own table with an ecodivision row: the setting replaces it too
sheet <- rbind(copy(t0)[, Pool := match(Pool, def$Pool)], data.table(StratumId = "Marine", Pool = 3L, BaseDecayRate = 0.2, ReferenceTemperature = 10, Q10 = 2.4, ShareEmitted = 0.83, TransferToBGSlow = NA_real_))
opts <- list(DeadWoodQ10 = 3); t2 <- e$read_dom_parameters()
expect("with the scenario's own table, the setting replaces the ecodivision rows of its pools too, and keeps their decay rates", all(t2[Pool == "AG Fast", Q10] == 3) && t2[StratumId == "Marine", BaseDecayRate] == 0.2 && all(t2[Pool == "AG Slow", Q10] == 2.65))

# the climate stages: the soil group only when the soil's Q10 is not 1
cl <- new.env(); eval(parse(file.path(pkg, "src/climate.R")), cl); wd <- tempfile(); dir.create(wd); dpt <- NULL; groups <- unique(fmt$FlowGroupId)
cs <- list(write_raster = function(r, f, type) { f <- file.path(wd, f); terra::writeRaster(r, f, overwrite = TRUE); f }, pkg_file = function(...) file.path(pkg, ...),
           read_default = function(...) fread(file.path(pkg, "defaults", ...), colClasses = "character", na.strings = ""), check = function(...) invisible(),
           say = function(...) said <<- c(said, sprintf(...)), fail = function(...) stop(sprintf(...), call. = FALSE),
           stsim_list = function(x) if (x == "FlowGroup") data.table(Name = groups) else data.table(Name = "Marine", Id = 240L), read_dom_parameters = function() dpt)
for (n in names(cs)) assign(n, cs[[n]], envir = cl)
co <- data.frame(ForestGrowthModel = 1L, NonForestGrowthModel = 1L, DecompositionModel = 2L, WetlandGrowthModel = 1L)
P <- rast(nrows = 2, ncols = 2, xmin = 0, xmax = 2000, ymin = 0, ymax = 2000, crs = "EPSG:5070", vals = 240L)
dpt <- t0; f0 <- cl$climate_flows(co, "t")
expect("soil Q10 1 (the CBM table): no multiplier for the upland soil", !"Q10 Soil Flows" %in% f0$FlowGroupId && all(c("Q10 Fast Flows", "Q10 Slow Flows") %in% f0$FlowGroupId))
dpt <- t1; said <- character(); f1 <- cl$climate_flows(co, "t"); prm <- cl$climate_params(f1, P, "t", NULL); em <- cl$climate_emitter(f1, P, prm)
em$emit(2001, init(P, 12), init(P, 1000), init(P, 1000), init(P, 10), init(P, 1000), cl$climate_normals(init(P, 10), init(P, 1000)), "test")
v <- function(g) unique(values(rast(em$rows[[which(vapply(em$rows, function(r) r$FlowGroupId == g, TRUE))]]$MultiplierFileName), mat = FALSE))
expect("soil Q10 2 and litter 1.4: a year 2 C warm multiplies the soil's release by 2^0.2 and the litter's by 1.4^0.2; dead wood keeps 2.0", "Q10 Soil Flows" %in% f1$FlowGroupId &&
       isTRUE(all.equal(v("Q10 Soil Flows"), round(2^0.2, 3), tolerance = 1e-6)) && isTRUE(all.equal(v("Q10 Fast Flows"), round(1.4^0.2, 3), tolerance = 1e-6)) && isTRUE(all.equal(v("Q10 Slow Flows"), round(2^0.2, 3), tolerance = 1e-6)) && any(grepl("upland soil", said)))
groups <- setdiff(groups, "Q10 Soil Flows")
expect("a library without the flow group stops and says to update it", grepl("update the library", tryCatch(cl$climate_flows(co, "t"), error = conditionMessage)))
expect("with decomposition set to None the soil has no multiplier and nothing stops", !nrow(cl$climate_flows(within(co, DecompositionModel <- 1L), "t")[Role == "Decomposition"]))
cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
