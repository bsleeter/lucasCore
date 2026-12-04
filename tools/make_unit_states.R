# =============================================================================
# make_unit_states.R - the states each strata unit touches (defaults/strata/unit-states.csv), for the Build Options page
# =============================================================================
# The Build Options page lists the tertiary units a Build can use: the units of its tertiary source (or of each source of a stack) in the
# study area's states, which the user ticks and adds with Update (ui/BuildOptionsView.cs). The page reads this table, since it cannot
# intersect polygons itself. One row per unit of every source of its own polygons: Id (universal: Number x 1e8 + the source's id) and
# States (2-digit state FIPS codes joined by ";", or "*" = listed for every study area). "*" is given to
#   - the units of a source with few units, which are national classes rather than places (Federal Lands, GAP Status: up to 20 units)
#   - each source's DefaultId unit (Not National Wildlife Refuge System land ...), which a Build needs wherever it is
# States take their own code, counties the first two digits of their GEOID, metropolitan areas their counties' states; every other
# source is intersected with the states, from its national polygons in Data Sources Home (the copy a Data Download fetches).
# A unit no state polygon touches (a source's offshore or out-of-CONUS unit) gets no row, and the page leaves it out.
# Usage: Rscript tools/make_unit_states.R [Data Sources Home = E:/lucasData]
# =============================================================================
suppressPackageStartupMessages({ library(data.table); library(sf) })
sf_use_s2(FALSE)
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
a <- commandArgs(TRUE); home <- if (length(a)) a[1] else "E:/lucasData"
source(file.path(pkg, "src", "strata.R")); source(file.path(pkg, "src", "datahome.R"))
hl <- home_layout(pkg)
# a preset's national polygons from the home, in the newest edition that holds its layer (as src/shared.R strata_from_home)
options(lucas.strata.home = function(col, layer = NA_character_) {
  hp <- hl[Column == col, HomePath]; if (length(hp) != 1) return(NA_character_)
  pk <- home_pick(home, col, hp); if (is.null(pk)) return(NA_character_)
  has <- function(p) tryCatch(layer %in% sf::st_layers(p)$name, error = function(e) FALSE)
  if (is.na(layer) || !nzchar(layer) || has(pk$path)) return(pk$path)
  ed <- home_editions(home, col)[nzchar(Edition)][order(-as.numeric(as.POSIXct(Downloaded, tz = "UTC")))]
  for (i in seq_len(nrow(ed))) { p <- home_path(ed$Dir[i], hp); if (!is.na(p) && has(p)) return(p) }
  pk$path })

rows <- strata_presets(pkg)
own <- Filter(function(s) is.null(strata_stack(s, pkg)) && s$Number > 1, rows)   # (FIA ecodivisions are the primary strata, never tertiary)
FEW <- 20
states <- strata_polygons(rows[["States"]], pkg)
states <- st_simplify(st_make_valid(states[, "StratumId"]), dTolerance = 500)
fips <- sprintf("%02d", states$StratumId)
out <- list()
for (s in own) {
  t0 <- Sys.time(); l <- strata_list(s, pkg); uid <- unit_id(s$Number, l$Id)
  st <- if (nrow(l) <= FEW) rep("*", nrow(l))
    else if (s$Preset == "States") sprintf("%02d", l$Id)
    else if (s$Preset == "Counties") sprintf("%02d", l$Id %/% 1000)
    else if (s$Preset == "Metropolitan Areas") { cw <- fread(strata_file(s$CrosswalkFile, pkg), colClasses = "character")
      cw[, St := substr(sprintf("%05d", as.integer(Value)), 1, 2)]
      m <- cw[, .(States = paste(sort(unique(St)), collapse = ";")), by = .(Id = as.integer(Id))]
      m$States[match(l$Id, m$Id)] }
    else { p <- strata_polygons(s, pkg); p <- st_make_valid(p[, "StratumId"])
      hit <- st_intersects(p, states)
      d <- data.table(Id = rep(p$StratumId, lengths(hit)), St = fips[unlist(hit)])
      m <- d[, .(States = paste(sort(unique(St)), collapse = ";")), by = Id]
      m$States[match(l$Id, m$Id)] }
  if (!is.na(s$DefaultId)) st[l$Id == as.integer(s$DefaultId)] <- "*"
  out[[s$Preset]] <- data.table(Id = uid, States = st)
  cat(sprintf("%-32s %5d units, %5d with states, %.1f min\n", s$Preset, nrow(l), sum(!is.na(st)), as.numeric(difftime(Sys.time(), t0, units = "mins"))))
}
u <- rbindlist(out)[!is.na(States)][order(Id)]
stopifnot(!anyDuplicated(u$Id))
fwrite(u, file.path(pkg, "defaults", "strata", "unit-states.csv"))
cat(sprintf("unit-states.csv: %d units\n", nrow(u)))
