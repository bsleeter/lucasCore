# =============================================================================
# loca2-fetch.R - download LOCA2 CONUS monthly runs into a data home's LOCA2 folder, outside a library run
# =============================================================================
# For a national copy (many models at once) the Data Download stage would hold a SyncroSim run open for hours; this fetches the same
# files to the same place (<home>/climate/loca2/<gcm>/<member>/<run>/<var>/), from UCSD's CONUS tree (the regional "west" tree has
# answered 403 since November 2026). Runs come from defaults/download/loca2-catalog.csv; the member is the handler's: r1i1p1f1, else
# the model's first. A file is skipped when a file of the same variable, run and years is already there (any version tag).
# Downloads resume (curl Range) and land as <name>.part until complete. Afterwards record them: Rscript tools/loca2-register.R <home>.
# Usage: Rscript tools/loca2-fetch.R <home> [--models=a,b] [--scenarios=ssp245,ssp370,ssp585] [--conns=6] [--dry]
# =============================================================================
suppressPackageStartupMessages({ library(data.table); library(curl) })
a <- commandArgs(TRUE); pos <- a[!grepl("^--", a)]; if (!length(pos)) stop("usage: Rscript tools/loca2-fetch.R <home> [--dry]")
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), a, value = TRUE); if (length(m)) strsplit(sub(sprintf("^--%s=", k), "", m[1]), ",")[[1]] else d }
here <- tryCatch(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE)))), error = function(e) "tools")
pkg <- normalizePath(file.path(here, ".."), winslash = "/")
place <- file.path(normalizePath(pos[1], winslash = "/"), "climate", "loca2"); dir.create(place, recursive = TRUE, showWarnings = FALSE)
cat2 <- fread(file.path(pkg, "defaults", "download", "loca2-catalog.csv"))
models <- opt("models", sort(unique(cat2$Model))); scen <- opt("scenarios", c("ssp245", "ssp370", "ssp585")); conns <- as.integer(opt("conns", "6"))
first <- function(m) if ("r1i1p1f1" %in% m) "r1i1p1f1" else sort(m)[1]
runs <- rbindlist(lapply(models, function(g) { mem <- first(unique(cat2[Model == g, Member])); cat2[Model == g & Member == mem & Scenario %in% c("historical", scen) & Conus == "yes"] }))
runs <- runs[Model %in% runs[Scenario != "historical", unique(Model)]]   # a historical run alone is no use
B <- "https://cirrus.ucsd.edu/~pierce/LOCA2/NAmer/%s/0p0625deg/%s/%s/%s/"
dirs <- runs[, .(Model, Member, Scenario, v = rep(c("pr", "tasmax", "tasmin"), each = .N))][, url := sprintf(B, Model, Member, Scenario, v)]

# folder listings, a few at a time, asked again when the server drops one
listing <- setNames(rep(list(NULL), nrow(dirs)), dirs$url)
for (round in 1:5) { todo <- names(listing)[vapply(listing, is.null, TRUE)]; if (!length(todo)) break
  p <- new_pool(host_con = 4)
  for (u in todo) local({ uu <- u; multi_add(new_handle(url = uu), pool = p, done = function(r) if (r$status_code == 200) listing[[uu]] <<- rawToChar(r$content), fail = function(e) NULL) })
  multi_run(pool = p); if (round > 1) Sys.sleep(5) }
if (any(vapply(listing, is.null, TRUE))) stop(sum(vapply(listing, is.null, TRUE)), " UCSD listings failed, e.g. ", names(listing)[vapply(listing, is.null, TRUE)][1])
files <- rbindlist(lapply(seq_len(nrow(dirs)), function(i) { h <- listing[[dirs$url[i]]]
  f <- unique(regmatches(h, gregexpr(sprintf('(?<=href=")%s[.][^"]*?[.]monthly[.]nc(?=")', dirs$v[i]), h, perl = TRUE))[[1]])
  if (length(f)) data.table(dirs[i, .(Model, Member, Scenario, v)], url = paste0(dirs$url[i], f), file = f) }))
files[, years := regmatches(file, regexpr("[0-9]{4}-[0-9]{4}", file))]
files[, dest := file.path(place, Model, Member, Scenario, v, file)]
# already there: same variable, run and years under any version tag (the west cut does not count: it is not CONUS)
have <- function(d, v, y) { f <- list.files(dirname(d), sprintf("^%s[.].*[.]%s[.]LOCA_16thdeg_v[0-9]+[.]monthly[.]nc$", v, y)); length(f) > 0 }
files[, held := mapply(have, dest, v, years)]
get <- files[held == FALSE]
cat(sprintf("%d runs of %d models (first member each); %d files listed, %d already here, %d to fetch\n", nrow(runs), uniqueN(runs$Model), nrow(files), sum(files$held), nrow(get)))
print(get[, .(files = .N), by = .(Model, Member, Scenario)][, .(runs = paste(sprintf("%s(%d)", Scenario, files), collapse = " ")), by = .(Model, Member)])
if ("--dry" %in% a || !nrow(get)) quit(save = "no")

for (d in unique(dirname(get$dest))) dir.create(d, recursive = TRUE, showWarnings = FALSE)
# in batches of `conns`: handed all at once, curl queues the rest and the queued transfers fail while waiting. A failed file goes
# back to the end of the list, up to 5 tries
t0 <- Sys.time(); left <- get[, tries := 0L]; done <- 0L
while (nrow(left) && any(left$tries < 5)) {
  b <- left[tries < 5][seq_len(min(conns, sum(left$tries < 5)))]
  r <- multi_download(b$url, paste0(b$dest, ".part"), resume = TRUE, progress = FALSE, multiplex = FALSE, timeout = Inf)
  ok <- r$success %in% TRUE & r$status_code %in% c(200, 206, 416)
  for (i in which(ok)) file.rename(paste0(b$dest[i], ".part"), b$dest[i])
  for (i in which(!ok)) cat(sprintf("  failed (try %d): %s: %s %s\n", b$tries[i] + 1, basename(b$dest[i]), r$status_code[i], r$error[i]))
  left[dest %in% b$dest[!ok], tries := tries + 1L]; left <- left[!dest %in% b$dest[ok]]; done <- done + sum(ok)
  cat(sprintf("%d done, %d left (%.0f min)\n", done, nrow(left), as.numeric(difftime(Sys.time(), t0, units = "mins")))) }
if (nrow(left)) { print(left[, .(url)]); stop(nrow(left), " files not fetched; run again to resume") }
cat(sprintf("fetched %d files, %.0f GB, in %.0f min. Next: Rscript tools/loca2-register.R %s\n", nrow(get), sum(file.size(get$dest)) / 1e9,
  as.numeric(difftime(Sys.time(), t0, units = "mins")), pos[1]))
