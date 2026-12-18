# 02_limpieza.R ----------------------------------------------------------
# Arma dos insumos limpios:
#   1. data/processed/radios.gpkg: un polígono por radio censal con los
#      indicadores del censo ya calculados como proporciones de hogares.
#   2. data/processed/servicios.gpkg: una capa por tipo de servicio.
#
# Entrada: data/raw/* (ver 01_descarga.R)

source("R/00_config.R")

# 1. Indicadores por radio ------------------------------------------------------
message("\n== Indicadores censales por radio")
censo <- arrow::open_dataset(ruta_raw("censo_radios")) |>
  filter(valor_provincia == "02",
         codigo_variable %in% c("HOGAR_NBI_TOT", "HOGAR_NBI_HAC", "HOGAR_H20CP",
                                "HOGAR_EDUHOG", "HOGAR_IPMH", "PERSONA_P02",
                                "HOGAR_H19", "HOGAR_H15_17_18")) |>
  select(id_geo, codigo_variable, valor_categoria, conteo) |>
  collect() |>
  mutate(cat = as.integer(valor_categoria))

# Suma los conteos de las categorías elegidas de una variable, por radio
contar <- function(var, cats = NULL) {
  censo |>
    filter(codigo_variable == var, is.null(cats) | cat %in% cats) |>
    group_by(id_geo) |>
    summarise(n = sum(conteo), .groups = "drop")
}
unir <- function(...) reduce(list(...), full_join, by = "id_geo")

ind <- unir(
  contar("PERSONA_P02")                    |> rename(personas = n),
  contar("HOGAR_NBI_TOT")                  |> rename(hogares = n),
  contar("HOGAR_NBI_TOT", 1)               |> rename(h_nbi = n),
  # Hacinamiento: 2 o más personas por cuarto (categorías 5 y 6 de H20CP).
  # Es el umbral habitual de "hacinamiento" (el crítico, > 3, es parte del NBI).
  contar("HOGAR_H20CP", 5:6)               |> rename(h_hacin = n),
  contar("HOGAR_NBI_HAC", 1)               |> rename(h_hacin_critico = n),
  # Clima educativo del hogar (INDEC): promedio de años de escolaridad de
  # los miembros de 18 años y más. 1 = muy bajo ... 5 = muy alto;
  # 9 = no corresponde (hogares sin miembros de 18+), se excluye del denominador.
  contar("HOGAR_EDUHOG", 1:5)              |> rename(h_clima_valido = n),
  contar("HOGAR_EDUHOG", 1:2)              |> rename(h_clima_bajo = n),
  contar("HOGAR_EDUHOG", 4:5)              |> rename(h_clima_alto = n),
  # Índice de privación material de los hogares (IPMH, INDEC). No entra al
  # índice: se usa en 03 como validación externa a nivel radio.
  contar("HOGAR_IPMH", 2:4)                |> rename(h_ipmh = n),
  # Capas descriptivas de servicios domiciliarios (no entran al índice):
  # - cocina con garrafa, gas en tubo, leña u otro: proxy de falta de acceso
  #   a gas de red. No se cuenta la electricidad, porque muchos edificios
  #   nuevos de nivel alto son "todo eléctrico" sin que sea una privación.
  contar("HOGAR_H19", 3:6)                 |> rename(h_sin_gas = n),
  # - sin inodoro con descarga de agua y desagüe a red pública (cloaca)
  contar("HOGAR_H15_17_18", 2:4)           |> rename(h_sin_cloaca = n)
) |>
  mutate(across(-id_geo, \(x) replace_na(x, 0L)))

# Promedio de clima educativo (1-5) por radio
clima_prom <- censo |>
  filter(codigo_variable == "HOGAR_EDUHOG", cat %in% 1:5) |>
  group_by(id_geo) |>
  summarise(clima_prom = sum(cat * conteo) / sum(conteo))

ind <- ind |>
  left_join(clima_prom, by = "id_geo") |>
  mutate(
    comuna        = as.integer(substr(id_geo, 3, 5)) / 7L,
    fraccion      = substr(id_geo, 6, 7),
    pct_nbi       = h_nbi / hogares,
    pct_hacin     = h_hacin / hogares,
    pct_hacin_crit= h_hacin_critico / hogares,
    pct_clima_bajo= h_clima_bajo / h_clima_valido,
    pct_clima_alto= h_clima_alto / h_clima_valido,
    pct_ipmh      = h_ipmh / hogares,
    pct_sin_gas   = h_sin_gas / hogares,
    pct_sin_cloaca= h_sin_cloaca / hogares
  )

chequear(nrow(ind) == 3820, "hay una fila por radio (3.820)")
chequear(all(ind$h_nbi <= ind$hogares & ind$h_hacin <= ind$hogares), "ningún numerador supera su denominador")
chequear(all(ind$h_hacin_critico <= ind$h_hacin), "el hacinamiento crítico (>3) es un subconjunto del hacinamiento (>=2)")
chequear(all(ind$comuna %in% 1:15), "todos los radios tienen comuna 1 a 15")
tot_gas <- sum(ind$h_sin_gas) / sum(ind$hogares); tot_clo <- sum(ind$h_sin_cloaca) / sum(ind$hogares)
message(sprintf("  CABA: %.1f%% de hogares cocina con garrafa u otro combustible; %.1f%% sin baño con descarga a cloaca",
                100 * tot_gas, 100 * tot_clo))
chequear(tot_gas > 0.03 && tot_gas < 0.10 && tot_clo > 0.005 && tot_clo < 0.05,
         "las proporciones de CABA de gas y saneamiento están en el rango esperado")

# Radios con pocos hogares: los porcentajes son muy inestables (un hogar
# mueve mucho la tasa). Se marcan y no entran al índice.
UMBRAL_HOGARES <- 30
ind <- ind |> mutate(pocos_hogares = hogares < UMBRAL_HOGARES)
message(sprintf("  radios con menos de %d hogares: %d (%.2f%% de la población); quedan sin índice",
                UMBRAL_HOGARES, sum(ind$pocos_hogares),
                100 * sum(ind$personas[ind$pocos_hogares]) / sum(ind$personas)))
print(summary(select(ind, hogares, pct_nbi, pct_hacin, pct_clima_bajo, clima_prom, pct_sin_gas, pct_sin_cloaca)))

# 2. Geometría -----------------------------------------------------------------
message("\n== Geometría de radios")
geo <- arrow::read_parquet(ruta_raw("radios_geo")) |>
  filter(PROV == "02") |>
  select(id_geo = COD_2022, geometry)
geo <- st_as_sf(geo |> mutate(geometry = st_as_sfc(geometry)), crs = CRS_GEO) |>
  st_transform(CRS_CABA) |>
  st_make_valid()

radios <- geo |>
  inner_join(ind, by = "id_geo") |>
  mutate(area_km2 = as.numeric(units::set_units(st_area(geometry), "km^2")),
         densidad = personas / area_km2)
chequear(nrow(radios) == 3820, "el join censo-cartografía conserva los 3.820 radios")
chequear(all(st_is_valid(radios)), "todas las geometrías son válidas")
chequear(abs(sum(radios$area_km2) - 204) < 5, sprintf("la suma de áreas (%.1f km2) es la superficie de CABA", sum(radios$area_km2)))

st_write(radios, file.path(DIR_PROC, "radios.gpkg"), delete_dsn = TRUE, quiet = TRUE)
message("  guardado: ", file.path(DIR_PROC, "radios.gpkg"))

# 3. Servicios -----------------------------------------------------------------
message("\n== Servicios")
# Escuelas de gestión estatal y oferta común (excluye adultos, especial,
# formación profesional, etc.). Una escuela puede ofrecer varios niveles:
# Oferta_CABA_cod lista los códigos (PriCom, SecCom, ...).
escuelas <- read_delim(ruta_raw("escuelas"), delim = ";", locale = locale(decimal_mark = ","),
                       show_col_types = FALSE) |>
  filter(estado_est_desc == "activo", sector_desc == "Estatal") |>
  st_as_sf(coords = c("point_x", "point_y"), crs = CRS_GKBA) |>
  st_transform(CRS_CABA)

primarias <- escuelas |> filter(str_detect(Oferta_CABA_cod, "\\bPriCom\\b")) |>
  transmute(nombre = nombre_est, tipo = "Escuela primaria estatal", detalle = d_tipest)
secundarias <- escuelas |> filter(str_detect(Oferta_CABA_cod, "\\bSecCom\\b")) |>
  transmute(nombre = nombre_est, tipo = "Escuela secundaria estatal", detalle = d_tipest)

# Varias "escuelas" del padrón son anexos que comparten edificio: para
# medir distancia alcanza con una por ubicación.
dedup <- function(x) x[!duplicated(st_coordinates(x)), ]
primarias <- dedup(primarias); secundarias <- dedup(secundarias)

# Salud pública: primer nivel (CeSAC y Centros Médicos Barriales) + hospitales
cesac <- read_csv(ruta_raw("cesac"), show_col_types = FALSE) |>
  st_as_sf(wkt = "geometry", crs = CRS_GEO) |>
  transmute(nombre, tipo = "Salud pública", detalle = "CeSAC")
cmb <- st_read(ruta_raw("cmb"), quiet = TRUE) |>
  transmute(nombre, tipo = "Salud pública", detalle = "Centro Médico Barrial")
hosp <- st_read(ruta_raw("hospitales"), quiet = TRUE) |>
  transmute(nombre, tipo = "Salud pública", detalle = paste("Hospital -", .data$tipo))
salud <- bind_rows(st_transform(cesac, CRS_CABA), st_transform(cmb, CRS_CABA),
                   st_transform(hosp, CRS_CABA))

subte <- st_read(ruta_raw("subte"), quiet = TRUE) |>
  st_transform(CRS_CABA) |>
  transmute(nombre = str_to_title(estacion), tipo = "Estación de subte", detalle = paste("Línea", linea))

servicios <- list(primaria = primarias, secundaria = secundarias, salud = salud, subte = subte)
for (nm in names(servicios)) {
  x <- servicios[[nm]]
  chequear(nrow(x) > 15 && !any(st_is_empty(x)), sprintf("%s: %d puntos sin geometrías vacías", nm, nrow(x)))
  st_write(x, file.path(DIR_PROC, "servicios.gpkg"), layer = nm,
           delete_layer = TRUE, quiet = TRUE)
}
print(map_int(servicios, nrow))
message("  guardado: ", file.path(DIR_PROC, "servicios.gpkg"))
