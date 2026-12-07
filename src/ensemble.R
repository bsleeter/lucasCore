# =============================================================================
# ensemble.R - the Build ensemble for uncertainty in starting conditions (to-do 1, user 2026-12-04; the Claude Doc "lucasCore
#              uncertainty plan"): 10 to 20 Builds of one study area that each start the model a different, defensible way
# =============================================================================
# A Build scenario lists its ensemble's members on the Build > Ensemble page (sheet EnsembleMember, ui/EnsembleView.cs): one line
# per setting a member changes (Member, Setting, Value), so a member that combines two settings has two lines. The settings a member
# may change are the catalogue defaults/ensemble/settings.csv: each names the sheet and column it sets, in the words of the page it
# is on. A list setting's choices and a number's range come from package.xml, so the catalogue never repeats them. tools/new-ensemble.R
# makes one Build scenario per member from the list: a copy of the Build with the member's settings changed (src/resume.R then
# copies every stage the change does not reach from the Build's own result).
# This file is plain R with no SyncroSim, so the tool, the tests (tests/unit-ensemble.R) and a later reporting stage share it:
#   ens_settings(pkg)                 the catalogue, with each setting's choices or range
#   ens_plan(rows, settings, base)    the members and the changes of each, checked; stops in plain words on a list that cannot be made
#   ens_scenario_name(build, member)  the name of a member's Build scenario
#   ens_describe(member, build)       the text kept on the member scenario: what it changes, from what, to what
# =============================================================================

ens_fail <- function(...) stop(sprintf(...), call. = FALSE)
ens_num <- function(v) format(v, trim = TRUE, scientific = FALSE, drop0trailing = TRUE)

# "1:A|2:B" -> data.frame(code, label)
ens_choices <- function(formula) { if (is.na(formula) || !nzchar(formula)) return(data.frame(code = numeric(), label = character(), stringsAsFactors = FALSE))
  p <- strsplit(formula, "|", fixed = TRUE)[[1]]; data.frame(code = as.numeric(sub(":.*$", "", p)), label = sub("^[^:]*:", "", p), stringsAsFactors = FALSE) }

# the catalogue: one row per setting, with list columns choices (code, label) and the numbers min, max, integer, default
ens_settings <- function(pkg) {
  s <- utils::read.csv(file.path(pkg, "defaults", "ensemble", "settings.csv"), stringsAsFactors = FALSE, na.strings = "", encoding = "UTF-8", colClasses = "character")
  if (anyDuplicated(s$Key)) ens_fail("defaults/ensemble/settings.csv lists %s twice", s$Key[duplicated(s$Key)][1])
  x <- xml2::read_xml(file.path(pkg, "package.xml"))
  s$choices <- vector("list", nrow(s)); s$min <- NA_real_; s$max <- NA_real_; s$integer <- FALSE; s$default <- NA_real_
  for (i in seq_len(nrow(s))) {
    n <- xml2::xml_find_first(x, sprintf("//dataSheet[@name='%s'][not(parent::dataFeed)][not(parent::transformer)]/column[@name='%s']", s$Sheet[i], s$Column[i]))
    if (inherits(n, "xml_missing")) ens_fail("defaults/ensemble/settings.csv: %s names %s > %s, which package.xml does not have", s$Key[i], s$Sheet[i], s$Column[i])
    a <- function(k) xml2::xml_attr(n, k)
    s$integer[i] <- identical(a("dataType"), "Integer"); s$default[i] <- suppressWarnings(as.numeric(a("defaultValue")))
    # the catalogue's Default: the value a blank stands for where package.xml states none (75, 100; words = off by default), so a
    # member given that value changes nothing, on the page and here alike
    d <- if ("Default" %in% names(s)) suppressWarnings(as.numeric(s$Default[i])) else NA_real_; if (!is.na(d)) s$default[i] <- d
    if (s$Type[i] == "list") {
      if (!identical(a("validationType"), "List")) ens_fail("defaults/ensemble/settings.csv: %s is a list, but %s > %s is not a list in package.xml", s$Key[i], s$Sheet[i], s$Column[i])
      ch <- ens_choices(a("formula1"))
      if (!is.na(s$Choices[i])) { keep <- as.numeric(strsplit(s$Choices[i], "|", fixed = TRUE)[[1]])   # only some of the column's values are offered
        if (!all(keep %in% ch$code)) ens_fail("defaults/ensemble/settings.csv: %s offers a value %s > %s does not have", s$Key[i], s$Sheet[i], s$Column[i])
        ch <- ch[match(keep, ch$code), , drop = FALSE] }
      s$choices[[i]] <- ch
    } else if (s$Type[i] == "number") {
      if (!identical(a("validationCondition"), "Between")) ens_fail("defaults/ensemble/settings.csv: %s is a number, but %s > %s has no range in package.xml", s$Key[i], s$Sheet[i], s$Column[i])
      s$min[i] <- as.numeric(a("formula1")); s$max[i] <- as.numeric(a("formula2"))
    } else ens_fail("defaults/ensemble/settings.csv: %s has the type %s (list or number)", s$Key[i], s$Type[i])
  }
  s }

# a value in words: a list's label, a number as written; blank as "the package default"
ens_value_label <- function(setting, v) { if (is.na(v)) return("blank (the package default)")
  if (setting$Type == "list") { ch <- setting$choices[[1]]; i <- match(v, ch$code); if (is.na(i)) sprintf("%s (not a choice now)", ens_num(v)) else ch$label[i] } else ens_num(v) }

# "ForestDefinition=2" -> list(key, value)
ens_requires <- function(txt) { if (is.na(txt) || !nzchar(txt)) return(NULL); p <- strsplit(txt, "=", fixed = TRUE)[[1]]; list(key = trimws(p[1]), value = as.numeric(p[2])) }

# rows: the EnsembleMember sheet (Member, Setting, Value). base(sheet, column): what the Build itself has there (NA = blank).
# Returns one entry per member, in the order the list first names them: name, changes (a data.frame: Key, Label, Sheet, Column,
# Value, ValueLabel, From, FromLabel).
ens_plan <- function(rows, settings, base = function(sheet, column) NA_real_) {
  rows <- as.data.frame(rows, stringsAsFactors = FALSE)
  if (!nrow(rows)) ens_fail("The Ensemble page lists no members: add a member and the setting it changes")
  need <- c("Member", "Setting", "Value"); if (!all(need %in% names(rows))) ens_fail("The member list needs the columns %s", paste(need, collapse = ", "))
  rows$Member <- trimws(as.character(rows$Member)); rows$Setting <- trimws(as.character(rows$Setting)); rows$Value <- suppressWarnings(as.numeric(as.character(rows$Value)))
  if (any(is.na(rows$Member) | !nzchar(rows$Member))) ens_fail("A line of the member list has no member name")
  odd <- grepl("[][\"]", rows$Member); if (any(odd)) ens_fail("Member %s: a member name cannot hold a double quote or a square bracket (it becomes part of a scenario name)", rows$Member[odd][1])
  # a line with no setting is how the page keeps a member that changes nothing yet: it is refused as such when it is all the member has
  blank <- is.na(rows$Setting) | !nzchar(rows$Setting); only <- setdiff(rows$Member[blank], rows$Member[!blank])
  if (length(only)) ens_fail("Member %s changes nothing yet: choose a setting for it to change, or remove it", only[1])
  rows <- rows[!blank, , drop = FALSE]
  bad <- setdiff(rows$Setting, settings$Key); if (length(bad)) ens_fail("%s is not a setting a member can change (defaults/ensemble/settings.csv lists them)", bad[1])
  base_of <- function(key) { s <- settings[settings$Key == key, ]; v <- suppressWarnings(as.numeric(base(s$Sheet, s$Column))); if (!length(v) || is.na(v[1])) s$default else v[1] }
  out <- list()
  for (m in unique(rows$Member)) { r <- rows[rows$Member == m, , drop = FALSE]
    if (anyDuplicated(r$Setting)) ens_fail("Member %s sets %s twice", m, settings$Label[match(r$Setting[duplicated(r$Setting)][1], settings$Key)])
    ch <- NULL
    for (i in seq_len(nrow(r))) { s <- settings[settings$Key == r$Setting[i], ]; v <- r$Value[i]
      if (is.na(v)) ens_fail("Member %s: no value is chosen for %s", m, s$Label)
      if (s$Type == "list") { if (!v %in% s$choices[[1]]$code) ens_fail("Member %s: %s is not a choice of %s (%s)", m, ens_num(v), s$Label, paste(sprintf("%s = %s", ens_num(s$choices[[1]]$code), s$choices[[1]]$label), collapse = "; ")) }
      else { if (v < s$min || v > s$max) ens_fail("Member %s: %s must be from %s to %s, not %s", m, s$Label, ens_num(s$min), ens_num(s$max), ens_num(v))
        if (s$integer && v != round(v)) ens_fail("Member %s: %s must be a whole number, not %s", m, s$Label, ens_num(v)) }
      from <- base_of(s$Key)
      ch <- rbind(ch, data.frame(Key = s$Key, Label = s$Label, Sheet = s$Sheet, Column = s$Column, Value = v, ValueLabel = ens_value_label(s, v),
                                 From = from, FromLabel = ens_value_label(s, from), stringsAsFactors = FALSE)) }
    # a setting that acts only beside another: the other must hold in the member (its own line, else the Build's value)
    for (i in seq_len(nrow(ch))) { q <- ens_requires(settings$Requires[settings$Key == ch$Key[i]]); if (is.null(q)) next
      have <- if (q$key %in% ch$Key) ch$Value[ch$Key == q$key] else base_of(q$key); o <- settings[settings$Key == q$key, ]
      if (is.na(have) || have != q$value) ens_fail("Member %s changes %s, which acts only when %s is \"%s\". The member would run with \"%s\": add a line to the member that sets it, or set it on the Build",
                                                   m, ch$Label[i], o$Label, ens_value_label(o, q$value), ens_value_label(o, have)) }
    same <- !is.na(ch$From) & ch$From == ch$Value
    if (all(same)) ens_fail("Member %s changes nothing: the Build already has %s", m, paste(sprintf("%s = %s", ch$Label, ch$ValueLabel), collapse = " and "))
    out[[length(out) + 1]] <- list(name = m, changes = ch) }
  # two members that would be the same Build
  sig <- vapply(out, function(o) { k <- o$changes[!(!is.na(o$changes$From) & o$changes$From == o$changes$Value), ]; paste(sort(paste(k$Key, ens_num(k$Value))), collapse = "|") }, "")
  if (anyDuplicated(sig)) { j <- which(duplicated(sig))[1]; ens_fail("Members %s and %s make the same changes", out[[match(sig[j], sig)]]$name, out[[j]]$name) }
  if (anyDuplicated(tolower(vapply(out, function(o) o$name, "")))) ens_fail("Two members have the same name in another case")
  out }

# the named sets (defaults/ensemble/member-sets.csv: Set, Member, Setting, Value; the page's Add this set, the tool's --set): a set
# is a group of members for one source of uncertainty, so an ensemble is put together a source at a time (user 2026-12-05; the
# first is Forest stand age and cover, user 2026-12-07: type by age with matching off, and single changes). A
# member's lines may name what the Build already has: those lines are dropped here, and a member left with no line is not made.
# A member the list already has (by name) is left alone.
ens_set_file <- function(pkg) utils::read.csv(file.path(pkg, "defaults", "ensemble", "member-sets.csv"), stringsAsFactors = FALSE, colClasses = c("character", "character", "character", "numeric"))
ens_set_names <- function(pkg) unique(ens_set_file(pkg)$Set)
ens_set <- function(pkg, set, settings, base = function(sheet, column) NA_real_, have = character()) {
  x <- ens_set_file(pkg); if (!set %in% x$Set) ens_fail("defaults/ensemble/member-sets.csv has no set \"%s\" (it has: %s)", set, paste(unique(x$Set), collapse = ", "))
  x <- x[x$Set == set, c("Member", "Setting", "Value"), drop = FALSE]
  bad <- setdiff(x$Setting, settings$Key); if (length(bad)) ens_fail("defaults/ensemble/member-sets.csv: %s is not a setting of settings.csv", bad[1])
  now <- vapply(x$Setting, function(k) { s <- settings[settings$Key == k, ]; v <- suppressWarnings(as.numeric(base(s$Sheet, s$Column))); if (!length(v) || is.na(v[1])) s$default else v[1] }, 1)
  x <- x[is.na(now) | now != x$Value, , drop = FALSE]; x[!tolower(x$Member) %in% tolower(have), , drop = FALSE] }

ens_scenario_name <- function(build, member) sprintf("%s [%s]", build, member)

# the text kept on a member scenario (its Description): what it is a member of, and each change from what to what. One line with
# no double quote: rsyncrosim hands a description to the SyncroSim console as an argument, and a quote ends it there
ens_describe <- function(member, build, build_id) gsub('"', "'", fixed = TRUE, paste0(
  sprintf("Ensemble member '%s' of the Build '%s' [%s], made by tools/new-ensemble.R on %s. A copy of that Build with ", member$name, build, build_id, format(Sys.Date(), "%d %B %Y")),
  paste(sprintf("%s: %s (the Build has %s)", member$changes$Label, member$changes$ValueLabel, member$changes$FromLabel), collapse = "; "), "."))

# ---- reporting across the members (tools/ensemble-report.R) --------------------------------------------------------------------
# What one Build result starts the model with, from its summary sheets:
#   stock    Initial Stock Summary rows (StateClassId, Cells, Live, Dom, Soil: means in Mg C/ha)
#   ages     State Class Summary rows (StateClassId, Cells, MeanAge)
#   classes  the project's state classes (StateClassId, Name); forest is the classes named "Forest: ..."
#   cell_ha  the area of a cell in hectares
ENS_MEASURES <- c(TotalTg = "Starting carbon (Tg C)", LiveTg = "Live (Tg C)", DomTg = "Dead organic matter (Tg C)", SoilTg = "Soil (Tg C)",
                  ForestKm2 = "Forest (km2)", ForestAge = "Forest mean age (yr)", ForestLive = "Forest live (Mg C/ha)",
                  ForestDom = "Forest dead organic matter (Mg C/ha)", ForestSoil = "Forest soil (Mg C/ha)")
ens_measures <- function(stock, ages, classes, cell_ha) {
  stock <- as.data.frame(stock); ages <- as.data.frame(ages); classes <- as.data.frame(classes)
  if (!nrow(stock)) ens_fail("the result has no Initial Stock Summary")
  forest <- classes$StateClassId[grepl("^Forest:", classes$Name)]
  tg <- function(col) sum(stock$Cells * stock[[col]]) * cell_ha / 1e6
  wm <- function(x, w) if (length(w) && sum(w) > 0) sum(x * w) / sum(w) else NA_real_
  f <- stock$StateClassId %in% forest; fa <- ages$StateClassId %in% forest
  c(TotalTg = tg("Live") + tg("Dom") + tg("Soil"), LiveTg = tg("Live"), DomTg = tg("Dom"), SoilTg = tg("Soil"),
    ForestKm2 = sum(stock$Cells[f]) * cell_ha / 100, ForestAge = wm(ages$MeanAge[fa], ages$Cells[fa]),
    ForestLive = wm(stock$Live[f], stock$Cells[f]), ForestDom = wm(stock$Dom[f], stock$Cells[f]), ForestSoil = wm(stock$Soil[f], stock$Cells[f])) }

# members: a named list of ens_measures() vectors, the Build itself first. Returns one row per member, then the lowest and highest
# of each measure and the spread (highest less lowest) as a percentage of the Build's value.
ens_report <- function(members) {
  if (length(members) < 1) ens_fail("no Build of the ensemble has a finished result")
  m <- do.call(rbind, lapply(members, function(v) v[names(ENS_MEASURES)])); rownames(m) <- NULL
  lo <- apply(m, 2, min, na.rm = TRUE); hi <- apply(m, 2, max, na.rm = TRUE)
  out <- data.frame(Member = c(names(members), "Lowest", "Highest", "Spread (% of the Build)"), rbind(m, lo, hi, ifelse(m[1, ] == 0, NA, 100 * (hi - lo) / m[1, ])),
                    check.names = FALSE, stringsAsFactors = FALSE); rownames(out) <- NULL; out }
