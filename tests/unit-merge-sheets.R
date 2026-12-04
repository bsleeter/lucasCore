# =============================================================================
# unit-merge-sheets.R - sheets a multiprocessing job brings back (package.xml), no SyncroSim
# =============================================================================
# SyncroSim merges a job's result back sheet by sheet, only the sheets its transformer lists (Transformer.GetDataSheetsForMerge). A
# stage that writes the starting maps must also list their grid row, stsim_InitialConditionsSpatialProperties, or a result run side by
# side comes back without it and a projection on it stops ("Object reference not set", sea-level Climate results until 2026-12-04).
# Usage: Rscript tests/unit-merge-sheets.R
# =============================================================================
pkg <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."), winslash = "/")
ok <- 0; bad <- 0
expect <- function(what, cond, detail = "") { if (isTRUE(cond)) { ok <<- ok + 1; cat("pass:", what, "\n") } else { bad <<- bad + 1; cat("FAIL:", what, detail, "\n") } }
x <- xml2::read_xml(file.path(pkg, "package.xml"))
tr <- xml2::xml_find_all(x, "//transformer[dataSheet]")
writes <- function(t, sheet) { d <- xml2::xml_find_all(t, sprintf("dataSheet[@name='%s']", sheet)); length(d) && any(xml2::xml_attr(d, "type") %in% c("Output", "Both")) }
w <- tr[vapply(tr, writes, TRUE, sheet = "stsim_InitialConditionsSpatial")]
expect("some stages write the starting maps", length(w) >= 5)
for (t in w) expect(sprintf("%s also brings back the maps' grid row", xml2::xml_attr(t, "name")), writes(t, "stsim_InitialConditionsSpatialProperties"))
expect("Projection Climate is one of them (sea level writes the setup's maps)", "ProjectionClimate" %in% xml2::xml_attr(w, "name"))
cat(sprintf("\n%d passed, %d failed\n", ok, bad)); if (bad) quit(status = 1)
