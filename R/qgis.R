# Step 06: the QGIS / QField project output/Eemwandeling.qgz.
#
# The project (layers, styles, labels, forms for field notes, PDOK
# background map) is kept as a template in qgis/Eemwandeling.qgs. It refers to
# the layers of output/Eemwandeling_kaartlagen.gpkg and the GeoTIFFs by
# relative path and by layer name, so it does not have to be rebuilt when the
# data change: this step only copies it next to the GeoPackage.
#
# To change the look: open output/Eemwandeling.qgz in QGIS, adjust it, and save
# it with Project > Save As... as qgis/Eemwandeling.qgs (QGIS project, not
# .qgz) in the repository; keep "relative paths" on (Project > Properties >
# General). The template was made with scripts/06_qgis_project.py (PyQGIS,
# QGIS 3.34); that script is no longer needed to run the pipeline.
#
# The layer "Veldcontroles (bewerkbaar)" points to
# ../data/veldcontroles/veldcontroles.gpkg, outside output/, so field checks
# survive every run; this step creates that file when it does not exist yet.
# For a phone, use the QField package from the release (README).

#' Step 06: copy the QGIS project template into output/
#'
#' Writes a .qgz (zipped project) when a zip program is available, otherwise
#' the plain .qgs (QGIS and QField open both).
#'
#' @param cfg Settings from [eem_config()].
#' @return Path of the project file, invisibly.
step_qgis_project <- function(cfg = eem_config()) {
  ensure_dirs(cfg)
  template <- file.path(cfg$root, "qgis", "Eemwandeling.qgs")
  stopifnot(file.exists(template), file.exists(file.path(cfg$out, "Eemwandeling_kaartlagen.gpkg")))
  ensure_field_checks(cfg)
  qgs <- file.path(cfg$out, "Eemwandeling.qgs")
  file.copy(template, qgs, overwrite = TRUE)
  qgz <- file.path(cfg$out, "Eemwandeling.qgz")
  zipped <- tryCatch(
    {
      unlink(qgz)
      old <- setwd(cfg$out)
      on.exit(setwd(old), add = TRUE)
      utils::zip(basename(qgz), basename(qgs), flags = "-q")
      file.exists(qgz)
    },
    error = \(e) FALSE,
    warning = \(w) FALSE
  )
  if (zipped) {
    unlink(qgs)
    out <- qgz
  } else {
    out <- qgs
  }
  message("-> ", out)
  invisible(out)
}
