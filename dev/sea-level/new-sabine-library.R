# new-sabine-library.R - a small coastal test library for sea-level rise (to-do 2): Sabine NWR, 150 m (2026-12-01)
# =============================================================================
# tools/new-library.R makes the library (definitions, strata lists, Stock-Flow Definitions, Carbon Assumptions); this adds a Build
# scenario as tools/build_starter.R does (its pipeline and package-default options), set to the refuge: Study Area = FWS Refuges /
# Sabine National Wildlife Refuge, cell size 150 m, secondary strata Counties, Data Sources Home E:/lucasData (the region folder for
# Lacassine and Sabine NWRs already holds the downloads). --run runs the Build.
# Usage: Rscript dev/sea-level/new-sabine-library.R [library = dev/libs/Sabine SLR.ssim] [--res=150] [--run]
#        [--source="FWS Refuges" --unit="Sabine National Wildlife Refuge"]   (another study area: marsh migration used
#        --source=Counties --unit="County: Dorchester Maryland", library dev/libs/Dorchester SLR.ssim, 2026-12-01)
#        [--curves-from="dev/libs/Sabine SLR.ssim" | --fit-curves]   (growth curves: by default copied from a dev/libs library fitted
#        with the same options, tools/reuse-curves.R; or from that library; or fitted anew)
# =============================================================================
suppressPackageStartupMessages({ library(rsyncrosim); library(data.table) })
a <- commandArgs(TRUE); pos <- a[!grepl("^--", a)]; opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), a, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
f <- normalizePath(if (length(pos)) pos[1] else file.path("dev", "libs", "Sabine SLR.ssim"), winslash = "/", mustWork = FALSE)
RES <- as.integer(opt("res", 150)); REFUGE <- opt("unit", "Sabine National Wildlife Refuge"); SOURCE <- opt("source", "FWS Refuges"); HOME <- "E:/lucasData"
pkg <- normalizePath(".", winslash = "/")
if (!file.exists(f) && system2(file.path(R.home("bin"), "Rscript.exe"), c(shQuote(file.path(pkg, "tools", "new-library.R")), shQuote(f)))) stop("new-library.R failed")

L <- ssimLibrary(f); P <- rsyncrosim::project(L, "Definitions"); sc <- as.data.table(scenario(L, summary = TRUE))
ds <- datasheet(P, "lucasCore_DataSource", optional = TRUE); if (!nrow(ds)) ds <- data.frame(DataSourcesHome = HOME) else ds$DataSourcesHome <- HOME
saveDatasheet(P, ds, "lucasCore_DataSource")

xml <- paste(readLines(file.path(pkg, "package.xml"), warn = FALSE), collapse = "\n")
defaults_of <- function(sheet) { blk <- regmatches(xml, regexpr(sprintf('(?s)<dataSheet name="%s"[^>]*(?<!/)>.*?</dataSheet>', sheet), xml, perl = TRUE))
  cols <- regmatches(blk, gregexpr('<column [^>]*>', blk))[[1]]
  att <- function(tag, a) { m <- regmatches(tag, regexpr(sprintf('%s="[^"]*"', a), tag)); if (length(m)) sub('^[^"]*"(.*)"$', "\\1", m) else NA }
  v <- lapply(cols, function(tg) { d <- att(tg, "defaultValue"); if (is.na(d)) return(NULL)
    switch(att(tg, "dataType"), Integer = as.integer(d), Double = as.numeric(d), Boolean = d != "0", d) })
  names(v) <- vapply(cols, att, "", a = "name"); as.data.frame(v[!vapply(v, is.null, TRUE)]) }

B <- if ("Build" %in% sc[IsResult == "No", Name]) rsyncrosim::scenario(P, sc[Name == "Build" & IsResult == "No", ScenarioId][1]) else rsyncrosim::scenario(P, "Build")
dependency(B) <- sc[Name %in% c("Stock-Flow Definitions", "Carbon Assumptions") & IsResult == "No", ScenarioId]
stages <- c("0 - Stock-Flow Definitions", "1 - Study Area and Strata", "5 - Initial Conditions", "2 - Fit Growth Curves", "3 - Carbon Flows",
            "4 - Spin-up and Initial Stocks", "6 - Historical Transitions", "7 - Climate Multipliers", "8 - Initial Stock Maps")
saveDatasheet(B, data.frame(StageNameId = stages, RunOrder = seq_along(stages)), "core_Pipeline")
bo <- defaults_of("BuildOptions"); bo$Resolution <- RES; bo$SecondarySourceId <- "Counties"; bo$TertiarySourceId <- "Federal Lands"
saveDatasheet(B, bo, "lucasCore_BuildOptions")
saveDatasheet(B, defaults_of("ClimateOptions"), "lucasCore_ClimateOptions")
# growth curves: copied from a dev/libs library fitted with the same options and FIA folder (tools/reuse-curves.R; stage 2 fits the
# same national 589 curves every time, about 19 minutes; user 2026-12-01: "use already completed growth curves from another library").
# --curves-from=<library.ssim> names the library; --fit-curves fits new ones (a new FIA edition, a growth method change)
saveDatasheet(B, defaults_of("GrowthOptions"), "lucasCore_GrowthOptions")
source(file.path(pkg, "tools", "reuse-curves.R"))
rc <- reuse_curves(B, pkg, f, from = opt("curves-from", NA_character_), fit = "--fit-curves" %in% a, fia = file.path(HOME, "forest", "fia-datamart"))
cat(if (rc$fit) sprintf("growth curves: fitted in stage 2 (%s)\n", rc$why) else sprintf("growth curves: copied from %s%s\n", rc$library, if (!is.null(rc$scenario)) sprintf(", result %d", rc$scenario) else ""))
CA <- rsyncrosim::scenario(P, sc[Name == "Carbon Assumptions" & IsResult == "No", ScenarioId][1])
if (!nrow(datasheet(CA, "lucasCore_CarbonOptions", optional = TRUE))) saveDatasheet(CA, defaults_of("CarbonOptions"), "lucasCore_CarbonOptions")
xw <- fread(file.path(pkg, "defaults", "landcover", "land-cover-crosswalks.csv"), na.strings = "")
saveDatasheet(B, as.data.frame(xw[, .(Source, Code, Description, StateClassId, Note)]), "lucasCore_LandCoverCrosswalk")

# the study area: the unit in its source (the refuge in FWS Refuges by default)
saveDatasheet(B, data.frame(SourceId = SOURCE), "lucasCore_StudyAreaOptions")
u <- as.data.table(datasheet(P, "stsim_SecondaryStratum", lookupsAsFactors = FALSE))
unit <- u[grepl(REFUGE, Name, fixed = TRUE), Name]
if (length(unit) != 1) stop(sprintf("expected one unit named like '%s', found: %s", REFUGE, paste(unit, collapse = "; ")))
saveDatasheet(B, data.frame(UnitId = unit), "lucasCore_StudyArea")
cat(sprintf("library %s: Build scenario %d, %d m, study area %s\n", f, scenarioId(B), RES, unit))

if ("--run" %in% a) { t0 <- Sys.time(); R <- run(B); cat(sprintf("Build result %d in %.1f min\n", scenarioId(R), as.numeric(difftime(Sys.time(), t0, units = "mins")))) }
