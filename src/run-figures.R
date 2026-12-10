# =============================================================================
# run-figures.R - report figures of an ST-Sim run (a historical run or a projection) on a lucasCore Build; sourced by stage 13
# (src/13-run-figures.R), and testable outside a run (dev/figures/test_run_figures.R)
# =============================================================================
# Same format as the Build figures (src/figures.R, figure_kit): "Figure N" headers, lettered panels, maps on shaded relief.
#   maps    land cover in the first and last year and the land-use change between them, harvest included | fire: times burned,
#           (after disturbance: how each disturbed cell came out, what disturbed it - stand-replacing fire or drought and insect
#           mortality - and when; reforestation by year)
#           highest severity, last burn | harvest: times harvested, type, last harvest | total ecosystem carbon in the first and last
#           year and its change
#   charts  land area by cover group | transitions per year, simulated against the Build's record | carbon stocks | carbon fluxes |
#           harvested wood products and NBP with them (when stage 18 has been run on the run: wp_of_run) |
#           carbon by secondary stratum (counties)
# A stand-alone projection is drawn with its historical run in front (find_history, join_runs): one set of figures from the start of the
# history to the end of the projection, a dashed line where the projection starts.
# A run of more than one iteration also gives its tables by iteration (the spread drawn around the means: itmat, itrng) and the maps of
# every iteration, counted into the chance-of-change map figure; and, when the run kept the stock maps of every iteration (a run on a
# Build from lucasCore 2.6.0), the spread of total ecosystem carbon and live carbon over the iterations, cell by cell (it_stock_files).
# load_run(lib, rid, ...) reads the run: its tables summed in SQL (iterations averaged) and its first-iteration maps by path; maps the
# run did not write (state class, fire or harvest transitions, total ecosystem carbon) leave their figure or panel out. Drought and
# insect mortality (lucasCore 2.0) has a panel of Transitions per year, is a cause in the after-disturbance maps and charts, and its
# killed carbon is in Carbon fluxes (g); a year the run wrote no map of it is read from the Build's placed events. Harvest is
# read from every mapped group named "Forest Harvest..." (the clearcut and selection [Type] groups by default), its cells classed by
# transition type name.
# =============================================================================
suppressPackageStartupMessages({ library(DBI); library(RSQLite) })

cover_group <- function(x) { g <- sub(":.*$", "", x); g[grepl("^Forest", x)] <- "Forest"
  g[!g %in% c("Forest", "Disturbed", "Shrubland", "Grassland", "Agriculture", "Developed", "Wetland", "Water")] <- "Barren and other"; g }   # Disturbed: waiting to return or convert (to-do 57)
COVER_COLS <- c(Forest = "#2b8152", Disturbed = "#b5651d", Shrubland = "#c9a26b", Grassland = "#e6d77a", Agriculture = "#d98b3a", Developed = "#c0392b",
                Wetland = "#5aa9b8", Water = "#3b6ea8", `Barren and other` = "#a3a3a3")
FAMILIES <- c("Urbanization", "Intensification", "Ag Expansion", "Ag Contraction", "Ag Change", "Fire", "Forest Harvest", "Mortality")
FAMILY_LAB <- c(Mortality = "Drought and insect mortality")   # (the panel title of a family whose group name is not its title)
# carbon lost each year, by cause (user, 2026-11-10: the flux figure's "fire emissions" were every transition's emissions): a transition's
# emissions and removals (LULC: Emission, LULC: Harvest) by its type, crop harvest (Harvest: Agriculture) and drained peat
LOSS_COLS <- c(Fire = "#c93a1d", `Drought and insects` = "#7b4a8b", `Forest harvest` = "#6b6b6b", `Land use change` = "#8c6d31", `Crop harvest` = "#e3b23c", `Drained peat` = "#4a2f17")
loss_cause <- function(grp, type) data.table::fcase(grp == "Harvest: Agriculture", "Crop harvest", grepl("^Emission: Drained", grp), "Drained peat", grp == "Lateral Flux", "Lateral export",
                                                    grepl("^Fire", type), "Fire", grepl("^(Insect|Mortality)", type), "Drought and insects", grepl("^Forest Harvest", type), "Forest harvest",
                                                    default = "Land use change")
# emissions to the atmosphere by driver (Carbon fluxes c), carbon carried off the land (d), net biome productivity by land cover (f)
EMIS_COLS <- c(`Fire: vegetation` = "#c93a1d", `Fire: peat` = "#7f1d0f", `Drought and insects` = "#7b4a8b", `Forest harvest` = "#6b6b6b", Urbanization = "#b07aa1", `Other land change` = "#8c6d31", `Drained peat` = "#4a2f17")
emis_driver <- function(type) data.table::fcase(grepl("^Fire", type), "Fire", grepl("^(Insect|Mortality)", type), "Drought and insects", grepl("^Forest Harvest", type), "Forest harvest",
                                               grepl("^Urbanization", type), "Urbanization", default = "Other land change")
REM_COLS <- c(`Forest harvest wood` = "#6b6b6b", `Wood from land use change` = "#8c6d31", `Crop harvest` = "#e3b23c", `Lateral export (water)` = "#6baed6")
BAL_COLS <- c(Forest = "#2b8152", Disturbed = "#b5651d", `Forested wetland` = "#66c2a5", `Emergent wetland` = "#9ecae1", Agriculture = "#d98b3a", `Grass and shrub` = "#c9a26b", Developed = "#c0392b", Other = "#a3a3a3")
# wetland methane (lucasCore 1.5) by the kind of wetland it came from: the two emergent classes, and the forested wetland classes together
CH4_COLS <- c(`Palustrine emergent marsh` = "#7fb6d9", `Estuarine emergent marsh` = "#2c7fb8", `Forested wetland` = "#66c2a5")
methane_kind <- function(x) data.table::fcase(grepl("Palustrine Emergent", x), "Palustrine emergent marsh", grepl("Estuarine Emergent", x), "Estuarine emergent marsh", default = "Forested wetland")
balance_group <- function(x) data.table::fcase(grepl("^Forest", x), "Forest", grepl("^Disturbed", x), "Disturbed", grepl("^Wetland: .*(Group|Forested)$", x), "Forested wetland", grepl("^Wetland", x), "Emergent wetland",
                                               grepl("^Agriculture", x), "Agriculture", grepl("^(Grassland|Shrubland)", x), "Grass and shrub", grepl("^Developed", x), "Developed", default = "Other")
RAMP_CHG <- colorRampPalette(c("#7a3b12", "#c98b4f", "#efd9b4", "#f5f2ec", "#cfe3b8", "#6fae74", "#1f5f3f"))

# ---- the run's tables and maps ---------------------------------------------------------------------------------------------
# lib: the library file; rid: the run's result scenario id
load_run <- function(lib, rid) {
  con <- dbConnect(SQLite(), lib, flags = SQLITE_RO); on.exit(dbDisconnect(con))
  q <- function(s, ...) as.data.table(dbGetQuery(con, sprintf(s, ...)))
  dd <- file.path(paste0(lib, ".data"), sprintf("Scenario-%d", rid))
  nit <- q("SELECT COUNT(DISTINCT Iteration) n FROM stsim_OutputStratumState WHERE ScenarioId = %d", rid)$n
  if (!nit) stop(sprintf("scenario %d has no ST-Sim state class output: is it a result of an ST-Sim run?", rid))
  sc <- q("SELECT ID AS Id, Name FROM stsim_StateClass"); tt <- q("SELECT ID AS Id, Name FROM stsim_TransitionType")
  area <- q("SELECT s.Timestep, c.Name AS Class, SUM(s.Amount) / %d AS ha FROM stsim_OutputStratumState s JOIN stsim_StateClass c ON c.StateClassId = s.StateClassId
             WHERE s.ScenarioId = %d GROUP BY s.Timestep, c.Name", nit, rid)
  yrs <- range(area$Timestep)
  trans <- q("SELECT t.Timestep, g.Name AS TransitionGroup, SUM(t.Amount) / %d AS ha FROM stsim_OutputStratumTransition t JOIN stsim_TransitionGroup g ON g.TransitionGroupId = t.TransitionGroupId
              WHERE t.ScenarioId = %d GROUP BY t.Timestep, g.Name", nit, rid)
  stocks <- if (dbExistsTable(con, "stsim_OutputStock")) q("SELECT o.Timestep, g.Name AS StockGroup, SUM(o.Amount) / %d AS Mg FROM stsim_OutputStock o JOIN stsim_StockGroup g ON g.StockGroupId = o.StockGroupId
              WHERE o.ScenarioId = %d AND g.Name IN ('Total Ecosystem', 'Biomass: Total', 'DOM: Deadwood', 'DOM: Litter', 'DOM: Soil') GROUP BY o.Timestep, g.Name", nit, rid) else NULL
  flows <- if (dbExistsTable(con, "stsim_OutputFlow")) q("SELECT o.Timestep, g.Name AS FlowGroup, SUM(o.Amount) / %d AS Mg FROM stsim_OutputFlow o JOIN stsim_FlowGroup g ON g.FlowGroupId = o.FlowGroupId
              WHERE o.ScenarioId = %d AND g.Name IN ('Net Primary Productivity', 'Emission: Total Rh', 'Net Ecosystem Productivity', 'Net Biome Productivity', 'LULC: Emission', 'LULC: Harvest')
              GROUP BY o.Timestep, g.Name", nit, rid) else NULL
  losses <- if (dbExistsTable(con, "stsim_OutputFlow")) q("SELECT o.Timestep, g.Name AS FlowGroup, t.Name AS TransitionType, SUM(o.Amount) / %d AS Mg FROM stsim_OutputFlow o
              JOIN stsim_FlowGroup g ON g.FlowGroupId = o.FlowGroupId LEFT JOIN stsim_TransitionType t ON t.TransitionTypeId = o.TransitionTypeId WHERE o.ScenarioId = %d
              AND g.Name IN ('LULC: Emission', 'LULC: Emission Peat', 'LULC: Harvest', 'Harvest: Agriculture', 'Emission: Drained Organic Soil -> Atmosphere [Type]', 'Lateral Flux', 'LULC: Mortality')
              GROUP BY o.Timestep, g.Name, t.Name", nit, rid) else NULL
  if (!is.null(losses)) losses[, Cause := loss_cause(FlowGroup, TransitionType)]
  # net biome productivity by the class it came from (a transition's losses count to the class the cell left)
  nbp_cls <- if (dbExistsTable(con, "stsim_OutputFlow")) q("SELECT o.Timestep, c.Name AS Class, SUM(o.Amount) / %d AS Mg FROM stsim_OutputFlow o JOIN stsim_FlowGroup g ON g.FlowGroupId = o.FlowGroupId
              JOIN stsim_StateClass c ON c.StateClassId = o.FromStateClassId WHERE o.ScenarioId = %d AND g.Name = 'Net Biome Productivity' GROUP BY o.Timestep, c.Name", nit, rid) else NULL
  # wetland methane by the class that released it, in carbon and in CO2 equivalent (none in a run made before lucasCore 1.5)
  ch4 <- if (dbExistsTable(con, "stsim_OutputFlow")) q("SELECT o.Timestep, c.Name AS Class, g.Name AS FlowGroup, SUM(o.Amount) / %d AS Mg FROM stsim_OutputFlow o JOIN stsim_FlowGroup g ON g.FlowGroupId = o.FlowGroupId
              JOIN stsim_StateClass c ON c.StateClassId = o.FromStateClassId WHERE o.ScenarioId = %d AND g.Name IN ('Emission: Wetland CH4', 'Emission: Wetland CH4 (CO2e)') GROUP BY o.Timestep, c.Name, g.Name", nit, rid) else NULL
  unit_c <- if (!is.null(stocks)) q("SELECT s.Name AS Unit, o.Timestep, SUM(o.Amount) / %d AS Mg FROM stsim_OutputStock o JOIN stsim_StockGroup g ON g.StockGroupId = o.StockGroupId
              JOIN stsim_SecondaryStratum s ON s.SecondaryStratumId = o.SecondaryStratumId WHERE o.ScenarioId = %d AND g.Name = 'Total Ecosystem' AND o.Timestep IN (%d, %d)
              GROUP BY s.Name, o.Timestep", nit, rid, yrs[1], yrs[2]) else NULL
  # the last year's by iteration (the whiskers of the carbon by secondary stratum figure)
  unit_ci <- if (!is.null(stocks) && nit > 1) q("SELECT s.Name AS Unit, o.Iteration, SUM(o.Amount) AS Mg FROM stsim_OutputStock o JOIN stsim_StockGroup g ON g.StockGroupId = o.StockGroupId
              JOIN stsim_SecondaryStratum s ON s.SecondaryStratumId = o.SecondaryStratumId WHERE o.ScenarioId = %d AND g.Name = 'Total Ecosystem' AND o.Timestep = %d
              GROUP BY s.Name, o.Iteration", rid, yrs[2]) else NULL
  unit_a <-q("SELECT s.Name AS Unit, SUM(o.Amount) / %d AS ha FROM stsim_OutputStratumState o JOIN stsim_SecondaryStratum s ON s.SecondaryStratumId = o.SecondaryStratumId
              WHERE o.ScenarioId = %d AND o.Timestep = %d GROUP BY s.Name", nit, rid, yrs[1])
  # a run of more than one iteration: the same tables by iteration (the spread drawn around the means), and the maps of every
  # iteration that the chance-of-change figure counts (fire, harvest and mortality transitions; the last year's state class)
  it <- NULL; tr_all <- NULL; sc_last <- NULL
  if (nit > 1) { inl <- function(v) paste(sprintf("'%s'", v), collapse = ", ")
    it <- list(
      area = q("SELECT s.Iteration, s.Timestep, c.Name AS Class, SUM(s.Amount) AS ha FROM stsim_OutputStratumState s JOIN stsim_StateClass c ON c.StateClassId = s.StateClassId
                WHERE s.ScenarioId = %d GROUP BY s.Iteration, s.Timestep, c.Name", rid),
      trans = q("SELECT t.Iteration, t.Timestep, g.Name AS TransitionGroup, SUM(t.Amount) AS ha FROM stsim_OutputStratumTransition t JOIN stsim_TransitionGroup g ON g.TransitionGroupId = t.TransitionGroupId
                 WHERE t.ScenarioId = %d AND g.Name IN (%s) GROUP BY t.Iteration, t.Timestep, g.Name", rid, inl(FAMILIES)),
      stocks = if (!is.null(stocks)) q("SELECT o.Iteration, o.Timestep, g.Name AS StockGroup, SUM(o.Amount) AS Mg FROM stsim_OutputStock o JOIN stsim_StockGroup g ON g.StockGroupId = o.StockGroupId
                 WHERE o.ScenarioId = %d AND g.Name IN ('Total Ecosystem', 'Biomass: Total', 'DOM: Deadwood', 'DOM: Litter', 'DOM: Soil') GROUP BY o.Iteration, o.Timestep, g.Name", rid),
      flows = if (!is.null(flows)) q("SELECT o.Iteration, o.Timestep, g.Name AS FlowGroup, SUM(o.Amount) AS Mg FROM stsim_OutputFlow o JOIN stsim_FlowGroup g ON g.FlowGroupId = o.FlowGroupId
                 WHERE o.ScenarioId = %d AND g.Name IN ('Net Primary Productivity', 'Emission: Total Rh', 'Net Ecosystem Productivity', 'Net Biome Productivity') GROUP BY o.Iteration, o.Timestep, g.Name", rid),
      # fire emissions and the live carbon a transition kills, by transition type (the comparison figures' period means)
      losses = if (!is.null(flows)) q("SELECT o.Iteration, o.Timestep, g.Name AS FlowGroup, t.Name AS TransitionType, SUM(o.Amount) AS Mg FROM stsim_OutputFlow o JOIN stsim_FlowGroup g ON g.FlowGroupId = o.FlowGroupId
                 LEFT JOIN stsim_TransitionType t ON t.TransitionTypeId = o.TransitionTypeId WHERE o.ScenarioId = %d AND g.Name IN ('LULC: Emission', 'LULC: Emission Peat', 'LULC: Mortality')
                 GROUP BY o.Iteration, o.Timestep, g.Name, t.Name", rid),
      ids = q("SELECT DISTINCT Iteration FROM stsim_OutputStratumState WHERE ScenarioId = %d ORDER BY Iteration", rid)$Iteration, from = yrs[1])
    if (!is.null(it$losses) && nrow(it$losses)) it$losses[, Cause := loss_cause(FlowGroup, TransitionType)]
    tr_all <- q("SELECT o.Iteration, o.Timestep, g.Name AS Grp, o.Filename FROM stsim_OutputSpatialTransition o JOIN stsim_TransitionGroup g ON g.TransitionGroupId = o.TransitionGroupId
                 WHERE o.ScenarioId = %d AND (g.Name = 'Fire' OR g.Name LIKE 'Forest Harvest%%' OR g.Name LIKE 'Mortality: %%')", rid)
    if (nrow(tr_all)) tr_all[, `:=`(File = file.path(dd, "stsim_OutputSpatialTransition", basename(Filename)), Kind = fifelse(Grp == "Fire", "Fire", fifelse(grepl("^Mortality", Grp), "Mortality", "Harvest")))]
    sc_last <- q("SELECT Iteration, Filename FROM stsim_OutputSpatialState WHERE ScenarioId = %d AND Timestep = %d", rid, yrs[2])
    if (nrow(sc_last)) sc_last[, File := file.path(dd, "stsim_OutputSpatialState", basename(Filename))] }
  # total ecosystem carbon by iteration (Tg C): the Monte Carlo range of the comparison figures (src/compare-figures.R)
  te_it <- if (!is.null(it$stocks)) it$stocks[StockGroup == "Total Ecosystem", .(Iteration, Timestep, Tg = Mg / 1e6)] else NULL
  path <- function(folder, f) if (length(f) && !is.na(f[1])) file.path(dd, folder, basename(f[1])) else NA_character_
  ssm <- q("SELECT Timestep, Filename FROM stsim_OutputSpatialState WHERE ScenarioId = %d AND Iteration = 1", rid)
  # the stand age maps of iteration 1 in the first and last year (the stand age figure; a run without spatial age output has none)
  agm <- if (dbExistsTable(con, "stsim_OutputSpatialAge")) q("SELECT Timestep, Filename FROM stsim_OutputSpatialAge WHERE ScenarioId = %d AND Iteration = 1", rid) else data.table(Timestep = integer(), Filename = character())
  # and every iteration's in the last year (the mean stand age, its change and its spread over the iterations)
  agl <- if (dbExistsTable(con, "stsim_OutputSpatialAge")) q("SELECT Iteration, Filename FROM stsim_OutputSpatialAge WHERE ScenarioId = %d AND Timestep = %d ORDER BY Iteration", rid, yrs[2]) else data.table(Iteration = integer(), Filename = character())
  fire_id <- q("SELECT TransitionGroupId FROM stsim_TransitionGroup WHERE Name = 'Fire'")$TransitionGroupId
  fm <- if (length(fire_id)) q("SELECT Timestep, Filename FROM stsim_OutputSpatialTransition WHERE ScenarioId = %d AND Iteration = 1 AND TransitionGroupId = %d", rid, fire_id[1]) else data.table()
  hm <- q("SELECT o.Timestep, o.Filename FROM stsim_OutputSpatialTransition o JOIN stsim_TransitionGroup g ON g.TransitionGroupId = o.TransitionGroupId
           WHERE o.ScenarioId = %d AND o.Iteration = 1 AND g.Name LIKE 'Forest Harvest%%'", rid)
  # drought and insect mortality (lucasCore 2.0): the yearly maps of iteration 1 of its type group
  mm <- q("SELECT o.Timestep, o.Filename FROM stsim_OutputSpatialTransition o JOIN stsim_TransitionGroup g ON g.TransitionGroupId = o.TransitionGroupId
           WHERE o.ScenarioId = %d AND o.Iteration = 1 AND g.Name LIKE 'Mortality: %%'", rid)
  # the Build's placed events (stage 6's yearly multiplier maps, a copy in the run's folder): under ranked selection they are 1 on the
  # cells that have the event, the same in every iteration, so they stand in for a year the run wrote no mortality map of (a library
  # whose transition output filter was written before lucasCore 2.0.2 has those maps off in its historical run)
  mi <- if (dbExistsTable(con, "stsim_TransitionSpatialMultiplier")) q("SELECT m.Timestep, m.MultiplierFileName AS Filename FROM stsim_TransitionSpatialMultiplier m JOIN stsim_TransitionGroup g ON g.TransitionGroupId = m.TransitionGroupId
           WHERE m.ScenarioId = %d AND g.Name LIKE 'Mortality: %%' AND m.Timestep > %d AND m.Timestep <= %d AND m.MultiplierFileName IS NOT NULL", rid, yrs[1], yrs[2]) else data.table()
  te <- q("SELECT o.Timestep, o.Filename FROM stsim_OutputAverageSpatialStockGroup o JOIN stsim_StockGroup g ON g.StockGroupId = o.StockGroupId WHERE o.ScenarioId = %d AND g.Name = 'Total Ecosystem'", rid)
  # the pools the carbon capacity counts (src/capacity.R): their average maps in the first and last year, for the deficit by cause
  hl <- q("SELECT o.Timestep, g.Name AS Grp, o.Filename FROM stsim_OutputAverageSpatialStockGroup o JOIN stsim_StockGroup g ON g.StockGroupId = o.StockGroupId
           WHERE o.ScenarioId = %d AND g.Name IN ('Biomass: Total', 'DOM: Deadwood', 'DOM: Litter') AND o.Timestep IN (%d, %d)", rid, yrs[1], yrs[2])
  hl_of <- function(y) { d <- hl[Timestep == y]; if (uniqueN(d$Grp) < 3) character() else vapply(c("Biomass: Total", "DOM: Deadwood", "DOM: Litter"), function(g) path("stsim_OutputAverageSpatialStockGroup", d[Grp == g, Filename]), "") }
  # the stock maps of every iteration in the last year (lucasCore 2.6.0: a run on a Build writes its stock type maps for every
  # iteration, src/iteration-stock-maps.R), and the stock types each summary group adds up: the spread of carbon figure
  stk_it <- if (nit > 1 && dbExistsTable(con, "stsim_OutputSpatialStockGroup")) q("SELECT o.Iteration, g.Name AS Grp, o.Filename FROM stsim_OutputSpatialStockGroup o JOIN stsim_StockGroup g ON g.StockGroupId = o.StockGroupId
           WHERE o.ScenarioId = %d AND o.Timestep = %d", rid, yrs[2]) else data.table()
  if (nrow(stk_it)) stk_it[, File := file.path(dd, "stsim_OutputSpatialStockGroup", basename(Filename))]
  stk_mem <- if (nrow(stk_it) && dbExistsTable(con, "stsim_StockTypeGroupMembership")) q("SELECT DISTINCT g.Name AS Grp, t.Name AS Typ FROM stsim_StockTypeGroupMembership m JOIN stsim_StockGroup g ON g.StockGroupId = m.StockGroupId
           JOIN stsim_StockType t ON t.StockTypeId = m.StockTypeId WHERE m.ScenarioId = %d AND g.Name IN ('Total Ecosystem', 'Biomass: Total')", rid) else data.table(Grp = character(), Typ = character())
  # post-disturbance return and conversion, and reforestation (to-do 57 step 6): their yearly maps of iteration 1
  pdm <- q("SELECT o.Timestep, g.Name AS Grp, o.Filename FROM stsim_OutputSpatialTransition o JOIN stsim_TransitionGroup g ON g.TransitionGroupId = o.TransitionGroupId
           WHERE o.ScenarioId = %d AND o.Iteration = 1 AND (g.Name LIKE 'Post-disturbance: %%' OR g.Name = 'Reforestation')", rid)
  if (nrow(pdm)) pdm[, File := vapply(Filename, function(f) path("stsim_OutputSpatialTransition", f), "")]
  list(rid = rid, nit = nit, years = yrs, sc_list = sc, tt_list = tt, area = area, trans = trans, stocks = stocks, flows = flows, losses = losses, nbp_cls = nbp_cls, ch4 = ch4, unit_c = unit_c, unit_ci = unit_ci, unit_a = unit_a, te_it = te_it, it = it, tr_all = tr_all, sc_last = sc_last,
       sc0 = path("stsim_OutputSpatialState", ssm[Timestep == yrs[1], Filename]), sc1 = path("stsim_OutputSpatialState", ssm[Timestep == yrs[2], Filename]),
       fire = if (nrow(fm)) setNames(vapply(fm$Filename, function(f) path("stsim_OutputSpatialTransition", f), ""), fm$Timestep) else character(),
       harvest = if (nrow(hm)) setNames(vapply(hm$Filename, function(f) path("stsim_OutputSpatialTransition", f), ""), hm$Timestep) else character(),
       mort = if (nrow(mm)) setNames(vapply(mm$Filename, function(f) path("stsim_OutputSpatialTransition", f), ""), mm$Timestep) else character(),
       mort_in = if (nrow(mi)) setNames(vapply(mi$Filename, function(f) path("stsim_TransitionSpatialMultiplier", f), ""), mi$Timestep) else character(),
       carbon0 = path("stsim_OutputAverageSpatialStockGroup", te[Timestep == yrs[1], Filename]), carbon1 = path("stsim_OutputAverageSpatialStockGroup", te[Timestep == yrs[2], Filename]),
       hl0 = hl_of(yrs[1]), hl1 = hl_of(yrs[2]), age0 = path("stsim_OutputSpatialAge", agm[Timestep == yrs[1], Filename]), age1 = path("stsim_OutputSpatialAge", agm[Timestep == yrs[2], Filename]),
       age_last = if (nrow(agl)) setNames(file.path(dd, "stsim_OutputSpatialAge", basename(agl$Filename)), agl$Iteration) else character(),
       pd =if (nrow(pdm)) pdm[, .(Timestep, Grp, File)] else NULL, stk_it = stk_it, stk_mem = stk_mem)
}
# it_stock_files: the last year's maps of stock group grp by iteration (load_run's stk_it), a list named by iteration of the files to
# add up: the group's own map where the run wrote one for each iteration (runs made before 2.6.0 with the maps switched on by hand),
# else the maps of every stock type in the group (its membership in the run). An iteration lacking a file is left out; NULL when
# fewer than two iterations have their maps.
it_stock_files <- function(X, grp) { S <- X$stk_it; if (is.null(S) || !nrow(S)) return(NULL)
  typ <- paste0(X$stk_mem[Grp == grp, Typ], " [Type]")
  out <- lapply(split(S, S$Iteration), function(d) { own <- d[Grp == grp, File]
    f <- if (length(own)) own[1] else if (length(typ) && all(typ %in% d$Grp)) d[Grp %in% typ, File] else character()
    if (length(f) && all(file.exists(f))) f else NULL })
  out <- out[!vapply(out, is.null, TRUE)]; if (length(out) < 2) NULL else out }

# ---- a projection's historical run, and the two joined -------------------------------------------------------------------
# A stand-alone projection starts from a historical run's final year (stage 9's Projection Start, in its Projection Setup result).
# find_history: that run's id for result scenario rid (its own, its parent's or its parent's dependencies' Projection Start), or NA.
find_history <- function(lib, rid) {
  con <- dbConnect(SQLite(), lib, flags = SQLITE_RO); on.exit(dbDisconnect(con))
  q <- function(s, ...) dbGetQuery(con, sprintf(s, ...))
  if (!dbExistsTable(con, "lucasCore_ProjectionStart")) return(NA_integer_)
  par <- q("SELECT ScenarioId FROM core_ScenarioResult WHERE ResultId = %d", rid)$ScenarioId
  ids <- c(rid, par, if (length(par)) q("SELECT DependencyId FROM core_ScenarioDependency WHERE ScenarioId = %d ORDER BY Priority", par[1])$DependencyId)
  for (i in ids) { h <- q("SELECT HistoricalScenarioId FROM lucasCore_ProjectionStart WHERE ScenarioId = %d", i)$HistoricalScenarioId
    if (length(h) && !is.na(h[1])) return(as.integer(h[1])) }
  NA_integer_ }
# join_runs: one run from the historical run's start to the projection's end. Tables: the historical run up to the projection's
# start year (its final year, which the projection starts from), the projection after it; maps: the first year from the historical
# run, the last from the projection; fire and harvest maps of both. `join` holds total ecosystem carbon in the start year in each
# (the hand-over check); `proj_start` marks the join in the charts.
join_runs <- function(H, P) {
  ys <- P$years[1]
  cut <- function(a, b) if (is.null(a) || is.null(b)) NULL else rbind(a[Timestep <= ys], b[Timestep > ys])
  J <- P; J$years <- c(H$years[1], P$years[2])
  for (k in c("area", "trans", "stocks", "flows", "losses", "nbp_cls", "ch4")) J[k] <- list(cut(H[[k]], P[[k]]))
  J$unit_c <- if (!is.null(H$unit_c) && !is.null(P$unit_c)) rbind(H$unit_c[Timestep == H$years[1]], P$unit_c[Timestep == P$years[2]]) else NULL
  J$unit_a <- H$unit_a; J$sc0 <- H$sc0; J$carbon0 <- H$carbon0; J$age0 <- H$age0; J["hl0"] <- list(H$hl0)
  late <- function(m) m[as.integer(names(m)) > ys]
  J$fire <- c(H$fire, late(P$fire)); J$harvest <- c(H$harvest, late(P$harvest)); J$mort <- c(H$mort, late(P$mort)); J$mort_in <- H$mort_in   # (the Build's events are the historical years' alone)
  J$pd <- rbind(H$pd, if (!is.null(P$pd)) P$pd[Timestep > ys])
  # the spread over iterations is the projection's: its tables by iteration from the start year (where every iteration holds the
  # historical run's final state), its transition maps of the years after it; sc_from: the state class the projection starts from
  if (!is.null(P$it)) J$it$from <- ys
  if (!is.null(P$tr_all)) J$tr_all <- P$tr_all[Timestep > ys]
  J$sc_from <- P$sc0
  te <- function(X) { s <- X$stocks; if (is.null(s)) NA_real_ else s[StockGroup == "Total Ecosystem" & Timestep == ys, sum(Mg)] / 1e6 }
  J$join <- c(history = te(H), projection = te(P)); J$proj_start <- ys; J$hist <- list(rid = H$rid, years = H$years)
  J }

# ---- the model grid from a run -------------------------------------------------------------------------------------------
# run_grid: the state class map of the first of result scenarios rids whose own initial conditions file is in the library's data
# folder (a run's result holds a copy of its Build's, or the projection's start map), or NA. Stages 13 and 14 read the grid from the
# Build result they depend on, and fall back to this when that file is gone (Puget Lowlands, 2026-11-12: the data folders of its
# older results, the Build's among them, had been removed, and SyncroSim failed the read with "Object reference not set").
run_grid <- function(lib, rids) {
  con <- dbConnect(SQLite(), lib, flags = SQLITE_RO); on.exit(dbDisconnect(con))
  for (r in rids[!is.na(rids)]) { f <- dbGetQuery(con, sprintf("SELECT StateClassFileName f FROM stsim_InitialConditionsSpatial WHERE ScenarioId = %d", as.integer(r)))$f
    if (length(f) && !is.na(f[1])) { p <- file.path(paste0(lib, ".data"), sprintf("Scenario-%d", as.integer(r)), "stsim_InitialConditionsSpatial", basename(f[1]))
      if (file.exists(p)) return(structure(p, run = as.integer(r))) } }
  NA_character_ }
# the grid a figures stage draws on: the Build result's state class map (ic: its Initial Conditions Spatial sheet, or an error), else
# run_grid's; say: the stage's log function
figures_grid <- function(ic, lib, rids, say) {
  f <- if (inherits(ic, "error") || !nrow(ic) || is.na(ic$StateClassFileName[1])) NA_character_ else ic$StateClassFileName[1]
  if (!is.na(f) && file.exists(f)) return(f)
  g <- run_grid(lib, rids)
  if (!is.na(g)) say("The Build result's state class map is not readable (%s): the grid is read from run %d's initial conditions instead",
                     if (inherits(ic, "error")) "SyncroSim could not read it; its file may be missing from the library's data folder" else if (is.na(f)) "the Build result has none" else "its file is missing",
                     attr(g, "run"))
  as.character(g) }

# ---- harvested wood products (stage 18) ------------------------------------------------------------------------------------
# wp_of_run: the wood products of run rid, from the newest Wood Products result that followed it (stage 18's Wood Products sheet, the
# rows over all iterations: Year, Variable, Mean, Lower, Upper; Mg C), or NULL when stage 18 has not been run on it. A projection's
# result holds its historical run's years too (stage 18 joins them). Stages 13 and 14 keep it as X$wp.
wp_of_run <- function(lib, rid) {
  con <- dbConnect(SQLite(), lib, flags = SQLITE_RO); on.exit(dbDisconnect(con))
  if (!dbExistsTable(con, "lucasCore_OutputWoodProducts")) return(NULL)
  s <- dbGetQuery(con, sprintf("SELECT MAX(ScenarioId) s FROM lucasCore_OutputWoodProducts WHERE RunScenarioId = %d", rid))$s
  if (!length(s) || is.na(s)) return(NULL)
  w <- as.data.table(dbGetQuery(con, sprintf("SELECT Year, Variable, Mean, Lower, Upper FROM lucasCore_OutputWoodProducts WHERE ScenarioId = %d AND RunScenarioId = %d AND Iteration IS NULL", s, rid)))
  if (!nrow(w)) return(NULL)
  setattr(w, "scenario", as.integer(s)); w }
# a wood products variable (or the sum of several) over the run's years, Tg C: Timestep, Tg (and Lower, Upper for one variable)
wp_tg <- function(X, v) { W <- X$wp; if (is.null(W)) return(data.table(Timestep = integer(), Tg = numeric(), Lower = numeric(), Upper = numeric()))
  W[Variable %in% v & Year >= X$years[1] & Year <= X$years[2], .(Tg = sum(Mean) / 1e6, Lower = if (.N == 1) Lower / 1e6 else NA_real_, Upper = if (.N == 1) Upper / 1e6 else NA_real_),
    by = .(Timestep = Year)][order(Timestep)] }
# net biome productivity counting storage in products (the production approach): the ecosystem's NBP, which counts harvest as a loss,
# plus the change in carbon stored in products in use and in landfills and dumps; Tg C per year, with the products' interval
nbp_products <- function(X) { s <- wp_tg(X, "StockChange")
  if (is.null(X$flows) || !nrow(s)) return(data.table(Timestep = integer(), Tg = numeric(), Lower = numeric(), Upper = numeric()))
  n <- X$flows[FlowGroup == "Net Biome Productivity", .(NBP = sum(Mg) / 1e6), by = Timestep]
  m <- merge(n, s, by = "Timestep"); m[, .(Timestep, Tg = NBP + Tg, Lower = NBP + Lower, Upper = NBP + Upper, NBP)][order(Timestep)] }

# ---- the figures -----------------------------------------------------------------------------------------------------------
# X: load_run(); grid: the Build's state class map (the model grid); sc_colours: state class Name -> colour; dem; label; observed: the
# Build's transition summary (Timestep, TransitionGroup, Area km2) or NULL; run_name
run_figures <- function(X, grid, sc_colours, dem, label, observed, outdir, run_name = sprintf("result %d", X$rid)) {
  y0 <- X$years[1]; y1 <- X$years[2]; ha_cell <- prod(res(grid)) / 1e4
  # more than one iteration: the charts draw the mean, with the spread over the iterations as shading or whiskers
  IT <- X$it; has_it <- !is.null(IT) && length(IT$ids) > 1; IT_PCT <- has_it && length(IT$ids) >= 20
  SPREAD <- if (IT_PCT) "the 5th to 95th percentile of the iterations" else "the lowest and highest iteration"
  IT_NOTE <- sprintf("s (charts: mean and %s; maps of iteration 1)", if (IT_PCT) "5th-95th percentile" else "range")   # (one line of a chart's header)
  NOTE <- if (is.null(X$hist)) sprintf("%s; %s, %d-%d, %d iteration%s, %g m grid.", label, run_name, y0, y1, X$nit, if (X$nit > 1) IT_NOTE else "", res(grid)[1]) else
    sprintf("%s; historical run %d, %d-%d, then %s, %d-%d (dashed line), %d iteration%s, %g m grid.", label, X$hist$rid, y0, X$proj_start, run_name, X$proj_start + 1, y1, X$nit, if (X$nit > 1) IT_NOTE else "", res(grid)[1])
  K <- figure_kit(grid, dem, outdir, NOTE); use_kit(K, environment())
  relief <- if (dem_ok) " Shaded relief from the elevation data source." else ""
  rd <- function(f) if (!is.na(f) && file.exists(f)) rast(f) else NULL
  # a legend in rows under the plot (for panels whose legends are too long for the line above them); the panel needs mar[1] >= 7
  under_legend <- function(...) { n <- length(list(...)[[1]]); legend("top", ..., ncol = if (max(nchar(list(...)[[1]])) > 20) min(n, 2) else min(n, 3), inset = c(0, 1.12), xpd = NA, bty = "n", cex = .75, border = NA) }
  low <- function() par(mar = c(8, 5, 3, 1))
  # the join of a historical run and its projection (join_runs): a dashed line at the projection's start year, on year axes or between bars
  ps <- X$proj_start
  mark_at <- function(x) { abline(v = x, col = MUTED, lty = 2); mtext("projection", side = 3, at = x, adj = -0.05, line = -1.1, cex = .6, col = MUTED) }
  mark_line <- function() if (!is.null(ps)) mark_at(ps)
  mark_bar <- function(b, yrs) if (!is.null(ps)) { i <- match(ps, yrs); if (!is.na(i) && i < length(b)) mark_at((b[i] + b[i + 1]) / 2) }
  SPR <- if (has_it) sprintf(" Shading and whiskers: %s%s.", SPREAD, if (is.null(ps)) "" else ", in the projection years") else ""
  # itmat: a table by iteration (Iteration, Timestep, v) as a years x iterations matrix (no row = 0); itrng: its spread by year, kept
  # for the years after the iterations part (after = FALSE: from the year they part, where they are still equal)
  itmat <- function(d, yrs) { m <- matrix(0, length(yrs), length(IT$ids)); if (nrow(d)) { s <- d[, .(v = sum(v)), by = .(Iteration, Timestep)]
    i <- match(s$Timestep, yrs); j <- match(s$Iteration, IT$ids); ok <- !is.na(i) & !is.na(j); m[cbind(i[ok], j[ok])] <- s$v[ok] }; m }
  itrng <- function(m, yrs, after = TRUE) { keep <- if (after) yrs > IT$from else yrs >= IT$from
    lo <- apply(m, 1, if (IT_PCT) function(v) quantile(v, .05, names = FALSE) else min); hi <- apply(m, 1, if (IT_PCT) function(v) quantile(v, .95, names = FALSE) else max)
    lo[!keep] <- NA; hi[!keep] <- NA; list(lo = lo, hi = hi, keep = keep) }
  band <- function(x, r, col, alpha = .25) { k <- which(r$keep); if (length(k) > 1) polygon(c(x[k], rev(x[k])), c(r$lo[k], rev(r$hi[k])), col = adjustcolor(col, alpha), border = NA) }
  whisk <- function(x, r) { k <- which(r$keep); if (length(k)) segments(x[k], r$lo[k], x[k], r$hi[k], col = INK, lwd = .9) }
  scn <- X$sc_list

  # ---- harvest per cell (iteration 1): times harvested, most intensive type (1 selection, 2 salvage, 3 clearcut), last year --------
  n_harv <- integer(length(inz)); hkind <- integer(length(inz)); last_h <- rep(NA_integer_, length(inz))
  kind_of <- function(id) { nm <- X$tt_list$Name[match(id, X$tt_list$Id)]; ifelse(grepl("Clearcut", nm), 3L, ifelse(grepl("Salvage", nm), 2L, 1L)) }
  for (y in unique(names(X$harvest))) { hit <- logical(length(inz))
    for (f in X$harvest[names(X$harvest) == y]) { r <- rd(f); if (is.null(r)) next; v <- cv(r); h <- !is.na(v) & v > 0
      hkind[h] <- pmax(hkind[h], kind_of(v[h])); hit <- hit | h }
    n_harv[hit] <- n_harv[hit] + 1L; last_h[hit] <- as.integer(y) }
  HARV_LAB <- c("Selection harvest", "Salvage logging", "Clearcut"); HARV_COLS <- c("#e0b43a", "#6b6b6b", "#7a4419")
  # ---- 5-year classes of a year map (user 2026-11-26: uniform bins, not one class for the projection): edges on round 5-year marks
  # after the first year, the last class running to the end (a tail shorter than 3 years joins it); drawn as a colour bar labelled at
  # the first and last year and each decade. Returns the class of each year in v (NA stays NA), the colours and the bar's labels.
  ybin <- function(v, ramp, from = y0 + 1, to = y1) { e <- seq(ceiling(from / 5) * 5, to, by = 5); e <- e[e > from]; if (length(e) && to - e[length(e)] < 3) e <- e[-length(e)]
    brk <- c(from, e, to + 1); edg <- ifelse(brk %% 10 == 0 & brk - from > 3 & to + 1 - brk > 3, as.character(brk), ""); edg[1] <- from; edg[length(edg)] <- to
    list(k = ifelse(is.na(v), NA_integer_, findInterval(v, brk)), cols = colorRampPalette(ramp)(length(brk) - 1), lab = rep("", length(brk) - 1), edges = edg) }
  # ---- fire and drought and insect mortality per cell (iteration 1): the year of each cell's last fire (any severity) and last
  # mortality event, for the land cover change map (what changed a class) and the after-disturbance maps
  last_f <- rep(NA_integer_, length(inz))
  for (y in names(X$fire)) { r <- rd(X$fire[[y]]); if (is.null(r)) next; v <- cv(r); last_f[!is.na(v) & v > 0] <- as.integer(y) }
  last_mo <- rep(NA_integer_, length(inz)); mort_placed <- FALSE
  mfile <- X$mort; mplaced <- X$mort_in[!names(X$mort_in) %in% names(X$mort)]   # (the Build's placed events, for years the run did not map)
  for (y in sort(unique(c(names(mfile), names(mplaced))))) { own <- y %in% names(mfile); r <- rd(if (own) mfile[[y]] else mplaced[[y]]); if (is.null(r)) next
    if (!own && !grepl("^INT", datatype(r)[1])) next   # (fractions as chances name no cells)
    v <- cv(r); last_mo[!is.na(v) & (if (own) v > 0 else v == 1)] <- as.integer(y); if (!own) mort_placed <- TRUE }

  # ---- maps: land cover change ---------------------------------------------------------------------------------------------
  r0 <- rd(X$sc0); r1 <- rd(X$sc1)
  if (!is.null(r0) && !is.null(r1)) {
    a <- scn$Name[match(cv(r0), scn$Id)]; b <- scn$Name[match(cv(r1), scn$Id)]; ga <- cover_group(a); gb <- cover_group(b)
    lev <- c(Developed = 4L, Agriculture = 0L); dv <- function(x) match(sub("^Developed: ", "", x), c("Open Space", "Low Intensity", "Medium Intensity", "High Intensity"))
    ch <- rep(NA_integer_, length(a)); ok <- inz & !is.na(a) & !is.na(b)
    ch[ok] <- 1L
    ch[ok & gb == "Developed" & ga != "Developed"] <- 2L
    ch[ok & ga == "Developed" & gb == "Developed" & dv(b) > dv(a)] <- 3L
    ch[ok & gb == "Agriculture" & ga != "Agriculture"] <- 4L
    ch[ok & ga == "Agriculture" & gb != "Agriculture" & gb != "Developed"] <- 5L
    ch[ok & ch == 1L & a != b] <- 9L
    # harvest on land whose use did not change (forest stays forest): its most intensive type in the run, over any class change
    hv <- ok & ch %in% c(1L, 9L) & hkind > 0; ch[hv] <- 5L + hkind[hv]
    # any other change of class (the land's cover, not its use): fire or drought and insect mortality, whichever the cell had last
    # (iteration 1's yearly maps), else another change (succession, a disturbed stand returning as another type)
    oc <- ok & ch == 9L; byf <- !is.na(last_f) & (is.na(last_mo) | last_f >= last_mo); bym <- !is.na(last_mo) & !byf
    ch[oc & byf] <- 10L; ch[oc & bym] <- 11L; ch[oc & !byf & !bym] <- 12L
    cl <- c("No change", "Urbanized", "Intensified", "To agriculture", "From agriculture", HARV_LAB, "", "Fire", "Drought and insect mortality", "Other change")
    cc <- c("#f1eee6", "#e0457b", "#b0306a", "#d98b3a", "#6fae74", HARV_COLS, NA, "#c93a1d", "#7b4a8b", "#4f7fa8")
    pres <- sort(unique(ch[!is.na(ch)]))
    km2 <- function(k) sum(ch %in% k, na.rm = TRUE) * prod(res(el)) / 1e6
    # (a, b) the state classes as display classes (user 2026-11-26): land cover (each forest type, wetland, shrubland, grassland and
    # one class of disturbed land), land use (developed, agriculture, pasture) and the rest (water, barren, snow and ice), one legend
    disp <- function(x) { g <- cover_group(x); d <- ifelse(g == "Forest", short_class(x), NA_character_)
      w <- !is.na(x) & startsWith(x, "Wetland: "); d[w] <- ifelse(grepl("^Wetland: .*(Group|Forested)$", x[w]), "Forested wetland", "Emergent wetland")
      d[g == "Shrubland"] <- "Shrubland"; d[g == "Grassland"] <- "Grassland"; d[g == "Disturbed"] <- "Disturbed lands"; d[g == "Developed"] <- "Developed"
      d[g == "Agriculture"] <- ifelse(x[g == "Agriculture"] %in% "Agriculture: Pasture", "Pasture", "Agriculture"); d[g == "Water"] <- "Water"
      d[!is.na(x) & startsWith(x, "Barren")] <- "Barren"; d[!is.na(x) & startsWith(x, "Snow")] <- "Snow and ice"; d[is.na(d) & !is.na(x)] <- "Other"; d }
    da <- disp(a); db <- disp(b); both <- c(da[inz], db[inz]); first <- function(lab) { x <- c(a, b)[match(lab, c(da, db))]; unname(sc_colours[x]) }
    fo <- names(sort(table(both[!both %in% c("Forested wetland", "Emergent wetland", "Shrubland", "Grassland", "Disturbed lands", "Developed", "Agriculture", "Pasture",
                                               "Water", "Barren", "Snow and ice", "Other")]), decreasing = TRUE))
    if (length(fo) > 14) { da[da %in% fo[-(1:13)]] <- "Other forest"; db[db %in% fo[-(1:13)]] <- "Other forest"; fo <- c(fo[1:13], "Other forest") }
    LC <- c(fo, intersect(c("Forested wetland", "Emergent wetland", "Shrubland", "Grassland", "Disturbed lands"), both))
    LU <- intersect(c("Developed", "Agriculture", "Pasture"), both); OT <- intersect(c("Water", "Barren", "Snow and ice", "Other"), both); L <- c(LC, LU, OT)
    fixed <- c(`Forested wetland` = "#3f8f8a", `Emergent wetland` = "#5aa9b8", `Disturbed lands` = "#566573", Developed = "#c0392b", `Snow and ice` = "#e3eaee",
               `Other forest` = "#8fbc8f", Other = "#bdbdbd")
    LCOL <- vapply(L, function(l) if (l %in% names(fixed)) fixed[[l]] else first(l) %||% COVER_COLS[["Barren and other"]], "")
    col_of <- function(v) LCOL[match(v, L)]; half <- if (length(LC) > 8) ceiling(length(LC) / 2) else length(LC)
    cols_lc <- list(list(list(head = "Land cover", lab = LC[seq_len(half)], cols = col_of(LC[seq_len(half)]))))
    if (half < length(LC)) cols_lc[[2]] <- list(list(head = " ", lab = LC[-seq_len(half)], cols = col_of(LC[-seq_len(half)])))
    cols_lu <- list(c(if (length(LU)) list(list(head = "Land use", lab = LU, cols = col_of(LU))), if (length(OT)) list(list(head = "Water, barren and other", lab = OT, cols = col_of(OT)))))
    P <- list(list(k = match(da, L), cols = LCOL, lab = L, glegend = list(span = 2, columns = c(cols_lc, cols_lu)), title = sprintf("State class, %d", y0), sub = "the run's initial conditions"),
              list(k = match(db, L), cols = LCOL, lab = L, nokey = TRUE, title = sprintf("State class, %d", y1), sub = "iteration 1"),
              list(k = match(ch, pres), cols = cc[pres], lab = cl[pres], key = TRUE, title = sprintf("Change, %d-%d", y0, y1),
                   sub = sprintf("urbanized %.0f km2%s; first year against last", km2(2), if (any(hv)) sprintf(", harvested %.0f km2", km2(6:8)) else "")))
    map_figure("land_cover_change", "Land cover change", P,
      sprintf("(a, b) Land cover and land use in the first and last year of the run: each forest type, wetland, shrubland, grassland and disturbed land (a stand waiting to return after a stand-replacing fire or drought and insect mortality), then developed land, agriculture and pasture, then water, barren land and snow and ice. (c) What changed between them: development of non-developed land, a higher development intensity, gain or loss of agriculture, %sor another change of class, put down to fire or drought and insect mortality when the cell had one (the later of the two, from the yearly transition maps of iteration 1), else other change (succession, a disturbed stand returning as another type). A cell that changed and changed back counts as no change.%s",
              if (any(hv)) "forest harvested at least once during the run (its most intensive harvest type, from the yearly harvest transition maps of iteration 1), " else "", relief)) }

  # a run that mapped its transitions in a few years only (bookend maps) shows the fire and harvest of those years alone: say so
  part_maps <- function(files) { n <- length(unique(names(files))); if (n < y1 - y0) sprintf("; MAPPED IN %d OF %d YEARS ONLY (%s): the run did not write yearly transition maps", n, y1 - y0, paste(range(as.integer(names(files))), collapse = "-")) else "" }
  # ---- maps: fire --------------------------------------------------------------------------------------------------------------
  if (length(X$fire)) {
    n_burn <- integer(sum(TRUE, length(inz) - 1)); sev <- integer(length(inz)); last <- rep(NA_integer_, length(inz))
    tnames <- X$tt_list$Name; sev_of <- function(id) { nm <- tnames[match(id, X$tt_list$Id)]; ifelse(grepl("High", nm), 3L, ifelse(grepl("Medium", nm), 2L, ifelse(grepl("Low", nm), 1L, 0L))) }
    for (y in names(X$fire)) { r <- rd(X$fire[[y]]); if (is.null(r)) next; v <- cv(r); hit <- !is.na(v) & v > 0
      n_burn[hit] <- n_burn[hit] + 1L; s <- sev_of(v[hit]); sev[hit] <- pmax(sev[hit], s); last[hit] <- as.integer(y) }
    nb <- ifelse(n_burn == 0, NA, pmin(n_burn, 4L))
    burned_km2 <- sum(n_burn > 0 & inz) * prod(res(el)) / 1e6
    map_figure("fire", sprintf("Fire, %d-%d", y0 + 1, y1), list(
      list(k = nb, cols = c("#fbe3a2", "#ef8f2a", "#c93a1d", "#5c0f14"), lab = c("1", "2", "3", "4+"), title = "Times burned", sub = sprintf("%.0f km2 burned at least once; grey: not burned%s", burned_km2, part_maps(X$fire))),
      list(k = ifelse(sev == 0, NA, sev), cols = c("#fbe3a2", "#ef8f2a", "#a81d1a"), lab = c("Low", "Medium", "High"), key = TRUE, title = "Highest burn severity", sub = "MTBS severity classes, as simulated"),
      c(ybin(last, c("#fde7b0", "#e0702b", "#6b1a10")), list(title = "Year of the last fire", sub = "5-year classes; grey: not burned"))),
      sprintf("Fire in the run (iteration 1), from its yearly fire transition maps: how often each cell burned, its highest severity, and when it last burned (5-year classes).%s", relief)) }

  # ---- maps: harvest -----------------------------------------------------------------------------------------------------------
  if (any(n_harv > 0)) {
    harv_km2 <- sum(n_harv > 0 & inz) * prod(res(el)) / 1e6; pk <- sort(unique(hkind[hkind > 0]))
    map_figure("harvest", sprintf("Forest harvest, %d-%d", y0 + 1, y1), list(
      list(k = ifelse(n_harv == 0, NA, pmin(n_harv, 3L)), cols = c("#e0b43a", "#a0612a", "#3d230b"), lab = c("1", "2", "3+"), title = "Times harvested", sub = sprintf("%.0f km2 harvested at least once; grey: not harvested%s", harv_km2, part_maps(X$harvest))),
      list(k = ifelse(hkind == 0, NA, match(hkind, pk)), cols = HARV_COLS[pk], lab = HARV_LAB[pk], key = TRUE, title = "Most intensive harvest", sub = "clearcut over salvage over selection"),
      c(ybin(last_h, c("#efe3bd", "#b8894a", "#4a2c10")), list(title = "Year of the last harvest", sub = "5-year classes; grey: not harvested"))),
      sprintf("Forest harvest in the run (iteration 1), from its yearly harvest transition maps (the Forest Harvest groups mapped by the transition group output filter): how often each cell was harvested, its most intensive harvest type, and when it was last harvested (5-year classes).%s", relief)) }

  # ---- maps: the chance of change over the iterations (a run of more than one iteration that mapped every iteration) -----------
  # For each cell, the share of iterations in which it burned, was harvested, or had drought and insect mortality at least once (in
  # the projection years of a joined run), from the yearly transition maps of every iteration; and the share in which it is developed
  # in the last year and was not at the start. Counted here once, after the run (user 2026-11-25).
  ta <- X$tr_all; nI <- if (has_it) length(IT$ids) else 0L
  if (nI > 1 && !is.null(ta) && nrow(ta) && uniqueN(ta$Iteration) == nI) {
    f0 <- min(ta$Timestep); f1 <- max(ta$Timestep); cell_km2 <- prod(res(el)) / 1e6
    count_kind <- function(kd) { cnt <- integer(length(inz)); d <- ta[Kind == kd]; if (!nrow(d)) return(NULL)
      for (it in unique(d$Iteration)) { hit <- logical(length(inz)); for (fl in d[Iteration == it, File]) { r <- rd(fl); if (is.null(r)) next; v <- cv(r); hit <- hit | (!is.na(v) & v > 0) }; cnt <- cnt + hit }
      cnt[!inz] <- 0L; cnt }
    # the probability (the share of the iterations) on a colour bar (user 2026-11-26): one class per count of iterations when they are
    # few (labelled with its probability), else classes of shares labelled at their edges
    few <- nI <= 10; pb <- c(0, .1, .25, .5, .75, .9, 1); nk <- if (few) nI else length(pb) - 1L
    pct <- function(x) sprintf("%.0f%%", 100 * x)
    klab <- if (few) pct(seq_len(nI) / nI) else rep("", nk); kedg <- if (few) rep("", nI + 1) else pct(pb)
    kof <- function(cnt) ifelse(cnt == 0, NA, if (few) cnt else findInterval(cnt / nI, pb, left.open = TRUE, rightmost.closed = TRUE))
    panel <- function(cnt, ramp, title, what) list(k = kof(cnt), cols = colorRampPalette(ramp)(nk), lab = klab, edges = kedg, title = title,
      sub = sprintf("%s km2 with a probability above 0; %s km2 in a run on average; grey: 0", format(round(sum(cnt > 0) * cell_km2), big.mark = ","), format(round(sum(cnt) / nI * cell_km2), big.mark = ",")))
    P <- list(); cf <- count_kind("Fire"); cm <- count_kind("Mortality"); ch <- count_kind("Harvest")
    if (!is.null(cf)) P[[length(P) + 1]] <- panel(cf, c("#fde7b0", "#e0702b", "#6b1a10"), "Probability of burning")
    if (!is.null(cm) && any(cm > 0)) P[[length(P) + 1]] <- panel(cm, c("#cfaedd", "#8e4fa8", "#3f1d52"), "Probability of drought and insect mortality")
    if (!is.null(ch) && any(ch > 0)) P[[length(P) + 1]] <- panel(ch, c("#ecd27a", "#b0762c", "#4a2c10"), "Probability of harvest")
    # developed in the last year and not at the start (the projection's start in a joined run)
    rs <- rd(X$sc_from %||% X$sc0); sl <- X$sc_last
    if (!is.null(rs) && !is.null(sl) && nrow(sl) && uniqueN(sl$Iteration) == nI) { dev0 <- cover_group(scn$Name[match(cv(rs), scn$Id)]) %in% "Developed"; cu <- integer(length(inz))
      for (fl in sl$File) { r <- rd(fl); if (is.null(r)) next; cu <- cu + (cover_group(scn$Name[match(cv(r), scn$Id)]) %in% "Developed" & !dev0 & inz) }
      if (any(cu > 0)) P[[length(P) + 1]] <- panel(cu, c("#f6cfd0", "#c0392b", "#5c0f14"), sprintf("Probability of development by %d", y1)) }
    nyr <- uniqueN(ta$Timestep)
    if (length(P)) map_figure("chance_of_change", sprintf("Probability of change over %d iterations, %d-%d", nI, f0, f1), P,
      sprintf("The probability that each cell changes: the share of the run's %d iterations in which it burned, had a drought and insect mortality event, or was harvested at least once in %d-%d (the yearly transition maps%s), and in which it is developed in %d where it was not in %d (the state class maps). %s A cell with a low probability is a place the event can reach; a cell near 100%% is where the model puts it whatever the draw.%s",
              nI, f0, f1, if (nyr < f1 - f0 + 1) sprintf("; MAPPED IN %d OF %d YEARS ONLY", nyr, f1 - f0 + 1) else "", y1, (if (is.null(ps)) y0 else ps),
              if (few) sprintf("With %d iterations the probability moves in steps of %.0f%%.", nI, 100 / nI) else "Classes are ranges of probability.", relief)) }

  # ---- maps: after disturbance, and reforestation (to-do 57 step 6) ----------------------------------------------------------
  # Each cell that was in a disturbed class during the run (iteration 1): how it left it, from the yearly Post-disturbance maps (the
  # latest wins), or still waiting at the end (a disturbed class in the last year); when it last burned at high severity; and the
  # cells that reforested, by year
  pd <- X$pd; SHRUB_P <- c("Sage", "Native Sage Steppe", "Invaded Sage Steppe", "Non-sage", "Chaparral")
  if (!is.null(pd) && nrow(pd) && !is.null(r1)) {
    outc <- rep(NA_integer_, length(inz)); refy <- rep(NA_integer_, length(inz))
    code <- c(`Post-disturbance: Forest Return [Type]` = 1L, `Post-disturbance: Shrub Return [Type]` = 2L, `Post-disturbance: Conversion [Type]` = 3L)
    for (i in order(pd$Timestep)) { r <- rd(pd$File[i]); if (is.null(r)) next; v <- cv(r); hit <- !is.na(v) & v > 0
      if (pd$Grp[i] == "Reforestation") refy[hit] <- pd$Timestep[i] else if (pd$Grp[i] %in% names(code)) outc[hit] <- code[[pd$Grp[i]]] }
    v1 <- cv(r1); outc[inz & !is.na(v1) & v1 >= 2000] <- 4L
    v0 <- if (!is.null(r0)) cv(r0) else rep(NA_real_, length(inz)); started <- inz & !is.na(v0) & v0 >= 2000
    # the last stand-replacing fire: high severity, or moderate (Medium) in the shrub classes (tools/make_post_disturbance.R); a cell
    # counts as shrub when it starts or ends in a disturbed shrub class or came back to shrubland
    last_hs <- rep(NA_integer_, length(inz)); last_ms <- last_hs
    for (y in names(X$fire)) { r <- rd(X$fire[[y]]); if (is.null(r)) next; v <- cv(r); nm <- X$tt_list$Name[match(v, X$tt_list$Id)]
      last_hs[!is.na(v) & v > 0 & grepl("High", nm)] <- as.integer(y); last_ms[!is.na(v) & v > 0 & grepl("High|Medium", nm)] <- as.integer(y) }
    dsh <- X$sc_list$Id[X$sc_list$Name %in% paste0("Disturbed: ", SHRUB_P)]
    ssh <- X$sc_list$Id[grepl("^Shrubland: ", X$sc_list$Name)]   # (a cell that starts as shrubland and converts after its fire never shows a disturbed shrub class in the first or last year)
    shr <- outc %in% 2L | v1 %in% dsh | v0 %in% c(dsh, ssh); last_hs[shr] <- last_ms[shr]
    # drought and insect mortality also moves a stand into its disturbed class (last_mo, above): which of the two came last
    by_mort <- !is.na(last_mo) & (is.na(last_hs) | last_mo > last_hs); last_ev <- ifelse(by_mort, last_mo, last_hs)
    if (any(!is.na(outc)) || any(!is.na(refy))) {
      km2c <- function(k) sum(outc %in% k & inz) * prod(res(el)) / 1e6
      OL <- c("Back to forest", "Back to shrubland", "Converted (shrub or grass)", "Still disturbed at the end"); OC <- c("#2b8152", "#c9a26b", "#c0392b", "#b5651d")
      pres <- sort(unique(outc[!is.na(outc)]))
      P <- list()
      if (length(pres)) P[[1]] <- list(k = match(outc, pres), cols = OC[pres], lab = sprintf("%s (%.1f km2)", OL[pres], vapply(pres, km2c, 0)), key = TRUE,
                                         title = "After disturbance: how each cell came out", sub = sprintf("cells in a disturbed class during the run; %.1f km2 started in one", sum(started) * prod(res(el)) / 1e6))
      if (length(pres)) { yb <- ybin(last_ev, c("#fde7b0", "#e0702b", "#6b1a10")); nb <- length(yb$cols)
        # no stand-replacing event on the maps: started disturbed (before the run), else a year the run did not map (a run that wrote no
        # transition maps, as a projection made with bookend maps)
        hs <- ifelse(is.na(outc), NA, ifelse(!is.na(last_ev), yb$k + 1L, ifelse(started, 1L, nb + 2L)))
        nomap <- any(hs %in% (nb + 2L))
        # what put the cell there: the later of its last stand-replacing fire and its last mortality event; a cell that had both during
        # the run is shown as both (user 2026-11-26)
        both <- !is.na(last_hs) & !is.na(last_mo)
        cause <- ifelse(is.na(outc), NA, ifelse(is.na(last_ev), ifelse(started, 3L, 4L), ifelse(both, 5L, ifelse(by_mort, 2L, 1L))))
        CL <- c("Stand-replacing fire", "Drought and insect mortality", sprintf("Disturbed before %d", y0 + 1), "Not on the run's maps", "Both fire and drought and insect mortality")
        CC <- c("#c93a1d", "#7b4a8b", "#d9d4c7", "#8f8f8f", "#e0a030")
        cp <- intersect(c(1L, 2L, 5L, 3L, 4L), cause); km2k <- function(k) sum(cause %in% k & inz) * prod(res(el)) / 1e6
        P[[length(P) + 1]] <- list(k = match(cause, cp), cols = CC[cp], lab = sprintf("%s (%.1f km2)", CL[cp], vapply(cp, km2k, 0)), key = TRUE,
          title = "What disturbed each cell", sub = "the same cells; fire, mortality, or both during the run")
        P[[length(P) + 1]] <- list(k = hs, cols = c("#d9d4c7", yb$cols, if (nomap) "#8f8f8f"), lab = c("before", yb$lab, if (nomap) "no map"),
          edges = c("", "", yb$edges[-1], if (nomap) ""), title = "Year of the last of those events", sub = sprintf("5-year classes; before: the cell started the run disturbed")) }
      if (any(!is.na(refy))) P[[length(P) + 1]] <- c(ybin(refy, c("#dfe6b4", "#62ab68", "#0f3a2b")), list(title = "Reforestation, by year",
          sub = sprintf("%.1f km2 of natural non-forest became forest; 5-year classes", sum(!is.na(refy) & inz) * prod(res(el)) / 1e6)))
      map_figure("post_disturbance", sprintf("After disturbance, and reforestation, %d-%d", y0 + 1, y1), P,
        sprintf("Iteration 1, from the run's yearly transition maps. %sA stand-replacing fire (high severity in forest, moderate or high in shrubland) or a drought and insect mortality event (softwood forest) moves the cell into its type's disturbed class; it returns to its type when %s, or converts to shrubland or grassland at the end of its window or at a stand-replacing reburn.%s%s",
                if (length(pres)) sprintf("(a) How each cell that was in a disturbed class left it (the latest exit), or that it is still waiting in the last year. (b) What put it there: a stand-replacing fire, drought and insect mortality, or both during the run; a cell that started the run disturbed and had neither since is dated before %d (a fire perimeter or the Build's mortality record dates it). (c) The year of the last of those events, in 5-year classes.%s%s ", y0 + 1, if (mort_placed) " Mortality in years the run wrote no map of it is read from the Build's placed events (the same cells in every iteration)." else "", if (nomap) " Not on the run's maps: the cell entered its disturbed class in a year the run wrote no transition map of." else "") else "",
                if (is.null(ps)) "the annual NLCD shows it again (historical years)" else "the annual NLCD shows it again (historical years) or with its yearly chance (projection years)",
                if (any(!is.na(refy))) sprintf(" (%s) Natural non-forest cells that became forest (Reforestation), by year.", letters[length(P)]) else "", relief)) }
  }

  # ---- charts: disturbed land and its outcomes over time (to-do 57 step 6) ----------------------------------------------------
  dis <- X$area[grepl("^Disturbed: ", Class)]
  pdt <- X$trans[TransitionGroup %in% c("Post-disturbance: Forest Return", "Post-disturbance: Shrub Return", "Post-disturbance: Conversion", "Reforestation")]
  if (nrow(dis) || nrow(pdt)) {
    dis[, Family := ifelse(sub("^Disturbed: ", "", Class) %in% SHRUB_P, "Disturbed shrubland", "Disturbed forest")]
    yrs <- y0:y1; da <- dcast(dis[, .(km2 = sum(ha) / 100), by = .(Timestep, Family)], Timestep ~ Family, value.var = "km2", fill = 0)
    ser <- function(g) { s <- pdt[TransitionGroup == g][match(yrs, Timestep), ha] / 100; s[is.na(s)] <- 0; s }
    TL <- c(`Post-disturbance: Forest Return` = "Back to forest", `Post-disturbance: Shrub Return` = "Back to shrubland", `Post-disturbance: Conversion` = "Converted", Reforestation = "Reforestation")
    TC <- c("#2b8152", "#c9a26b", "#c0392b", "#62ab68")
    # the area entering the disturbed classes each year: the change in their area plus the area that left; the part drought and
    # insect mortality moved there is its transition's area, the rest stand-replacing fire
    tot_d <- dis[, .(km2 = sum(ha) / 100), by = Timestep][match(yrs, Timestep), km2]; tot_d[is.na(tot_d)] <- 0
    left <- rowSums(sapply(names(TL)[1:3], ser)); ent <- pmax(c(0, diff(tot_d)) + left, 0); ent[1] <- 0
    mo <- X$trans[TransitionGroup == "Mortality"][match(yrs, Timestep), ha] / 100; mo[is.na(mo)] <- 0
    EN <- rbind(`Stand-replacing fire` = pmax(ent - mo, 0), `Drought and insect mortality` = mo); EC <- c("#c93a1d", "#7b4a8b")
    chart_figure("post_disturbance_time", "Disturbed land and reforestation over time",
      sprintf("(a) Area in the disturbed classes each year (forest types and shrub types waiting to return or convert). (b) Area entering them each year, by cause: drought and insect mortality is its transition's area; stand-replacing fire is the rest of the area that entered (the year's change in the disturbed area plus the area that left). (c) Area leaving them each year, back to their type or converted, and the area that reforested (natural non-forest becoming forest), in km2 a year%s.%s", if (is.null(ps)) "" else "; the dashed line marks the projection's start", SPR),
      1, 3, h = 1150, draw = function() {
        low(); fams <- setdiff(names(da), "Timestep")
        rg <- if (has_it) lapply(fams, function(g) itrng(itmat(IT$area[grepl("^Disturbed: ", Class)][ifelse(sub("^Disturbed: ", "", Class) %in% SHRUB_P, "Disturbed shrubland", "Disturbed forest") == g, .(Iteration, Timestep, v = ha / 100)], yrs), yrs, FALSE)) else NULL
        top <- max(c(unlist(da[, ..fams]), unlist(lapply(rg, `[[`, "hi")), 0.01), na.rm = TRUE) * 1.1
        plot(NA, xlim = range(yrs), ylim = c(0, top), xlab = "", ylab = "km2"); hgrid()
        for (j in seq_along(rg)) band(yrs, rg[[j]], c("#b5651d", "#d9b27a")[j])
        for (j in seq_along(fams)) lines(da$Timestep, da[[fams[j]]], col = c("#b5651d", "#d9b27a")[j], lwd = 2)
        mark_line(); ptitle(1, "Area in disturbed classes"); if (length(fams)) under_legend(fams, col = c("#b5651d", "#d9b27a")[seq_along(fams)], lwd = 2)
        low(); eb <- EN[, -1, drop = FALSE]; ey <- yrs[-1]
        b <- barplot(eb, col = EC, border = NA, ylim = c(0, max(colSums(eb), 0.01) * 1.1), ylab = "km2 per year"); hgrid(); barplot(eb, col = EC, border = NA, add = TRUE, axes = FALSE)
        at <- which(ey %% 5 == 0); axis(1, at = b[at], labels = ey[at], cex.axis = .75); mark_bar(b, ey)
        ptitle(2, "Entering the disturbed classes"); under_legend(sprintf("%s (%.1f km2 in all)", rownames(EN), rowSums(eb)), fill = EC)
        low(); S <- sapply(names(TL), ser); top <- max(c(S, 0.01)) * 1.1
        plot(NA, xlim = range(yrs), ylim = c(0, top), xlab = "", ylab = "km2 per year"); hgrid()
        for (j in seq_along(TL)) lines(yrs, S[, j], col = TC[j], lwd = 2, type = "s")
        mark_line(); ptitle(3, "Leaving the disturbed classes, and reforestation")
        under_legend(sprintf("%s (%.1f km2 in all)", TL, colSums(S)), col = TC, lwd = 2) }) }

  # ---- forest stand age in the first and last year (user 2026-11-19: stand age is the model's least certain input) --------------
  # the age maps of iteration 1 on forest and forested wetland (a disturbed class counts its years since the disturbance and is left out)
  g0 <- rd(X$age0 %||% NA_character_); g1 <- rd(X$age1 %||% NA_character_)
  if (!is.null(g0) && !is.null(g1) && !is.null(r0) && !is.null(r1)) local({
    is_for <- function(nm) !is.na(nm) & grepl("Group$|Forested$", nm) & grepl("^(Forest|Wetland)", nm)
    n0 <- scn$Name[match(values(r0, mat = FALSE), scn$Id)]; n1 <- scn$Name[match(values(r1, mat = FALSE), scn$Id)]; f0 <- is_for(n0); f1 <- is_for(n1)
    v0 <- values(g0, mat = FALSE); v1 <- values(g1, mat = FALSE); v0[!f0 | v0 < 1] <- NA; v1[!f1 | v1 < 1] <- NA
    if (sum(!is.na(v0)) > 0 && sum(!is.na(v1)) > 0) {
      shr <- function(v) { t <- tabulate(cut(v[!is.na(v)], AGE_BRK, labels = FALSE), length(AGE_LAB)); 100 * t / sum(t) }
      M <- rbind(shr(v0), shr(v1)); dimnames(M) <- list(as.character(c(y0, y1)), AGE_LAB); ycol <- setNames(c("#a9a498", "#2b8152"), c(y0, y1))
      md <- function(v, nm) data.table(a = v, n = nm)[!is.na(a), .(m = as.numeric(median(a)), cells = .N), by = n]
      m0 <- md(v0, n0); m1 <- md(v1, n1); ft <- m0[order(-cells)][seq_len(min(.N, 10)), n]
      D <- data.table(Group = c("All forest", ft)); D[[as.character(y0)]] <- c(median(v0, na.rm = TRUE), m0$m[match(ft, m0$n)]); D[[as.character(y1)]] <- c(median(v1, na.rm = TRUE), m1$m[match(ft, m1$n)])
      km2 <- function(v) sum(!is.na(v)) * ha_cell / 100; u80 <- function(i) sum(M[i, 1:3]); o250 <- function(i) sum(M[i, 8:9])
      mv <- function(g, f) { v <- cv(g); nm <- scn$Name[match(cv(f), scn$Id)]; v[!is_for(nm) | v < 1] <- NA; v }
      a0 <- mv(g0, r0); a1 <- mv(g1, r1)
      # more than one iteration (user 2026-11-26): the last year's age as the mean over the iterations in which the cell is forest, its
      # change since the first year (younger or older), and the spread of that change over the iterations (the highest less the lowest)
      AL <- X$age_last; SL <- X$sc_last; nA <- length(AL)
      multi <- nA > 1 && !is.null(SL) && nrow(SL) && all(names(AL) %in% as.character(SL$Iteration))
      if (multi) { A <- vapply(names(AL), function(i) { g <- rd(AL[[i]]); s <- rd(SL[Iteration == as.integer(i), File][1]); if (is.null(g) || is.null(s)) rep(NA_real_, length(inz)) else mv(g, s) }, numeric(length(inz)))
        a1 <- rowMeans(A, na.rm = TRUE); a1[is.nan(a1)] <- NA
        spr <- apply(A, 1, function(v) if (sum(!is.na(v)) < 2) NA_real_ else diff(range(v, na.rm = TRUE))) }
      d <- a1 - a0; ny <- y1 - y0
      CB <- c(-Inf, -100, -50, -20, -5, 5, 20, 40, Inf); CR <- c("#7f3b08", "#b35806", "#e08214", "#fdb863", "#f1eee6", "#b8e186", "#7fbc41", "#276419")
      P <- list(list(k = classed(a0, AGE_MAP_BRK), cols = RAMP_AGE(length(AGE_LAB)), lab = AGE_LAB, title = sprintf("Stand age, %d (years)", y0), sub = sprintf("%s km2 of forest; median %.0f years; grey: not forest", format(round(km2(v0)), big.mark = ","), median(v0, na.rm = TRUE))),
        list(k = classed(a1, AGE_MAP_BRK), cols = RAMP_AGE(length(AGE_LAB)), lab = AGE_LAB, title = sprintf("Stand age, %d (years)", y1),
             sub = sprintf("%s km2 of forest; median %.0f years; %s", format(round(sum(!is.na(a1) & inz) * prod(res(el)) / 1e6), big.mark = ","), median(a1[inz], na.rm = TRUE), if (multi) sprintf("mean of %d iterations", nA) else "iteration 1")),
        list(k = classed(d, CB), cols = CR, lab = rep("", 8), edges = c("younger", "-100", "-50", "-20", "-5", "+5", "+20", "+40", "older"), title = sprintf("Change in stand age, %d-%d (years)", y0, y1),
             sub = sprintf("forest in both years; %.0f%% younger, %.0f%% older; +%d if never disturbed", 100 * mean(d[inz] < -5, na.rm = TRUE), 100 * mean(d[inz] > 5, na.rm = TRUE), ny)))
      if (multi) { SB <- c(0, 1, 10, 25, 50, 100, Inf)
        P[[4]] <- list(k = classed(spr, SB), cols = colorRampPalette(c("#eef0f5", "#8c96c6", "#4d3a7f"))(6), lab = rep("", 6), edges = c("0", "1", "10", "25", "50", "100", "more"),
          title = sprintf("Spread over %d iterations (years)", nA), sub = sprintf("highest less lowest age in %d; median %.0f years", y1, median(spr[inz], na.rm = TRUE))) }
      map_figure("stand_age_maps", sprintf("Forest stand age, %d and %d", y0, y1), P,
        sprintf("Stand age of the forest and forested wetland cells. (a) The first year of the run. (b) The last year, %s. (c) The change between them: below zero the stand is younger than it was (a stand-replacing fire or a clearcut set it back), above zero older; a stand never disturbed is %d years older. %sThe classes of (a) and (b) are those of the next figure. A stand ages a year each year, and a cell is left out while it sits in a disturbed class.%s",
                if (multi) sprintf("the mean over the %d iterations in which the cell is forest", nA) else "iteration 1", ny,
                if (multi) "(d) How much the last year's age differs over the iterations (the highest less the lowest): where the draws of fire, harvest and mortality disagree. " else "", relief))
      chart_figure("stand_age", "Forest by stand age", sprintf(paste0("(a) The share of the forest in each stand age class in %d and %d (iteration 1). Forest under 80 years goes from %.0f%% to %.0f%%, forest over 250 years from %.0f%% to %.0f%%. ",
          "(b) Median stand age of all forest and of the ten most extensive forest types of %d. The starting ages come from the Build's age map and the Stand Age page's rules, and are the model's least certain input (Build Figures: Forest stand age compares them with the study area's FIA plots)."),
          y0, y1, u80(1), u80(2), o250(1), o250(2), y0), 1, 2, h = 1150, draw = function() age_panels(M, ycol, D, ptitle, "Forest by stand age class", "Median stand age")) } })

  # ---- maps: carbon ------------------------------------------------------------------------------------------------------------
  # total ecosystem carbon, and live carbon alone (user 2026-11-26: a twin of the figure for live biomass), in the first and last year
  # and the change; the maps are the run's average stock maps (the mean over the iterations)
  carbon_maps <- function(slug, what, f0, f1, pools) { c0 <- rd(f0 %||% NA_character_); c1 <- rd(f1 %||% NA_character_); if (is.null(c0) || is.null(c1)) return(invisible())
    v0 <- cv(c0); v1 <- cv(c1); s <- steps(c(v0, v1)); dv <- v1 - v0
    m <- unname(quantile(abs(dv[inz]), 0.99, na.rm = TRUE)); m <- if (m > 0) m else 1; b <- unique(signif(m * c(-1, -.5, -.2, -.05, .05, .2, .5, 1), 1))
    dbrk <- c(-Inf, b, Inf); fm <- function(x) format(x, trim = TRUE)
    dlab <- c(paste0("<", fm(b[1])), ifelse(abs(b[-length(b)] + b[-1]) < 1e-9, paste0("±", fm(b[-1])), fm(b[-length(b)])), paste0(">", fm(b[length(b)])))   # lower edges; the class around 0 as +/-
    tot <- function(v) sum(v[inz], na.rm = TRUE) * prod(res(el)) / 1e4 / 1e6
    mean_note <- if (X$nit > 1) sprintf(", the mean of %d iterations", X$nit) else ""
    map_figure(slug, sprintf("%s, %d and %d", what, y0, y1), list(
      list(k = classed(v0, s$brk), cols = RAMP_C(length(s$brk) - 1), lab = s$lab, title = sprintf("%s, %d (Mg C/ha)", what, y0), sub = sprintf("%.1f Tg C", tot(v0))),
      list(k = classed(v1, s$brk), cols = RAMP_C(length(s$brk) - 1), lab = s$lab, title = sprintf("%s, %d (Mg C/ha)", what, y1), sub = sprintf("%.1f Tg C%s", tot(v1), mean_note)),
      list(k = classed(dv, dbrk), cols = RAMP_CHG(length(dbrk) - 1), lab = dlab, title = sprintf("Change, %d-%d (Mg C/ha)", y0, y1), sub = sprintf("%+.1f Tg C; brown loss, green gain", tot(v1) - tot(v0)))),
      sprintf("%s (%s) in the first and last year of the run%s and the change between them; (a) and (b) share one scale, running to the 99.5th percentile.%s", what, pools, mean_note, relief)) }
  carbon_maps("carbon_change", "Total ecosystem carbon", X$carbon0, X$carbon1, "all 14 CBM pools")
  live_of <- function(h) if ("Biomass: Total" %in% names(h)) h[["Biomass: Total"]] else NA_character_
  carbon_maps("live_carbon_change", "Live carbon", live_of(X$hl0), live_of(X$hl1), "live biomass: stems, branches, foliage and roots")

  # ---- maps: the spread of carbon over the iterations (user 2026-12-09) -------------------------------------------------------
  # A run on a Build keeps the stock type maps of every iteration (lucasCore 2.6.0), so the spread the charts draw around a total can
  # be mapped cell by cell: the last year's total ecosystem carbon and live carbon of each iteration, their spread (as the charts':
  # the highest less the lowest, or the 95th less the 5th percentile of 20 iterations or more) in Mg C/ha and as a share of the
  # cell's mean. Left out when the run did not write those maps.
  FT <- if (has_it) it_stock_files(X, "Total Ecosystem") else NULL; FL <- if (has_it) it_stock_files(X, "Biomass: Total") else NULL
  has_cspread <- !is.null(FT)
  if (has_cspread) {
    w <- which(inz)
    cell_spread <- function(Fs) { n <- length(Fs); A <- vapply(Fs, function(fs) { v <- 0; for (f in fs) v <- v + cv(rast(f))[w]; v }, numeric(length(w)))
      mn <- rowMeans(A)
      sp <- if (n >= 20) { S <- matrix(A[order(row(A), A)], ncol = n, byrow = TRUE)   # (each row sorted; type 7 quantiles, as quantile())
          qv <- function(p) { h <- (n - 1) * p + 1; l <- floor(h); S[, l] + (h - l) * (S[, min(l + 1, n)] - S[, l]) }; qv(.95) - qv(.05)
        } else { cols <- lapply(seq_len(n), function(j) A[, j]); do.call(pmax, cols) - do.call(pmin, cols) }
      sp[is.na(mn)] <- NA; full <- function(v) { o <- rep(NA_real_, length(inz)); o[w] <- v; o }
      list(sp = full(sp), mn = full(mn), n = n, tg = colSums(A, na.rm = TRUE) * prod(res(el)) / 1e4 / 1e6) }
    RMP <- colorRampPalette(c("#eef0f5", "#8c96c6", "#4d3a7f")); SB <- c(0, 1, 2, 5, 10, 20, 50, Inf)
    how <- function(n) if (n >= 20) "95th less 5th percentile" else "highest less lowest iteration"
    # the classes of a spread in Mg C/ha: under 0.1 (no spread to speak of), then breaks at the 10th, 25th, 50th, 75th, 90th and 98th
    # percentile of the cells above it, rounded
    sbrk <- function(v) { pos <- v[inz & !is.na(v) & v >= 0.1]; p <- if (length(pos)) quantile(pos, c(.1, .25, .5, .75, .9, .98), names = FALSE) else numeric()
      b <- unique(c(0.1, ifelse(p >= 10, round(p), round(p, 1)))); b <- b[b >= 0.1]; fm <- function(x) format(x, big.mark = ",", trim = TRUE, scientific = FALSE, drop0trailing = TRUE)
      list(brk = c(-Inf, b, Inf), lab = c(paste0("<", fm(b[1])), if (length(b) > 1) vapply(b[-length(b)], fm, ""), paste0(">", fm(b[length(b)])))) }
    pan <- function(D, what) { s <- sbrk(D$sp); rel <- ifelse(!is.na(D$mn) & D$mn >= 1, 100 * D$sp / D$mn, NA_real_)
      list(list(k = classed(D$sp, s$brk), cols = RMP(length(s$brk) - 1), lab = s$lab, title = sprintf("%s: spread over %d iterations (Mg C/ha)", what, D$n),
                sub = sprintf("%s; median %.1f Mg C/ha", how(D$n), median(D$sp[inz], na.rm = TRUE))),
           list(k = classed(rel, SB), cols = RMP(7), lab = rep("", 7), edges = c("0", "1", "2", "5", "10", "20", "50", "more"), title = sprintf("%s: spread as a share of the mean (%%)", what),
                sub = sprintf("median %.0f%%; over 20%% on %.0f%% of the land; grey: under 1 Mg C/ha", median(rel[inz], na.rm = TRUE), 100 * mean(rel[inz] > 20, na.rm = TRUE)))) }
    DT <- cell_spread(FT); DL <- if (!is.null(FL)) cell_spread(FL) else NULL
    map_figure("carbon_spread", sprintf("Spread of carbon over the iterations, %d", y1), c(pan(DT, "Total ecosystem carbon"), if (!is.null(DL)) pan(DL, "Live carbon")),
      sprintf(paste0("How much each cell's carbon in %d differs over the run's iterations, from the stock maps the run keeps of every iteration. (a) Total ecosystem carbon: %s, where %d iterations have their maps ",
          "(their totals run from %.1f to %.1f Tg C). (b) The same as a share of the cell's mean over the iterations. %s",
          "The iterations differ by chance, in where fire, harvest and the other transitions fall: a cell disturbed in one iteration and not in another has a wide spread. ",
          "In a run on a Build with draws they also differ in each iteration's own growth and carbon values (FIA draws, non-forest draws, climate response draws), which widens the spread on undisturbed land as well. ",
          "The lightest class of (a)%s is land with no spread to speak of (under 0.1 Mg C/ha); the others are set by the spread of the rest of the land.%s"),
        y1, if (DT$n >= 20) "the 95th percentile of the iterations less the 5th" else "the highest iteration less the lowest", DT$n, min(DT$tg), max(DT$tg),
        if (!is.null(DL)) "(c, d) The same for live carbon (stems, branches, foliage and roots). " else "", if (!is.null(DL)) " and (c)" else "", relief)) }

  # ---- charts: land area by cover group --------------------------------------------------------------------------------------
  ar <- copy(X$area); ar[, Group := cover_group(Class)]; ag <- ar[, .(km2 = sum(ha) / 100), by = .(Timestep, Group)]
  gr <- names(COVER_COLS)[names(COVER_COLS) %in% ag$Group]; yy <- sort(unique(ag$Timestep))
  M <- sapply(gr, function(g) ag[Group == g][match(yy, Timestep), km2]); M[is.na(M)] <- 0
  chart_figure("land_area", "Land area by cover group", sprintf("(a) Area of each land cover group, %d-%d. (b) Its change since %d.%s", y0, y1, y0, SPR), 1, 2, h = 1150, draw = function() {
    low(); cs <- t(apply(M, 1, cumsum)); plot(NA, xlim = range(yy), ylim = c(0, max(cs) * 1.02), xlab = "", ylab = "Area (km2)", bty = "l", yaxt = "n")
    axis(2, at = axTicks(2), labels = format(axTicks(2), big.mark = ",", scientific = FALSE)); hgrid()
    for (j in rev(seq_along(gr))) polygon(c(yy, rev(yy)), c(cs[, j], rev(if (j > 1) cs[, j - 1] else rep(0, length(yy)))), col = COVER_COLS[gr[j]], border = NA); mark_line()
    ptitle(1, "Area by cover group"); under_legend(gr, fill = COVER_COLS[gr])
    low(); D <- sweep(M, 2, M[1, ])
    rg <- if (has_it) { ia <- copy(IT$area)[, Group := cover_group(Class)]
      setNames(lapply(gr, function(g) { r <- itrng(itmat(ia[Group == g, .(Iteration, Timestep, v = ha / 100)], yy), yy, FALSE); r$lo <- r$lo - M[1, g]; r$hi <- r$hi - M[1, g]; r }), gr) } else NULL
    plot(NA, xlim = range(yy), ylim = range(c(D, unlist(lapply(rg, function(r) c(r$lo, r$hi)))), na.rm = TRUE), xlab = "", ylab = sprintf("Change since %d (km2)", y0), bty = "l"); hgrid(); abline(h = 0, col = MUTED, lty = 2)
    for (g in names(rg)) band(yy, rg[[g]], COVER_COLS[g])
    for (g in gr) lines(yy, D[, g], col = COVER_COLS[g], lwd = 2); mark_line(); ptitle(2, sprintf("Change since %d", y0)); under_legend(gr, col = COVER_COLS[gr], lwd = 2) })

  # ---- charts: transitions, simulated and recorded ---------------------------------------------------------------------------
  tr <- X$trans[TransitionGroup %in% FAMILIES, .(km2 = sum(ha) / 100), by = .(Timestep, Family = TransitionGroup)]
  fams <- FAMILIES[FAMILIES %in% tr$Family]
  if (length(fams)) {
    ob <- if (!is.null(observed) && nrow(observed)) { o <- copy(observed); o[, Family := sub(":.*$", "", trimws(sub(" \\[Type\\]$", "", TransitionGroup)))]; o[Family %in% fams, .(km2 = sum(Area)), by = .(Timestep, Family)] } else NULL
    nc <- min(3, length(fams)); nr <- ceiling(length(fams) / nc); yrs <- (y0 + 1):y1
    chart_figure("transitions", "Transitions per year", sprintf("Area of each transition family per year in the run (bars)%s%s.%s", if (is.null(ps)) "" else sprintf("; titles give the area simulated to %d + the area projected after it, and the record (to %d) in brackets", ps, ps), if (is.null(ob)) "" else ", and in the Build's historical record (points; the Build's transition summary, which double counted urbanization and intensification in Builds run before 24 October 2026: rerun stage 6)", SPR),
      nr, nc, draw = function() for (i in seq_along(fams)) { s <- tr[Family == fams[i]][match(yrs, Timestep), km2]; s[is.na(s)] <- 0
        o <- if (!is.null(ob)) ob[Family == fams[i]][match(yrs, Timestep), km2] else NULL
        rg <- if (has_it) itrng(itmat(IT$trans[TransitionGroup == fams[i], .(Iteration, Timestep, v = ha / 100)], yrs), yrs) else NULL
        top <- max(c(s, o, rg$hi), 0.01, na.rm = TRUE) * 1.1
        b <- barplot(s, col = "#8da9c4", border = NA, space = .15, ylim = c(0, top), ylab = "km2 per year"); hgrid(); barplot(s, col = "#8da9c4", border = NA, space = .15, add = TRUE, axes = FALSE)
        if (has_it) whisk(b, rg)
        at <- which(yrs %% 5 == 0); axis(1, at = b[at], labels = yrs[at], cex.axis = .75)
        if (!is.null(o)) points(b, o, pch = 16, cex = .6, col = INK); mark_bar(b, yrs)
        fl <- if (fams[i] %in% names(FAMILY_LAB)) FAMILY_LAB[[fams[i]]] else fams[i]
        ptitle(i, if (is.null(ps)) sprintf("%s: %.0f km2 simulated%s", fl, sum(s), if (!is.null(o)) sprintf(", %.0f recorded", sum(o, na.rm = TRUE)) else "") else
          sprintf("%s: %.0f + %.0f km2%s", fl, sum(s[yrs <= ps]), sum(s[yrs > ps]), if (!is.null(o)) sprintf(" (%.0f recorded)", sum(o, na.rm = TRUE)) else "")) }) }

  # ---- charts: carbon stocks -------------------------------------------------------------------------------------------------
  if (!is.null(X$stocks) && nrow(X$stocks)) {
    st <- X$stocks[, .(Tg = sum(Mg) / 1e6), by = .(Timestep, StockGroup)]; yy <- sort(unique(st$Timestep))
    pools <- c(`Live biomass` = "Biomass: Total", `Dead wood` = "DOM: Deadwood", Litter = "DOM: Litter", Soil = "DOM: Soil")
    pc <- c(`Live biomass` = "#2b8152", `Dead wood` = "#a6611a", Litter = "#dfc27d", Soil = "#5a3a1c")
    M <- sapply(pools, function(g) st[StockGroup == g][match(yy, Timestep), Tg]); M[is.na(M)] <- 0; colnames(M) <- names(pools)
    te <- st[StockGroup == "Total Ecosystem"][match(yy, Timestep), Tg]
    chart_figure("carbon_stocks", "Carbon stocks", sprintf("(a) Carbon by pool, %d-%d. (b) The year-to-year change in total ecosystem carbon: the net ecosystem carbon balance, gain above zero.%s", y0, y1, if (has_it) sprintf(" Dotted lines and whiskers: %s%s.", SPREAD, if (is.null(ps)) "" else ", in the projection years") else ""), 1, 2, h = 1150, draw = function() {
      tm <- if (has_it && !is.null(IT$stocks)) itmat(IT$stocks[StockGroup == "Total Ecosystem", .(Iteration, Timestep, v = Mg / 1e6)], yy) else NULL
      rt <- if (!is.null(tm)) itrng(tm, yy, FALSE) else NULL
      low(); cs <- t(apply(M, 1, cumsum)); plot(NA, xlim = range(yy), ylim = c(0, max(cs, te, rt$hi, na.rm = TRUE) * 1.05), xlab = "", ylab = "Tg C", bty = "l"); hgrid()
      for (j in rev(seq_len(ncol(M)))) polygon(c(yy, rev(yy)), c(cs[, j], rev(if (j > 1) cs[, j - 1] else rep(0, length(yy)))), col = pc[j], border = NA)
      lines(yy, te, lwd = 2, col = INK)
      if (!is.null(rt)) { lines(yy, rt$lo, lty = 3, col = "white"); lines(yy, rt$hi, lty = 3, col = INK) }   # the spread of the total: dotted, white inside the stack and dark above it
      mark_line(); ptitle(1, if (is.null(rt)) sprintf("Carbon stocks: %.0f to %.0f Tg C", te[1], te[length(te)]) else sprintf("Carbon stocks: %.0f to %.0f Tg C (%.0f-%.0f)", te[1], te[length(te)], rt$lo[length(yy)], rt$hi[length(yy)]))
      under_legend(c(names(pc), "Total", if (!is.null(rt)) "Its spread"), fill = c(pc, NA, if (!is.null(rt)) NA), lty = c(rep(NA, 4), 1, if (!is.null(rt)) 3), col = c(rep(NA, 4), INK, if (!is.null(rt)) INK))
      low(); d <- diff(te); rd1 <- if (!is.null(tm)) itrng(apply(tm, 2, diff), yy[-1]) else NULL
      b <- barplot(d, col = ifelse(d >= 0, "#2b8152", "#a81d1a"), border = NA, ylab = "Tg C per year", ylim = range(c(d, rd1$lo, rd1$hi, 0), na.rm = TRUE) * 1.05); hgrid(); abline(h = 0, col = MUTED)
      if (!is.null(rd1)) whisk(b, rd1)
      at <- which(yy[-1] %% 5 == 0); axis(1, at = b[at], labels = yy[-1][at], cex.axis = .75); mark_bar(b, yy[-1]); ptitle(2, sprintf("Net ecosystem carbon balance (mean %+.2f Tg C/yr)", mean(d))) }) }

  # ---- carbon against the carrying capacity (the Build's Carbon Capacity maps; src/capacity.R; user 2026-11-18) -----------------
  # X$cap: capacity_maps() of the Build result, set by the stage. (a) the run's live biomass, dead wood and litter against the capacity
  # (the natural-regime mean) and its upper bound (old growth); (b) the stock as a share of the capacity; (c) the deficit by cause in
  # the first and last year, from the run's maps (when it wrote them); and maps of the capacity, the last year's stock and the difference
  C <- X$cap; cs <- if (!is.null(C) && exists("capacity_series", mode = "function")) capacity_series(X$stocks, C$total, C$upper_total) else NULL
  if (!is.null(cs)) {
    c0y <- capacity_year(C, X$sc0, X$hl0, scn); c1y <- capacity_year(C, X$sc1, X$hl1, scn); has_split <- !is.null(c0y) && !is.null(c1y)
    pools <- c(`Live biomass` = "Biomass: Total", `Dead wood` = "DOM: Deadwood", Litter = "DOM: Litter"); pc <- c(`Live biomass` = "#2b8152", `Dead wood` = "#a6611a", Litter = "#dfc27d")
    stc <- X$stocks[, .(Tg = sum(Mg) / 1e6), by = .(Timestep, StockGroup)]; yy <- cs$Timestep
    M <- sapply(pools, function(g) stc[StockGroup == g][match(yy, Timestep), Tg]); M[is.na(M)] <- 0; n1 <- nrow(cs); has_up <- !is.na(C$upper_total)
    # the spread over the iterations (user 2026-11-26): the stock of the three pools by iteration, as Tg C and as a share of the capacity
    rk <- if (has_it && !is.null(IT$stocks)) itrng(itmat(IT$stocks[StockGroup %in% pools, .(Iteration, Timestep, v = Mg / 1e6)], yy), yy) else NULL
    rsh <- if (is.null(rk)) NULL else list(lo = 100 * rk$lo / C$total, hi = 100 * rk$hi / C$total, keep = rk$keep)
    chart_figure("carbon_capacity", "Carbon against the carrying capacity", paste0(
      "The carrying capacity is what the land would hold in live biomass, dead wood and litter under its potential natural vegetation and natural fire regime: for forest, the mean stock of a landscape of the type ",
      "burning at its natural stand-replacing fire return interval (LANDFIRE), from the Build's own stock curves; land that is forest keeps its type, natural grassland and shrubland their class (unless Carbon Capacity Options says otherwise), and LANDFIRE Biophysical Settings say what developed and farmed ",
      "land would carry. Soil is not counted. It is fixed at the Build's historical climate. ",
      sprintf("(a) The run's stock of the three pools against the capacity%s. (b) The stock as a share of the capacity; above 100%% the land holds more than its natural regime would keep (fire exclusion, for one). ", if (has_up) " and its upper bound, the same land at the old-growth end of its curves" else ""),
      if (has_split) sprintf("(c) The deficit (capacity less stock) by cause in %d and %d, from the run's maps: developed and farmed land; disturbed land waiting to return to its cover; and, on land in its potential cover, live biomass (for forest, stands younger or older than the natural regime's mean age; a cell's stocking is in its capacity) apart from dead wood and litter (which also follow stand age: a landscape under its natural regime holds recently burned stands, rich in dead wood, and old ones; and, in part, the disturbance the Build starts each stand after, Carbon Assumptions: Spin-up). A cause's value is net of land above its capacity; and natural grassland, shrubland and barren land whose capacity is mostly forest (forest at the start that has since converted and, when Carbon Capacity Options counts it so, land LANDFIRE BpS maps as forest potential).", y0, y1) else "",
      if (!is.null(rk)) paste0(SPR, if (has_split) " The split by cause in (c) is of the run's mean maps (the mean over the iterations); the range in its title is the total deficit's." else "") else ""),
      1, if (has_split) 3 else 2, h = 1150, draw = function() {
        low(); cum <- t(apply(M, 1, cumsum)); top <- max(cum, cs$Capacity, if (has_up) cs$UpperBound, na.rm = TRUE) * 1.06
        plot(NA, xlim = range(yy), ylim = c(0, top), xlab = "", ylab = "Tg C", bty = "l"); hgrid()
        for (j in rev(seq_len(ncol(M)))) polygon(c(yy, rev(yy)), c(cum[, j], rev(if (j > 1) cum[, j - 1] else rep(0, length(yy)))), col = pc[j], border = NA)
        abline(h = C$total, lwd = 2, col = INK); if (has_up) abline(h = C$upper_total, lty = 2, col = MUTED); mark_line()
        if (!is.null(rk)) { lines(yy, rk$lo, lty = 3, col = "white"); lines(yy, rk$hi, lty = 3, col = INK) }   # (as the carbon stocks figure: white inside the stack, dark above it)
        ptitle(1, sprintf("Stock %.0f of %.0f Tg C capacity in %d%s", cs$Stock[n1], C$total, y1, if (is.null(rk)) "" else sprintf(" (%.0f-%.0f)", rk$lo[n1], rk$hi[n1])))
        under_legend(c(names(pc), "Carrying capacity", if (has_up) "Upper bound (old growth)", if (!is.null(rk)) "Spread of the stock"), fill = c(pc, NA, if (has_up) NA, if (!is.null(rk)) NA),
                     lty = c(rep(NA, 3), 1, if (has_up) 2, if (!is.null(rk)) 3), col = c(rep(NA, 3), INK, if (has_up) MUTED, if (!is.null(rk)) INK))
        low(); plot(NA, xlim = range(yy), ylim = range(c(cs$RealisedShare, 100, rsh$lo, rsh$hi), na.rm = TRUE) + c(-3, 3), xlab = "", ylab = "% of the carrying capacity", bty = "l"); hgrid(); abline(h = 100, col = MUTED, lty = 2)
        if (!is.null(rsh)) { band(yy, rsh, "#2b8152"); lines(yy, rsh$lo, col = "#2b8152", lwd = .7); lines(yy, rsh$hi, col = "#2b8152", lwd = .7) }
        lines(yy, cs$RealisedShare, lwd = 2, col = "#2b8152"); mark_line()
        ptitle(2, sprintf("Share of the capacity: %.0f%% in %d, %.0f%% in %d%s", cs$RealisedShare[1], y0, cs$RealisedShare[n1], y1, if (is.null(rsh)) "" else sprintf(" (%.0f-%.0f%%)", rsh$lo[n1], rsh$hi[n1])))
        if (has_split) { low(); S <- rbind(c0y$split, c1y$split); S <- S[, colSums(abs(S)) > 1e-9, drop = FALSE]; colnames(S) <- CAPACITY_CAUSE_LABELS[match(colnames(S), CAPACITY_CAUSES)]; bc <- c("#b9b4a6", "#8c6d31")
          b <- barplot(S, beside = TRUE, col = bc, border = NA, ylim = range(c(0, S)) * 1.15, ylab = "Tg C below the capacity", cex.names = .75); hgrid(); abline(h = 0, col = MUTED)
          barplot(S, beside = TRUE, col = bc, border = NA, add = TRUE, axes = FALSE, names.arg = rep("", ncol(S)))
          ptitle(3, sprintf("Deficit by cause: %.0f Tg C in %d, %.0f in %d%s", sum(S[1, ]), y0, sum(S[2, ]), y1, if (is.null(rk)) "" else sprintf(" (%.0f-%.0f)", C$total - rk$hi[n1], C$total - rk$lo[n1])))
          under_legend(c(as.character(y0), as.character(y1)), fill = bc) } })
    if (!is.null(c1y)) {
      rc <- C$grid; rs <- setValues(rast(C$grid), c1y$stock); vc <- cv(rc); vs1 <- cv(rs); s <- steps(c(vc, vs1)); dv <- vs1 - vc
      m <- unname(quantile(abs(dv[inz]), 0.99, na.rm = TRUE)); m <- if (is.finite(m) && m > 0) m else 1; b <- unique(signif(m * c(-1, -.5, -.2, -.05, .05, .2, .5, 1), 1))
      dbrk <- c(-Inf, b, Inf); fm <- function(x) format(x, trim = TRUE)
      dlab <- c(paste0("<", fm(b[1])), ifelse(abs(b[-length(b)] + b[-1]) < 1e-9, paste0("±", fm(b[-1])), fm(b[-length(b)])), paste0(">", fm(b[length(b)])))
      tot <- function(v) sum(v[inz], na.rm = TRUE) * prod(res(el)) / 1e4 / 1e6
      map_figure("carbon_capacity_map", sprintf("Carbon against the carrying capacity, %d", y1), list(
        list(k = classed(vc, s$brk), cols = RAMP_C(length(s$brk) - 1), lab = s$lab, title = "Carrying capacity (Mg C/ha)", sub = sprintf("%.1f Tg C; live biomass, dead wood and litter", C$total)),
        list(k = classed(vs1, s$brk), cols = RAMP_C(length(s$brk) - 1), lab = s$lab, title = sprintf("%sStock of the same pools, %d (Mg C/ha)", if (X$nit > 1) "Mean " else "", y1),
             sub = sprintf("%.1f Tg C%s", tot(vs1), if (X$nit > 1) sprintf("; the mean of %d iterations", X$nit) else "")),
        list(k = classed(dv, dbrk), cols = RAMP_CHG(length(dbrk) - 1), lab = dlab, title = sprintf("%sStock less capacity, %d (Mg C/ha)", if (X$nit > 1) "Mean " else "", y1), sub = "brown below the capacity, green above")),
        sprintf("(a) The carbon carrying capacity: live biomass, dead wood and litter under each cell's potential natural vegetation and natural fire regime (the Build's Carbon Capacity map). (b) The run's stock of those pools in its last year%s. (c) The difference; a forest cell older than its regime's mean stands above its capacity, a young or cleared one below. (a) and (b) share one scale.%s%s",
                if (X$nit > 1) sprintf(", the mean of its %d iterations", X$nit) else "",
                if (X$nit <= 1) "" else if (has_cspread) " The spread of carbon over the iterations is mapped in Spread of carbon over the iterations, and the spread of this stock's total is charted in Carbon against the carrying capacity." else
                  " This run kept no stock maps of each iteration (a run on a Build made with lucasCore 2.6.0 or later keeps them), so the spread over the iterations is not mapped; Carbon against the carrying capacity charts the spread of the totals.", relief)) } }

  # ---- charts: carbon fluxes -------------------------------------------------------------------------------------------------
  # (a) productivity and respiration; (b) losses by cause and NBP; (c) emissions to the atmosphere by driver; (d) carbon carried off the
  # land; (e) the mean balance, NPP to NBP; (f) NBP by the land cover it came from (user, 2026-11-10: "include a couple more plots ...
  # to expand on the sources and types of the carbon losses")
  if (!is.null(X$flows) && nrow(X$flows)) {
    fl <- X$flows[, .(Tg = sum(Mg) / 1e6), by = .(Timestep, FlowGroup)]; yy <- sort(unique(fl$Timestep))
    g <- function(nm) { v <- fl[FlowGroup == nm][match(yy, Timestep), Tg]; v[is.na(v)] <- 0; v }
    LO <- if (!is.null(X$losses) && nrow(X$losses)) X$losses else NULL
    # a matrix of yearly series (rows: the keys present, in order; Tg C) from a table with Timestep, a key column and Mg
    ymat <- function(d, key, keys) { keys <- keys[keys %in% d[[key]]]; m <- matrix(0, length(keys), length(yy), dimnames = list(keys, NULL))
      for (k in keys) { s <- d[d[[key]] == k, .(Tg = sum(Mg) / 1e6), by = Timestep]; v <- s[match(yy, Timestep), Tg]; v[is.na(v)] <- 0; m[k, ] <- v }; m }
    B_GROUPS <- c("LULC: Emission", "LULC: Harvest", "Harvest: Agriculture", "Emission: Drained Organic Soil -> Atmosphere [Type]")   # (b): what NBP subtracts, and drained peat
    Lb <- if (is.null(LO)) NULL else ymat(LO[FlowGroup %in% B_GROUPS], "Cause", names(LOSS_COLS))
    E <- if (is.null(LO)) NULL else {
      e <- LO[FlowGroup == "LULC: Emission"][, Driver := emis_driver(TransitionType)]
      e <- rbind(e, LO[FlowGroup == "LULC: Emission Peat"][, Driver := "Fire: peat"], LO[grepl("^Emission: Drained", FlowGroup)][, Driver := "Drained peat"])
      m <- ymat(e, "Driver", c("Fire", names(EMIS_COLS)))
      if ("Fire" %in% rownames(m)) { pe <- if ("Fire: peat" %in% rownames(m)) m["Fire: peat", ] else 0
        m <- rbind(`Fire: vegetation` = m["Fire", ] - pe, m[rownames(m) != "Fire", , drop = FALSE]) }
      m[names(EMIS_COLS)[names(EMIS_COLS) %in% rownames(m)], , drop = FALSE] }
    R <- if (is.null(LO)) NULL else {
      r <- LO[FlowGroup %in% c("LULC: Harvest", "Harvest: Agriculture", "Lateral Flux")]
      r[, Kind := fcase(FlowGroup == "Harvest: Agriculture", "Crop harvest", FlowGroup == "Lateral Flux", "Lateral export (water)", Cause == "Forest harvest", "Forest harvest wood",
                        default = "Wood from land use change")]
      ymat(r, "Kind", names(REM_COLS)) }
    stack_bars <- function(M, cols, ylab, line = NULL) { M <- M[rowSums(abs(M)) > 0, , drop = FALSE]; cols <- cols[rownames(M)]
      yl <- range(c(0, colSums(pmax(M, 0)), colSums(pmin(M, 0)), line)) * 1.1
      b <- barplot(pmax(M, 0), col = cols, border = NA, ylim = yl, ylab = ylab); hgrid(); abline(h = 0, col = MUTED)
      barplot(pmax(M, 0), col = cols, border = NA, add = TRUE, axes = FALSE); if (any(M < 0)) barplot(pmin(M, 0), col = cols, border = NA, add = TRUE, axes = FALSE)
      if (!is.null(line)) lines(b, line, lwd = 2, col = "#3b6ea8")
      at <- which(yy %% 5 == 0); axis(1, at = b[at], labels = yy[at], cex.axis = .75); mark_bar(b, yy); list(b = b, M = M, cols = cols) }
    legend_means <- function(M, cols, extra = NULL) { lab <- sprintf("%s (%.3g)", rownames(M), rowMeans(M))
      if (length(extra)) under_legend(c(lab, extra), fill = c(cols, NA), lty = c(rep(NA, nrow(M)), 1), col = c(rep(NA, nrow(M)), "#3b6ea8")) else under_legend(lab, fill = cols) }
    nbp <- g("Net Biome Productivity")
    # (g) live carbon a transition kills and leaves on the land (LULC: Mortality: live pools to dead wood, litter and soil), by cause
    Kl <- if (is.null(LO)) NULL else ymat(LO[FlowGroup == "LULC: Mortality"], "Cause", names(LOSS_COLS))
    has_k <- !is.null(Kl) && nrow(Kl) > 0 && sum(Kl) > 0
    cap <- paste("(a) Net primary productivity, heterotrophic respiration and net ecosystem productivity.",
      "(b) Carbon lost each year by cause: what each transition emits and removes (fire, including peat; forest harvest, its wood and slash; land use change, mostly the emissions",
      "and wood of urbanization and agricultural expansion), crop harvest (carried off the field each year and mostly respired off site within the year) and drained peat (oxidized under",
      "cropland and pasture; part of heterotrophic respiration); net biome productivity, the change in ecosystem carbon, is net ecosystem productivity less the transitions' losses and crop harvest.",
      "(c) Carbon emitted to the atmosphere by the transitions and drained peat, by driver (fire split into vegetation and peat). (d) Carbon carried off the land: wood from forest harvest and",
      "land use change (to the Forestry Sector), crop harvest (to the Agriculture Sector) and wetland carbon carried away by water (to Aquatic).",
      "(e) The mean carbon balance: net primary productivity less decomposition and lateral export is net ecosystem productivity, less the losses of (b) is net biome productivity.",
      "(f) Net biome productivity by the land cover it came from (a transition's losses count to the class the land left).",
      if (has_k) paste("(g) Live carbon killed by a transition and left on the land, by cause: it moves to dead wood, litter and soil, is not a loss in its year, and is respired as it decays",
                       "(part of heterotrophic respiration in later years). Drought and insect mortality emits nothing in its year and removes nothing, so it shows here and not in (b) to (d).") else "",
      "Legends give each series' mean, Tg C per year.", if (has_it) sprintf("Shading in (a) and around net biome productivity in (b): %s. Whiskers in (e): the spread of the period mean over the iterations, where the run keeps the flow by iteration (net primary productivity, decomposition, net ecosystem productivity, fire and net biome productivity).", SPREAD) else "")
    # three columns (user 2026-11-26)
    chart_figure("carbon_fluxes", "Carbon fluxes", cap, if (has_k) 3 else 2, 3, w = 3600, h = if (has_k) 3500 else 2400, draw = function() {
      # (a)
      low(); a <- cbind(NPP = g("Net Primary Productivity"), Rh = g("Emission: Total Rh"), NEP = g("Net Ecosystem Productivity"))
      fg <- c(NPP = "Net Primary Productivity", Rh = "Emission: Total Rh", NEP = "Net Ecosystem Productivity")
      frng <- function(nm) itrng(itmat(IT$flows[FlowGroup == nm, .(Iteration, Timestep, v = Mg / 1e6)], yy), yy)
      rg <- if (has_it && !is.null(IT$flows)) lapply(fg, frng) else NULL
      plot(NA, xlim = range(yy), ylim = range(c(0, a, unlist(lapply(rg, function(r) c(r$lo, r$hi)))), na.rm = TRUE), xlab = "", ylab = "Tg C per year", bty = "l"); hgrid(); abline(h = 0, col = MUTED, lty = 2)
      fc <- c(NPP = "#2b8152", Rh = "#a6611a", NEP = "#3b6ea8"); for (k in names(rg)) band(yy, rg[[k]], fc[k], .2)
      for (k in colnames(a)) lines(yy, a[, k], col = fc[k], lwd = 2); mark_line()
      ptitle(1, "Productivity and respiration"); under_legend(c("Net primary productivity", "Heterotrophic respiration", "Net ecosystem productivity"), col = fc, lwd = 2)
      # (b)
      low(); has_b <- !is.null(Lb) && nrow(Lb) > 0
      L <- if (has_b) Lb else rbind(`Transition emissions` = g("LULC: Emission"), Harvest = g("LULC: Harvest"))   # a run read without the losses table
      lcol <- if (has_b) LOSS_COLS[rownames(L)] else c("#c93a1d", "#6b6b6b")
      rn <- if (has_it && !is.null(IT$flows)) frng("Net Biome Productivity") else NULL
      b <- barplot(-L, col = lcol, border = NA, ylim = range(c(-colSums(L), nbp, rn$lo, rn$hi, 0), na.rm = TRUE) * 1.1, ylab = "Tg C per year"); hgrid(); abline(h = 0, col = MUTED)
      if (!is.null(rn)) band(b, rn, "#3b6ea8")
      lines(b, nbp, lwd = 2, col = "#3b6ea8"); at <- which(yy %% 5 == 0); axis(1, at = b[at], labels = yy[at], cex.axis = .75); mark_bar(b, yy)
      ptitle(2, sprintf("Losses by cause and net biome productivity (mean %+.3g Tg C/yr)", mean(nbp))); legend_means(L, lcol, "Net biome productivity")
      # (c)
      low()
      if (!is.null(E) && nrow(E)) { s <- stack_bars(E, EMIS_COLS, "Tg C emitted per year"); ptitle(3, sprintf("Emissions to the atmosphere by driver (mean %.3g Tg C/yr)", sum(rowMeans(s$M)))); legend_means(s$M, s$cols)
      } else { plot.new(); ptitle(3, "Emissions by driver: not in this run's output") }
      # (d)
      low()
      if (!is.null(R) && nrow(R)) { s <- stack_bars(R, REM_COLS, "Tg C carried off per year"); ptitle(4, sprintf("Carbon carried off the land (mean %.3g Tg C/yr)", sum(rowMeans(s$M)))); legend_means(s$M, s$cols)
      } else { plot.new(); ptitle(4, "Carbon carried off the land: not in this run's output") }
      # (e) the balance, as a waterfall of means
      par(mar = c(10, 5, 3, 1))
      lat <- if (!is.null(R) && "Lateral export (water)" %in% rownames(R)) mean(R["Lateral export (water)", ]) else 0
      st <- c(`Net primary productivity` = mean(g("Net Primary Productivity")), Decomposition = -mean(g("Emission: Total Rh")), `Lateral export` = -lat)
      nep <- mean(g("Net Ecosystem Productivity")); oth <- nep - sum(st); if (abs(oth) > 1e-6 * max(abs(st))) st <- c(st, Other = oth)
      lm <- if (has_b) rowMeans(Lb[rownames(Lb) != "Drained peat", , drop = FALSE]) else c(Losses = mean(g("LULC: Emission") + g("LULC: Harvest")))
      steps <- c(st, `Net ecosystem productivity` = NA, -lm, `Net biome productivity` = NA); tot <- is.na(steps)
      run <- 0; lo <- hi <- numeric(length(steps)); lvl <- numeric(length(steps))
      for (i in seq_along(steps)) { if (tot[i]) { steps[i] <- run; lo[i] <- min(0, run); hi[i] <- max(0, run) } else { lo[i] <- min(run, run + steps[i]); hi[i] <- max(run, run + steps[i]); run <- run + steps[i] }; lvl[i] <- run }
      wcol <- ifelse(tot, "#3b6ea8", ifelse(steps > 0, "#2b8152", ifelse(names(steps) %in% names(LOSS_COLS), LOSS_COLS[names(steps)], "#a6611a")))
      # whiskers (user 2026-11-26): the spread over the iterations of the period mean, where the run kept the flow by iteration (NPP,
      # decomposition, NEP, fire emissions, NBP); a year before the iterations part counts its one value
      wl <- wh <- rep(NA_real_, length(steps))
      if (has_it && !is.null(IT$flows)) {
        pmean <- function(d, mean_v) { m <- itmat(d, yy); k <- yy <= IT$from; m[k, ] <- mean_v[k]; colMeans(m) }
        put <- function(nm, v, total = FALSE) { i <- match(nm, names(steps)); if (is.na(i) || !length(v)) return(invisible()); base <- if (total || i == 1) 0 else lvl[i - 1]
          wl[i] <<- base + min(v); wh[i] <<- base + max(v) }
        fpm <- function(nm) pmean(IT$flows[FlowGroup == nm, .(Iteration, Timestep, v = Mg / 1e6)], g(nm))
        put("Net primary productivity", fpm("Net Primary Productivity")); put("Decomposition", -fpm("Emission: Total Rh"))
        put("Net ecosystem productivity", fpm("Net Ecosystem Productivity"), TRUE); put("Net biome productivity", fpm("Net Biome Productivity"), TRUE)
        if (has_b && "Fire" %in% rownames(Lb) && !is.null(IT$losses)) put("Fire", -pmean(IT$losses[FlowGroup == "LULC: Emission" & Cause == "Fire", .(Iteration, Timestep, v = Mg / 1e6)], Lb["Fire", ])) }
      plot(NA, xlim = c(.5, length(steps) + .5), ylim = range(c(0, lo, hi, wl, wh), na.rm = TRUE) * 1.15, xaxt = "n", xlab = "", ylab = "Tg C per year (mean)", bty = "l"); hgrid(); abline(h = 0, col = MUTED)
      rect(seq_along(steps) - .38, lo, seq_along(steps) + .38, hi, col = wcol, border = NA)
      segments(seq_len(length(steps) - 1) + .38, lvl[-length(lvl)], seq_len(length(steps) - 1) + 1 - .38, lvl[-length(lvl)], col = MUTED, lty = 3)
      ok <- !is.na(wl); if (any(ok)) { xi <- seq_along(steps)[ok]; segments(xi, wl[ok], xi, wh[ok], col = INK, lwd = .9); segments(xi - .1, wl[ok], xi + .1, wl[ok], col = INK, lwd = .9); segments(xi - .1, wh[ok], xi + .1, wh[ok], col = INK, lwd = .9) }
      text(seq_along(steps), pmax(hi, wh, na.rm = TRUE) + diff(par("usr")[3:4]) * .02, sprintf("%+.3g", steps), cex = .65, adj = c(.5, 0), col = INK)
      axis(1, at = seq_along(steps), labels = names(steps), las = 2, cex.axis = .7, tick = FALSE)
      ptitle(5, sprintf("Mean carbon balance, %d-%d", yy[1], yy[length(yy)]))
      # (f) NBP by land cover
      low()
      if (!is.null(X$nbp_cls) && nrow(X$nbp_cls)) { nc <- copy(X$nbp_cls)[, Group := balance_group(Class)]
        s <- stack_bars(ymat(nc, "Group", names(BAL_COLS)), BAL_COLS, "Tg C per year", line = nbp)
        ptitle(6, "Net biome productivity by land cover"); legend_means(s$M, s$cols, "Net biome productivity")
      } else { plot.new(); ptitle(6, "Net biome productivity by land cover: not in this run's output") }
      # (g) live carbon killed and left on the land
      if (has_k) { low(); s <- stack_bars(Kl, LOSS_COLS, "Tg C killed per year")
        ptitle(7, sprintf("Live carbon killed and left on the land (mean %.3g Tg C/yr)", sum(rowMeans(s$M)))); legend_means(s$M, s$cols) } }) }

  # ---- charts: wetland methane (lucasCore 1.5; drawn when the run's wetlands released any) -----------------------------------
  # (a) carbon released as methane each year by the kind of wetland; (b) net biome productivity as CO2, and with that methane counted
  # at its CO2 equivalent instead of as CO2. Methane is part of heterotrophic respiration, so (a) is already inside NEP and NBP.
  M4 <- X$ch4
  if (!is.null(M4) && nrow(M4) && !is.null(X$flows) && nrow(X$flows) && M4[FlowGroup == "Emission: Wetland CH4", sum(Mg)] > 0) {
    y4 <- sort(unique(X$flows$Timestep)); ser <- function(d) { s <- d[, .(v = sum(Mg)), by = Timestep]; v <- s[match(y4, Timestep), v]; v[is.na(v)] <- 0; v }
    c4 <- M4[FlowGroup == "Emission: Wetland CH4"][, Kind := methane_kind(Class)]; kinds <- names(CH4_COLS)[names(CH4_COLS) %in% c4$Kind]
    Mk <- do.call(rbind, lapply(kinds, function(k) ser(c4[Kind == k]) / 1e3)); rownames(Mk) <- kinds   # Gg C as CH4 per year
    tot <- colSums(Mk) / 1e3; e4 <- ser(M4[FlowGroup == "Emission: Wetland CH4 (CO2e)"]) / 1e6          # Tg C; Tg CO2e
    wgt <- if (sum(tot) > 0 && sum(e4) > 0) sum(e4) / sum(tot) else NA_real_                               # CO2e per unit of methane carbon, as the run counted it
    extra <- e4 - 3.67 * tot                                                                                 # what methane adds over the same carbon as CO2
    nb <- ser(X$flows[FlowGroup == "Net Biome Productivity"]) / 1e6 * 3.67; rh <- ser(X$flows[FlowGroup == "Emission: Total Rh"]) / 1e6
    chart_figure("wetland_methane", "Wetland methane", paste0(
      "(a) Carbon released to the atmosphere as methane by wetland soil and litter each year, by the kind of wetland, in thousand tonnes of carbon (Gg C). It is part of heterotrophic respiration ",
      sprintf("(%.2g%% of it over the run), so it is already inside net ecosystem and net biome productivity. ", 100 * sum(tot) / sum(rh)),
      if (is.na(wgt)) "(b) Net biome productivity as CO2 (carbon x 3.67); this run has no CO2 equivalent for its methane. " else
        sprintf("(b) Net biome productivity as CO2 (carbon x 3.67), and with wetland methane counted at its CO2 equivalent (%.3g per unit of methane carbon) instead of as CO2; the bars are the difference. ", wgt),
      "Positive is uptake by the land. Legends give each series' mean per year."), 1, 2, h = 1150, draw = function() {
        low(); Ms <- Mk[rowSums(Mk) > 0, , drop = FALSE]; cs <- CH4_COLS[rownames(Ms)]
        b <- barplot(Ms, col = cs, border = NA, ylim = c(0, max(colSums(Ms)) * 1.1), ylab = "Gg C as CH4 per year"); hgrid(); barplot(Ms, col = cs, border = NA, add = TRUE, axes = FALSE)
        at <- which(y4 %% 5 == 0); axis(1, at = b[at], labels = y4[at], cex.axis = .75); mark_bar(b, y4)
        ptitle(1, sprintf("Methane from wetlands (mean %.3g Gg C/yr)", mean(colSums(Ms)))); under_legend(sprintf("%s (%.3g)", rownames(Ms), rowMeans(Ms)), fill = cs)
        low(); wm <- nb - extra
        plot(NA, xlim = range(y4) + c(-.6, .6), ylim = range(c(0, nb, wm, -extra)) * 1.08, xlab = "", ylab = "Tg CO2e per year", bty = "l"); hgrid(); abline(h = 0, col = MUTED, lty = 2)
        rect(y4 - .4, 0, y4 + .4, -extra, col = "#a0468c", border = NA)
        lines(y4, nb, col = "#3b6ea8", lwd = 2); lines(y4, wm, col = "#6a3d9a", lwd = 2); mark_line()
        ptitle(2, sprintf("NBP with methane as CO2e (mean %+.3g Tg CO2e/yr)", mean(wm)))
        under_legend(c(sprintf("NBP as CO2 (%+.3g)", mean(nb)), sprintf("Methane beyond its carbon as CO2 (%+.3g)", -mean(extra)), sprintf("NBP with methane as CO2e (%+.3g)", mean(wm))),
                     col = c("#3b6ea8", NA, "#6a3d9a"), lwd = c(2, NA, 2), fill = c(NA, "#a0468c", NA)) }) }

  # ---- charts: harvested wood products (stage 18's result on this run, when there is one) ------------------------------------
  # (a) carbon stored in products in use and in landfills and dumps, with the interval of the total; (b) NBP with and without the
  # change in that store (the production approach)
  ws <- wp_tg(X, "Stored"); wn <- nbp_products(X)
  if (nrow(ws) && nrow(wn)) {
    wu <- wp_tg(X, c("InUse", "Recovered"))[match(ws$Timestep, Timestep)]; wl <- wp_tg(X, c("Landfill", "Dump"))[match(ws$Timestep, Timestep)]
    ivl <- if (any(ws$Upper > ws$Lower)) "the shading the interval over the parameter draws" else "the published parameters (no draws)"
    chart_figure("wood_products", "Harvested wood products", paste0(sprintf("Stage 18 (Wood Products, result %d) on this run, the USFS harvested wood products model (production approach). ", attr(X$wp, "scenario")),
      "(a) Carbon stored in harvested wood products: in use (products in use and recovered for reuse) and in landfills and dumps, including what was harvested before the run and is still stored; ",
      sprintf("the dashed lines the interval of the total. (b) Net biome productivity of the ecosystem (harvest counted as a loss) and with the change in carbon stored in products added (%s). Means in Tg C per year.", ivl)),
      1, 2, h = 1150, draw = function() {
        low(); yy <- ws$Timestep; u <- wu$Tg; l <- wl$Tg; u[is.na(u)] <- 0; l[is.na(l)] <- 0
        plot(NA, xlim = range(yy), ylim = c(0, max(ws$Upper, u + l, na.rm = TRUE) * 1.05), xlab = "", ylab = "Tg C", bty = "l"); hgrid()
        polygon(c(yy, rev(yy)), c(rep(0, length(yy)), rev(l)), col = "#8c6d31", border = NA)
        polygon(c(yy, rev(yy)), c(l, rev(l + u)), col = "#d9a441", border = NA)
        if (any(ws$Upper > ws$Lower)) { lines(yy, ws$Lower, lty = 2, col = INK); lines(yy, ws$Upper, lty = 2, col = INK) }
        mark_line(); n1 <- nrow(ws)
        ptitle(1, sprintf("Carbon stored in products, %d: %.3g Tg C (%.3g-%.3g)", yy[n1], ws$Tg[n1], ws$Lower[n1], ws$Upper[n1]))
        under_legend(c("In use", "Landfills and dumps"), fill = c("#d9a441", "#8c6d31"))
        low(); yy <- wn$Timestep; dw <- wn$Tg - wn$NBP   # the change in carbon stored in products, as bars on the zero line
        plot(NA, xlim = range(yy), ylim = range(c(0, wn$NBP, wn$Lower, wn$Upper, dw)) * 1.05, xlab = "", ylab = "Tg C per year", bty = "l"); hgrid(); abline(h = 0, col = MUTED, lty = 2)
        rect(yy - .4, 0, yy + .4, dw, col = "#d9a441", border = NA)
        if (any(wn$Upper > wn$Lower)) polygon(c(yy, rev(yy)), c(wn$Lower, rev(wn$Upper)), col = adjustcolor("#2b8152", .25), border = NA)
        lines(yy, wn$NBP, col = "#3b6ea8", lwd = 2); lines(yy, wn$Tg, col = "#2b8152", lwd = 2); mark_line()
        ptitle(2, sprintf("NBP with wood products (mean %+.3g Tg C/yr)", mean(wn$Tg)))
        under_legend(c(sprintf("Ecosystem NBP (%+.3g)", mean(wn$NBP)), sprintf("Change in products (%+.3g)", mean(dw)), sprintf("NBP with products (%+.3g)", mean(wn$Tg))),
                     col = c("#3b6ea8", NA, "#2b8152"), lwd = c(2, NA, 2), fill = c(NA, "#d9a441", NA)) }) }

  # ---- charts: carbon by secondary stratum -----------------------------------------------------------------------------------
  if (!is.null(X$unit_c) && nrow(X$unit_c) > 1 && uniqueN(X$unit_c$Unit) > 1) {
    u <- dcast(X$unit_c, Unit ~ Timestep, value.var = "Mg"); setnames(u, c("Unit", "c0", "c1")); u <- merge(u, X$unit_a, by = "Unit")
    u[, `:=`(name = sub("^[^:]*: ", "", Unit), d0 = c0 / ha, d1 = c1 / ha, chg = (c1 - c0) / ha, Tg1 = c1 / 1e6)]
    # whiskers (user 2026-11-26): the last year's carbon of the lowest and highest iteration (the first year is the same in every one)
    ci <- X$unit_ci; has_w <- !is.null(ci) && nrow(ci) && uniqueN(ci$Iteration) > 1
    if (has_w) { w <- ci[, .(lo = min(Mg), hi = max(Mg)), by = Unit]; u <- merge(u, w, by = "Unit", all.x = TRUE); u[, `:=`(clo = (lo - c0) / ha, chi = (hi - c0) / ha, Tlo = lo / 1e6, Thi = hi / 1e6)] }
    u <- u[order(chg)]
    hbar <- function(v, lo, hi, nm, col, xlab) { xl <- range(c(0, v, if (has_w) c(lo, hi)), na.rm = TRUE); xl <- xl + c(-1, 1) * diff(xl) * .04
      b <- barplot(v, names.arg = nm, horiz = TRUE, col = col, border = NA, cex.names = .7, xlab = xlab, xlim = xl)
      if (has_w) { ok <- !is.na(lo); segments(lo[ok], b[ok], hi[ok], b[ok], col = INK, lwd = .9); segments(lo[ok], b[ok] - .15, lo[ok], b[ok] + .15, col = INK, lwd = .9); segments(hi[ok], b[ok] - .15, hi[ok], b[ok] + .15, col = INK, lwd = .9) } }
    chart_figure("carbon_by_unit", "Carbon by secondary stratum", sprintf("(a) Change in mean total ecosystem carbon density, %d-%d, by secondary stratum. (b) Total ecosystem carbon in %d.%s", y0, y1, y1,
        if (has_w) sprintf(" Bars: the mean of the iterations; whiskers: the lowest and highest of the %d iterations.", uniqueN(ci$Iteration)) else ""),
      1, 2, h = max(960, 300 + 60 * nrow(u)), draw = function() {   # at least one chart row's height: 2 units (Great Dismal Swamp, 2026-11-10) left 420 px, less than the margins
        par(mar = c(4.5, 12, 3, 1)); hbar(u$chg, u$clo, u$chi, u$name, ifelse(u$chg >= 0, "#2b8152", "#a81d1a"), "Mg C/ha")
        abline(v = 0, col = MUTED); ptitle(1, sprintf("Change in carbon density, %d-%d", y0, y1))
        o <- order(u$Tg1); hbar(u$Tg1[o], u$Tlo[o], u$Thi[o], u$name[o], "#2b8152", "Tg C")
        ptitle(2, sprintf("Total ecosystem carbon, %d", y1)) }) }

  rbindlist(K$rows) }
