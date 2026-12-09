# unit-iteration-stock-maps.R - stock type maps of every iteration, every year (src/iteration-stock-maps.R and the package defaults). Plain R.
# Run: Rscript tests/unit-iteration-stock-maps.R
here <- tryCatch(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE)))), error = function(e) "tests")
source(file.path(here, "..", "src", "iteration-stock-maps.R"))
n <- 0L; ok <- function(what, cond) { n <<- n + 1L; if (!isTRUE(cond)) stop("FAIL: ", what); cat("pass:", what, "\n") }
rd <- function(f) read.csv(file.path(here, "..", "defaults", "stockflow", f), stringsAsFactors = FALSE, na.strings = "")
def <- rd("stsim_OutputOptionsStockFlow.csv"); fil <- rd("stsim_OutputFilterStocks.csv"); mem <- rd("stsim_StockTypeGroupMembership.csv")
SUMMARY <- c("Biomass: Total", "DOM: Deadwood", "DOM: Litter", "DOM: Soil", "Total Ecosystem")
# the package defaults
ok("defaults: the maps of every iteration are on, every year", identical(def$SpatialOutputST, "Yes") && def$SpatialOutputSTTimesteps == 1L)
ok("defaults: the averaged maps stay on, every year", identical(def$AvgSpatialOutputST, "Yes") && def$AvgSpatialOutputSTTimesteps == 1L)
ok("defaults: the flow maps of every iteration stay off", is.na(def$SpatialOutputFL))
it <- fil$StockGroupId[fil$Spatial == "Yes"]; av <- fil$StockGroupId[fil$AvgSpatial == "Yes"]
ok("defaults: 16 stock types have maps of every iteration", length(it) == 16L && all(endsWith(it, " [Type]")))
ok("defaults: the averages map those and five summary groups", setequal(av, c(it, SUMMARY)))
# every stock type that belongs to Total Ecosystem (what a run starts from) is among them
if (all(c("StockTypeId", "StockGroupId") %in% names(mem))) { te <- unique(mem$StockTypeId[mem$StockGroupId == "Total Ecosystem"])
  ok("defaults: every stock type of Total Ecosystem is mapped by iteration", length(te) > 0 && all(paste0(te, " [Type]") %in% it)) }
# a library whose definitions were made before: as read, the maps off and the old filter (Spatial = AvgSpatial)
old_o <- data.frame(OutputOptionsStockFlowId = 7L, ScenarioId = 3L, SummaryOutputST = TRUE, SummaryOutputSTTimesteps = 1L, SpatialOutputST = NA, SpatialOutputSTTimesteps = 1L, SpatialOutputFL = NA, AvgSpatialOutputST = TRUE, AvgSpatialOutputSTTimesteps = 1L)
old_f <- data.frame(OutputFilterStocksId = seq_len(nrow(fil)), ScenarioId = 3L, StockGroupId = fil$StockGroupId, Summary = TRUE, Spatial = fil$AvgSpatial == "Yes", AvgSpatial = fil$AvgSpatial == "Yes")
r <- iteration_stock_output(old_o, old_f)
ok("earlier definitions: switched on, every year", r$changed && isTRUE(r$options$SpatialOutputST) && r$options$SpatialOutputSTTimesteps == 1L)
ok("earlier definitions: the other options stay, blank columns and keys dropped", isTRUE(r$options$AvgSpatialOutputST) && !any(c("SpatialOutputFL", "ScenarioId", "OutputOptionsStockFlowId") %in% names(r$options)))
ok("earlier definitions: the filter becomes the package's", setequal(r$filter$StockGroupId[r$filter$Spatial], it) && setequal(r$filter$StockGroupId[r$filter$AvgSpatial], av) && all(r$filter$Summary) && !"ScenarioId" %in% names(r$filter))
r <- iteration_stock_output(def, fil); ok("the package defaults: nothing to change", !r$changed)
for (v in list(TRUE, "Yes", -1L)) { on <- old_o; on$SpatialOutputST <- v; on$SpatialOutputSTTimesteps <- 5L; r <- iteration_stock_output(on, old_f)
  ok(sprintf("already on (%s): options and filter left as set", format(v)), !r$changed && r$options$SpatialOutputSTTimesteps == 5L && sum(r$filter$Spatial) == 21L) }
off <- old_o; off$SpatialOutputST <- FALSE; ok("set to off: switched on", iteration_stock_output(off, old_f)$changed)
ok("no options or no filter in the scenario: nothing to change", !iteration_stock_output(old_o[0, ], old_f)$changed && !iteration_stock_output(old_o, old_f[0, ])$changed)
cat(sprintf("\n%d checks passed\n", n))
