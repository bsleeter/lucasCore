# =============================================================================
# unit-run-switches.R - transitions switched off in a run (src/run-switches.R; tools/new-historical.R and new-projection.R --off)
# =============================================================================
# Plain R, no SyncroSim. Usage: Rscript tests/unit-run-switches.R
# =============================================================================
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
source(file.path(pkg, "src", "run-switches.R"))
ok <- 0; bad <- 0
expect <- function(what, cond) { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, "\n") } }
says <- function(expr, pattern) { r <- tryCatch({ force(expr); "" }, error = function(e) conditionMessage(e)); nzchar(r) && grepl(pattern, r) }
T <- switch_table(pkg)
# the transition groups of a library (the Kitsap test library, December 2026), with two per-type groups as rsyncrosim may list them
G <- c("Ag Change", "Ag Contraction", "Ag Contraction: Cropland", "Ag Contraction: Pasture", "Ag Expansion", "Fire", "Forest Harvest", "Insect", "Intensification",
       "Restoration Wetland", "Succession", "Succession: Post Fire Recovery", "Urbanization", "Wetland Change: Gain", "Wetland Change: Loss", "Post-disturbance",
       "Post-disturbance: Forest Return", "Post-disturbance: Shrub Return", "Post-disturbance: Conversion", "Reforestation", "Management: Replanting", "Site Preparation: Burn",
       "Site Preparation: Mechanical", "Fuel Treatment", "Management: Rangeland Restoration", "Mortality", "Fire: High Severity [Type]", "Urbanization: Low [Type]")
named <- G[!grepl("\\[Type\\]$", G)]
res <- function(...) switch_resolve(c(...), G, T)

expect("table: the shortcuts are landuse, harvest, management, fire and mortality, with the kept recovery groups", setequal(unique(T$Switch), c("landuse", "harvest", "management", "fire", "mortality", "keep")))
expect("table: no group is in two shortcuts, and no shortcut holds a kept group", !anyDuplicated(T$Group) && !any(T$Group[T$Switch != "keep"] %in% T$Group[T$Switch == "keep"]))
expect("table: every group of the library is placed", !length(res("fire")$unplaced))
expect("fire: the Fire group alone, never a per-type group", identical(res("fire")$groups, "Fire"))
expect("landuse: urbanization, intensification, agriculture, wetland change (gain and loss) and reforestation",
       setequal(res("landuse")$groups, c("Urbanization", "Intensification", "Ag Expansion", "Ag Contraction", "Ag Contraction: Cropland", "Ag Contraction: Pasture", "Ag Change", "Wetland Change: Gain", "Wetland Change: Loss", "Reforestation")))
expect("management: the groups under Management and Site Preparation, fuel treatment and wetland restoration",
       setequal(res("management")$groups, c("Management: Replanting", "Management: Rangeland Restoration", "Site Preparation: Burn", "Site Preparation: Mechanical", "Fuel Treatment", "Restoration Wetland")))
expect("mortality: Mortality and Insect", setequal(res("mortality")$groups, c("Mortality", "Insect")))
a <- res("all")
expect("all: every group but the recovery ones", setequal(a$groups, setdiff(named, a$kept)) && setequal(a$kept, grep("^(Succession|Post-disturbance)", named, value = TRUE)))
expect("all: a group the table does not know is off too, and is reported as not placed", { r <- switch_resolve("all", c(G, "Sea Level"), T); "Sea Level" %in% r$groups && identical(r$unplaced, "Sea Level") })
expect("a shortcut run reports a group the table does not place", identical(switch_resolve("landuse", c(G, "Sea Level"), T)$unplaced, "Sea Level"))
expect("a group by its name, any case, with the groups under it", setequal(res("ag contraction")$groups, c("Ag Contraction", "Ag Contraction: Cropland", "Ag Contraction: Pasture")) && identical(res("ag contraction")$words, "Ag Contraction"))
expect("a narrower group alone", identical(res("Ag Contraction: Cropland")$groups, "Ag Contraction: Cropland"))
expect("a kept group can be named outright", identical(res("Post-disturbance: Conversion")$groups, "Post-disturbance: Conversion"))
expect("several, with spaces after the commas", { r <- switch_resolve(strsplit("landuse, Fire ,harvest", ",")[[1]], G, T); all(c("Fire", "Forest Harvest", "Urbanization") %in% r$groups) && identical(r$words, c("landuse", "fire", "harvest")) })
expect("the name suffix and the description say what is off", identical(switch_suffix(res("landuse", "fire")), " [off: landuse, fire]") && grepl("Urbanization", switch_describe(res("landuse"))) && !grepl('"', switch_describe(res("all"))))
expect("refused: a name that is neither, with the shortcuts and the groups", says(res("urban"), "not a shortcut \\(.*landuse.*all\\).*Urbanization"))
expect("refused: nothing named", says(res(" "), "names no transition group"))
expect("refused: a shortcut with no group in this library", says(switch_resolve("mortality", setdiff(G, c("Mortality", "Insect")), T), "no transition group for mortality"))

# the run's multiplier sheet
z <- switch_rows(res("fire", "harvest"))
expect("rows: a 0 of the switch's own type for each group", nrow(z) == 2 && all(z$Amount == 0) && all(z$TransitionMultiplierTypeId == SWITCH_TYPE) && setequal(z$TransitionGroupId, c("Fire", "Forest Harvest")))
old <- data.frame(TransitionMultiplierValueId = 1:3, ScenarioId = 9, Timestep = c(2024, 2025, NA), StratumId = NA, TransitionGroupId = factor(c("Fire", "Fire", "Post-disturbance: Shrub Return [Type]")),
                  TransitionMultiplierTypeId = c(NA, NA, "Fire: Climate"), Amount = c(1.2, 0.8, 0.5))
m <- switch_rows(res("fire"), old)
expect("rows: the dependency's rows are kept as they are, the zeros added after them", nrow(m) == 4 && identical(m$Amount, c(1.2, 0.8, 0.5, 0)) && identical(m$Timestep, c(2024, 2025, NA, NA)) && is.character(m$TransitionGroupId))
expect("rows: no id columns and no empty columns", !any(c("TransitionMultiplierValueId", "ScenarioId", "StratumId") %in% names(m)))
expect("rows: a dependency that was itself a switched run does not pass its zeros on", { o2 <- rbind(old, data.frame(TransitionMultiplierValueId = 4, ScenarioId = 9, Timestep = NA, StratumId = NA, TransitionGroupId = "Urbanization", TransitionMultiplierTypeId = SWITCH_TYPE, Amount = 0))
  m2 <- switch_rows(res("fire"), o2); nrow(m2) == 4 && !"Urbanization" %in% m2$TransitionGroupId })
cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
