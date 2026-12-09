# =============================================================================
# iteration-stock-maps.R - a run on a Build keeps the stock type maps of every iteration, every year
# =============================================================================
# A projection starts each of its iterations from the same iteration of the historical run (Projection Start, stage 9), which needs
# that run's stock type maps by iteration in its last year; and the spread between iterations at any year is the spatial uncertainty
# of a run with draws. ST-Sim writes those maps when Stock-Flow Output has the maps of every iteration on (SpatialOutputST), for the
# stock groups the output filter marks (Spatial). User 2026-12-09: on for every run, every year (no dependence on the length of a
# run, nothing to set on a run made by hand in Studio), for the stock types only: the summary groups (Biomass: Total, Total
# Ecosystem, ...) are sums of the types and stay with the maps averaged over iterations.
# The package defaults carry this (defaults/stockflow/stsim_OutputOptionsStockFlow.csv and stsim_OutputFilterStocks.csv); the Build's
# last stage calls iteration_stock_output() so a Build on a Stock-Flow Definitions scenario made before it gets the same. Options
# that already have the maps on are left as they are, with their filter.
#   so  the Stock-Flow Output options as read (one row; none = nothing to change)
#   fs  the stock output filter as read (StockGroupId by name, Summary, Spatial, AvgSpatial)
# Returns list(changed, options, filter): the two sheets to save when changed (keys and all-blank columns dropped).
# =============================================================================
iteration_stock_yes <- function(v) !is.na(v) & as.character(v) %in% c("TRUE", "Yes", "-1", "1")
iteration_stock_output <- function(so, fs) {
  so <- as.data.frame(so, stringsAsFactors = FALSE); fs <- as.data.frame(fs, stringsAsFactors = FALSE)
  so <- so[, setdiff(names(so), c("OutputOptionsStockFlowId", "ScenarioId")), drop = FALSE]; fs <- fs[, setdiff(names(fs), c("OutputFilterStocksId", "ScenarioId")), drop = FALSE]
  if (!nrow(so) || !nrow(fs) || ("SpatialOutputST" %in% names(so) && iteration_stock_yes(so$SpatialOutputST[1]))) return(list(changed = FALSE, options = so, filter = fs))
  so <- so[1, !vapply(so, function(v) all(is.na(v) | !nzchar(as.character(v))), TRUE), drop = FALSE]
  so$SpatialOutputST <- TRUE; so$SpatialOutputSTTimesteps <- 1L
  # the stock types the averages map: the summary groups stay with the averages
  fs$Spatial <- endsWith(as.character(fs$StockGroupId), " [Type]") & iteration_stock_yes(fs$AvgSpatial)
  for (k in intersect(c("Summary", "AvgSpatial"), names(fs))) fs[[k]] <- iteration_stock_yes(fs[[k]])
  list(changed = TRUE, options = so, filter = fs) }
