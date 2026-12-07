# =============================================================================
# new-ensemble.R - make the member Builds of a Build's ensemble (to-do 1, user 2026-12-04; src/ensemble.R)
# =============================================================================
# A Build scenario lists its ensemble's members on its Build > Ensemble page: each member's name and the settings it changes. This
# makes one Build scenario per member, named "<the Build's name> [<member>]": a copy of the Build (its settings, pipeline and
# dependencies) with the member's settings changed and nothing else. The copy's description says what was changed, from what, to
# what. The whole list is checked before any scenario is made (ens_plan): a value outside a setting's choices or range, a member
# that changes nothing, two members that are the same Build, and a setting that would not act stop it in plain words.
# A sheet the Build takes from a dependency (the Carbon Method of a Carbon Assumptions scenario) is copied into the member with the
# change, since a scenario's own sheet replaces its dependency's.
# Run the Build itself first: a member Build copies every stage its change does not reach from the Build's result (src/resume.R).
# Usage: Rscript tools/new-ensemble.R <library.ssim> --build=<Build scenario id> [--dry-run] [--replace] [--run] [--members=<file.csv> | --set=<name>]
#   --build     the Build scenario (not a result) whose Ensemble page holds the members
#   --dry-run   check the list and print what would be made; the library is only read
#   --replace   delete an existing member scenario of the same name first (its results go with it)
#   --run       run each member Build after making it, one after another, and print which stages ran and which were copied
#   --members   take the list from a CSV (columns Member, Setting, Value) instead of the Ensemble page
#   --set       take the list from a named set of defaults/ensemble/member-sets.csv (--set="Forest stand age and cover"): its members that differ
#               from this Build, as the page's Add this set gives them
# Do not use on a library while a run is active in it.
# =============================================================================
suppressPackageStartupMessages({ library(rsyncrosim); library(data.table) })
a <- commandArgs(TRUE); opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), a, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
pos <- a[!grepl("^--", a)]; if (!length(pos)) stop("usage: Rscript tools/new-ensemble.R <library.ssim> --build=<Build scenario id> [--dry-run] [--replace] [--run] [--members=<file.csv>]")
here <- tryCatch(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE)))), error = function(e) "tools")
pkg <- normalizePath(file.path(here, ".."), winslash = "/"); source(file.path(pkg, "src", "ensemble.R"))
dry <- "--dry-run" %in% a; f <- normalizePath(pos[1], winslash = "/")
L <- ssimLibrary(f); sc <- as.data.table(scenario(L, summary = TRUE))
bid <- as.integer(opt("build", NA)); if (is.na(bid)) stop("--build=<id>: the Build scenario whose Ensemble page lists the members")
if (!bid %in% sc$ScenarioId) stop(sprintf("the library has no scenario %d", bid))
if (sc[ScenarioId == bid, IsResult] == "Yes") stop(sprintf("scenario %d is a result: give the Build scenario it was run from (%s)", bid, sc[ScenarioId == bid, ParentId]))
B <- scenario(L, bid); bname <- sc[ScenarioId == bid, Name]; P <- rsyncrosim::project(L, sc[ScenarioId == bid, ProjectId])
sheet_of <- function(S, name) tryCatch(suppressWarnings(as.data.table(datasheet(S, paste0("lucasCore_", name), optional = TRUE, lookupsAsFactors = FALSE))), error = function(e) data.table())   # (a sheet the library's package version lacks: no rows)
deps <- tryCatch({ d <- dependency(B); as.integer(if (is.data.frame(d)) d[[intersect(c("ScenarioId", "Id", "scenarioId"), names(d))[1]]] else d) }, error = function(e) integer()); deps <- deps[!is.na(deps)]

# the library file, read only: a list column is held as its value there (rsyncrosim returns its label)
sql <- function(q) { con <- DBI::dbConnect(RSQLite::SQLite(), f, flags = RSQLite::SQLITE_RO); on.exit(DBI::dbDisconnect(con)); DBI::dbGetQuery(con, q) }
stored <- function(id, sheet, column) tryCatch({ x <- sql(sprintf("select \"%s\" as v from \"lucasCore_%s\" where ScenarioId = %d", column, sheet, id)); if (nrow(x)) as.numeric(x$v[1]) else NULL }, error = function(e) NULL)
# what the Build has for a setting: its own row, else the first dependency that holds the sheet, else blank (the package default)
base <- function(sheet, column) { for (id in c(bid, deps)) { v <- stored(id, sheet, column); if (!is.null(v)) return(v) }; NA_real_ }

S <- ens_settings(pkg)
if (!is.na(opt("members", NA)) && !is.na(opt("set", NA))) stop("give --members or --set, not both")
rows <- if (!is.na(opt("members", NA))) utils::read.csv(opt("members", NA), stringsAsFactors = FALSE) else if (!is.na(opt("set", NA))) ens_set(pkg, opt("set", NA), S, base) else sheet_of(B, "EnsembleMember")
if (!is.na(opt("set", NA)) && !nrow(rows)) stop(sprintf("the Build already has every alternative of the set \"%s\": no member to make", opt("set", NA)))
if (is.na(opt("members", NA)) && is.na(opt("set", NA)) && !nrow(rows) && !"lucasCore_EnsembleMember" %in% sql("select name from sqlite_master where type = 'table'")$name)
  stop("this library has no Ensemble page yet (it was made with an earlier lucasCore): update it, or give the list with --members=<file.csv>")
plan <- ens_plan(rows, S, base)

cat(sprintf("Build \"%s\" [%d]: %d member%s, %d Builds in the ensemble with the Build itself\n", bname, bid, length(plan), if (length(plan) == 1) "" else "s", length(plan) + 1))
for (m in plan) { nm <- ens_scenario_name(bname, m$name); cat(sprintf("  %s%s\n", nm, if (nrow(sc[Name == nm & IsResult == "No"])) "   (exists)" else ""))
  cat(sprintf("      %s: %s   (the Build has %s)\n", m$changes$Label, m$changes$ValueLabel, m$changes$FromLabel), sep = "") }
if (!nrow(sc[ParentId %in% bid & IsResult == "Yes"])) cat("note: the Build has no result yet. Run it first, so the members copy the stages their change does not reach\n")
if (dry) { cat("dry run: nothing was made\n"); quit(save = "no", status = 0) }

made <- integer()
for (m in plan) { nm <- ens_scenario_name(bname, m$name); old <- sc[Name == nm & IsResult == "No", ScenarioId]
  if (length(old)) { if (!"--replace" %in% a) stop(sprintf("scenario \"%s\" exists (use --replace); members made so far: %s", nm, paste(made, collapse = ", ")))
    for (i in old) delete(L, scenario = i, force = TRUE) }
  M <- scenario(P, nm, sourceScenario = B)
  # a member is not itself an ensemble: the copy does not keep the list
  if (nrow(sheet_of(M, "EnsembleMember"))) tryCatch(delete(M, datasheet = "lucasCore_EnsembleMember", force = TRUE), error = function(e) cat(sprintf("note: the copy keeps the member list (%s)\n", conditionMessage(e))))
  for (sh in unique(m$changes$Sheet)) { x <- sheet_of(M, sh)
    if (!nrow(x)) for (id in deps) { d <- sheet_of(scenario(L, id), sh); if (nrow(d)) { x <- d; break } }   # (a dependency's sheet: copied whole, as the member's own replaces it)
    ch <- m$changes[m$changes$Sheet == sh, ]; x <- as.data.frame(x)[, setdiff(names(x), c("ScenarioId", "ProjectId", paste0(sh, "Id"))), drop = FALSE]
    if (!nrow(x)) x <- as.data.frame(setNames(as.list(rep(NA, nrow(ch))), ch$Column))
    for (i in seq_len(nrow(ch))) x[[ch$Column[i]]] <- if (S$integer[S$Key == ch$Key[i]]) as.integer(ch$Value[i]) else ch$Value[i]
    saveDatasheet(M, x, paste0("lucasCore_", sh))
    for (i in seq_len(nrow(ch))) { v <- stored(scenarioId(M), sh, ch$Column[i])   # read back from the file: the value the stages will get
      if (is.null(v) || is.na(v) || v != ch$Value[i]) stop(sprintf("member \"%s\": %s was not saved as %s (the library holds %s)", m$name, ch$Label[i], ens_num(ch$Value[i]), if (is.null(v)) "nothing" else ens_num(v))) } }
  description(M) <- ens_describe(m, bname, bid); made <- c(made, scenarioId(M))
  cat(sprintf("made \"%s\" [%d]\n", nm, scenarioId(M))) }

if ("--run" %in% a) for (id in made) { M <- scenario(L, id); t0 <- Sys.time(); cat(sprintf("running [%d] %s ...\n", id, name(M)))
  R <- tryCatch(run(M), error = function(e) { cat(sprintf("  failed: %s\n", conditionMessage(e))); NULL }); if (is.null(R)) next
  st <- sheet_of(R, "OutputBuildStage")
  cat(sprintf("  %.1f min; ran: %s; copied: %s\n", as.numeric(Sys.time() - t0, units = "mins"), paste(st[Status == "Ran", Stage], collapse = ", "), paste(st[Status != "Ran", Stage], collapse = ", "))) }
cat(paste(made, collapse = ","), "\n")
