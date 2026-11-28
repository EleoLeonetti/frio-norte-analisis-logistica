<p align="center">
  <img src="img/frionorte_logo_casa_copo_azul.png" alt="Frío Norte" width="90">
</p>

# Frío Norte · Análisis de gestión de una pyme de logística refrigerada

**Excel / Power Query · SQL Server · Power BI**

Análisis de punta a punta de una empresa de transporte y almacenamiento en frío: desde planillas operativas desordenadas hasta un tablero de gestión con hallazgos y recomendaciones. Basado en un caso real con datos anonimizados.

![Portada del tablero](img/01_portada.png)

---

## Contenido

- [El problema](#el-problema)
- [Hallazgos principales](#hallazgos-principales)
- [El tablero](#el-tablero)
- [Cómo está construido](#cómo-está-construido)
- [Decisiones de criterio](#decisiones-de-criterio)
- [Calidad de datos](#calidad-de-datos)
- [Limitaciones](#limitaciones)
- [Recomendaciones](#recomendaciones)
- [Cómo reproducirlo](#cómo-reproducirlo)
- [Estructura del repositorio](#estructura-del-repositorio)
- [Confidencialidad](#confidencialidad)

---

## El problema

**Frío Norte Logística Integral** es una pyme con dos unidades de negocio: **transporte** refrigerado (una flota de camionetas que reparte para clientes de alimentos) y **almacenes** (una cámara de frío de 46 posiciones).

En 2026 la empresa tenía menos trabajo, cobros atrasados y menos margen, pero en pesos las ventas parecían estables. La información estaba repartida en planillas de ingresos, costos y cuenta corriente, sin una vista integrada.

El análisis responde tres preguntas, una por página del tablero:

| Área | Pregunta |
|---|---|
| Tesorería | ¿Cobramos a tiempo y dónde está el riesgo? |
| Clientes | ¿De quién dependemos y dónde podemos crecer? |
| Flota | ¿Qué unidades ganan y qué las hace rentables? |

**Período:** enero 2025 – septiembre 2026. Las comparaciones entre años usan los mismos meses (enero a septiembre) y se hacen en dólares. Todo se mira como una foto al **30/09/2026**.

---

## Hallazgos principales

> **La caída no viene de perder clientes, sino de que los mismos clientes compran menos y más barato.**

| | |
|---|---|
| **−20%** | **Ventas netas en dólares** (USD 246.670 → 197.332). En pesos parecían estables: la inflación escondía la caída. El margen operativo bajó de **20,7% a 5,9%**. |
| **20 días** | **De atraso en los cobros**: se cobra a 42,9 días contra 23,2 pactados. Unos **USD 17.000** de facturación financian a clientes de forma permanente. El 34% de la deuda está vencida. |
| **62%** | **De las ventas en 3 clientes**, y los tres pagan tarde: concentran el 85% del capital inmovilizado. El cliente principal (41,5% de las ventas) cayó 30%. |
| **44%** | **Utilización de la flota**: trabaja menos de la mitad de los días disponibles. 3 de 9 unidades pierden plata, y cada reparto conectado aporta la mitad que en 2025. |

### Tesorería

- Se cobra al ritmo que se factura (94% de lo facturado en ene–sep 2026), pero tarde.
- La deuda vencida se concentra en pocos clientes; dos clientes no pagaron ninguna factura y son candidatos a incobrables.
- Algunos clientes importantes pagan antes del plazo: la demora no es generalizada.

### Clientes

- Ventas brutas −18,8%: transporte −23,5% (caída de volumen, con precio por servicio casi igual) y almacenes +63,5% (duplica su peso en las ventas, de 5,4% a 10,9%).
- Se perdieron 22 clientes y entraron 18, pero lo más grave está en los que se quedaron: varios clientes "retenidos" cayeron más de 60%.
- La cámara casi no se vende sola: se vende junto con el transporte. Los clientes grandes que solo usan transporte son la oportunidad de venta cruzada.

### Flota

- El ingreso por jornada casi no cambió (USD 218 → 215), pero el costo por km subió 17%: la flota trabaja menos días con la misma estructura.
- La caída del margen se concentra en las **unidades grandes** (−42%), las más rentables, que perdieron jornadas de alto valor. La capacidad ociosa está en las **chicas** (36,7% de utilización).
- **Consolidar rinde menos:** se consolida en la misma proporción que en 2025 (42,5% de los días), pero el segundo cliente de la jornada aporta USD 31 en vez de 71. Los clientes pasaron de contratar segundos repartos completos a entregas sueltas, porque su volumen ya no justifica una camioneta.
- Una unidad parada desde 2025 genera pérdida solo por amortización.

---

## El tablero

Cuatro páginas con el mismo sistema de diseño: título como pregunta, tarjetas con franja de estado, gráficos en 2 × 2. El color tiene significado: azul = período actual, gris = anterior o referencia, rojo y verde = malo y bueno, ámbar = alerta.

| Tesorería | Clientes | Flota |
|---|---|---|
| ![Tesorería](img/02_tesoreria.png) | ![Clientes](img/03_clientes.png) | ![Flota](img/04_flota.png) |

El informe completo en PDF está en [`powerbi/frio_norte.pdf`](powerbi/frio_norte.pdf).

---

## Cómo está construido

```
Planillas Excel ──► Power Query ──► CSV ──► SQL Server ──────────────────────► Power BI
                    (preparación    │       staging → tablas limpias → vistas   (modelo estrella,
                    y anonimización)│       (validación: 23 controles)          medidas DAX, tablero)
```

**SQL Server** (8 scripts, re-ejecutables):

| Script | Qué hace |
|---|---|
| `01_staging.sql` | Carga los CSV tal cual (`BULK INSERT`) |
| `02_maestros.sql` | Clientes, vehículos, tipos de servicio, calendario con feriados, dólar mensual |
| `03_hechos.sql` | Servicios, costos mensuales y km: limpieza de fechas, cantidades y unidades |
| `04_facturas_cobros.sql` | Facturas y cobros, con cuadres de control |
| `05_validacion.sql` | 23 controles de calidad con estado OK / REVISAR / INFO |
| `06`, `07`, `08` | Vistas de análisis de cada proyecto: tesorería, clientes y flota |

Tres capas: **staging** (dato crudo), **tablas** (limpias, en pesos, como el dato original) y **vistas** (criterios de negocio: conversión a dólares, fecha de corte, períodos comparables). Los años y meses se deducen de la fecha de corte, guardada en una sola vista (`v_parametros`): cambiarla actualiza todo el análisis.

**Power BI:** modelo estrella con 3 dimensiones (calendario, cliente, vehículo) y 21 relaciones; tabla de medidas; títulos y comparaciones dinámicos en DAX. Cada medida se validó contra la misma consulta en SQL.

Técnicas usadas: CTE, funciones de ventana (`RANK`, sumas acumuladas para Pareto), prorrateo de costos con control de cuadre, validaciones con excepciones documentadas; en DAX, `CALCULATE`, iteradores (`SUMX`), `CONCATENATEX`, formato condicional con medidas de color.

El [diccionario de datos](docs/Frio_Norte_Diccionario_de_datos.xlsx) describe las 13 tablas, sus columnas, las 16 vistas y las relaciones.

---

## Decisiones de criterio

| Decisión | Por qué |
|---|---|
| Comparar en **dólares** | En pesos nominales la inflación hace parecer que todo crece. |
| **Dólar oficial del BCRA** (Tipo de Cambio Nominal Promedio Mensual) | Fuente pública y auditable. Cada operación se convierte con el dólar de su mes. |
| **Mismos meses** en ambos años | Comparar 12 meses de 2025 con 9 de 2026 daría una caída falsa. |
| **Ventas netas** en la portada, **brutas** en clientes | Los descuentos por fallas operativas propias restan ventas, no son costo. |
| **Margen del vehículo = contribución** | Ingresos − costos directos − costos comunes de flota prorrateados por días trabajados − amortización por valor de reposición. Sirve para comparar unidades. |
| **Modalidad deducida de los datos** | Exclusiva = 1 cliente en el día; consolidada = 2 o más. |
| **Punto de equilibrio en días por mes** | Se compara directo con el uso real de cada unidad. |
| **Días de cobro ponderados por importe** | Una factura grande que tardó 60 días pesa más que una chica que tardó 5. |
| **Ranking de deudores por deuda vencida** | El riesgo es lo atrasado, no el tamaño de la cuenta. |
| **Filtros solo si afectan toda la página** | En tesorería no hay filtro de período: la deuda es un stock (se mide *a* una fecha) y los cobros un flujo. |

**Fuera de alcance, a propósito:**
- **Margen por unidad de negocio:** el registro de costos de la cámara no permite separarlo de forma confiable.
- **Flujo de caja:** los egresos no tienen fecha de pago.
- **Estacionalidad de las demoras:** 21 meses no alcanzan.
- **Rotación de stock:** no hay registro de stock.
- **Km vacíos:** no hay datos por viaje.

---

## Calidad de datos

| # | Problema | Resolución |
|---|---|---|
| 1 | Fechas en dos formatos distintos según el año | Conversión con varios estilos |
| 2 | Cantidades dañadas por Excel (`1/2` convertido en `1-feb`) | Mapeo confirmado con el negocio |
| 3 | 58 variantes de unidad de medida | 4 categorías, con el valor original guardado |
| 4 | Números de factura dañados por Excel y repetidos entre clientes | Renumeración completa |
| 5 | Cobros registrados antes de su factura | Regla del negocio: se toma la fecha de factura |
| 6 | Una unidad con servicios después de quedar inoperativa | Fecha corregida en origen |
| 7 | Facturas cobradas que figuraban como deuda (72% de la deuda de más de 90 días) | Detectado al revisar resultados; corregido en origen |
| 8 | Fechas de vehículos en otro formato tras una reexportación | Conversión con varios estilos y control de fechas |

El caso 7 se detectó porque el resultado no cerraba con el conocimiento del negocio: sin esa revisión, el hallazgo principal de tesorería habría sido falso.

---

## Limitaciones

- Los datos empiezan en enero 2025: faltan los cobros de facturas de 2024, por eso no se comparan cobranzas entre años.
- En la evolución de los días de cobro, los meses recientes están subestimados: las facturas que se pagan tarde todavía no se cobraron.
- Exclusiva vs. consolidada se compara en ingreso por jornada, no en margen: el costo se registra por mes.
- Los km se estiman a partir del combustible.
- La ocupación de la cámara es ocupación **facturada**: puede superar el 100% por sobrealquiler con clientes de alta rotación.
- Los márgenes sirven para comparar unidades y años; sus valores absolutos no son representativos.

---

## Recomendaciones

Propuestas a validar con el negocio:

1. **Redimensionar la flota:** vender o reasignar unidades paradas y concentrar el trabajo en menos unidades, más usadas.
2. **Revisar la tarifa por entrega**, por ejemplo con un mínimo por punto: hoy completa jornadas sin cubrir el valor que aportaban los repartos completos.
3. **Gestionar la cobranza de los tres clientes principales** y definir una política para incobrables.
4. **Diversificar la cartera** y ofrecer cámara a los clientes grandes que solo usan transporte.
5. **Mejorar el registro** de costos de la cámara y de tipos de servicio, para medir el margen por unidad de negocio.

---

## Cómo reproducirlo

Requisitos: SQL Server (Express alcanza), SQL Server Management Studio y Power BI Desktop.

1. Clonar el repositorio.
2. Los scripts leen los CSV desde `C:\da_portfolio\frio_norte\csv\`. Si el repositorio está en otra carpeta, reemplazar esa ruta en `sql/01_staging.sql` (Ctrl+H).
3. Ejecutar los scripts `01` a `08` en orden. El `05` tiene que mostrar todos los controles en OK o INFO.
4. Abrir `powerbi/frio_norte.pbix`, ajustar el servidor en la configuración del origen de datos y actualizar.

---

## Estructura del repositorio

```
├── README.md
├── csv/        datos de entrada (anonimizados)
├── sql/        scripts 01 a 08
├── powerbi/    frio_norte.pbix · frio_norte_tema.json · frio_norte.pdf
├── img/        logo y capturas del tablero
└── docs/       diccionario de datos
```

---

## Confidencialidad

El caso se basa en datos reales de una empresa. Los nombres de clientes y patentes son ficticios, y los importes, la numeración de comprobantes y parte de los registros fueron alterados o generados con fines de confidencialidad. **Los resultados no representan la situación real de la empresa.**

Los importes en dólares se calcularon con el Tipo de Cambio Nominal Promedio Mensual publicado por el BCRA, para comparar períodos sin el efecto de la inflación.
