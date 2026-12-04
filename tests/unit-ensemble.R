# =============================================================================
# unit-ensemble.R - the Build ensemble's member list (src/ensemble.R): the catalogue of settings against package.xml, and the
#                   checks on a list before any member Build is made
# =============================================================================
# Plain R, no SyncroSim. Usage: Rscript tests/unit-ensemble.R
# =============================================================================
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
source(file.path(pkg, "src", "ensemble.R"))
ok <- 0; bad <- 0
expect <- function(what, cond) { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, "\n") } }
says <- function(expr, pattern) { r <- tryCatch({ force(expr); "" }, error = function(e) conditionMessage(e)); nzchar(r) && grepl(pattern, r) }
rows <- function(...) { a <- list(...); data.frame(Member = vapply(a, `[[`, "", 1), Setting = vapply(a, `[[`, "", 2), Value = vapply(a, function(x) as.numeric(x[[3]]), 1), stringsAsFactors = FALSE) }

# ---- the catalogue ----
S <- ens_settings(pkg)
expect("catalogue: every setting names a sheet and column of package.xml (ens_settings stops otherwise)", nrow(S) >= 10)
expect("catalogue: every setting has a label, a page and a note", all(nzchar(S$Label) & !is.na(S$Page) & !is.na(S$Note)))
expect("catalogue: a list has at least two choices", all(vapply(S$choices[S$Type == "list"], nrow, 1L) >= 2))
expect("catalogue: a number has a range", all(!is.na(S$min[S$Type == "number"]) & S$min[S$Type == "number"] < S$max[S$Type == "number"]))
expect("catalogue: only the two current dead organic matter methods are offered", identical(S$choices[[match("DeadOrganicMatterModel", S$Key)]]$code, c(4, 3)))
expect("catalogue: the forest type map offers every map", nrow(S$choices[[match("ForestTypeMap", S$Key)]]) == 4)
rq <- S$Requires[!is.na(S$Requires)]
expect("catalogue: what a setting requires is a setting and one of its choices", all(vapply(rq, function(t) { q <- ens_requires(t); q$key %in% S$Key && q$value %in% S$choices[[match(q$key, S$Key)]]$code }, TRUE)))
expect("catalogue: the stage that reads each sheet is a Build stage (the sheet is an Input of a transformer)", {
  x <- xml2::read_xml(file.path(pkg, "package.xml")); all(vapply(unique(S$Sheet), function(s) length(xml2::xml_find_all(x, sprintf("//transformer/dataSheet[@name='%s'][@type='Input']", s))) > 0, TRUE)) })

# ---- a list that can be made ----
base <- function(sheet, column) if (column == "ForestTypeMap") 1 else NA_real_
P <- ens_plan(rows(list("TreeMap ages", "StandAgeSource", 2), list("USFS types", "ForestTypeMap", 2),
                   list("Low forest", "ForestDefinition", 2), list("Low forest", "CanopyThreshold", 25)), S, base)
expect("plan: one entry per member, in the order of the list", identical(vapply(P, function(p) p$name, ""), c("TreeMap ages", "USFS types", "Low forest")))
expect("plan: a member of two settings holds both", nrow(P[[3]]$changes) == 2 && all(P[[3]]$changes$Sheet == "ForestCoverOptions"))
expect("plan: a value in the page's words", grepl("TreeMap", P[[1]]$changes$ValueLabel) && grepl("USFS", P[[2]]$changes$ValueLabel) && P[[3]]$changes$ValueLabel[2] == "25")
expect("plan: what the Build has, from the Build or else the package default", grepl("LANDFIRE", P[[2]]$changes$FromLabel) && grepl("NASA CMS", P[[1]]$changes$FromLabel))
d <- ens_describe(P[[3]], "P26 Build", 12)
expect("description: the member, its Build and each change from what to what", grepl("Low forest", d) && grepl("P26 Build", d) && grepl("\\[12\\]", d) && grepl("threshold.*: 25", d) && grepl("the Build has", d))
expect("description: one line with no double quote (rsyncrosim passes it to the console as an argument)", !grepl("[\"\n]", d))
expect("refused: a member name with a double quote or a bracket", says(ens_plan(rows(list("a \"b\"", "ForestTypeMap", 2)), S), "double quote") && says(ens_plan(rows(list("a [b]", "ForestTypeMap", 2)), S), "square bracket"))
expect("name: the Build's name with the member", ens_scenario_name("P26 Build", "Low forest") == "P26 Build [Low forest]")

# ---- lists that cannot ----
expect("refused: an empty list", says(ens_plan(rows()[0, ], S), "no members"))
expect("refused: a line with no member name", says(ens_plan(rows(list(" ", "ForestTypeMap", 2)), S), "no member name"))
expect("refused: a setting the catalogue does not have", says(ens_plan(rows(list("a", "Resolution", 30)), S), "not a setting"))
expect("refused: a value that is not a choice, with the choices", says(ens_plan(rows(list("a", "ForestTypeMap", 9)), S), "not a choice.*USFS"))
expect("refused: a method no longer offered", says(ens_plan(rows(list("a", "DeadOrganicMatterModel", 1)), S), "not a choice"))
expect("refused: a number outside its range", says(ens_plan(rows(list("a", "UnknownPercentile", 100)), S), "from 1 to 99"))
expect("refused: a fraction where a whole number is needed", says(ens_plan(rows(list("a", "UnknownPercentile", 62.5)), S), "whole number"))
expect("refused: no value", says(ens_plan(data.frame(Member = "a", Setting = "ForestTypeMap", Value = NA), S), "no value"))
expect("refused: a setting twice in one member", says(ens_plan(rows(list("a", "ForestTypeMap", 2), list("a", "ForestTypeMap", 3)), S), "twice"))
expect("refused: a member that changes nothing", says(ens_plan(rows(list("a", "ForestTypeMap", 1)), S, base), "changes nothing"))
expect("refused: two members that are the same Build", says(ens_plan(rows(list("a", "ForestTypeMap", 2), list("b", "ForestTypeMap", 2)), S, base), "same changes"))
expect("refused: a canopy threshold while forest is NLCD alone", says(ens_plan(rows(list("a", "CanopyThreshold", 25)), S, base), "acts only when"))
expect("allowed: a canopy threshold when the Build itself uses tree canopy cover",
       length(ens_plan(rows(list("a", "CanopyThreshold", 25)), S, function(sheet, column) if (column == "ForestDefinition") 2 else NA_real_)) == 1)
expect("allowed: a share that is a fraction", length(ens_plan(rows(list("a", "ForestDefinition", 2), list("a", "CellShare", 0.25)), S, base)) == 1)

cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
