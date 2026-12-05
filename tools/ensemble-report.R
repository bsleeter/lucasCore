# =============================================================================
# ensemble-report.R - what each Build of an ensemble starts the model with, side by side (to-do 1; src/ensemble.R)
# =============================================================================
# For a Build scenario and its member Builds (the scenarios named "<the Build's name> [<member>]", tools/new-ensemble.R), this reads
# the newest finished result of each and prints one line per Build: starting carbon in all and by pool, forest area, forest mean
# age and the forest's mean carbon per hectare. The last lines give the lowest and highest of each and the spread as a percentage
# of the Build's own value. A member with no finished result is named and left out.
# The library is only read (it can be open in Studio, but not while a run is writing the results being read).
# Usage: Rscript tools/ensemble-report.R <library.ssim> --build=<Build scenario id> [--out=<file.csv>]
# =============================================================================
a <- commandArgs(TRUE); opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), a, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
pos <- a[!grepl("^--", a)]; if (!length(pos)) stop("usage: Rscript tools/ensemble-report.R <library.ssim> --build=<Build scenario id> [--out=<file.csv>]")
here <- tryCatch(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE)))), error = function(e) "tools")
pkg <- normalizePath(file.path(here, ".."), winslash = "/"); source(file.path(pkg, "src", "ensemble.R"))
f <- normalizePath(pos[1], winslash = "/"); bid <- as.integer(opt("build", NA)); if (is.na(bid)) stop("--build=<id>: the Build scenario of the ensemble")
con <- DBI::dbConnect(RSQLite::SQLite(), f, flags = RSQLite::SQLITE_RO); sql <- function(q, ...) DBI::dbGetQuery(con, sprintf(q, ...))
sc <- sql("select s.ScenarioId, s.Name, s.ProjectId, r.ScenarioId as ParentId from core_Scenario s left join core_ScenarioResult r on r.ResultId = s.ScenarioId")
if (!bid %in% sc$ScenarioId) stop(sprintf("the library has no scenario %d", bid))
if (!is.na(sc$ParentId[sc$ScenarioId == bid])) stop(sprintf("scenario %d is a result: give the Build scenario it was run from (%d)", bid, sc$ParentId[sc$ScenarioId == bid]))
bname <- sc$Name[sc$ScenarioId == bid]; par <- sc[is.na(sc$ParentId) & sc$ProjectId == sc$ProjectId[sc$ScenarioId == bid], ]
mem <- par[startsWith(par$Name, paste0(bname, " [")) & endsWith(par$Name, "]"), ]
ids <- c(bid, mem$ScenarioId); labels <- c(sprintf("%s (the Build)", bname), sub("\\]$", "", substring(mem$Name, nchar(bname) + 3)))
classes <- sql("select StateClassId, Name, Id from stsim_StateClass")
# cells and mean age by state class from a result's own starting maps, as the last stage left them. Stage 5's State Class Summary is
# not used for this: stage 6 writes the age map again where a cut or fire dates a stand, which is where a member's age setting acts
map_ages <- function(r) { ic <- sql("select StateClassFileName, AgeFileName from stsim_InitialConditionsSpatial where ScenarioId = %d", r)
  p <- file.path(paste0(f, ".data"), sprintf("Scenario-%d", r), "stsim_InitialConditionsSpatial", c(ic$StateClassFileName[1], ic$AgeFileName[1]))
  if (!nrow(ic) || anyNA(p) || !all(file.exists(p))) return(NULL)
  s <- terra::values(terra::rast(p[1]))[, 1]; g <- terra::values(terra::rast(p[2]))[, 1]; ok <- !is.na(s) & !is.na(g)
  z <- stats::aggregate(g[ok], list(Id = s[ok]), function(v) c(length(v), mean(v)))
  data.frame(StateClassId = classes$StateClassId[match(z$Id, classes$Id)], Cells = z$x[, 1], MeanAge = z$x[, 2]) }
# the newest result of a scenario whose nine Build stages all finished
finished <- function(id) { r <- sort(sc$ScenarioId[sc$ParentId %in% id], decreasing = TRUE)
  for (x in r) if (sql("select count(*) n from lucasCore_OutputBuildStage where ScenarioId = %d", x)$n >= 9 && sql("select count(*) n from lucasCore_OutputInitialStockSummary where ScenarioId = %d", x)$n > 0) return(x)
  NA_integer_ }
out <- list(); used <- integer()
for (i in seq_along(ids)) { r <- finished(ids[i])
  if (is.na(r)) { cat(sprintf("left out: %s [%d] has no finished result\n", labels[i], ids[i])); next }
  ha <- sql("select CellArea from stsim_InitialConditionsSpatialProperties where ScenarioId = %d", r)$CellArea
  if (!length(ha) || is.na(ha[1])) { cat(sprintf("left out: result %d of %s has no grid row\n", r, labels[i])); next }
  ages <- map_ages(r); if (is.null(ages)) { cat(sprintf("note: result %d of %s has no state class and age maps on disk, so its forest age is blank\n", r, labels[i])); ages <- data.frame(StateClassId = integer(), Cells = integer(), MeanAge = numeric()) }
  out[[labels[i]]] <- ens_measures(sql("select StateClassId, Cells, Live, Dom, Soil from lucasCore_OutputInitialStockSummary where ScenarioId = %d", r), ages, classes, ha[1]); used <- c(used, r) }
DBI::dbDisconnect(con)
if (!length(out) || names(out)[1] != labels[1]) stop("the Build itself has no finished result: run it first")
rep <- ens_report(out); names(rep) <- c("Member", unname(ENS_MEASURES))
cat(sprintf("Build \"%s\" [%d]: %d of %d Builds of the ensemble have a finished result (results %s)\n\n", bname, bid, length(out), length(ids), paste(used, collapse = ", ")))
show <- rep; show[-1] <- lapply(show[-1], function(v) formatC(v, format = "f", digits = 1, big.mark = ",")); print(show, row.names = FALSE, right = FALSE)
if (!is.na(opt("out", NA))) { utils::write.csv(rep, opt("out", NA), row.names = FALSE); cat(sprintf("\nwritten: %s\n", opt("out", NA))) }
