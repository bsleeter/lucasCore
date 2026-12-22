# =============================================================================
# 31-library-fire-test.R - the new high-severity fire flows end to end on a small library (a copy of Yellowstone, 300 m)
# =============================================================================
# With SyncroSim pointed at this folder: runs the Build again (its Carbon Assumptions were never filled, so stage 3 takes the fire flows
# from this folder's presets), then the Historical scenario on the new Build for 1985-1995 (the 1988 fires). The copy still holds the
# Build and the Historical run made with the old flows (results 14 and 15) for comparison (32-library-fire-compare.R).
# Usage: Rscript dev/fia/31-library-fire-test.R
# =============================================================================
suppressPackageStartupMessages({ library(rsyncrosim); library(data.table) })
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), "../.."), winslash = "/")
f <- file.path(pkg, "dev/libs/Yellowstone fire test.ssim"); stopifnot(file.exists(f)); L <- ssimLibrary(f); P <- rsyncrosim::project(L, 1)
pk <- as.data.table(packages(installed = TRUE)); cat("lucasCore runs from:", pk[name == "lucasCore" & version == "2.6.0", location], "\n")
t0 <- Sys.time(); cat(format(t0), "Build\n"); RB <- run(scenario(L, 4)); cat(format(Sys.time()), "Build result", scenarioId(RB), "\n")
lg <- trimws(strsplit(paste(runLog(RB), collapse = "\n"), "\n")[[1]]); cat(grep("Disturbance Flows|snag share|Decay calibration took|fail|Error|: FAIL", lg, value = TRUE), sep = "\n")
S <- scenario(P, "Historical (fire flow test, 1985-1995)", sourceScenario = 10); dependency(S) <- scenarioId(RB)
rc <- datasheet(S, "stsim_RunControl"); rc$MaximumTimestep <- 1995L; saveDatasheet(S, rc, "stsim_RunControl")
cat(format(Sys.time()), "Historical 1985-1995 on Build", scenarioId(RB), "\n"); RH <- run(S); cat(format(Sys.time()), "Historical result", scenarioId(RH), "\n")
cat(tail(trimws(strsplit(paste(runLog(RH), collapse = "\n"), "\n")[[1]]), 8), sep = "\n")
cat(sprintf("done in %.0f min: Build %d, Historical %d\n", as.numeric(Sys.time() - t0, units = "mins"), scenarioId(RB), scenarioId(RH)))
