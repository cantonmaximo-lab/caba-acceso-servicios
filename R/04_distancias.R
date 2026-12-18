# 04_distancias.R --------------------------------------------------------
# Para cada radio, distancia en línea recta (metros) al servicio más cercano
# de cada tipo, y cómo varía según el nivel socioeconómico.
#
# Desde dónde se mide: un punto garantizado dentro del radio
# (st_point_on_surface). El centroide puede caer fuera en radios con forma
# de L o de U. En radios chicos (la mayoría, mediana ~0,03 km2) la elección
# casi no importa; en los grandes (parques, puerto) sí, y se avisa.
#
# Entrada: data/processed/radios_indice.gpkg, data/processed/servicios.gpkg
# Salida:  data/processed/radios_final.gpkg, output/tablas/*, output/figuras/*

source("R/00_config.R")
radios <- st_read(file.path(DIR_PROC, "radios_indice.gpkg"), quiet = TRUE)
capas <- c(primaria = "Escuela primaria estatal", secundaria = "Escuela secundaria estatal",
           salud = "Salud pública (CeSAC, CMB u hospital)", subte = "Estación de subte")
servicios <- map(names(capas), \(l) st_read(file.path(DIR_PROC, "servicios.gpkg"), layer = l, quiet = TRUE)) |>
  setNames(names(capas))
chequear(all(map_lgl(servicios, \(x) st_crs(x) == st_crs(radios))), "radios y servicios están en el mismo CRS (9498, metros)")

puntos <- st_point_on_surface(st_geometry(radios))
dentro <- mapply(\(i) lengths(st_within(puntos[i], radios[i, ])) == 1, seq_along(puntos))
chequear(all(dentro), "el punto de origen de cada radio cae dentro de su propio radio")

# Distancia al más cercano --------------------------------------------------------
message("\n== Distancias al servicio más cercano")
for (s in names(capas)) {
  idx <- st_nearest_feature(puntos, servicios[[s]])
  d <- st_distance(puntos, servicios[[s]][idx, ], by_element = TRUE)
  radios[[paste0("dist_", s)]] <- round(as.numeric(d))
  radios[[paste0("cerca_", s)]] <- servicios[[s]]$nombre[idx]
}

# Chequeo independiente: para 200 radios al azar, calcular la matriz completa
# de distancias y confirmar que el mínimo coincide con st_nearest_feature.
set.seed(2022)
muestra <- sample(nrow(radios), 200)
for (s in names(capas)) {
  m <- st_distance(puntos[muestra], servicios[[s]])
  minimo <- apply(units::drop_units(m), 1, min)
  chequear(max(abs(minimo - radios[[paste0("dist_", s)]][muestra])) <= 1,
           sprintf("%s: la distancia mínima coincide con un cálculo por fuerza bruta", s))
}
dist_cols <- paste0("dist_", names(capas))
chequear(all(sapply(st_drop_geometry(radios)[dist_cols], \(x) all(x >= 0 & x < 10000))),
         "todas las distancias están entre 0 y 10 km (CABA mide ~20 km de punta a punta)")

# Resumen por quintil socioeconómico --------------------------------------------------
# Medianas ponderadas por población: "la persona típica del quintil vive a X m".
mediana_pond <- function(x, w) {
  o <- order(x); x <- x[o]; w <- w[o]
  x[which(cumsum(w) / sum(w) >= 0.5)[1]]
}
tab <- radios |> st_drop_geometry() |> filter(!is.na(quintil)) |>
  pivot_longer(all_of(dist_cols), names_to = "servicio", values_to = "dist",
               names_prefix = "dist_") |>
  group_by(servicio, quintil) |>
  summarise(mediana_m = mediana_pond(dist, personas),
            pct_pob_mas_1km = 100 * sum(personas[dist > 1000]) / sum(personas),
            .groups = "drop") |>
  mutate(servicio = factor(capas[servicio], levels = capas))
print(tab, n = 30)
write_csv(tab, file.path(DIR_TAB, "distancias_por_quintil.csv"))

cors <- map_dfr(names(capas), function(s) {
  b <- radios |> st_drop_geometry() |> filter(!is.na(ise))
  tibble(servicio = capas[s], rho_ise_dist = cor(b$ise, b[[paste0("dist_", s)]], method = "spearman"))
})
print(cors)
write_csv(cors, file.path(DIR_TAB, "correlacion_ise_distancia.csv"))

# Gráfico: índice vs. acceso --------------------------------------------------------
etq_q <- c("1\n(más bajo)", "2", "3", "4", "5\n(más alto)")
g <- ggplot(tab, aes(factor(quintil), mediana_m)) +
  geom_col(fill = "#2b6c8f", width = 0.7) +
  geom_text(aes(label = scales::label_number(big.mark = ".", decimal.mark = ",")(mediana_m)),
            vjust = -0.4, size = 3) +
  facet_wrap(~servicio, nrow = 1, labeller = label_wrap_gen(24)) +
  scale_x_discrete(labels = etq_q) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.15)),
                     labels = scales::label_number(big.mark = ".", decimal.mark = ",")) +
  labs(x = "Quintil del índice socioeconómico (cada uno reúne ~20% de la población)",
       y = "Distancia mediana en línea recta (m)",
       title = "Distancia al servicio público más cercano según nivel socioeconómico",
       subtitle = "Radios censales de CABA, mediana ponderada por población",
       caption = "Fuentes: INDEC, Censo 2022; GCBA, BA Data. Distancia euclidiana, no a pie.") +
  theme_minimal(base_size = 10) +
  theme(plot.title.position = "plot", panel.grid.major.x = element_blank(),
        strip.text = element_text(face = "bold"))
ggsave(file.path(DIR_FIG, "distancia_por_quintil.png"), g, width = 10, height = 4.2, dpi = 150, bg = "white")

# Efecto borde: radios cerca de la General Paz / Riachuelo pueden tener un
# servicio más cerca del otro lado del límite (Provincia), que no está en
# los datos. Se marca para el README.
limite <- st_cast(st_union(radios) |> st_buffer(0), "MULTILINESTRING")
radios$borde_1km <- as.numeric(st_distance(puntos, limite)) < 1000
message(sprintf("  radios a menos de 1 km del límite de CABA: %d (%.0f%% de la población)",
                sum(radios$borde_1km), 100 * sum(radios$personas[radios$borde_1km]) / sum(radios$personas)))

st_write(radios, file.path(DIR_PROC, "radios_final.gpkg"), delete_dsn = TRUE, quiet = TRUE)
message("\n  guardado: ", file.path(DIR_PROC, "radios_final.gpkg"))
