# ¿Quién vive cerca de qué? Nivel socioeconómico y acceso a servicios en CABA

Mapa interactivo de los 3.820 radios censales de la Ciudad de Buenos Aires que cruza un índice socioeconómico construido con el Censo 2022 con la distancia a escuelas estatales, salud pública y subte. Solo con datos públicos, en R.

**[Ver el mapa y los resultados](https://cantonmaximo-lab.github.io/caba-acceso-servicios/)**

![Distancia al servicio más cercano por quintil socioeconómico](output/figuras/distancia_por_quintil.png)

## Pregunta

¿Los servicios públicos básicos están distribuidos de forma pareja en la Ciudad, o la población de menor nivel socioeconómico vive más lejos de ellos?

## Resultados principales

| Servicio | Distancia mediana, quintil más bajo | Distancia mediana, quintil más alto | Spearman (índice vs. distancia) |
|---|---|---|---|
| Escuela primaria estatal | 265 m | 281 m | 0,01 |
| Escuela secundaria estatal | 466 m | 507 m | 0,06 |
| Salud pública (CeSAC, CMB u hospital) | 414 m | 748 m | 0,29 |
| Estación de subte | 1.207 m | 565 m | −0,14 |

*Medianas ponderadas por población; cada quintil reúne ~20% de las personas. Spearman positivo = los radios de mayor nivel están más lejos.*

- **Escuelas: distribución pareja.** No hay relación entre nivel socioeconómico y distancia a una escuela estatal.
- **Salud pública: distribución compensatoria.** Los radios más pobres están más cerca de un efector público. Es consistente con la ubicación de muchos CeSAC en villas y barrios populares (y con que en los radios de mayor nivel predomina la cobertura por obra social o prepaga, que no está en el mapa).
- **Subte: distribución regresiva.** En el quintil más bajo el 52% de la población vive a más de 1 km de una estación; en el más alto, el 22%. La relación radio por radio es débil (rho = −0,14): la diferencia está sobre todo entre los extremos, porque la red cubre el centro y el norte y deja lejos al sur.
- **Gas y cloacas: privaciones muy concentradas.** En toda la ciudad, el 6,7% de los hogares cocina con garrafa u otro combustible sin gas de red y el 2,8% no tiene baño con descarga a cloaca. Pero en algunos radios (villas, asentamientos, inquilinatos) afecta a la mayoría de los hogares. Son capas descriptivas del mapa y no entran al índice (el NBI ya incluye las condiciones sanitarias).

Todo esto es descriptivo: muestra cómo se reparten los servicios, no por qué. El censo cubre a toda la población, así que las medianas no tienen error de muestreo.

## Fuentes

| Dato | Organismo | Formato | Fecha del dato | URL |
|---|---|---|---|---|
| Censo 2022, conteos por radio censal (86 variables) | INDEC, base REDATAM oficial; procesada por [ciut-redatam](https://github.com/nlebovits/ciut-redatam) y [censoargentino](https://github.com/pedroorden/censoargentino) | Parquet | 18/05/2022 | [censo-2022-largo.parquet](https://huggingface.co/datasets/pedroorden/censoargentino/resolve/main/censo-2022-largo.parquet) |
| Diccionario de variables del censo | ídem | Parquet | 2022 | [censo-2022-metadatos.parquet](https://huggingface.co/datasets/pedroorden/censoargentino/resolve/main/censo-2022-metadatos.parquet) |
| Cartografía de radios 2022 (revisada para SIG) | INDEC / CONICET | GeoParquet | 2022 | [radios-2022.parquet](https://huggingface.co/datasets/pedroorden/censoargentino/resolve/main/radios-2022.parquet) |
| Ingreso per cápita familiar promedio por comuna | IDECBA, Encuesta Anual de Hogares | XLSX | 2022 | [MT_eah_2417.xlsx](https://www.estadisticaciudad.gob.ar/eyc/wp-content/uploads/2023/12/MT_eah_2417.xlsx) |
| Padrón de establecimientos educativos | GCBA, Min. de Educación (BA Data) | CSV | vigente al descargar | [padron-establecimientos.csv](https://cdn.buenosaires.gob.ar/datosabiertos/datasets/ministerio-de-educacion/establecimientos-educativos/padron-establecimientos.csv) |
| Centros de Salud y Acción Comunitaria (CeSAC) | GCBA, Min. de Salud (BA Data) | CSV | 2020 | [centros_salud_nivel_1_cesac.csv](https://cdn.buenosaires.gob.ar/datosabiertos/datasets/ministerio-de-salud/centros-salud-accion-comunitaria-cesac/centros_salud_nivel_1_cesac.csv) |
| Centros Médicos Barriales | GCBA, Min. de Salud (BA Data) | GeoJSON | 2019 | [centros_medicos_barriales.geojson](https://cdn.buenosaires.gob.ar/datosabiertos/datasets/ministerio-de-salud/centros-medicos-barriales/centros_medicos_barriales.geojson) |
| Hospitales públicos | GCBA, Min. de Salud (BA Data) | GeoJSON | 2022 | [hospitales.geojson](https://cdn.buenosaires.gob.ar/datosabiertos/datasets/ministerio-de-salud/hospitales/hospitales.geojson) |
| Estaciones de subte | GCBA / SBASE (BA Data) | GeoJSON | 2022 | [estaciones_de_subte.geojson](https://cdn.buenosaires.gob.ar/datosabiertos/datasets/sbase/subte-estaciones/estaciones_de_subte.geojson) |
| Límites de comunas | GCBA (BA Data) | GeoJSON | 2019 | [comunas.geojson](https://cdn.buenosaires.gob.ar/datosabiertos/datasets/innovacion-transformacion-digital/comunas/comunas.geojson) |

La lista también está en [`data/fuentes.csv`](data/fuentes.csv), que es la que usan los scripts.

**Sobre el censo.** INDEC publicó la base del Censo 2022 en formato RedatamX para descargar, pero la dio de baja el 4 de mayo de 2026; hoy solo ofrece procesamiento en línea (REDATAM 7). Por eso uso una conversión a Parquet de esa base oficial, hecha con el paquete [`redatamx`](https://ideasybits.github.io/redatamx4r/). Para confiar en ella, el script 01 verifica que el total de hogares de CABA coincida exactamente con el oficial (1.406.735, IDECBA) y que la población de cada radio coincida con la de la cartografía.

## Método

### 1. Índice socioeconómico (ISE)

El censo no pregunta ingresos, así que el nivel socioeconómico se aproxima con indicadores de privación. Para cada radio calculo la proporción de hogares con:

| Indicador | Variable INDEC | Por qué |
|---|---|---|
| Al menos una necesidad básica insatisfecha | `HOGAR_NBI_TOT` | Medida clásica de pobreza estructural en Argentina (vivienda, saneamiento, hacinamiento crítico, escolaridad, capacidad de subsistencia). |
| Hacinamiento: 2 o más personas por cuarto | `HOGAR_H20CP` (categorías 5-6) | Captura restricciones habitacionales más amplias que el hacinamiento crítico (> 3) incluido en el NBI. |
| Clima educativo bajo o muy bajo | `HOGAR_EDUHOG` (categorías 1-2) | Promedio de años de escolaridad de los miembros de 18 y más. Es el mejor predictor individual del ingreso en los datos (ver validación). |

**Cambio respecto del diseño original.** La idea era usar el nivel educativo del jefe o jefa de hogar. La base publicada trae cada variable por radio pero no permite cruzarla con la relación de parentesco, así que uso el *clima educativo del hogar* de INDEC. Conceptualmente es una mejora: no privilegia a una persona del hogar (la designación de "jefe/a" arrastra sesgos de género) y resume el capital educativo de todos los adultos.

**Construcción.** Estandarizo los tres indicadores (puntaje z) y promedio con pesos iguales, con el signo invertido para que *más alto = mejor posición*. Los radios con menos de 30 hogares (7 de 3.820, 0,01% de la población) quedan sin índice porque sus porcentajes son demasiado inestables. Los quintiles se cortan por población, no por cantidad de radios.

### 2. Validación del índice

| Prueba | Resultado |
|---|---|
| Correlación entre indicadores (Spearman) | 0,61 a 0,76 |
| Alfa de Cronbach | 0,88 |
| Varianza explicada por el primer componente principal | 81% |
| ISE con pesos iguales vs. primer componente | rho = 1,00 |
| ISE sin cada uno de los indicadores vs. ISE completo | rho ≥ 0,93 |
| ISE vs. % de hogares con privación material (IPMH, INDEC; no usado en el índice), por radio | rho = −0,74 |
| ISE vs. ingreso per cápita familiar (EAH 2022), por comuna (n = 15) | rho = 0,89 |

![Validación del índice contra el ingreso por comuna](output/figuras/validacion_ise_ipcf.png)

El índice ordena a las comunas casi igual que el ingreso. Dos cosas para destacar:

- **El clima educativo por sí solo correlaciona más con el ingreso (rho = −0,95) que el índice completo.** NBI y hacinamiento distinguen muy bien la pobreza estructural (villas, inquilinatos) pero poco entre niveles medios y altos. Lo mantengo en el índice porque la pregunta es sobre desigualdad de acceso, donde esa distinción importa, pero es un resultado a tener en cuenta.
- **Las comunas 10 y 1 son las que más se apartan.** En la comuna 1 conviven Puerto Madero y el Barrio Padre Mugica (ex villa 31): el índice, que promedia radios, la ubica más abajo que el ingreso medio de sus hogares. Es un recordatorio de que un promedio por comuna esconde mucha desigualdad interna.

### 3. Distancias

Para cada radio mido la distancia en línea recta desde un punto garantizado dentro del radio (`st_point_on_surface`; el centroide puede caer afuera en radios con forma irregular) hasta el servicio más cercano de cada tipo:

- **Escuela primaria estatal / secundaria estatal**: establecimientos activos de gestión estatal con oferta de nivel primario común / secundario común (462 y 153 ubicaciones).
- **Salud pública**: CeSAC, Centros Médicos Barriales y hospitales públicos (105).
- **Subte**: estaciones (90).

Todo se calcula en la proyección oficial de la Ciudad (POSGAR 2007 / CABA 2019, EPSG:9498), en metros. El padrón de escuelas viene en la proyección anterior (Gauss-Krüger Buenos Aires); el script 01 verifica la conversión comprobando que el 99,9% de las escuelas cae en la comuna que declara el padrón. Las distancias se verifican contra un cálculo por fuerza bruta en una muestra de radios.

### 4. Capas de servicios domiciliarios

- **Sin gas de red**: hogares que cocinan principalmente con garrafa, gas en tubo, leña u otro combustible (`HOGAR_H19`, categorías 3-6). No se cuenta la electricidad, porque muchos edificios nuevos de nivel alto son "todo eléctrico" sin que eso sea una privación.
- **Sin cloaca**: hogares sin inodoro con descarga de agua y desagüe a red pública (`HOGAR_H15_17_18`, categorías 2-4).
- **Agua**: el 98% de los hogares de CABA tiene agua de red; varía tan poco que no se mapea.
- **Estabilidad del suministro eléctrico**: no hay un dato público por radio. El censo no lo mide y el ENRE publica los cortes en tiempo real, sin un histórico descargable por zona.

### 5. Decisiones de diseño del mapa

- Los 3.820 radios se dibujan una sola vez y un selector cambia la variable que los colorea: el HTML pesa 6 MB en lugar de ~30.
- Paleta *viridis* para los quintiles, que es apta para daltonismo y no tiene un color blanco intermedio que se confunda con "sin dato".
- Los radios con menos de 2.000 hab/km² (37 radios: parques, puerto, zonas industriales) se dibujan más transparentes. Ocupan el 20% de la superficie, pero tienen el 0,6% de la población.
- En celulares el selector arranca plegado. Dentro de la página, un dedo hace scroll y dos dedos hacen zoom. Hay un botón para abrir el mapa en pantalla completa.
- El popup de cada radio muestra el quintil, no el puntaje z, que no se interpreta solo. El ingreso de la EAH aclara que es un dato de toda la comuna.

## Antecedentes

- **Factor Data, IDAES-UNSAM y Fundación Bunge y Born (2020), dirigido por Germán Rosati.** Midió el tiempo a pie a seis servicios por radio censal en el AMBA, con el Censo 2010 y la red de calles. Es el antecedente más directo; la v2 de este proyecto (distancia a pie) va en esa dirección. [Nota de UNSAM](https://noticias.unsam.edu.ar/2020/07/08/cuarentena-y-desigualdad-dime-donde-vives-y-te-dire-a-cuantos-servicios-accedes/)
- **"Geografías de la desigualdad en el nuevo milenio: los mapas sociales de la Buenos Aires metropolitana".** Cartografía social del AMBA. [ResearchGate](https://www.researchgate.net/publication/346231002_Geografias_de_la_desigualdad_en_el_nuevo_milenio_los_mapas_sociales_de_la_Buenos_Aires_metropolitana)
- **Atlas de Espacios Verdes (Brust et al., Jornadas IDERA 2023).** Acceso a espacios verdes. [PDF](https://opendata.fi.uncoma.edu.ar/jornadasIDERA/trabajos2023/Brust_etal.pdf)
- **Índice de Privación Material de los Hogares (IPMH), INDEC.** Se usa acá como validación externa del índice.

Lo que agrega este proyecto: Censo 2022, un índice validado de forma explícita contra el ingreso y un código reproducible de punta a punta, con chequeos automáticos en cada paso.

## Limitaciones

- **Falacia ecológica.** Los datos describen radios, no personas. Un radio de nivel alto puede tener hogares pobres, y que un radio esté cerca de una escuela no dice si sus chicos van a esa escuela.
- **Proxies, no ingreso.** El índice mide privación material y educativa; no reemplaza al ingreso y discrimina mejor en la parte baja de la distribución que en la alta.
- **Distancia en línea recta.** No considera la red de calles, vías, autopistas ni barreras (por ejemplo, el Riachuelo o las vías del ferrocarril). Tampoco la capacidad, calidad, horarios o vacantes de cada servicio.
- **Efecto borde.** No incluye servicios de la Provincia de Buenos Aires. Para los radios a menos de 1 km del límite (14% de la población) la distancia real puede ser menor.
- **Radios grandes y poco poblados** (parques, puerto, Ciudad Universitaria) ocupan mucha superficie en el mapa. Las medianas están ponderadas por población, así que no pesan en los resultados, pero sí en la impresión visual.
- **Error de muestreo de la EAH.** El ingreso por comuna es una estimación de encuesta; con 15 comunas, la validación muestra que el índice ordena bien, no que lo haga con precisión fina.
- **Fechas distintas.** Censo: mayo de 2022. Padrón de escuelas: vigente a la fecha de descarga (ver `data/raw/registro_descargas.csv`). CeSAC: 2020. Centros Médicos Barriales: 2019. Hospitales y subte: 2022. EAH: 2022. No incluye, por ejemplo, estaciones de subte abiertas después de 2022.
- **Base del censo derivada.** Ver "Sobre el censo" arriba.

## Estructura del repositorio

```
caba-acceso-servicios/
├── R/
│   ├── 00_config.R        # rutas, paquetes, CRS y funciones de chequeo
│   ├── 01_descarga.R      # baja las fuentes y verifica que estén bien
│   ├── 02_limpieza.R      # indicadores por radio y capas de servicios
│   ├── 03_indice.R        # índice socioeconómico y su validación
│   ├── 04_distancias.R    # distancia al servicio más cercano
│   └── 05_mapa.R          # mapa Leaflet y página web
├── data/
│   ├── fuentes.csv        # lista de fuentes que usan los scripts
│   ├── raw/               # datos originales (no se suben; los baja 01)
│   └── processed/         # radios y servicios procesados (GeoPackage y CSV)
├── output/
│   ├── figuras/           # gráficos
│   ├── tablas/            # resultados de validación y distancias
│   └── sessionInfo.txt    # versiones de R y paquetes usadas
└── docs/                  # sitio de GitHub Pages (index.html y mapa.html)
```

`data/processed/radios_final.csv` tiene una fila por radio con todos los indicadores, el índice, las distancias y el nombre del servicio más cercano, para quien quiera usar los datos sin SIG.

## Cómo reproducirlo

Requiere R 4.3 o posterior y estos paquetes:

```r
install.packages(c("sf", "dplyr", "tidyr", "readr", "readxl", "stringr", "purrr",
                   "ggplot2", "arrow", "leaflet", "htmlwidgets", "scales",
                   "jsonlite", "rmapshaper", "units"))
```

Desde la carpeta del repositorio:

```r
source("R/01_descarga.R")    # ~200 MB de descarga la primera vez
source("R/02_limpieza.R")
source("R/03_indice.R")
source("R/04_distancias.R")
source("R/05_mapa.R")         # guardar el mapa autocontenido requiere pandoc (viene con RStudio)
```

Cada script corre chequeos y se detiene con `CHEQUEO FALLIDO: ...` si algo no da lo esperado. Las versiones exactas usadas están en [`output/sessionInfo.txt`](output/sessionInfo.txt).

## Próximos pasos (v2)

- Sumar Ecobici y espacios verdes.
- Distancia a pie sobre la red de calles (OpenStreetMap), en lugar de línea recta.
- Incluir servicios de la Provincia a menos de 2 km del límite.

## Licencia

Código bajo licencia MIT. Los datos pertenecen a sus organismos productores (INDEC, IDECBA, GCBA) y se usan según sus licencias de datos abiertos.
