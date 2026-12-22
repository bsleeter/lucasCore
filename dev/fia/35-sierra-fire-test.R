# =============================================================================
# 35-sierra-fire-test.R - the new high-severity fire flows on a copy of the Sierra Nevada library (150 m, 2.36 million cells)
# =============================================================================
# With SyncroSim pointed at this folder: runs the Build again (its Carbon Assumptions sheets are empty, so stage 3 takes the fire flows
# from this folder's presets), then the Historical scenario on the new Build, 1985-2023. The copy holds the Build and the Historical run
# made with the old flows (results 18 and 19, 15 Dec 2026, lucasCore 2.6.0; no Build or run code has changed on main since).
# Usage: Rscript dev/fia/35-sierra-fire-test.R
# =============================================================================
suppressPackageStartupMessages({ library(rsyncrosim); library(data.table) })
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), "../.."), winslash = "/")
f <- file.path(pkg, "dev/libs/Sierra Nevada fire test.ssim"); stopifnot(file.exists(f)); L <- ssimLibrary(f); P <- rsyncrosim::project(L, 1)
pk <- as.data.table(packages(installed = TRUE)); cat("lucasCore runs from:", pk[name == "lucasCore" & version == "2.6.0", location], "\n")
t0 <- Sys.time(); cat(format(t0), "Build\n"); RB <- run(scenario(L, 8)); cat(format(Sys.time()), "Build result", scenarioId(RB), "\n")
lg <- trimws(strsplit(paste(runLog(RB), collapse = "\n"), "\n")[[1]]); cat(grep("Disturbance Flows|snag share|Decay calibration took|Error|: FAIL|Total time: ", lg, value = TRUE), sep = "\n")
S <- scenario(P, "Historical (fire flow test)", sourceScenario = 11); dependency(S) <- scenarioId(RB)
cat(format(Sys.time()), "Historical 1985-2023 on Build", scenarioId(RB), "\n"); RH <- run(S); cat(format(Sys.time()), "Historical result", scenarioId(RH), "\n")
cat(tail(trimws(strsplit(paste(runLog(RH), collapse = "\n"), "\n")[[1]]), 12), sep = "\n")
cat(sprintf("done in %.0f min: Build %d, Historical %d\n", as.numeric(Sys.time() - t0, units = "mins"), scenarioId(RB), scenarioId(RH)))
