suppressMessages(library(rsyncrosim)); lib <- suppressWarnings(ssimLibrary("F:/lucasCore/dev/libs/Pyrome 27.ssim", session = session()))
t0 <- Sys.time(); r <- run(scenario(lib, 72)); cat(sprintf("result %d in %.0f min\n", scenarioId(r), as.numeric(difftime(Sys.time(), t0, units = "mins"))))
