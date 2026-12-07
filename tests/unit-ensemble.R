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
expect("catalogue: the soil carbon target is a percentage from 25 to 200", identical(c(S$min[S$Key == "SoilTargetPercent"], S$max[S$Key == "SoilTargetPercent"]), c(25, 200)) && !S$integer[S$Key == "SoilTargetPercent"])
expect("catalogue: the spin-up fire return interval is replacement fire, or replacement and mixed-severity fire", identical(S$choices[[match("SpinupFireInterval", S$Key)]]$code, c(1, 2)) && grepl("mixed", S$choices[[match("SpinupFireInterval", S$Key)]]$label[2]))
expect("plan: a member with a lower soil target and the shorter fire interval, both on the Carbon Method sheet", {
  p <- ens_plan(rows(list("Low soil, mixed fire", "SoilTargetPercent", 80), list("Low soil, mixed fire", "SpinupFireInterval", 2)), S); all(p[[1]]$changes$Sheet == "CarbonOptions") && p[[1]]$changes$ValueLabel[1] == "80" })
expect("refused: a soil target outside 25 to 200 percent", says(ens_plan(rows(list("a", "SoilTargetPercent", 10)), S), "from 25 to 200"))
GROUPS <- c("Forest Extent", "Forest Type", "Forest Stand Age", "Site Productivity and Stocking", "Carbon Assumptions", "Growth Responses", "Respiration Responses", "Sampling Error")
expect("catalogue: every setting is in a group of the page, the groups in the page's order and each in one run of rows", !anyNA(S$Group) && identical(unique(S$Group), GROUPS) && identical(rle(S$Group)$values, GROUPS))
expect("catalogue: every setting has a default to show: package.xml's, the catalogue's value, or words for one that is off by default",
       all(!is.na(S$default) | (!is.na(S$Default) & is.na(suppressWarnings(as.numeric(S$Default)))) | !is.na(S$DefaultIf)) && all(S$default[S$Type == "list" & is.na(S$DefaultIf) & !is.na(S$default)] %in% unlist(lapply(which(S$Type == "list"), function(i) S$choices[[i]]$code))))
expect("catalogue: a blank stands for the stated default (75th percentile, 100 percent, Q10 2.65, 2 and 1), and a number's default is inside its range",
       identical(S$default[match(c("UnknownPercentile", "CanopyThreshold", "CellShare", "SoilTargetPercent", "LitterQ10", "DeadWoodQ10", "SoilQ10"), S$Key)], c(75, 10, 0.5, 100, 2.65, 2, 1)) &&
       all(with(S[S$Type == "number" & !is.na(S$default), ], default >= min & default <= max)))
expect("catalogue: the wetland Q10s are settings too, on the Wetland Options sheet: litter and soil (1.5) and methane (2.57), among the Respiration Responses", {
  w <- S[S$Key %in% c("WetlandSoilQ10", "WetlandForestSoilQ10", "WetlandMethaneQ10"), ]; nrow(w) == 3 && all(w$Sheet == "WetlandOptions") && setequal(w$Column, c("SoilQ10", "ForestedSoilQ10", "MethaneQ10")) && setequal(w$default, c(1.5, 2, 2.57)) && all(w$Group == "Respiration Responses") })
expect("catalogue: soil carbon left alone follows the carbon method, so it has no fixed default: a member's soil choice is always written", {
  i <- match("SoilCarbonModel", S$Key); q <- strsplit(S$DefaultIf[i], "[=:|]")[[1]]
  is.na(S$default[i]) && q[1] == "DeadOrganicMatterModel" && as.numeric(q[2]) %in% S$choices[[match(q[1], S$Key)]]$code && all(as.numeric(q[3:4]) %in% S$choices[[i]]$code) && sum(!is.na(S$DefaultIf)) == 1 })
expect("catalogue: the CO2 response is a Growth Responses setting on the Build's Climate Options, blank by default (each Projection Climate scenario's choice), with the four series as choices", {
  i <- match("Co2Series", S$Key); S$Sheet[i] == "ClimateOptions" && S$Group[i] == "Growth Responses" && is.na(S$default[i]) && identical(S$choices[[i]]$label, c("None", "Low", "Central", "High")) &&
    ens_plan(rows(list("CO2 high", "Co2Series", 4), list("No CO2", "Co2Series", 1)), S)[[1]]$changes$ValueLabel == "High" })
expect("stage 11 takes the Build's CO2 series when it sets one, leaves the page's betas table out then, and stage 7 does not read the column", {
  s11 <- paste(readLines(file.path(pkg, "src/11-projection-climate.R"), warn = FALSE), collapse = "\n"); s7 <- paste(readLines(file.path(pkg, "src/7-climate-multipliers.R"), warn = FALSE), collapse = "\n")
  e <- new.env(); sys.source(file.path(pkg, "src/co2.R"), e); a <- e$co2_series_pick(3L, NA); b <- e$co2_series_pick(3L, 4L); d <- e$co2_series_pick(NA, "None")
  a$series == "Central" && !a$build && b$series == "High" && b$build && b$page == "Central" && d$series == "None" && d$page == "Central" &&
    grepl('read_ds("ClimateOptions", cols = "Co2Series")', s11, fixed = TRUE) && grepl("co2_pick$build && co2_pick$page != co2_choice", s11, fixed = TRUE) && !grepl('read_ds("ClimateOptions")', s7, fixed = TRUE) })
expect("the page's card for this Build reads a sheet the Build takes from a dependency, and copies that row into the Build before a change", {
  ui <- paste(readLines(file.path(pkg, "ui/EnsembleView.cs"), warn = FALSE), collapse = "\n")
  grepl("foreach (Scenario d in this.Scenario.Dependencies)", ui, fixed = TRUE) && grepl("DataSheet ds = SourceSheet(s, out from)", ui, fixed = TRUE) && grepl("Write(ds, n, r[c])", ui, fixed = TRUE) })
expect("the page's card for this Build writes a value to the sheet of the page it belongs to", {
  ui <- paste(readLines(file.path(pkg, "ui/EnsembleView.cs"), warn = FALSE), collapse = "\n")
  grepl('this.Scenario.GetDataSheet("lucasCore_" + st.Sheet)', ui, fixed = TRUE) && grepl("Write(ds, st.Column, val)", ui, fixed = TRUE) && grepl("v => SetBuild(st, v)", ui, fixed = TRUE) })
expect("the page shows the groups, the default beside a number and bold off the default, and has no \"as the Build\"", {
  ui <- paste(readLines(file.path(pkg, "ui/EnsembleView.cs"), warn = FALSE), collapse = "\n")
  grepl('Group = at(row, "Group")', ui, fixed = TRUE) && grepl('at(row, "Default")', ui, fixed = TRUE) && grepl("package default: ", ui, fixed = TRUE) && grepl("Off(v, dflt) ? FontStyle.Bold", ui, fixed = TRUE) && !grepl("as the Build", ui, fixed = TRUE) })
rq <- S$Requires[!is.na(S$Requires)]
expect("catalogue: what a setting requires is a setting and one of its choices", all(vapply(rq, function(t) { q <- ens_requires(t); q$key %in% S$Key && q$value %in% S$choices[[match(q$key, S$Key)]]$code }, TRUE)))
expect("catalogue: the stage that reads each sheet is a Build stage (the sheet is an Input of a transformer)", {
  x <- xml2::read_xml(file.path(pkg, "package.xml")); all(vapply(unique(S$Sheet), function(s) length(xml2::xml_find_all(x, sprintf("//transformer/dataSheet[@name='%s'][@type='Input']", s))) > 0, TRUE)) })

# ---- a list that can be made ----
# a Build with the settings the package had before 2026-12-07 (EVT types, NASA CMS ages, NLCD forest), so each line below is a change
base <- function(sheet, column) switch(column, ForestTypeMap = 1, StandAgeSource = 1, ForestDefinition = 1, NA_real_)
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

expect("refused: a member with only a line that has no setting yet", says(ens_plan(data.frame(Member = c("a", "b"), Setting = c("ForestTypeMap", NA), Value = c(2, NA)), S, base), "b changes nothing yet"))
expect("allowed: a line with no setting beside the member's real lines is passed over",
       length(ens_plan(data.frame(Member = c("a", "a"), Setting = c(NA, "ForestTypeMap"), Value = c(NA, 2)), S, base)) == 1)

# ---- the named sets (defaults/ensemble/member-sets.csv) ----
sets <- ens_set_names(pkg); all_sets <- utils::read.csv(file.path(pkg, "defaults", "ensemble", "member-sets.csv"), stringsAsFactors = FALSE)
fs <- "Forest stand age and cover"
expect("sets: Forest stand age and cover is a set, and every set's settings are in the catalogue", fs %in% sets && all(all_sets$Setting %in% S$Key))
expect("sets: a member name belongs to one set", !anyDuplicated(unique(all_sets[, c("Set", "Member")])$Member))
expect("sets: every set can be made on a Build with the package defaults", all(vapply(sets, function(s) length(ens_plan(ens_set(pkg, s, S), S)) >= 1, TRUE)))
age <- ens_set(pkg, fs, S); P <- ens_plan(age, S); blk <- all_sets[all_sets$Set == fs & all_sets$Setting %in% c("ForestTypeMap", "StandAgeSource", "StandAgeFiaMatch"), ]
expect("Forest stand age and cover: twelve members on a Build with the package defaults", length(unique(age$Member)) == 12 && length(P) == 12)
expect("Forest stand age and cover: a type by age member names its type map, age map and matching, so it is the same Build on any Build", all(table(blk$Member) == 3) && length(unique(blk$Member)) == 7)
expect("Forest stand age and cover: every pairing of the type and age maps is a member with matching off", { o <- blk[blk$Member %in% blk$Member[blk$Setting == "StandAgeFiaMatch" & blk$Value == 1], ]; k <- vapply(split(o, o$Member), function(m) paste(m$Value[m$Setting == "ForestTypeMap"], m$Value[m$Setting == "StandAgeSource"]), ""); setequal(k, c("3 2", "1 2", "2 2", "3 1", "1 1", "2 1")) })
expect("Forest stand age and cover: what the Build already has is left out (the package defaults here)", identical(age$Setting[age$Member == "Age not matched to FIA"], "StandAgeFiaMatch") && sum(age$Member == "EVT type, CMS age, not matched") == 3 && identical(age$Setting[age$Member == "CMS age, matched to FIA"], "StandAgeSource"))
tm <- function(sheet, column) switch(column, ForestTypeMap = 1, StandAgeSource = 1, FiaMatch = 1, NA_real_)   # an EVT, NASA CMS Build with ages not matched
age2 <- ens_set(pkg, fs, S, tm)
expect("Forest stand age and cover: on another Build the member that is that Build is not made, and no two members are the same", !"EVT type, CMS age, not matched" %in% age2$Member && length(ens_plan(age2, S, tm)) == 11)
eff <- ens_set(pkg, "Climate sensitivity", S); Pe <- ens_plan(eff, S); n_of <- function(m) sum(eff$Member == m)
expect("Climate sensitivity: eight members on a Build with the package defaults (growth off, decomposition off, both, all with CO2, CO2 off, low and high, and growth by Miami NPP)",
       length(Pe) == 8 && n_of("Growth responses off") == 3 && n_of("Decomposition response off") == 1 && n_of("Growth and decomposition off") == 4 && n_of("No climate effects") == 5)
expect("Climate sensitivity: the CO2 members change the CO2 series alone, to none, low and high", setequal(eff$Value[eff$Setting == "Co2Series" & eff$Member != "No climate effects"], c(1, 2, 4)) &&
       all(eff$Setting[eff$Member %in% c("CO2 off", "CO2 low", "CO2 high")] == "Co2Series"))
expect("Climate sensitivity: one member has Miami NPP for forest, non-forest and emergent wetland growth together", { m <- eff[eff$Member == "Growth by Miami NPP", ]
  setequal(m$Setting, c("ForestGrowthModel", "NonForestGrowthModel", "WetlandGrowthModel")) && all(m$Value == 2) && all(vapply(m$Setting, function(k) S$choices[[match(k, S$Key)]]$label[S$choices[[match(k, S$Key)]]$code == 2] == "Miami NPP", TRUE)) })
expect("the two sets together: twenty members, so twenty-one Builds with the Build itself", length(ens_plan(rbind(age, eff), S)) == 20)
expect("sets: the Climate response set is gone (its Miami NPP member is in Climate sensitivity, its off members are that set's)", !"Climate response" %in% sets)
expect("sets: members the list already has are left alone", !"Stocking off" %in% ens_set(pkg, fs, S, have = "stocking off")$Member)
expect("sets: a set the file does not have is refused, with the sets it has", says(ens_set(pkg, "Forest extent", S), "no set.*Forest stand age and cover"))

# ---- the report across members (ens_measures, ens_report; tools/ensemble-report.R) ----
cl <- data.frame(StateClassId = 1:3, Name = c("Forest: Douglas-fir Group", "Forest: Alder/Maple Group", "Water: All"), stringsAsFactors = FALSE)
st <- data.frame(StateClassId = 1:3, Cells = c(100, 300, 600), Live = c(200, 100, 0), Dom = c(40, 20, 0), Soil = c(150, 100, 50))
ag <- data.frame(StateClassId = 1:3, Cells = c(100, 300, 600), MeanAge = c(80, 40, 0))
m1 <- ens_measures(st, ag, cl, cell_ha = 2.25)
expect("report: carbon by pool is cells x mean x cell area, in Tg", isTRUE(all.equal(unname(m1[c("LiveTg", "DomTg", "SoilTg")]), c(50000, 10000, 75000) * 2.25 / 1e6)))
expect("report: the total is the three pools", isTRUE(all.equal(unname(m1["TotalTg"]), sum(m1[c("LiveTg", "DomTg", "SoilTg")]))))
expect("report: forest is the classes named Forest, its area in km2", isTRUE(all.equal(unname(m1["ForestKm2"]), 400 * 2.25 / 100)))
expect("report: forest means are weighted by cells", isTRUE(all.equal(unname(m1[c("ForestAge", "ForestLive", "ForestDom", "ForestSoil")]), c(50, 125, 25, 112.5))))
expect("report: a result with no age maps has a blank forest age and the rest", is.na(ens_measures(st, ag[0, ], cl, 2.25)["ForestAge"]) && !is.na(ens_measures(st, ag[0, ], cl, 2.25)["ForestLive"]))
expect("report: a result with no stock summary stops", says(ens_measures(st[0, ], ag, cl, 2.25), "Initial Stock Summary"))
st2 <- st; st2$Dom <- st$Dom * 2; m2 <- ens_measures(st2, ag, cl, 2.25); rp <- ens_report(list("Build (the Build)" = m1, "Dead wood" = m2))
expect("report: one row per member, then lowest, highest and spread", identical(rp$Member, c("Build (the Build)", "Dead wood", "Lowest", "Highest", "Spread (% of the Build)")))
expect("report: the spread is highest less lowest as a percentage of the Build", isTRUE(all.equal(rp$DomTg[5], 100)) && isTRUE(all.equal(rp$LiveTg[5], 0)))
expect("report: every measure has a heading", identical(names(rp)[-1], names(ENS_MEASURES)))

cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
