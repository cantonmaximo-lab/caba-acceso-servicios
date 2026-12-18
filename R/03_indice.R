# 03_indice.R ------------------------------------------------------------
# Construye un índice socioeconómico (ISE) por radio censal y lo valida.
#
# Indicadores (proporción de hogares del radio):
#   - pct_nbi        hogares con al menos una NBI
#   - pct_hacin      hogares con 2 o más personas por cuarto
#   - pct_clima_bajo hogares con clima educativo bajo o muy bajo
# Los tres miden privación, así que el ISE es el promedio de sus puntajes z
# con el signo invertido: más alto = mejor posición socioeconómica.
#
# Validaciones:
#   a) coherencia interna (correlaciones, alfa de Cronbach, PCA);
#   b) robustez (ISE vs. primer componente; ISE sin cada indicador);
#   c) externa a nivel radio: ISE vs. IPMH de INDEC (no usado en el índice);
#   d) externa a nivel comuna: ISE vs. ingreso per cápita familiar (EAH 2022).
#
# Entrada: data/processed/radios.gpkg, data/raw/eah_ipcf_comuna.xlsx
# Salida:  data/processed/radios_indice.gpkg, output/tablas/*, output/figuras/*

source("R/00_config.R")
radios <- st_read(file.path(DIR_PROC, "radios.gpkg"), quiet = TRUE)
base <- radios |> st_drop_geometry() |> filter(!pocos_hogares)
indicadores <- c("pct_nbi", "pct_hacin", "pct_clima_bajo")
etiquetas <- c(pct_nbi = "% hogares con NBI", pct_hacin = "% hogares con hacinamiento",
               pct_clima_bajo = "% hogares con clima educativo bajo")

# a) Coherencia interna -----------------------------------------------------
message("\n== Coherencia interna (n = ", nrow(base), " radios)")
cor_s <- cor(base[indicadores], method = "spearman")
print(round(cor_s, 2))
chequear(all(cor_s[upper.tri(cor_s)] > 0.5), "los tres indicadores se correlacionan positivamente y con fuerza (rho > 0,5)")

z <- scale(base[indicadores])  # estandariza: media 0, desvío 1
k <- length(indicadores)
alfa <- (k / (k - 1)) * (1 - sum(apply(z, 2, var)) / var(rowSums(z)))
message(sprintf("  alfa de Cronbach (indicadores estandarizados): %.2f", alfa))
chequear(alfa > 0.7, "consistencia interna aceptable (alfa > 0,7)")

pca <- prcomp(base[indicadores], scale. = TRUE)
var_pc1 <- summary(pca)$importance["Proportion of Variance", 1]
message(sprintf("  el primer componente explica el %.0f%% de la varianza; cargas: %s",
                100 * var_pc1, paste(sprintf("%s=%.2f", indicadores, pca$rotation[, 1]), collapse = ", ")))
chequear(var_pc1 > 0.6, "hay una dimensión común dominante (PC1 > 60% de la varianza)")

# Índice ----------------------------------------------------------------------
# Pesos iguales: más transparente que los pesos del PCA y casi idéntico (ver b).
base <- base |>
  mutate(ise = -rowMeans(z),
         ise_pc1 = -sign(sum(pca$rotation[, 1])) * pca$x[, 1])

# Quintiles ponderados por población: cada quintil reúne ~20% de las personas
# (no de los radios), para poder decir "el 20% de la población más pobre".
quintil_pond <- function(x, w) {
  o <- order(x); acum <- cumsum(w[o]) / sum(w)
  q <- integer(length(x)); q[o] <- pmin(5L, ceiling(acum * 5 - 1e-9))
  q
}
base <- base |> mutate(quintil = quintil_pond(ise, personas))
pob_q <- base |> group_by(quintil) |> summarise(pob = sum(personas)) |> mutate(p = pob / sum(pob))
chequear(all(abs(pob_q$p - 0.2) < 0.01), "cada quintil reúne ~20% de la población")

# b) Robustez -------------------------------------------------------------------
message("\n== Robustez")
r_pc1 <- cor(base$ise, base$ise_pc1, method = "spearman")
message(sprintf("  ISE (pesos iguales) vs. PC1: rho = %.3f", r_pc1))
chequear(r_pc1 > 0.98, "el ISE es prácticamente igual al primer componente")
sin_uno <- map_dbl(indicadores, function(v) {
  zz <- scale(base[setdiff(indicadores, v)])
  cor(base$ise, -rowMeans(zz), method = "spearman")
}) |> setNames(paste0("sin_", indicadores))
print(round(sin_uno, 3))
chequear(all(sin_uno > 0.85), "sacar cualquier indicador no cambia sustancialmente el orden de los radios")

# c) Validación externa por radio: IPMH -----------------------------------------
r_ipmh <- cor(base$ise, base$pct_ipmh, method = "spearman")
message(sprintf("  ISE vs. %% hogares con privación material (IPMH, INDEC): rho = %.2f", r_ipmh))
chequear(r_ipmh < -0.7, "el ISE se asocia fuerte y negativamente con el IPMH (que no se usó para construirlo)")

# d) Validación externa por comuna: ingreso (EAH 2022) --------------------------
message("\n== Validación contra ingreso per cápita familiar (EAH 2022, por comuna)")
eah <- readxl::read_excel(ruta_raw("eah_ipcf"), sheet = "2022", col_names = FALSE,
                          .name_repair = "minimal") |>
  setNames(c("comuna", "ipcf")) |>
  filter(str_detect(comuna, "^\\d+$")) |>
  mutate(comuna = as.integer(comuna), ipcf = as.numeric(ipcf))

# ISE de la comuna: promedio de los ISE de sus radios ponderado por hogares
# (la EAH promedia hogares).
comunas_ise <- base |>
  group_by(comuna) |>
  summarise(ise = weighted.mean(ise, hogares),
            pct_nbi = sum(h_nbi) / sum(hogares),
            pct_hacin = sum(h_hacin) / sum(hogares),
            pct_clima_bajo = sum(h_clima_bajo) / sum(h_clima_valido),
            hogares = sum(hogares), personas = sum(personas)) |>
  left_join(eah, by = "comuna")

val <- tibble(
  medida = c("ISE", etiquetas),
  rho_spearman = c(cor(comunas_ise$ise, comunas_ise$ipcf, method = "spearman"),
                   map_dbl(indicadores, \(v) cor(comunas_ise[[v]], comunas_ise$ipcf, method = "spearman"))),
  r_pearson_log_ipcf = c(cor(comunas_ise$ise, log(comunas_ise$ipcf)),
                         map_dbl(indicadores, \(v) cor(comunas_ise[[v]], log(comunas_ise$ipcf))))
)
print(val)
test <- cor.test(comunas_ise$ise, comunas_ise$ipcf, method = "spearman", exact = TRUE)
message(sprintf("  ISE vs. IPCF: rho = %.2f, p = %s (n = 15 comunas)", test$estimate, format.pval(test$p.value, digits = 2)))
chequear(test$estimate > 0.7 && test$p.value < 0.01,
         "el ISE ordena a las comunas de forma muy parecida al ingreso medido por la EAH")

# Comunas donde ISE e ingreso más discrepan (ranking)
comunas_ise <- comunas_ise |>
  mutate(rank_ise = rank(-ise), rank_ipcf = rank(-ipcf), dif_rank = rank_ise - rank_ipcf)
message("  comunas con mayor diferencia de ranking (ISE vs. ingreso):")
print(comunas_ise |> arrange(desc(abs(dif_rank))) |> select(comuna, ise, ipcf, rank_ise, rank_ipcf) |> head(4))

write_csv(comunas_ise, file.path(DIR_TAB, "validacion_comunas.csv"))
write_csv(val, file.path(DIR_TAB, "validacion_correlaciones.csv"))
write_csv(tibble(indicador = rownames(cor_s), as_tibble(round(cor_s, 3))), file.path(DIR_TAB, "correlaciones_indicadores.csv"))
write_csv(tibble(alfa_cronbach = alfa, var_pc1 = var_pc1, rho_ise_pc1 = r_pc1,
                 rho_ise_ipmh = r_ipmh, rho_ise_ipcf = unname(test$estimate), p_ise_ipcf = test$p.value,
                 radios_con_indice = nrow(base), radios_sin_indice = sum(radios$pocos_hogares)),
          file.path(DIR_TAB, "resumen_indice.csv"))

g <- ggplot(comunas_ise, aes(ise, ipcf / 1000)) +
  geom_smooth(method = "lm", formula = y ~ x, se = FALSE, colour = "grey70", linewidth = 0.6) +
  geom_point(aes(size = personas), colour = "#2b6c8f", alpha = 0.85) +
  geom_text(aes(label = comuna), colour = "white", size = 3, fontface = "bold") +
  scale_size_area(max_size = 9, guide = "none") +
  scale_x_continuous(labels = scales::label_number(decimal.mark = ",", accuracy = 0.1)) +
  labs(x = "Índice socioeconómico (promedio de los radios de la comuna)",
       y = "Ingreso per cápita familiar promedio\n(EAH 2022, miles de $)",
       title = "El índice censal ordena a las comunas como el ingreso",
       subtitle = paste0("Cada círculo es una comuna (tamaño = población). Spearman rho = ",
                         format(round(test$estimate, 2), decimal.mark = ",")),
       caption = "Fuentes: INDEC, Censo 2022; IDECBA, Encuesta Anual de Hogares 2022.") +
  theme_minimal(base_size = 11) + theme(plot.title.position = "plot")
ggsave(file.path(DIR_FIG, "validacion_ise_ipcf.png"), g, width = 7, height = 4.8, dpi = 150, bg = "white")

# Guardar ----------------------------------------------------------------------
radios_ise <- radios |>
  left_join(base |> select(id_geo, ise, quintil), by = "id_geo")
st_write(radios_ise, file.path(DIR_PROC, "radios_indice.gpkg"), delete_dsn = TRUE, quiet = TRUE)
message("\n  guardado: ", file.path(DIR_PROC, "radios_indice.gpkg"))
