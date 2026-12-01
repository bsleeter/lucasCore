# the dynamic test in the P27 library: a copy of setup result 40 with the static maps, the severity multipliers, a Fire time-since-
# transition group and its initial map; a copy of the SSP2-4.5 projection (25) on it, the climate result 43 and Build 37
suppressMessages({library(rsyncrosim); library(data.table)})
lib <- suppressWarnings(ssimLibrary("F:/lucasCore/dev/libs/Pyrome 27.ssim", session = session())); prj <- project(lib, 1)
mt <- as.data.table(datasheet(prj, "stsim_TransitionMultiplierType")); need <- setdiff(c("Fire: Reburn", "Fire Severity: State Class", "Fire Severity: Age", "Fire Severity: Time Since Fire"), mt$Name)
if (length(need)) saveDatasheet(prj, data.frame(Name = need), "stsim_TransitionMultiplierType", append = TRUE)
ns <- scenario(lib, "Projection Setup - severity patch test, calibrated 2", sourceScenario = 40); cat("setup", scenarioId(ns), "\n")
d <- as.data.table(datasheet(ns, "stsim_TransitionSpatialMultiplier", lookupsAsFactors = FALSE, optional = TRUE))
sevg <- c("Fire: High Severity [Type]", "Fire: Medium Severity [Type]", "Fire: Low Severity [Type]")
R <- fread("C:/Users/bsleeter/AppData/Local/Temp/claude/8f36988fa18b98a4/931675af-d14d-4e23-ae3e-3dca75d98506/scratchpad/sev/stsim-dyn/spatial-rows.csv")
new <- R[, .(Iteration = as.numeric(Iteration), Timestep = as.numeric(Timestep), TransitionGroupId, TransitionMultiplierTypeId = NA_character_, MultiplierFileName = gsub("/", "\\\\", File))]
saveDatasheet(ns, as.data.frame(rbind(d[!(TransitionGroupId %in% sevg & Timestep > 2023)], new)), "stsim_TransitionSpatialMultiplier", append = FALSE)
TM <- fread("C:/Users/bsleeter/AppData/Local/Temp/claude/8f36988fa18b98a4/931675af-d14d-4e23-ae3e-3dca75d98506/scratchpad/sev/stsim-calib2/multiplier-rows.csv"); saveDatasheet(ns, as.data.frame(TM), "stsim_TransitionMultiplierValue", append = TRUE)
saveDatasheet(ns, as.data.frame(fread("C:/Users/bsleeter/AppData/Local/Temp/claude/8f36988fa18b98a4/931675af-d14d-4e23-ae3e-3dca75d98506/scratchpad/sev/stsim-calib2/reburn-rows.csv")), "stsim_TransitionMultiplierValue", append = TRUE)
saveDatasheet(ns, data.frame(TransitionTypeId = c("Fire: High Severity", "Fire: Medium Severity", "Fire: Low Severity"), TransitionGroupId = "Fire"), "stsim_TimeSinceTransitionGroup", append = TRUE)
saveDatasheet(ns, data.frame(TransitionGroupId = "Fire", TSTFileName = normalizePath("C:/Users/bsleeter/AppData/Local/Temp/claude/8f36988fa18b98a4/931675af-d14d-4e23-ae3e-3dca75d98506/scratchpad/sev/stsim-dyn/Fire-YearsSince_2023.tif", winslash = "\\")), "stsim_InitialTSTSpatial", append = TRUE)
for (s in c("stsim_TransitionMultiplierValue", "stsim_TimeSinceTransitionGroup", "stsim_InitialTSTSpatial")) { x <- as.data.table(datasheet(ns, s, lookupsAsFactors = FALSE, optional = TRUE)); cat(s, nrow(x), "rows\n"); if (nrow(x) < 6) print(x) }
x <- as.data.table(datasheet(ns, "stsim_TransitionSpatialMultiplier", lookupsAsFactors = FALSE, optional = TRUE)); cat("spatial severity rows after 2023:", nrow(x[TransitionGroupId %in% sevg & Timestep > 2023]), "\n")
np <- scenario(lib, "Projection 2023-2050 ACCESS ssp245 - severity patch test, calibrated 2", sourceScenario = 25); dependency(np) <- c(scenarioId(ns), 43, 37)
print(dependency(np)); cat("projection", scenarioId(np), "\n")
saveRDS(c(setup = scenarioId(ns), projection = scenarioId(np)), "calib2-ids.rds")
