# =============================================================================
# unit-run-scenario-id.R - the id of the result being written, inside and outside a multiprocessing job (src/shared.R, src/resume.R)
# =============================================================================
# Plain R, no SyncroSim. In a multiprocessing job SyncroSim runs the scenario as scenario 1 of a copy of the library
# (<library>.temp/MultiProc/Scenario-<id>/tK/Job-1.ssim); lookups in the library the user opened must use <id> (found 2026-12-02:
# Projection Climate results run side by side found no dependencies and stopped at CO2 fertilization). Takes the functions from
# shared.R without running the file (it needs a SyncroSim run), and resume.R as it is.
# Usage: Rscript tests/unit-run-scenario-id.R
# =============================================================================
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
ok <- 0; bad <- 0
expect <- function(what, cond) { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, "\n") } }
# the definitions of shared.R this test needs, evaluated alone
ex <- parse(file.path(pkg, "src", "shared.R"), keep.source = FALSE)
want <- c("main_library", "job_scenario_id", "run_scenario_id")
for (e in ex) if (is.call(e) && identical(e[[1]], as.name("<-")) && as.character(e[[2]])[1] %in% want) eval(e, globalenv())
expect("shared.R defines job_scenario_id and run_scenario_id", exists("job_scenario_id") && exists("run_scenario_id"))

# ---- the id in a job's path ----
expect("job: forward slashes", identical(job_scenario_id("F:/libs/Dorchester SLR.ssim.temp/MultiProc/Scenario-40/t11885/Job-1.ssim"), 40L))
expect("job: backslashes", identical(job_scenario_id("F:\\libs\\Dorchester SLR.ssim.temp\\MultiProc\\Scenario-1234\\t11885\\Job-1.ssim"), 1234L))
expect("not a job: the library itself", is.na(job_scenario_id("F:/libs/Dorchester SLR.ssim")))
expect("not a job: a library named like a scenario folder", is.na(job_scenario_id("F:/libs/Scenario-40/Dorchester.ssim")))

# ---- run_scenario_id: the job folder's id, not the job copy's 1; main_library: the library the user opened ----
env <- list(LibraryFilePath = "F:/libs/Dorchester SLR.ssim.temp/MultiProc/Scenario-39/t11885/Job-1.ssim")
expect("in a job: the result's own id", identical(run_scenario_id(), 39L))
expect("in a job: the main library", identical(main_library(), "F:/libs/Dorchester SLR.ssim"))

# ---- resume.R: lookups in the main library use the result's id; a call on the job's scenario object is a call on this result ----
.rs <- new.env(); .rs$on <- TRUE; .rs$ok <- TRUE; .rs$files <- character(); .rs$md5 <- new.env(); .rs$written <- character(); .rs$reads <- list()
source(file.path(pkg, "src", "resume.R"))
expect("resume: the record's result is the job folder's id", identical(rs_me(), 39L))
local({ scn <<- structure(list(), class = "FakeScenario"); on.exit(rm(scn, envir = globalenv()))
  ns <- asNamespace("rsyncrosim"); old <- get("scenarioId", ns)
  unlockBinding("scenarioId", ns); assign("scenarioId", function(ssimObject, ...) if (is.null(attr(ssimObject, "sid"))) 1L else attr(ssimObject, "sid"), ns)
  on.exit({ assign("scenarioId", old, ns); lockBinding("scenarioId", ns) }, add = TRUE)
  expect("resume: the job's scenario object (1) is this result", identical(rs_me_local(), 1L))
  s1 <- structure(list(), class = "Scenario", sid = 1L); s9 <- structure(list(), class = "Scenario", sid = 15L)
  expect("resume: a call on the job's scenario is scope scn", identical(rs_scope(s1), "scn"))
  expect("resume: a call on a dependency is scope scenario:<id>", identical(rs_scope(s9), "scenario:15")) })

# ---- dependency_note: what stage 11's failures say about the dependencies found (the lookups stood in for) ----
for (e in ex) if (is.call(e) && identical(e[[1]], as.name("<-")) && as.character(e[[2]])[1] == "dependency_note") eval(e, globalenv())
suppressPackageStartupMessages(library(data.table)); ssimLibrary <- function(...) "lib"
run_dependencies <- function() structure(integer(0), from = "no parent found for result 39")
expect("note: none found says why", identical(dependency_note(), "dependencies found: none (no parent found for result 39)"))
run_dependencies <- function() stop("SyncroSim not reachable")
expect("note: a failed lookup says so", identical(dependency_note(), "dependencies found: none (SyncroSim not reachable)"))
run_dependencies <- function() structure(c(15L, 19L), from = "scenario 36, the one run")
local({ ns <- asNamespace("rsyncrosim"); old <- get("scenario", ns); unlockBinding("scenario", ns)
  assign("scenario", function(...) data.frame(ScenarioId = c(15L, 19L), Name = c("Build ([14] @ 01-Dec)", "Projection Setup ([18] @ 01-Dec)")), ns)
  on.exit({ assign("scenario", old, ns); lockBinding("scenario", ns) })
  expect("note: ids and names, and where they came from", identical(dependency_note(),
    "dependencies found (from scenario 36, the one run): 15 Build ([14] @ 01-Dec); 19 Projection Setup ([18] @ 01-Dec)")) })

cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
