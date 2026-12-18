# 01_descarga.R ----------------------------------------------------------
# Baja todas las fuentes a data/raw/, registra cuándo y qué se bajó, y
# chequea que cada archivo se lea bien y tenga lo esperado.
# Si un chequeo falla, el script se detiene con un mensaje.
#
# Entrada: data/fuentes.csv
# Salida:  data/raw/* y data/raw/registro_descargas.csv

source("R/00_config.R")
options(timeout = 1800)  # el parquet del censo pesa ~140 MB

# 1. Descarga -------------------------------------------------------------
message("\n== Descarga")
registro <- map_dfr(seq_len(nrow(fuentes)), function(i) {
  f <- fuentes[i, ]
  destino <- file.path(DIR_RAW, f$archivo)
  if (file.exists(destino) && file.size(destino) > 0) {
    message("  ya está: ", f$archivo)
  } else {
    message("  bajando: ", f$archivo)
    download.file(f$url, destino, mode = "wb", quiet = TRUE)
  }
  tibble(id = f$id, archivo = f$archivo, url = f$url,
         bytes = file.size(destino),
         md5 = unname(tools::md5sum(destino)),
         fecha_descarga = format(file.mtime(destino), "%Y-%m-%d"))
})
write_csv(registro, file.path(DIR_RAW, "registro_descargas.csv"))

# Algunos portales devuelven una página HTML en vez del archivo cuando el
# enlace cambió. Lo detectamos mirando los primeros bytes.
es_html <- function(path) {
  x <- readBin(path, "raw", 200)
  txt <- iconv(rawToChar(x[x != as.raw(0)]), "latin1", "UTF-8", sub = "")
  grepl("<!doctype html|<html", txt, ignore.case = TRUE, useBytes = TRUE)
}
for (a in registro$archivo) {
  chequear(!es_html(file.path(DIR_RAW, a)), paste(a, "es un archivo de datos (no una página HTML)"))
}

# 2. Censo 2022 por radio ---------------------------------------------------
# El parquet trae todo el país en formato largo: una fila por
# radio x variable x categoría, con el conteo de unidades.
message("\n== Censo 2022 (conteos por radio)")
censo <- arrow::open_dataset(ruta_raw("censo_radios")) |>
  filter(valor_provincia == "02") |>         # 02 = CABA
  collect()

radios_caba <- unique(censo$id_geo)
chequear(length(radios_caba) == 3820, "CABA tiene 3.820 radios censales")
chequear(all(nchar(radios_caba) == 9), "los códigos de radio tienen 9 dígitos (PP DDD FF RR)")

totales <- censo |>
  filter(codigo_variable %in% c("HOGAR_NBI_TOT", "PERSONA_P02")) |>
  group_by(codigo_variable) |>
  summarise(n = sum(conteo))
hogares <- totales$n[totales$codigo_variable == "HOGAR_NBI_TOT"]
personas <- totales$n[totales$codigo_variable == "PERSONA_P02"]
message(sprintf("  hogares: %s | personas en viviendas particulares: %s",
                format(hogares, big.mark = ".", decimal.mark = ","),
                format(personas, big.mark = ".", decimal.mark = ",")))
# Valor oficial: 1.406.735 hogares (IDECBA, Informe de resultados 1877, 2024)
chequear(hogares == 1406735, "el total de hogares coincide con el oficial publicado (1.406.735)")
# Población total oficial: 3.121.707, incluye viviendas colectivas y
# situación de calle, que no están en esta base de viviendas particulares.
chequear(personas < 3121707 && personas > 0.98 * 3121707,
         "la población en viviendas particulares es apenas menor a la total oficial (3.121.707)")

vars_necesarias <- c("HOGAR_NBI_TOT", "HOGAR_NBI_HAC", "HOGAR_H20CP",
                     "HOGAR_EDUHOG", "HOGAR_IPMH", "PERSONA_P02")
chequear(all(vars_necesarias %in% censo$codigo_variable),
         "están todas las variables del índice (NBI, hacinamiento, clima educativo, IPMH)")

# Cada variable de hogar debe sumar lo mismo en cada radio (son el mismo
# universo de hogares contado de distintas formas).
consistencia <- censo |>
  filter(codigo_variable %in% c("HOGAR_NBI_TOT", "HOGAR_H20CP", "HOGAR_EDUHOG", "HOGAR_IPMH")) |>
  group_by(id_geo, codigo_variable) |>
  summarise(n = sum(conteo), .groups = "drop") |>
  group_by(id_geo) |>
  summarise(rango = max(n) - min(n))
chequear(all(consistencia$rango == 0),
         "en cada radio, todas las variables de hogar suman el mismo total de hogares")

# 3. Diccionario -------------------------------------------------------------
meta <- arrow::read_parquet(ruta_raw("censo_meta"))
chequear(all(vars_necesarias %in% meta$codigo_variable), "el diccionario documenta todas las variables usadas")

# 4. Cartografía de radios ---------------------------------------------------
message("\n== Cartografía de radios")
geo <- arrow::read_parquet(ruta_raw("radios_geo"), as_data_frame = TRUE) |>
  filter(PROV == "02")
geo <- st_as_sf(geo |> mutate(geometry = st_as_sfc(geometry)), crs = CRS_GEO)
chequear(nrow(geo) == 3820, "la cartografía tiene 3.820 polígonos para CABA")
chequear(setequal(geo$COD_2022, radios_caba), "los códigos de la cartografía y del censo coinciden uno a uno")
chequear(!any(duplicated(geo$COD_2022)), "no hay polígonos duplicados")
invalidos <- sum(!st_is_valid(geo))
message("  polígonos con geometría inválida (se reparan en 02): ", invalidos)

# La población de la cartografía (POB_TOT_P) es la población en viviendas
# particulares del radio: debe coincidir con la que contamos en el censo.
pob_censo <- censo |> filter(codigo_variable == "PERSONA_P02") |>
  group_by(id_geo) |> summarise(pob = sum(conteo))
cruce <- geo |> st_drop_geometry() |> select(COD_2022, POB_TOT_P) |>
  inner_join(pob_censo, by = c("COD_2022" = "id_geo"))
chequear(mean(cruce$POB_TOT_P == cruce$pob) > 0.99,
         sprintf("la población por radio coincide entre cartografía y censo (%.1f%% de radios idénticos)",
                 100 * mean(cruce$POB_TOT_P == cruce$pob)))

# 5. Comunas -------------------------------------------------------------------
message("\n== Comunas")
comunas <- st_read(ruta_raw("comunas"), quiet = TRUE)
chequear(nrow(comunas) == 15, "hay 15 comunas")
area_km2 <- sum(st_area(st_transform(comunas, CRS_CABA))) |> units::set_units("km^2") |> as.numeric()
chequear(abs(area_km2 - 203) < 3, sprintf("la superficie total es ~203 km2 (da %.1f)", area_km2))

# El departamento censal (DDD) de CABA es la comuna: 007 = comuna 1, 014 = 2, ... (x7)
deptos <- sort(unique(substr(radios_caba, 3, 5)))
chequear(identical(as.integer(deptos) / 7, as.numeric(1:15)),
         "los 15 departamentos censales (007, 014, ..., 105) equivalen a las 15 comunas")

# 6. EAH: ingreso per cápita familiar por comuna -------------------------------
message("\n== EAH (IPCF por comuna, 2022)")
eah <- readxl::read_excel(ruta_raw("eah_ipcf"), sheet = "2022", col_names = FALSE,
                          .name_repair = "minimal")
eah <- eah |> setNames(c("comuna", "ipcf")) |>
  filter(str_detect(comuna, "^\\d+$")) |>
  mutate(comuna = as.integer(comuna), ipcf = as.numeric(ipcf))
chequear(nrow(eah) == 15 && setequal(eah$comuna, 1:15), "la EAH 2022 trae las 15 comunas")
chequear(all(eah$ipcf > 10000 & eah$ipcf < 1e6), "los IPCF están en un rango plausible para pesos de 2022")
print(eah |> arrange(ipcf), n = 15)

# 7. Servicios ---------------------------------------------------------------------
message("\n== Servicios")
caba <- st_union(st_transform(comunas, CRS_CABA))
dentro_caba <- function(x, tol_m = 200) {
  # proporción de puntos dentro de CABA (con tolerancia por bordes)
  mean(lengths(st_intersects(st_transform(x, CRS_CABA), st_buffer(caba, tol_m))) > 0)
}

# Escuelas: el padrón trae coordenadas en la proyección local GKBA
escuelas <- read_delim(ruta_raw("escuelas"), delim = ";", locale = locale(decimal_mark = ","),
                       show_col_types = FALSE)
chequear(all(c("point_x", "point_y", "sector_desc", "Oferta_CABA_cod", "comuna") %in% names(escuelas)),
         "el padrón de escuelas tiene coordenadas, sector y oferta")
message("  establecimientos: ", nrow(escuelas), " | sin coordenadas: ", sum(is.na(escuelas$point_x)))
esc_sf <- escuelas |> filter(!is.na(point_x)) |>
  st_as_sf(coords = c("point_x", "point_y"), crs = CRS_GKBA)
chequear(dentro_caba(esc_sf) > 0.99, "más del 99% de las escuelas cae dentro de CABA (confirma que el CRS es GKBA)")
# Chequeo cruzado: la comuna declarada en el padrón vs. la comuna donde cae el punto
esc_com <- st_join(st_transform(esc_sf, CRS_CABA), st_transform(comunas["comuna"], CRS_CABA) |> rename(comuna_geo = comuna))
coinc <- mean(as.integer(esc_com$comuna) == as.integer(esc_com$comuna_geo), na.rm = TRUE)
chequear(coinc > 0.95, sprintf("la comuna del padrón coincide con la ubicación en el %.1f%% de las escuelas", 100 * coinc))

cesac <- read_csv(ruta_raw("cesac"), show_col_types = FALSE) |>
  st_as_sf(wkt = "geometry", crs = CRS_GEO)
cmb <- st_read(ruta_raw("cmb"), quiet = TRUE)
hosp <- st_read(ruta_raw("hospitales"), quiet = TRUE)
subte <- st_read(ruta_raw("subte"), quiet = TRUE)

for (nm in c("cesac", "cmb", "hosp", "subte")) {
  x <- get(nm)
  message(sprintf("  %-6s %3d puntos", nm, nrow(x)))
  chequear(all(st_geometry_type(x) == "POINT"), paste(nm, ": todas las geometrías son puntos"))
  chequear(dentro_caba(x) == 1, paste(nm, ": todos los puntos caen dentro de CABA"))
}
chequear(nrow(subte) >= 90, "hay al menos 90 estaciones de subte")

message("\nTodo OK. Archivos en ", DIR_RAW, "; registro en ", file.path(DIR_RAW, "registro_descargas.csv"))
