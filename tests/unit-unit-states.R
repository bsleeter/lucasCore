# =============================================================================
# unit-unit-states.R - the states of every strata unit (defaults/strata/unit-states.csv, made by tools/make_unit_states.R), no SyncroSim
# =============================================================================
# The Build Options page lists the tertiary units in the study area's states from this table. Checks that it covers the national unit
# list, that its codes are state FIPS, and a few units whose states are known. Usage: Rscript tests/unit-unit-states.R
# =============================================================================
suppressPackageStartupMessages(library(data.table))
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
ok <- 0; bad <- 0
expect <- function(what, cond, detail = "") { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, detail, "\n") } }
u <- fread(file.path(pkg, "defaults", "strata", "unit-states.csv"), colClasses = c(Id = "numeric", States = "character"))
ul <- fread(file.path(pkg, "defaults", "library", "project", "stsim_SecondaryStratum.csv"))
idc <- intersect(c("ID", "Id"), names(ul))[1]
expect("one row per unit, no unit twice", !anyDuplicated(u$Id))
expect("every unit of the tertiary-capable sources (8-17) in the national list has its states",
       all(ul[[idc]][ul[[idc]] %/% 1e8 %in% 8:17] %in% u$Id), sprintf("%d missing", sum(!ul[[idc]][ul[[idc]] %/% 1e8 %in% 8:17] %in% u$Id)))
codes <- unlist(strsplit(u$States[u$States != "*"], ";", fixed = TRUE))
expect("states are 2-digit FIPS codes (Alaska's HUCs and the like keep their own)", all(grepl("^[0-9]{2}$", codes)) && all(as.integer(codes) %in% 1:78))
expect("a state is in its own state", u[Id == 2e8 + 37, States] == "37")
expect("a county is in its state (Dare County, North Carolina)", u[Id == 3e8 + 37055, States] == "37")
expect("a source's fill unit is in every state (Not National Wildlife Refuge System land)", u[Id == 11e8 + 99999 | Id == 11e8 + 9999, all(States == "*")] && u[Id %/% 1e8 == 11, any(States == "*")])
expect("Federal Lands' few classes are in every state", u[Id %/% 1e8 == 8, all(States == "*")])
cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
