# run-sabine-test.R - sea-level rise in a projection on the Sabine NWR library (to-do 2, 2026-12-01): Projection Setup on the Build
# (handed over from the historical run), Projection Climate with Sea Level on, and a projection; each made with the package's tools
# and run in turn, timed. Two Projection Climate results (sea level on and off) for the comparison.
# Usage: Rscript dev/sea-level/run-sabine-test.R [library = dev/libs/Sabine SLR.ssim] [--build=4] [--historical=6] [--years=30] [--ssp=SSP2-4.5]
#        [--no-migration]   (2.5: a third pair, sea level on with marsh migration unticked, for the migration test)
suppressPackageStartupMessages({ library(rsyncrosim); library(data.table) })
a <- commandArgs(TRUE); pos <- a[!grepl("^--", a)]; opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), a, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
lib <- normalizePath(if (length(pos)) pos[1] else file.path("dev", "libs", "Sabine SLR.ssim"), winslash = "/")
B <- opt("build", "4"); H <- opt("historical", "6"); YRS <- opt("years", "30"); SSP <- opt("ssp", "SSP2-4.5")
rs <- file.path(R.home("bin"), "Rscript.exe")
tool <- function(t, ...) { o <- system2(rs, c(shQuote(file.path("tools", t)), shQuote(lib), shQuote(c(...))), stdout = TRUE, stderr = TRUE); cat(tail(o, 3), sep = "\n")
  id <- suppressWarnings(as.integer(tail(o, 1))); if (is.na(id)) stop(t, " gave no scenario id"); id }
L <- ssimLibrary(lib)
run_id <- function(id, what) { t0 <- Sys.time(); R <- run(rsyncrosim::scenario(L, id)); rid <- scenarioId(R)
  cat(sprintf("%s: scenario %d -> result %d in %.1f min\n", what, id, rid, as.numeric(difftime(Sys.time(), t0, units = "mins")))); rid }

s9 <- tool("new-projection-setup.R", sprintf("--build=%s", B), sprintf("--historical=%s", H), "--end=2100", "--method=None", "--name=Projection Setup", "--replace")
# (Sabine has no drought and insect mortality on record: from 2026-12-01 stage 9 projects none and goes on; it had stopped the setup)
r9 <- run_id(s9, "Projection Setup")
mk <- function(name, on) { id <- tool("new-projection-climate.R", sprintf("--scenario=%s", SSP), "--model=ACCESS-CM2", sprintf("--build=%s", B), sprintf("--setup=%d", r9), sprintf("--name=%s", name), "--replace")
  S <- rsyncrosim::scenario(L, id); if (!isFALSE(on)) saveDatasheet(S, data.frame(Enabled = TRUE, Migration = !identical(on, "nomig")), "lucasCore_SeaLevel"); id }
c_on <- run_id(mk(sprintf("Climate %s, sea level", SSP), TRUE), "Projection Climate, sea level on")
c_off <- run_id(mk(sprintf("Climate %s", SSP), FALSE), "Projection Climate, sea level off")
p_on <- run_id(tool("new-projection.R", sprintf("--build=%d", r9), sprintf("--climate=%d", c_on), sprintf("--years=%s", YRS), "--iterations=1", sprintf("--name=Projection %s sea level", SSP), "--replace"), "Projection, sea level on")
p_off <- run_id(tool("new-projection.R", sprintf("--build=%d", r9), sprintf("--climate=%d", c_off), sprintf("--years=%s", YRS), "--iterations=1", sprintf("--name=Projection %s", SSP), "--replace"), "Projection, sea level off")
if ("--no-migration" %in% a) { c_nm <- run_id(mk(sprintf("Climate %s, sea level, no migration", SSP), "nomig"), "Projection Climate, sea level on, no migration")
  p_nm <- run_id(tool("new-projection.R", sprintf("--build=%d", r9), sprintf("--climate=%d", c_nm), sprintf("--years=%s", YRS), "--iterations=1", sprintf("--name=Projection %s sea level, no migration", SSP), "--replace"), "Projection, sea level on, no migration")
  cat(sprintf("no migration: climate %d, projection %d\n", c_nm, p_nm)) }
cat(sprintf("results: setup %d, climate %d (sea level) and %d, projections %d (sea level) and %d\n", r9, c_on, c_off, p_on, p_off))
