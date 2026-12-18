# 00_config.R ------------------------------------------------------------
# Configuración compartida por todos los scripts: rutas, paquetes, CRS y
# la tabla de fuentes. Cada script la carga con source("R/00_config.R").
# Correr siempre desde la raíz del repo (donde está este README).

if (!file.exists("R/00_config.R")) {
  stop("Corré los scripts desde la raíz del repositorio (setwd a la carpeta del repo).")
}

paquetes <- c("sf", "dplyr", "tidyr", "readr", "readxl", "stringr", "purrr",
              "ggplot2", "arrow", "leaflet", "htmlwidgets", "scales", "jsonlite",
              "rmapshaper", "units")
faltan <- paquetes[!vapply(paquetes, requireNamespace, logical(1), quietly = TRUE)]
if (length(faltan) > 0) {
  stop("Faltan paquetes: ", paste(faltan, collapse = ", "),
       "\nInstalalos con install.packages(c(", paste0('"', faltan, '"', collapse = ", "), "))")
}
suppressPackageStartupMessages({
  library(sf); library(dplyr); library(tidyr); library(readr); library(stringr)
  library(purrr); library(ggplot2)
})

# Rutas
DIR_RAW  <- "data/raw"
DIR_PROC <- "data/processed"
DIR_FIG  <- "output/figuras"
DIR_TAB  <- "output/tablas"
DIR_DOCS <- "docs"
for (d in c(DIR_RAW, DIR_PROC, DIR_FIG, DIR_TAB, DIR_DOCS)) dir.create(d, showWarnings = FALSE, recursive = TRUE)

# CRS
# - 4326 (WGS84, grados) para leer las fuentes y para Leaflet.
# - 9498 (POSGAR 2007 / CABA 2019, metros) para medir distancias: es la
#   proyección oficial de la Ciudad, con origen en el centro de CABA, así que
#   la distorsión de distancias dentro de la ciudad es despreciable.
CRS_GEO  <- 4326
CRS_CABA <- 9498
# - "Gauss-Krüger Buenos Aires" (GKBA): proyección local anterior a 2019,
#   que sigue usando el padrón de escuelas (point_x / point_y). No tiene
#   código EPSG; se define a mano. Se verificó en 01 que con esta definición
#   todas las escuelas caen dentro de CABA y en su comuna declarada.
CRS_GKBA <- "+proj=tmerc +lat_0=-34.629269 +lon_0=-58.4633 +k=0.999998 +x_0=100000 +y_0=100000 +ellps=intl +units=m +no_defs"

# Fuentes (también documentadas en el README)
fuentes <- read_csv("data/fuentes.csv", show_col_types = FALSE)

ruta_raw <- function(id) {
  f <- fuentes$archivo[fuentes$id == id]
  if (length(f) != 1) stop("Fuente desconocida: ", id)
  file.path(DIR_RAW, f)
}

# Chequeo con mensaje claro: si falla, el script se detiene.
chequear <- function(condicion, mensaje) {
  if (!isTRUE(condicion)) stop("CHEQUEO FALLIDO: ", mensaje, call. = FALSE)
  message("  OK  ", mensaje)
  invisible(TRUE)
}
