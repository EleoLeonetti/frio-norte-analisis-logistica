/* =====================================================================
   Frío Norte · 07_proyecto2_clientes.sql
   Proyecto 2: Clientes y mix de servicios.
     1. v_ventas_mensual     → ventas por mes, cliente y tipo de servicio
     2. v_cliente_mix        → mix de cada cliente, participación y ranking
     3. v_cliente_retencion  → clientes nuevos, retenidos y perdidos
     4. v_camara_mensual     → actividad de la cámara por mes y cliente
        v_camara_ocupacion   → índice de ocupación facturada por mes
     5. Primeros resultados

   Requiere: scripts 01 a 06 (usa v_parametros del 06).
   Re-ejecutable: CREATE OR ALTER.

   Criterios:
   - Ventas = importe neto por FECHA DEL SERVICIO (lo devengado), no por
     fecha de factura: acá interesa cuándo se trabajó, no cuándo se cobró.
   - Solo servicios reales (es_servicio = 1): sin recupero de peajes.
   - Servicio bonificado = importe 0 y peajes 0 (decisión del negocio).
   - Comparaciones entre años: mismos meses (enero a septiembre), para
     no comparar 12 meses de 2025 contra 9 de 2026.
   - Comparaciones entre años EN DÓLARES (tipo de cambio oficial promedio del mes, BCRA):
     en pesos nominales la inflación hace parecer que todo crece.
   ===================================================================== */

USE frio_norte;
GO

/* ---------------------------------------------------------------------
   1. Ventas mensuales
   La vista base del proyecto: las demás se arman sobre esta o con la
   misma lógica. Grano: mes × cliente × tipo de servicio.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_ventas_mensual AS
SELECT
    DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1) AS periodo,
    s.id_cliente,
    s.id_tipo_servicio,
    t.nombre          AS tipo_servicio,
    t.familia,
    t.unidad_negocio,
    COUNT(*)          AS servicios,
    SUM(CASE WHEN s.importe_neto = 0 AND s.peajes_factura = 0
             THEN 1 ELSE 0 END) AS servicios_bonificados,
    SUM(s.importe_neto)         AS importe_neto,
    SUM(s.importe_neto / d.tipo_cambio) AS importe_neto_usd
FROM dbo.servicio      AS s
JOIN dbo.tipo_servicio AS t ON t.id_tipo_servicio = s.id_tipo_servicio
CROSS JOIN dbo.v_parametros AS p
LEFT JOIN dbo.dolar_mensual AS d
       ON d.periodo = DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1)
WHERE t.es_servicio = 1
  AND s.fecha <= p.fecha_corte
GROUP BY DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1),
         s.id_cliente, s.id_tipo_servicio, t.nombre, t.familia, t.unidad_negocio;
GO

/* ---------------------------------------------------------------------
   2. Mix por cliente
   - modalidad_observada: se deduce de lo que el cliente realmente usó.
     Se compara con la modalidad declarada en la planilla de clientes.
     "Paquetería en frío" no se puede observar (la guarda de 1 día va
     incluida en la entrega), así que esos clientes figuran como
     "Solo transporte".
   - FUNCIONES DE VENTANA (OVER): calculan sobre un conjunto de filas
     sin agruparlas. Cada cliente sigue siendo una fila, pero puede
     "ver" el total de todos:
       SUM(x) OVER ()                → total general, en cada fila
       RANK() OVER (ORDER BY x DESC) → puesto en el ranking
       SUM(x) OVER (ORDER BY x DESC ROWS UNBOUNDED PRECEDING)
                                     → suma acumulada (curva de Pareto)
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_cliente_mix AS
WITH v AS (
    SELECT id_cliente,
           SUM(servicios)             AS servicios,
           SUM(servicios_bonificados) AS servicios_bonificados,
           SUM(importe_neto)          AS neto,
           SUM(CASE WHEN unidad_negocio = N'Transporte' THEN importe_neto ELSE 0 END) AS neto_transporte,
           SUM(CASE WHEN unidad_negocio = N'Almacenes'  THEN importe_neto ELSE 0 END) AS neto_almacenes
    FROM dbo.v_ventas_mensual
    GROUP BY id_cliente
),
base AS (
    SELECT cl.id_cliente,
           cl.nombre                         AS cliente,
           cl.rubro,
           cl.modalidad                      AS modalidad_declarada,
           COALESCE(v.servicios, 0)          AS servicios,
           COALESCE(v.servicios_bonificados, 0) AS servicios_bonificados,
           COALESCE(v.neto, 0)               AS neto,
           COALESCE(v.neto_transporte, 0)    AS neto_transporte,
           COALESCE(v.neto_almacenes, 0)     AS neto_almacenes
    FROM dbo.cliente AS cl
    LEFT JOIN v ON v.id_cliente = cl.id_cliente
)
SELECT
    id_cliente, cliente, rubro, modalidad_declarada,
    CASE WHEN servicios = 0                              THEN N'Sin actividad'
         WHEN neto_transporte > 0 AND neto_almacenes > 0 THEN N'Integral'
         WHEN neto_almacenes > 0                         THEN N'Solo cámara'
         ELSE N'Solo transporte'
    END AS modalidad_observada,
    servicios, servicios_bonificados,
    neto, neto_transporte, neto_almacenes,
    CAST(100.0 * neto_almacenes / NULLIF(neto, 0) AS DECIMAL(5,1)) AS pct_almacenes,
    CAST(100.0 * neto / SUM(neto) OVER () AS DECIMAL(5,2))         AS participacion,
    RANK() OVER (ORDER BY neto DESC)                               AS ranking,
    CAST(100.0 * SUM(neto) OVER (ORDER BY neto DESC, id_cliente
                                 ROWS UNBOUNDED PRECEDING)
         / SUM(neto) OVER () AS DECIMAL(5,1))                      AS participacion_acumulada
FROM base;
GO

/* ---------------------------------------------------------------------
   3. Retención de clientes
   Los años se deducen de la fecha de corte (no quedan escritos):
     año actual   = YEAR(fecha_corte)      → 2026
     año anterior = YEAR(fecha_corte) - 1  → 2025
   Período comparable: del 1/1 al mismo mes del corte en ambos años.
   Estado:
     Nuevo    → sin servicios en el año anterior, con servicios en el actual
     Perdido  → con servicios en el año anterior, sin servicios en el actual
     Retenido → con servicios en los dos años
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_cliente_retencion AS
WITH a AS (
    SELECT s.id_cliente,
           p.fecha_corte,
           SUM(CASE WHEN YEAR(s.fecha) = YEAR(p.fecha_corte) - 1 THEN 1 ELSE 0 END) AS servicios_anio_anterior,
           SUM(CASE WHEN YEAR(s.fecha) = YEAR(p.fecha_corte)     THEN 1 ELSE 0 END) AS servicios_anio_actual,
           SUM(CASE WHEN YEAR(s.fecha) = YEAR(p.fecha_corte) - 1
                     AND MONTH(s.fecha) <= MONTH(p.fecha_corte)
                    THEN s.importe_neto ELSE 0 END)                                 AS neto_anterior_comparable,
           SUM(CASE WHEN YEAR(s.fecha) = YEAR(p.fecha_corte)
                    THEN s.importe_neto ELSE 0 END)                                 AS neto_actual,
           SUM(CASE WHEN YEAR(s.fecha) = YEAR(p.fecha_corte) - 1
                     AND MONTH(s.fecha) <= MONTH(p.fecha_corte)
                    THEN s.importe_neto / d.tipo_cambio ELSE 0 END)                 AS usd_anterior_comparable,
           SUM(CASE WHEN YEAR(s.fecha) = YEAR(p.fecha_corte)
                    THEN s.importe_neto / d.tipo_cambio ELSE 0 END)                 AS usd_actual,
           COUNT(DISTINCT DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1))          AS meses_activos,
           MIN(s.fecha) AS primer_servicio,
           MAX(s.fecha) AS ultimo_servicio
    FROM dbo.servicio      AS s
    JOIN dbo.tipo_servicio AS t ON t.id_tipo_servicio = s.id_tipo_servicio
    CROSS JOIN dbo.v_parametros AS p
    LEFT JOIN dbo.dolar_mensual AS d
           ON d.periodo = DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1)
    WHERE t.es_servicio = 1
      AND s.fecha <= p.fecha_corte
    GROUP BY s.id_cliente, p.fecha_corte
)
SELECT
    cl.id_cliente,
    cl.nombre                  AS cliente,
    cl.estado_declarado,
    cl.relacion_declarada,
    CASE WHEN a.id_cliente IS NULL           THEN N'Sin actividad'
         WHEN a.servicios_anio_anterior = 0  THEN N'Nuevo'
         WHEN a.servicios_anio_actual = 0    THEN N'Perdido'
         ELSE N'Retenido'
    END AS estado_relacion,
    a.meses_activos,
    a.primer_servicio,
    a.ultimo_servicio,
    DATEDIFF(DAY, a.ultimo_servicio, a.fecha_corte) AS dias_sin_servicio,
    a.neto_anterior_comparable,
    a.neto_actual,
    CAST(100.0 * (a.neto_actual - a.neto_anterior_comparable)
         / NULLIF(a.neto_anterior_comparable, 0) AS DECIMAL(8,1)) AS variacion_pct,
    CAST(a.usd_anterior_comparable AS DECIMAL(14,2))             AS usd_anterior_comparable,
    CAST(a.usd_actual AS DECIMAL(14,2))                          AS usd_actual,
    CAST(100.0 * (a.usd_actual - a.usd_anterior_comparable)
         / NULLIF(a.usd_anterior_comparable, 0) AS DECIMAL(8,1)) AS variacion_usd_pct
FROM dbo.cliente AS cl
LEFT JOIN a ON a.id_cliente = cl.id_cliente;
GO

/* ---------------------------------------------------------------------
   4. Actividad de la cámara
   Servicios de la unidad Almacenes (familia Cámara), por mes, cliente,
   tipo y unidad de medida. Se analiza la ACTIVIDAD, no el inventario:
   no hay registro de stock, solo de movimientos facturados.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_camara_mensual AS
SELECT
    DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1) AS periodo,
    s.id_cliente,
    cl.id_regimen,
    t.nombre                  AS tipo_servicio,
    COALESCE(s.unidad, N'Sin unidad') AS unidad,
    COUNT(*)                  AS servicios,
    SUM(s.cantidad)           AS cantidad,
    SUM(s.importe_neto)       AS importe_neto
FROM dbo.servicio      AS s
JOIN dbo.tipo_servicio AS t  ON t.id_tipo_servicio = s.id_tipo_servicio
JOIN dbo.cliente       AS cl ON cl.id_cliente      = s.id_cliente
CROSS JOIN dbo.v_parametros AS p
WHERE t.familia = N'Cámara'
  AND s.fecha <= p.fecha_corte
GROUP BY DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1),
         s.id_cliente, cl.id_regimen, t.nombre, COALESCE(s.unidad, N'Sin unidad');
GO

/* ---------------------------------------------------------------------
   4b. Ocupación facturada de la cámara
   El almacenamiento se cobra por posición y por mes. Con clientes de
   mucha rotación, una misma posición física se factura a más de un
   cliente en el mes: por eso el índice puede superar el 100%
   (sobrealquiler). Es ocupación FACTURADA, no física: no hay registro
   de stock.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_camara_ocupacion AS
WITH cap AS (
    SELECT SUM(capacidad_posiciones) AS capacidad FROM dbo.regimen_frio
)
SELECT
    c.periodo,
    SUM(c.cantidad)  AS posiciones_facturadas,
    cap.capacidad,
    CAST(100.0 * SUM(c.cantidad) / cap.capacidad AS DECIMAL(6,1)) AS ocupacion_facturada_pct
FROM dbo.v_camara_mensual AS c
CROSS JOIN cap
WHERE c.tipo_servicio = N'Almacenamiento'
  AND c.unidad = N'Posición'
GROUP BY c.periodo, cap.capacidad;
GO

/* ---------------------------------------------------------------------
   5. Primeros resultados
   --------------------------------------------------------------------- */

-- 5.1 Modalidad declarada vs. observada (cuántos clientes en cada cruce)
SELECT modalidad_declarada, modalidad_observada, COUNT(*) AS clientes
FROM dbo.v_cliente_mix
GROUP BY modalidad_declarada, modalidad_observada
ORDER BY modalidad_declarada, clientes DESC;

-- 5.2 Concentración: los 10 clientes más grandes y su participación acumulada
SELECT TOP 10 ranking, cliente, modalidad_observada, neto,
       participacion, participacion_acumulada
FROM dbo.v_cliente_mix
ORDER BY ranking;

-- 5.3 Ventas por unidad de negocio, enero a septiembre de cada año
SELECT YEAR(periodo) AS anio, unidad_negocio,
       SUM(servicios) AS servicios, SUM(importe_neto) AS importe_neto,
       CAST(SUM(importe_neto_usd) AS DECIMAL(14,2)) AS importe_neto_usd
FROM dbo.v_ventas_mensual
WHERE MONTH(periodo) <= 9
GROUP BY YEAR(periodo), unidad_negocio
ORDER BY unidad_negocio, anio;

-- 5.4 Retención: clientes y ventas por estado
SELECT estado_relacion, COUNT(*) AS clientes,
       SUM(neto_anterior_comparable) AS neto_2025_ene_sep,
       SUM(neto_actual)              AS neto_2026_ene_sep,
       SUM(usd_anterior_comparable)  AS usd_2025_ene_sep,
       SUM(usd_actual)               AS usd_2026_ene_sep
FROM dbo.v_cliente_retencion
GROUP BY estado_relacion
ORDER BY clientes DESC;

-- 5.5 Cámara: ocupación facturada por mes (más de 100% = sobrealquiler)
SELECT periodo, posiciones_facturadas, capacidad, ocupacion_facturada_pct
FROM dbo.v_camara_ocupacion
ORDER BY periodo;

-- 5.6 Servicios bonificados: los 10 clientes con más
SELECT TOP 10 cliente, servicios, servicios_bonificados,
       CAST(100.0 * servicios_bonificados / NULLIF(servicios, 0) AS DECIMAL(5,1)) AS pct_bonificado
FROM dbo.v_cliente_mix
WHERE servicios_bonificados > 0
ORDER BY servicios_bonificados DESC;
