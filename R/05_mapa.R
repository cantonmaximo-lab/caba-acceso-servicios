# 05_mapa.R --------------------------------------------------------------
# Mapa interactivo (Leaflet) y página de resultados para GitHub Pages.
#
# Diseño del mapa: los 3.820 radios se dibujan una sola vez y un selector
# cambia la variable que colorea los polígonos (índice, distancias, ingreso
# de la comuna). Así el HTML pesa una fracción de lo que pesaría con una
# capa de polígonos por variable.
#
# Entrada: data/processed/radios_final.gpkg, servicios.gpkg, output/*
# Salida:  docs/mapa.html, docs/index.html, docs/img/*, data/processed/radios_final.csv

source("R/00_config.R")
library(leaflet)
library(htmlwidgets)

radios <- st_read(file.path(DIR_PROC, "radios_final.gpkg"), quiet = TRUE)
servicios <- map(c(primaria = "primaria", secundaria = "secundaria", salud = "salud", subte = "subte"),
                 \(l) st_read(file.path(DIR_PROC, "servicios.gpkg"), layer = l, quiet = TRUE) |>
                   st_transform(CRS_GEO))
eah <- read_csv(file.path(DIR_TAB, "validacion_comunas.csv"), show_col_types = FALSE) |>
  select(comuna, ipcf)
radios <- radios |> left_join(eah, by = "comuna")

# Tabla plana para quien quiera usar los datos sin SIG
write_csv(st_drop_geometry(radios), file.path(DIR_PROC, "radios_final.csv"))

# Geometría liviana para la web: simplificar conservando la topología
# (radios vecinos siguen compartiendo bordes) y pasar a WGS84.
radios_web <- radios |>
  st_transform(CRS_GEO) |>
  rmapshaper::ms_simplify(keep = 0.3, keep_shapes = TRUE)
chequear(nrow(radios_web) == nrow(radios) && all(radios_web$id_geo == radios$id_geo),
         "la simplificación conserva todos los radios en el mismo orden")
radios_web <- st_make_valid(radios_web)

# Paletas -----------------------------------------------------------------------
# Quintiles: secuencial divergente leve; distancias: secuencial por cortes fijos
# en metros (comparables entre servicios).
# Quintiles: viridis (apto para daltonismo y sin un color blanco en el medio
# que se confunda con "sin dato"); distancias y porcentajes: secuenciales.
col_quintil <- c("#440154", "#3b528b", "#21918c", "#5ec962", "#fde725")
cortes_dist <- c(0, 250, 500, 750, 1000, 1500, Inf)
etq_dist <- c("< 250 m", "250-500 m", "500-750 m", "750 m-1 km", "1-1,5 km", "> 1,5 km")
col_dist <- c("#fff5eb", "#fdd0a2", "#fdae6b", "#f16913", "#d94801", "#7f2704")
cortes_ipcf <- quantile(eah$ipcf, seq(0, 1, 0.2)); cortes_ipcf[c(1, 6)] <- c(-Inf, Inf)
col_ipcf <- c("#edf8e9", "#bae4b3", "#74c476", "#31a354", "#006d2c")
fmt_pesos <- scales::label_number(prefix = "$", big.mark = ".", decimal.mark = ",")
etq_ipcf <- sapply(1:5, \(i) { r <- range(eah$ipcf[cut(eah$ipcf, cortes_ipcf, labels = FALSE) == i])
  if (r[1] == r[2]) fmt_pesos(r[1]) else paste(fmt_pesos(r[1]), "-", fmt_pesos(r[2])) })
gris <- "#cccccc"

colorear_dist <- function(d) col_dist[cut(d, cortes_dist, right = FALSE, labels = FALSE)]
cortes_pct <- c(0, 0.01, 0.05, 0.15, 0.40, Inf)
etq_pct <- c("< 1%", "1-5%", "5-15%", "15-40%", "> 40%")
col_pct <- c("#f7f4f9", "#d4b9da", "#df65b0", "#ce1256", "#67001f")
colorear_pct <- function(x) col_pct[cut(x, cortes_pct, right = FALSE, labels = FALSE)]
variables <- list(
  ise = list(titulo = "Índice socioeconómico (quintiles: cada uno reúne ~20% de la población)",
             colores = ifelse(is.na(radios_web$quintil), gris, col_quintil[radios_web$quintil]),
             leyenda = list(colores = c(col_quintil, gris),
                            etiquetas = c("1 - más bajo", "2", "3", "4", "5 - más alto", "Sin dato (< 30 hogares)"))),
  dist_primaria = list(titulo = "Distancia a escuela primaria estatal", colores = colorear_dist(radios_web$dist_primaria),
                       leyenda = list(colores = col_dist, etiquetas = etq_dist)),
  dist_secundaria = list(titulo = "Distancia a escuela secundaria estatal", colores = colorear_dist(radios_web$dist_secundaria),
                         leyenda = list(colores = col_dist, etiquetas = etq_dist)),
  dist_salud = list(titulo = "Distancia a salud pública (CeSAC, CMB u hospital)", colores = colorear_dist(radios_web$dist_salud),
                    leyenda = list(colores = col_dist, etiquetas = etq_dist)),
  dist_subte = list(titulo = "Distancia a estación de subte", colores = colorear_dist(radios_web$dist_subte),
                    leyenda = list(colores = col_dist, etiquetas = etq_dist)),
  sin_gas = list(titulo = "Hogares que cocinan con garrafa u otro combustible (sin gas de red)",
                 colores = colorear_pct(radios_web$pct_sin_gas),
                 leyenda = list(colores = col_pct, etiquetas = etq_pct)),
  sin_cloaca = list(titulo = "Hogares sin baño con descarga a cloaca",
                    colores = colorear_pct(radios_web$pct_sin_cloaca),
                    leyenda = list(colores = col_pct, etiquetas = etq_pct)),
  ipcf = list(titulo = "Ingreso per cápita familiar promedio de la comuna (EAH 2022; mismo valor para todos los radios de la comuna)",
              colores = col_ipcf[cut(radios_web$ipcf, cortes_ipcf, labels = FALSE)],
              leyenda = list(colores = col_ipcf, etiquetas = etq_ipcf))
)
chequear(all(map_lgl(variables, \(v) length(v$colores) == nrow(radios_web) && !anyNA(v$colores))),
         "cada variable tiene un color para cada radio")

# Popups -------------------------------------------------------------------------
pct <- \(x) ifelse(is.na(x), "s/d", paste0(format(round(100 * x, 1), decimal.mark = ","), "%"))
mts <- \(x) paste0(format(x, big.mark = ".", decimal.mark = ","), " m")
num <- \(x) format(x, big.mark = ".", decimal.mark = ",")
esc <- htmltools::htmlEscape
popup <- with(radios_web, paste0(
  "<div class='pp'><b>Radio ", id_geo, "</b> · Comuna ", comuna, "<br>",
  num(personas), " personas · ", num(hogares), " hogares<hr>",
  "<b>Índice socioeconómico:</b> ",
  ifelse(is.na(quintil), "sin dato (menos de 30 hogares)",
         paste0("quintil ", quintil, " de 5", c(" (el más bajo)", "", "", "", " (el más alto)")[quintil])), "<br>",
  "Hogares con NBI: ", pct(pct_nbi), "<br>",
  "Hogares con hacinamiento: ", pct(pct_hacin), "<br>",
  "Hogares con clima educativo bajo: ", pct(pct_clima_bajo), "<br>",
  "Cocinan con garrafa u otro combustible: ", pct(pct_sin_gas), "<br>",
  "Sin baño con descarga a cloaca: ", pct(pct_sin_cloaca), "<hr>",
  "<b>Distancia en línea recta al más cercano</b><br>",
  "Primaria estatal: ", mts(dist_primaria), " <span class='n'>(", esc(cerca_primaria), ")</span><br>",
  "Secundaria estatal: ", mts(dist_secundaria), " <span class='n'>(", esc(cerca_secundaria), ")</span><br>",
  "Salud pública: ", mts(dist_salud), " <span class='n'>(", esc(cerca_salud), ")</span><br>",
  "Subte: ", mts(dist_subte), " <span class='n'>(", esc(cerca_subte), ")</span>",
  ifelse(borde_1km, "<br><i class='n'>A menos de 1 km del límite de CABA: puede haber servicios más cerca en Provincia.</i>", ""),
  "<hr>Ingreso per cápita familiar promedio de la comuna ", comuna, " (EAH 2022): ", fmt_pesos(ipcf),
  " <span class='n'>(dato de toda la comuna, no del radio)</span></div>"))

# Radios casi sin población (parques, puerto, zonas industriales) ocupan mucha
# superficie y dominan la impresión visual. Se dibujan más transparentes.
DENS_BAJA <- 2000  # hab/km2; la mediana de CABA ronda los 20.000
opacidad <- ifelse(radios_web$densidad < DENS_BAJA, 0.3, 0.8)
message(sprintf("  radios con menos de %d hab/km2 (más transparentes): %d, %.1f%% de la superficie y %.2f%% de la población",
                DENS_BAJA, sum(opacidad < 0.5), 100 * sum(radios_web$area_km2[opacidad < 0.5]) / sum(radios_web$area_km2),
                100 * sum(radios_web$personas[opacidad < 0.5]) / sum(radios_web$personas)))

# Mapa ---------------------------------------------------------------------------------
estilo_puntos <- list(
  primaria = list(color = "#1b7837", nombre = "Escuelas primarias estatales"),
  secundaria = list(color = "#762a83", nombre = "Escuelas secundarias estatales"),
  salud = list(color = "#c51b7d", nombre = "Salud pública"),
  subte = list(color = "#000000", nombre = "Estaciones de subte"))

m <- leaflet(options = leafletOptions(minZoom = 10, preferCanvas = TRUE, zoomSnap = 0.25)) |>
  # Fondo oficial del IGN: no pide clave (CARTO sí). {-y} es la numeración TMS.
  addTiles("https://wms.ign.gob.ar/geoserver/gwc/service/tms/1.0.0/mapabase_gris@EPSG%3A3857@png/{z}/{x}/{-y}.png",
           attribution = paste("<a href='https://www.ign.gob.ar/AreaServicios/Argenmap/Introduccion' target='_blank'>Instituto Geográfico Nacional</a> |",
                               "&copy; <a href='https://www.openstreetmap.org/copyright' target='_blank'>OpenStreetMap</a>"),
           options = tileOptions(minZoom = 3, maxZoom = 18), group = "Base") |>
  fitBounds(-58.531, -34.705, -58.335, -34.527) |>
  addPolygons(data = radios_web, layerId = ~id_geo, group = "Radios censales",
              fillColor = variables$ise$colores, fillOpacity = opacidad,
              color = "#555555", weight = 0.2, opacity = 0.6,
              popup = popup, popupOptions = popupOptions(maxWidth = 340),
              highlightOptions = highlightOptions(weight = 2, color = "#000", bringToFront = TRUE)) |>
  addPolylines(data = st_read(ruta_raw("comunas"), quiet = TRUE), group = "Límites de comunas",
               color = "#222222", weight = 1.5, opacity = 0.9, label = ~paste("Comuna", comuna))
for (s in names(estilo_puntos)) {
  e <- estilo_puntos[[s]]
  m <- m |> addCircleMarkers(data = servicios[[s]], group = e$nombre, radius = 3.5,
                             color = "white", weight = 1, fillColor = e$color, fillOpacity = 1,
                             label = ~paste0(nombre, " (", detalle, ")"))
}
m <- m |>
  addLayersControl(overlayGroups = c("Límites de comunas", unname(map_chr(estilo_puntos, "nombre"))),
                   options = layersControlOptions(collapsed = TRUE), position = "topright") |>
  hideGroup(unname(map_chr(estilo_puntos, "nombre"))) |>
  addScaleBar(position = "bottomleft", options = scaleBarOptions(imperial = FALSE))

# Selector de variable + leyenda (JavaScript): recolorea los mismos polígonos
cortos <- c(ise = "Índice socioeconómico", dist_primaria = "Distancia a primaria estatal",
            dist_secundaria = "Distancia a secundaria estatal", dist_salud = "Distancia a salud pública",
            dist_subte = "Distancia al subte", sin_gas = "Sin gas de red", sin_cloaca = "Sin cloaca",
            ipcf = "Ingreso de la comuna (EAH)")
chequear(identical(names(cortos), names(variables)), "cada variable tiene su etiqueta corta")
datos_js <- jsonlite::toJSON(list(
  ids = radios_web$id_geo,
  vars = map2(variables, cortos, \(v, c) list(titulo = v$titulo, corto = c, colores = v$colores, leyenda = v$leyenda))
), auto_unbox = TRUE)
js <- sprintf("
function(el, x) {
  var map = this, D = %s;
  var enIframe = window.self !== window.top;
  var angosto = window.innerWidth < 600;
  var ctl = L.control({position: 'topleft'});
  ctl.onAdd = function() {
    var div = L.DomUtil.create('div', 'selector');
    var html = '<button type=\"button\" class=\"toggle\" aria-expanded=\"true\">Cambiar variable &#9662;</button>';
    html += '<div class=\"opciones\"><b>Colorear radios por:</b>';
    Object.keys(D.vars).forEach(function(k, i) {
      html += '<label><input type=\"radio\" name=\"var\" value=\"' + k + '\"' + (i === 0 ? ' checked' : '') + '> ' + D.vars[k].corto + '</label>';
    });
    html += '</div><div class=\"titulo\"></div><div class=\"leyenda\"></div>';
    html += '<div class=\"nota\">Más transparentes: radios casi sin población (parques, puerto).</div>';
    div.innerHTML = html;
    L.DomEvent.disableClickPropagation(div);
    L.DomEvent.disableScrollPropagation(div);
    var btn = div.querySelector('.toggle');
    function plegar(si) { div.classList.toggle('plegado', si); btn.setAttribute('aria-expanded', String(!si)); }
    btn.addEventListener('click', function() { plegar(!div.classList.contains('plegado')); });
    div.querySelectorAll('input').forEach(function(inp) {
      inp.addEventListener('change', function() { pintar(this.value); if (angosto) plegar(true); });
    });
    if (angosto) plegar(true);
    return div;
  };
  ctl.addTo(map);
  function pintar(k) {
    var v = D.vars[k];
    D.ids.forEach(function(id, i) {
      var lyr = map.layerManager.getLayer('shape', id);
      if (lyr) lyr.setStyle({fillColor: v.colores[i]});
    });
    el.querySelector('.titulo').textContent = v.titulo;
    el.querySelector('.leyenda').innerHTML = v.leyenda.colores.map(function(c, i) {
      return '<div><span style=\"background:' + c + '\"></span>' + v.leyenda.etiquetas[i] + '</div>';
    }).join('');
  }
  pintar('ise');
  // Dentro de la página, en pantallas táctiles: un dedo hace scroll de la
  // página (no queda atrapado en el mapa); dos dedos hacen zoom.
  if (enIframe && L.Browser.touch) {
    map.dragging.disable();
    var aviso = L.control({position: 'bottomright'});
    aviso.onAdd = function() { var d = L.DomUtil.create('div', 'aviso');
      d.innerHTML = '<a href=\"mapa.html\" target=\"_top\">Abrir en pantalla completa para moverlo</a>'; return d; };
    aviso.addTo(map);
  }
  if (!enIframe) {
    var vol = L.control({position: 'bottomright'});
    vol.onAdd = function() { var d = L.DomUtil.create('div', 'aviso');
      d.innerHTML = '<a href=\"./\">&#8592; Resultados y método</a>'; return d; };
    vol.addTo(map);
  }
}", datos_js)
css <- htmltools::tags$style(htmltools::HTML("
  .selector { background: rgba(255,255,255,.96); padding: 8px 10px; border-radius: 6px;
              box-shadow: 0 1px 4px rgba(0,0,0,.3); font: 12px/1.45 system-ui, sans-serif; max-width: 260px; }
  .selector .toggle { display: block; width: 100%; text-align: left; font: 600 12px system-ui, sans-serif;
              background: #eef3f6; border: 1px solid #c9d6de; border-radius: 4px; padding: 5px 7px; cursor: pointer; margin-bottom: 6px; }
  .selector.plegado .opciones, .selector.plegado .nota { display: none; }
  .selector label { display: block; cursor: pointer; margin: 3px 0; }
  .selector .titulo { margin-top: 6px; border-top: 1px solid #ddd; padding-top: 6px; font-weight: 600; }
  .leyenda { margin-top: 4px; }
  .leyenda span { display: inline-block; width: 14px; height: 10px; margin-right: 6px; border: 1px solid #999; }
  .selector .nota { margin-top: 6px; color: #666; font-size: 11px; }
  .aviso { background: rgba(255,255,255,.95); padding: 4px 8px; border-radius: 4px; font: 12px system-ui, sans-serif;
           box-shadow: 0 1px 3px rgba(0,0,0,.25); }
  .pp { font: 12px/1.4 system-ui, sans-serif; } .pp hr { margin: 4px 0; border: 0; border-top: 1px solid #ddd; }
  .pp .n { color: #666; }
  @media (max-width: 600px) { .selector { max-width: 200px; font-size: 11px; } }"))
m <- m |> onRender(js) |> htmlwidgets::prependContent(css)
m$sizingPolicy$defaultHeight <- "100vh"

saveWidget(m, file.path(DIR_DOCS, "mapa.html"), selfcontained = TRUE,
           title = "Mapa: nivel socioeconómico y acceso a servicios en CABA")
unlink(file.path(DIR_DOCS, "mapa_files"), recursive = TRUE)
# Sin esta etiqueta los celulares renderizan la página como si fuera de
# escritorio (todo diminuto). saveWidget no la agrega, así que se inserta.
html <- readLines(file.path(DIR_DOCS, "mapa.html"), warn = FALSE, encoding = "UTF-8")
if (!any(grepl('name="viewport"', html, fixed = TRUE))) {
  i <- grep("<head>", html, fixed = TRUE)[1]
  html <- append(html, '<meta name="viewport" content="width=device-width, initial-scale=1">', after = i)
  writeLines(html, file.path(DIR_DOCS, "mapa.html"), useBytes = TRUE)
}
chequear(any(grepl('name="viewport"', readLines(file.path(DIR_DOCS, "mapa.html"), warn = FALSE), fixed = TRUE)),
         "el mapa tiene la etiqueta viewport para celulares")
tam <- file.size(file.path(DIR_DOCS, "mapa.html")) / 1e6
chequear(tam < 25, sprintf("el mapa pesa %.1f MB (límite práctico para GitHub Pages)", tam))

# Página de resultados (docs/index.html) ------------------------------------------------
dir.create(file.path(DIR_DOCS, "img"), showWarnings = FALSE)
file.copy(file.path(DIR_FIG, c("distancia_por_quintil.png", "validacion_ise_ipcf.png")),
          file.path(DIR_DOCS, "img"), overwrite = TRUE)

res <- read_csv(file.path(DIR_TAB, "resumen_indice.csv"), show_col_types = FALSE)
tab <- read_csv(file.path(DIR_TAB, "distancias_por_quintil.csv"), show_col_types = FALSE)
cors <- read_csv(file.path(DIR_TAB, "correlacion_ise_distancia.csv"), show_col_types = FALSE)
q <- \(serv, quint, col = "mediana_m") tab[[col]][tab$servicio == serv & tab$quintil == quint]
f0 <- \(x) format(round(x), big.mark = ".", decimal.mark = ",")
f2 <- \(x) format(round(x, 2), decimal.mark = ",")

pagina <- sprintf('<!DOCTYPE html>
<html lang="es"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>¿Quién vive cerca de qué? Nivel socioeconómico y acceso a servicios en CABA</title>
<style>
 body { font: 17px/1.6 Georgia, serif; color: #222; margin: 0; }
 main { max-width: 760px; margin: 0 auto; padding: 24px 18px 60px; }
 h1 { font: 700 30px/1.2 system-ui, sans-serif; margin: 12px 0 6px; }
 h2 { font: 700 21px/1.3 system-ui, sans-serif; margin-top: 36px; }
 .bajada { color: #555; font-size: 18px; }
 .mapa { width: 100%%; height: 78vh; border: 1px solid #ccc; border-radius: 6px; }
 figure { margin: 22px 0; } figure img { width: 100%%; } figcaption { font-size: 14px; color: #666; }
 .ancho { max-width: 1100px; margin: 0 auto; padding: 0 18px; }
 small, .meta { font: 14px/1.5 system-ui, sans-serif; color: #666; }
 a { color: #2b6c8f; }
 .boton { display: inline-block; background: #2b6c8f; color: #fff; padding: 8px 14px; border-radius: 6px; text-decoration: none; }
 .solo-movil { display: none; } @media (max-width: 600px) { .solo-movil { display: block; } .mapa { height: 70vh; } }
</style></head><body>
<main>
<p class="meta">Proyecto de portfolio · datos públicos · R + Leaflet</p>
<h1>¿Quién vive cerca de qué?</h1>
<p class="bajada">Nivel socioeconómico y distancia a escuelas, salud pública y subte en los 3.820 radios censales de la Ciudad de Buenos Aires.</p>
<p>El censo no pregunta ingresos. Para aproximar el nivel socioeconómico de cada radio armé un índice con tres indicadores del Censo 2022: hogares con necesidades básicas insatisfechas, hogares con hacinamiento y hogares con clima educativo bajo. Después medí la distancia en línea recta desde cada radio hasta el servicio público más cercano de cada tipo.</p>
</main>
<div class="ancho"><p class="meta solo-movil"><a class="boton" href="mapa.html">Abrir el mapa en pantalla completa</a></p><iframe class="mapa" src="mapa.html" title="Mapa interactivo" loading="lazy"></iframe>
<p class="meta">Usá el selector de arriba a la izquierda para cambiar la variable y el control de capas de la derecha para ver los servicios. Tocá un radio para ver sus datos. <a href="mapa.html">Abrir el mapa en pantalla completa</a>.</p></div>
<main>
<h2>Lo que muestran los datos</h2>
<p><b>Las escuelas estatales están repartidas de forma pareja.</b> La persona típica vive a unos %s m de una primaria estatal en cualquier quintil socioeconómico, y a unos %s m de una secundaria. La correlación entre índice y distancia es prácticamente nula (rho = %s y %s).</p>
<p><b>La salud pública (CeSAC, centros médicos barriales y hospitales) está más cerca de los radios más pobres.</b> En el quintil más bajo la mediana es %s m; en el más alto, %s m. Es consistente con que muchos CeSAC están dentro o cerca de villas y barrios populares: una distribución <i>compensatoria</i>. En los quintiles altos, además, buena parte de la población usa obra social o prepaga, que este mapa no incluye.</p>
<p><b>Con el subte pasa lo contrario.</b> En el quintil más bajo la mediana es %s m y el %s%% de la población vive a más de 1 km de una estación; en el más alto, %s m y %s%%. La relación radio por radio es débil (rho = %s): la diferencia aparece sobre todo entre los extremos, porque la red se concentra en el centro y el norte y deja lejos al sur.</p>
<p><b>Gas y cloacas.</b> En toda la ciudad, el %s%% de los hogares cocina con garrafa u otro combustible sin gas de red y el %s%% no tiene baño con descarga a cloaca. No es un problema difuso: se concentra en pocos radios (villas, asentamientos, algunos inquilinatos), donde llega a la mayoría de los hogares. Se ven en el mapa con el selector.</p>
<p class="meta">Todo esto es descriptivo: muestra cómo se reparten los servicios, no por qué. El censo cuenta a toda la población, así que estas medianas no tienen error de muestreo; la EAH sí (es una encuesta).</p>
<figure><img src="img/distancia_por_quintil.png" alt="Gráfico de barras: distancia mediana a cada servicio por quintil socioeconómico">
<figcaption>Distancia mediana en línea recta, ponderada por población. Cada quintil reúne ~20%% de las personas.</figcaption></figure>

<h2>¿El índice mide lo que dice medir?</h2>
<p>Lo validé de cuatro formas. Los tres indicadores están fuertemente correlacionados (alfa de Cronbach = %s) y comparten una dimensión común (el primer componente principal explica el %s%% de la varianza). El índice con pesos iguales ordena los radios igual que ese componente. A nivel radio, cuanto más alto el índice, menor la proporción de hogares con privación material según el índice de INDEC (IPMH), que no usé para construirlo (rho = %s). Y a nivel comuna ordena a las 15 comunas de forma muy parecida al ingreso per cápita familiar que mide la Encuesta Anual de Hogares 2022 (rho = %s).</p>
<figure><img src="img/validacion_ise_ipcf.png" alt="Dispersión: índice socioeconómico vs ingreso per cápita familiar por comuna">
<figcaption>Las comunas 10 y 1 son las que más se apartan. En la 1 conviven Puerto Madero y el Barrio Padre Mugica (ex villa 31): el índice, que promedia radios, la ubica más abajo que el ingreso medio de sus hogares.</figcaption></figure>

<h2>Antecedentes</h2>
<p>El proyecto dialoga con trabajos previos sobre desigualdad y acceso en Buenos Aires: el estudio de acceso a pie a servicios por radio censal en el AMBA de Factor Data (IDAES-UNSAM y Fundación Bunge y Born, 2020; Censo 2010), los mapas sociales de la Buenos Aires metropolitana y el Atlas de Espacios Verdes (Jornadas IDERA 2023). Lo que agrega este: Censo 2022, un índice validado de forma explícita contra el ingreso y un código reproducible de punta a punta. Referencias en el <a href="https://github.com/cantonmaximo-lab/caba-acceso-servicios#antecedentes">README</a>.</p>
<h2>Límites</h2>
<ul>
<li><b>Falacia ecológica.</b> Los datos describen radios, no personas: un radio de nivel alto puede tener hogares pobres.</li>
<li><b>Proxies, no ingreso.</b> El índice mide privación (NBI, hacinamiento, educación); distingue bien la pobreza estructural y peor los niveles medios.</li>
<li><b>Línea recta.</b> La distancia no considera calles, vías ni barreras; tampoco capacidad, calidad o vacantes de cada servicio.</li>
<li><b>Efecto borde.</b> No incluye servicios de la Provincia: en radios cerca de la General Paz o el Riachuelo (%s%% de la población) la distancia real puede ser menor.</li>
<li><b>Error de muestreo de la EAH.</b> El ingreso por comuna es una estimación de encuesta; con 15 comunas, la validación es un orden de magnitud, no una prueba fina.</li>
<li><b>Fechas distintas.</b> Censo: mayo de 2022. Escuelas: padrón vigente al descargar. CeSAC: 2020. Subte: 2022 (90 estaciones). EAH: 2022.</li>
</ul>
<p>Método completo, fuentes y cómo reproducirlo: <a href="https://github.com/cantonmaximo-lab/caba-acceso-servicios">repositorio en GitHub</a>. Datos por radio (CSV, una fila por radio con todos los indicadores y distancias): <a href="https://github.com/cantonmaximo-lab/caba-acceso-servicios/raw/main/data/processed/radios_final.csv">descargar</a>.</p>
<p class="meta">Fuentes: INDEC, Censo Nacional de Población, Hogares y Viviendas 2022; IDECBA, Encuesta Anual de Hogares 2022; GCBA, BA Data.</p>
</main></body></html>',
  f0(q("Escuela primaria estatal", 3)), f0(q("Escuela secundaria estatal", 3)),
  f2(cors$rho_ise_dist[1]), f2(cors$rho_ise_dist[2]),
  f0(q("Salud pública (CeSAC, CMB u hospital)", 1)), f0(q("Salud pública (CeSAC, CMB u hospital)", 5)),
  f0(q("Estación de subte", 1)), f0(q("Estación de subte", 1, "pct_pob_mas_1km")),
  f0(q("Estación de subte", 5)), f0(q("Estación de subte", 5, "pct_pob_mas_1km")), f2(cors$rho_ise_dist[4]),
  format(round(100 * sum(radios$h_sin_gas) / sum(radios$hogares), 1), decimal.mark = ","),
  format(round(100 * sum(radios$h_sin_cloaca) / sum(radios$hogares), 1), decimal.mark = ","),
  f2(res$alfa_cronbach), f0(100 * res$var_pc1), f2(res$rho_ise_ipmh), f2(res$rho_ise_ipcf),
  f0(100 * sum(radios$personas[radios$borde_1km]) / sum(radios$personas)))
writeLines(pagina, file.path(DIR_DOCS, "index.html"), useBytes = TRUE)
message("  guardado: docs/index.html y docs/mapa.html")

writeLines(capture.output(sessionInfo()), "output/sessionInfo.txt")
