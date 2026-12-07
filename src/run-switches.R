# =============================================================================
# run-switches.R - transitions switched off in a run (tools/new-historical.R and tools/new-projection.R, --off=...)
# =============================================================================
# A sensitivity test of the first-order drivers (user 2026-12-07): the same Build, run with and without land-use change, harvest,
# fire and so on, beside the Climate sensitivity members. Nothing in the Build or the Projection Setup changes: the run scenario gets
# a transition multiplier of 0, of a type of its own (SWITCH_TYPE), for the transition groups switched off. ST-Sim multiplies the
# multipliers of different types, so the 0 holds whatever the pathways, yearly maps and targets say (tried on a Kitsap projection:
# harvest and urbanization, both with targets, went to none).
# --off takes, separated by commas, any transition group of the library by its name (Urbanization, Fire, Ag Contraction: Cropland;
# a name also takes the groups under it, "Name: ...") or a shortcut of defaults/transitions/run-switches.csv (landuse, harvest,
# management, fire, mortality), or all. The table's keep rows are the recovery after a disturbance: all leaves them on, and no
# shortcut may hold them. A group the table does not place is reported, so a family added to the package later is not left on
# unnoticed in a shortcut run (all switches it off: it is every group but the kept ones).
# Plain R below, no SyncroSim (tests/unit-run-switches.R); switch_apply is the one function that writes to a library.
# =============================================================================
SWITCH_TYPE <- "Switched Off"
switch_fail <- function(...) stop(sprintf(...), call. = FALSE)
switch_table <- function(pkg) { x <- utils::read.csv(file.path(pkg, "defaults", "transitions", "run-switches.csv"), stringsAsFactors = FALSE)
  x$Switch <- trimws(x$Switch); x$Group <- trimws(x$Group); x }
# the library's groups an entry names: the group itself and the groups under it ("Entry: ...")
switch_under <- function(entry, groups) groups[tolower(groups) == tolower(entry) | startsWith(tolower(groups), paste0(tolower(entry), ": "))]
# off: the words of --off; groups: the library's transition groups (the per-type groups left out). Returns the groups to switch off,
# the words as recorded on the run, and the groups the table does not place
switch_resolve <- function(off, groups, table) {
  off <- trimws(off); off <- off[nzchar(off)]; groups <- groups[!grepl(" \\[Type\\]$", groups)]
  if (!length(off)) switch_fail("--off names no transition group or shortcut")
  short <- setdiff(unique(table$Switch), "keep"); entries <- function(s) table$Group[table$Switch == s]
  kept <- unique(unlist(lapply(entries("keep"), switch_under, groups)))
  placed <- unique(unlist(lapply(table$Group, switch_under, groups))); unplaced <- setdiff(groups, placed)
  one <- function(w) {
    if (tolower(w) == "all") return(setdiff(groups, kept))
    if (tolower(w) %in% tolower(short)) return(unique(unlist(lapply(entries(short[match(tolower(w), tolower(short))]), switch_under, groups))))
    g <- switch_under(w, groups)
    if (!length(g)) switch_fail("--off: \"%s\" is not a shortcut (%s, all) or a transition group of this library (%s)", w, paste(short, collapse = ", "), paste(sort(groups), collapse = "; "))
    g }
  got <- lapply(off, one); names(got) <- off
  empty <- off[lengths(got) == 0]; if (length(empty)) switch_fail("--off: this library has no transition group for %s", paste(empty, collapse = ", "))
  words <- vapply(off, function(w) if (tolower(w) == "all") "all" else if (tolower(w) %in% tolower(short)) tolower(w) else switch_under(w, groups)[1], "")
  list(groups = sort(unique(unlist(got))), words = unique(unname(words)), unplaced = sort(unplaced), kept = sort(kept)) }
switch_suffix <- function(r) sprintf(" [off: %s]", paste(r$words, collapse = ", "))
switch_describe <- function(r) sprintf(" Transitions switched off in this run (--off=%s; a transition multiplier of 0, type %s): %s.", paste(r$words, collapse = ","), SWITCH_TYPE, paste(r$groups, collapse = "; "))
# the run's own multiplier sheet: the rows its dependencies would have supplied (a scenario's own sheet replaces a dependency's
# whole sheet, so they are copied in) and a 0 for each group switched off
switch_rows <- function(r, existing = NULL) {
  z <- data.frame(TransitionGroupId = r$groups, TransitionMultiplierTypeId = SWITCH_TYPE, Amount = 0, stringsAsFactors = FALSE)
  if (is.null(existing) || !nrow(existing)) return(z)
  e <- as.data.frame(existing, stringsAsFactors = FALSE); e <- e[, !names(e) %in% c("TransitionMultiplierValueId", "ScenarioId"), drop = FALSE]
  e <- e[, vapply(e, function(v) any(!is.na(v)), TRUE), drop = FALSE]; for (k in names(e)) if (is.factor(e[[k]])) e[[k]] <- as.character(e[[k]])
  if ("TransitionMultiplierTypeId" %in% names(e) && any(e$TransitionMultiplierTypeId %in% SWITCH_TYPE)) e <- e[!e$TransitionMultiplierTypeId %in% SWITCH_TYPE, , drop = FALSE]
  for (k in setdiff(names(e), names(z))) z[[k]] <- NA; for (k in setdiff(names(z), names(e))) e[[k]] <- if (nrow(e)) NA else logical(0)
  rbind(e[, names(z), drop = FALSE], z) }

# ---- in a tool (rsyncrosim) ----------------------------------------------------------------------------------------------------
# S: the new run scenario; P: its project; from: its dependencies as scenarios, in priority order (the first with multipliers is the
# one ST-Sim would have used)
switch_plan <- function(P, off, pkg) {   # before the scenario is made: the run's name carries the words
  g <- rsyncrosim::datasheet(P, "stsim_TransitionGroup", lookupsAsFactors = FALSE)$Name
  switch_resolve(strsplit(off, ",", fixed = TRUE)[[1]], g, switch_table(pkg)) }
switch_apply <- function(S, P, r, from) {
  mt <- rsyncrosim::datasheet(P, "stsim_TransitionMultiplierType", lookupsAsFactors = FALSE)
  if (!SWITCH_TYPE %in% mt$Name) rsyncrosim::saveDatasheet(P, data.frame(Name = SWITCH_TYPE), "stsim_TransitionMultiplierType", append = TRUE)
  existing <- NULL
  for (B in from) { x <- suppressWarnings(as.data.frame(rsyncrosim::datasheet(B, "stsim_TransitionMultiplierValue", optional = TRUE, lookupsAsFactors = FALSE))); if (nrow(x)) { existing <- x; break } }
  rows <- switch_rows(r, existing); rsyncrosim::saveDatasheet(S, rows, "stsim_TransitionMultiplierValue")
  cat(sprintf("switched off (%s): %s\n", paste(r$words, collapse = ", "), paste(r$groups, collapse = "; ")))
  if (!is.null(existing)) cat(sprintf("the run's transition multipliers: %d row(s) copied from its dependencies and %d of 0\n", nrow(rows) - length(r$groups), length(r$groups)))
  u <- setdiff(r$unplaced, r$groups)
  if (length(u)) cat(sprintf("note: defaults/transitions/run-switches.csv has no shortcut for: %s (still on in this run)\n", paste(u, collapse = "; ")))
  invisible(r) }
