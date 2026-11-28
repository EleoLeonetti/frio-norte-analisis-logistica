/* =====================================================================
   Frío Norte · 08_proyecto3_flota.sql
   Proyecto 3: Rentabilidad de la flota.
     1. v_vehiculo_dia         → un registro por vehículo y día trabajado
                                 (modalidad exclusiva / consolidada)
     2. v_vehiculo_mes         → ingresos, costos, amortización y margen
                                 por vehículo y mes (pesos y dólares)
     3. v_vehiculo_resumen     → indicadores por vehículo y año
     4. v_vehiculo_equilibrio  → punto de equilibrio en días por mes
     5. v_resultado_mensual    → resultado de la empresa por mes
     6. Primeros resultados

   Requiere: scripts 01 a 07.
   Re-ejecutable: CREATE OR ALTER.

   Criterios:
   - Modalidad del día: Exclusiva = el vehículo atendió a 1 solo cliente
     ese día; Consolidada = atendió a 2 o más. Se deduce de los datos,
     no del rótulo "CONECTADO", que se usó de forma inconsistente.
   - Margen del vehículo = ingresos - costos directos - costos comunes de
     flota prorrateados - amortización. Es una CONTRIBUCIÓN: no descuenta
     los costos de estructura (administración), que no son de la flota.
   - Costos comunes de flota (área Flota sin patente: seguro de flota, GPS,
     etc.) se reparten entre los vehículos que trabajaron ese mes, en
     proporción a sus días trabajados. También se muestra el margen
     directo, sin ese reparto.
   - Amortización = valor de reposición (USD) / (vida útil × 12) por cada
     mes activo, convertida a pesos con el dólar del mes. Se usa el valor
     de REPOSICIÓN (lo que costaría reemplazar la unidad hoy), no el de
     compra: mide si el vehículo genera lo suficiente para renovarse.
   - Costos de "Inversión" no se suman como gasto del mes: su efecto ya
     está representado por la amortización.
   - Costo por km: acumulado por vehículo y año, nunca mes a mes
     (el km mensual es estimado; ver control N11 del script 05).
   ===================================================================== */

USE frio_norte;
GO

/* ---------------------------------------------------------------------
   1. Vehículo-día
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_vehiculo_dia AS
SELECT
    s.id_vehiculo,
    v.patente,
    v.tipo_unidad,
    s.fecha,
    COUNT(DISTINCT s.id_cliente)        AS clientes,
    COUNT(*)                            AS servicios,
    SUM(s.importe_neto)                 AS importe_neto,
    SUM(s.importe_neto / d.tipo_cambio) AS importe_neto_usd,
    CASE WHEN COUNT(DISTINCT s.id_cliente) = 1 THEN N'Exclusiva'
         ELSE N'Consolidada'
    END                                 AS modalidad
FROM dbo.servicio      AS s
JOIN dbo.tipo_servicio AS t ON t.id_tipo_servicio = s.id_tipo_servicio
JOIN dbo.vehiculo      AS v ON v.id_vehiculo      = s.id_vehiculo
CROSS JOIN dbo.v_parametros AS p
LEFT JOIN dbo.dolar_mensual AS d
       ON d.periodo = DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1)
WHERE t.es_servicio = 1
  AND s.fecha <= p.fecha_corte
GROUP BY s.id_vehiculo, v.patente, v.tipo_unidad, s.fecha;
GO

/* ---------------------------------------------------------------------
   2. Vehículo-mes
   La "grilla" es la lista de meses que hay que mostrar para cada
   vehículo. Se arma con UNION (que elimina duplicados) de:
     - los meses en que el vehículo estaba de alta (activo), y
     - cualquier mes en que tuvo servicios, costos o km.
   Así no se pierde, por ejemplo, el costo de puesta en marcha de una
   unidad antes de su fecha de alta.
   La amortización solo corre en los meses activos.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_vehiculo_mes AS
WITH periodos AS (
    SELECT DISTINCT c.periodo
    FROM dbo.calendario AS c
    CROSS JOIN dbo.v_parametros AS p
    WHERE c.fecha <= p.fecha_corte
),
activo AS (
    SELECT v.id_vehiculo, pe.periodo
    FROM dbo.vehiculo AS v
    CROSS JOIN periodos AS pe
    WHERE pe.periodo >= DATEFROMPARTS(YEAR(v.fecha_alta), MONTH(v.fecha_alta), 1)
      AND (v.fecha_baja IS NULL
           OR pe.periodo < DATEFROMPARTS(YEAR(v.fecha_baja), MONTH(v.fecha_baja), 1))
),
grilla AS (
    SELECT id_vehiculo, periodo FROM activo
    UNION
    SELECT id_vehiculo, DATEFROMPARTS(YEAR(fecha), MONTH(fecha), 1) FROM dbo.v_vehiculo_dia
    UNION
    SELECT cm.id_vehiculo, cm.periodo
    FROM dbo.costo_mensual AS cm
    CROSS JOIN dbo.v_parametros AS p
    WHERE cm.id_vehiculo IS NOT NULL AND cm.periodo <= p.fecha_corte
    UNION
    SELECT k.id_vehiculo, k.periodo
    FROM dbo.km_mensual AS k
    CROSS JOIN dbo.v_parametros AS p
    WHERE k.km > 0 AND k.periodo <= p.fecha_corte
),
dias AS (
    SELECT id_vehiculo,
           DATEFROMPARTS(YEAR(fecha), MONTH(fecha), 1)              AS periodo,
           COUNT(*)                                                AS dias_trabajados,
           SUM(CASE WHEN modalidad = N'Exclusiva' THEN 1 ELSE 0 END) AS dias_exclusivos,
           SUM(servicios)                                          AS servicios,
           SUM(importe_neto)                                       AS ingresos
    FROM dbo.v_vehiculo_dia
    GROUP BY id_vehiculo, DATEFROMPARTS(YEAR(fecha), MONTH(fecha), 1)
),
comun AS (
    -- Costos comunes de la flota: área Flota sin patente asignada
    SELECT periodo, SUM(importe) AS costo_comun
    FROM dbo.costo_mensual
    WHERE area = N'Flota' AND id_vehiculo IS NULL
      AND COALESCE(clasificacion, N'') <> N'Inversión'
    GROUP BY periodo
),
dias_total AS (
    SELECT periodo, SUM(dias_trabajados) AS dias_flota
    FROM dias
    GROUP BY periodo
),
costos AS (
    SELECT id_vehiculo, periodo,
           SUM(CASE WHEN tipo_costo = N'Fijo' THEN importe ELSE 0 END) AS costo_fijo,
           SUM(CASE WHEN tipo_costo = N'Fijo' THEN 0 ELSE importe END) AS costo_variable
    FROM dbo.costo_mensual
    WHERE id_vehiculo IS NOT NULL
      AND COALESCE(clasificacion, N'') <> N'Inversión'
    GROUP BY id_vehiculo, periodo
),
base AS (
    SELECT
        g.id_vehiculo, v.patente, v.tipo_unidad, g.periodo,
        CASE WHEN a.id_vehiculo IS NOT NULL THEN 1 ELSE 0 END AS activo,
        COALESCE(di.dias_trabajados, 0) AS dias_trabajados,
        COALESCE(di.dias_exclusivos, 0) AS dias_exclusivos,
        COALESCE(di.servicios, 0)       AS servicios,
        COALESCE(k.km, 0)               AS km,
        COALESCE(di.ingresos, 0)        AS ingresos,
        COALESCE(co.costo_fijo, 0)      AS costo_fijo,
        COALESCE(co.costo_variable, 0)  AS costo_variable,
        -- Reparto: costo común del mes × (días del vehículo / días de toda la flota)
        COALESCE(cc.costo_comun * di.dias_trabajados / NULLIF(dt.dias_flota, 0), 0) AS costo_comun,
        CASE WHEN a.id_vehiculo IS NOT NULL
             THEN v.valor_reposicion_usd / (v.vida_util_anios * 12.0) * d.tipo_cambio
             ELSE 0
        END                             AS amortizacion,
        d.tipo_cambio
    FROM grilla AS g
    JOIN dbo.vehiculo         AS v  ON v.id_vehiculo  = g.id_vehiculo
    LEFT JOIN activo          AS a  ON a.id_vehiculo  = g.id_vehiculo AND a.periodo  = g.periodo
    LEFT JOIN dias            AS di ON di.id_vehiculo = g.id_vehiculo AND di.periodo = g.periodo
    LEFT JOIN dbo.km_mensual  AS k  ON k.id_vehiculo  = g.id_vehiculo AND k.periodo  = g.periodo
    LEFT JOIN costos          AS co ON co.id_vehiculo = g.id_vehiculo AND co.periodo = g.periodo
    LEFT JOIN comun           AS cc ON cc.periodo     = g.periodo
    LEFT JOIN dias_total      AS dt ON dt.periodo     = g.periodo
    LEFT JOIN dbo.dolar_mensual AS d ON d.periodo     = g.periodo
)
SELECT
    id_vehiculo, patente, tipo_unidad, periodo, activo,
    dias_trabajados, dias_exclusivos,
    dias_trabajados - dias_exclusivos                       AS dias_consolidados,
    servicios, km,
    ingresos, costo_fijo, costo_variable, costo_comun, amortizacion,
    ingresos - costo_fijo - costo_variable - amortizacion                AS margen_directo,
    ingresos - costo_fijo - costo_variable - costo_comun - amortizacion  AS margen,
    ingresos       / tipo_cambio                            AS ingresos_usd,
    costo_fijo     / tipo_cambio                            AS costo_fijo_usd,
    costo_variable / tipo_cambio                            AS costo_variable_usd,
    costo_comun    / tipo_cambio                            AS costo_comun_usd,
    amortizacion   / tipo_cambio                            AS amortizacion_usd,
    (ingresos - costo_fijo - costo_variable - amortizacion) / tipo_cambio               AS margen_directo_usd,
    (ingresos - costo_fijo - costo_variable - costo_comun - amortizacion) / tipo_cambio AS margen_usd
FROM base;
GO

/* ---------------------------------------------------------------------
   3. Resumen por vehículo y año (en dólares)
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_vehiculo_resumen AS
WITH a AS (
    SELECT id_vehiculo, patente, tipo_unidad,
           YEAR(periodo)            AS anio,
           SUM(activo)              AS meses_activos,
           SUM(dias_trabajados)     AS dias_trabajados,
           SUM(dias_consolidados)   AS dias_consolidados,
           SUM(servicios)           AS servicios,
           SUM(km)                  AS km,
           SUM(ingresos_usd)        AS ingresos_usd,
           SUM(costo_fijo_usd + costo_variable_usd) AS costo_directo_usd,
           SUM(costo_comun_usd)     AS costo_comun_usd,
           SUM(amortizacion_usd)    AS amortizacion_usd,
           SUM(margen_usd)          AS margen_usd
    FROM dbo.v_vehiculo_mes
    GROUP BY id_vehiculo, patente, tipo_unidad, YEAR(periodo)
)
SELECT
    id_vehiculo, patente, tipo_unidad, anio,
    meses_activos, dias_trabajados, servicios, km,
    CAST(ingresos_usd      AS DECIMAL(14,2)) AS ingresos_usd,
    CAST(costo_directo_usd AS DECIMAL(14,2)) AS costo_directo_usd,
    CAST(costo_comun_usd   AS DECIMAL(14,2)) AS costo_comun_usd,
    CAST(amortizacion_usd  AS DECIMAL(14,2)) AS amortizacion_usd,
    CAST(margen_usd        AS DECIMAL(14,2)) AS margen_usd,
    CAST(100.0 * margen_usd / NULLIF(ingresos_usd, 0) AS DECIMAL(8,1))          AS margen_pct,
    CAST(ingresos_usd / NULLIF(dias_trabajados, 0) AS DECIMAL(10,2))            AS ingreso_por_dia_usd,
    CAST((costo_directo_usd + costo_comun_usd + amortizacion_usd) / NULLIF(km, 0) AS DECIMAL(10,3)) AS costo_por_km_usd,
    CAST(100.0 * dias_consolidados / NULLIF(dias_trabajados, 0) AS DECIMAL(5,1)) AS pct_dias_consolidados
FROM a;
GO

/* ---------------------------------------------------------------------
   4. Punto de equilibrio por vehículo (año de la fecha de corte)
   ¿Cuántos días por mes tiene que trabajar cada unidad para cubrir
   sus costos fijos y su amortización?
     margen por día   = (ingresos - costos variables) / días trabajados
     costo fijo mes   = (costos fijos + comunes de flota + amortización)
                        / meses activos
     días equilibrio  = costo fijo mes / margen por día
   Se calcula en dólares y con el año actual (la estructura de costos
   vigente), solo para vehículos activos en ese año.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_vehiculo_equilibrio AS
WITH a AS (
    SELECT vm.id_vehiculo, vm.patente, vm.tipo_unidad,
           SUM(vm.activo)                                AS meses_activos,
           SUM(vm.dias_trabajados)                       AS dias_trabajados,
           SUM(vm.ingresos_usd - vm.costo_variable_usd)  AS margen_variable_usd,
           SUM(vm.costo_fijo_usd + vm.costo_comun_usd + vm.amortizacion_usd) AS costo_fijo_total_usd
    FROM dbo.v_vehiculo_mes AS vm
    CROSS JOIN dbo.v_parametros AS p
    WHERE YEAR(vm.periodo) = YEAR(p.fecha_corte)
    GROUP BY vm.id_vehiculo, vm.patente, vm.tipo_unidad
    HAVING SUM(vm.activo) > 0
),
b AS (
    SELECT *,
           margen_variable_usd  / NULLIF(dias_trabajados, 0) AS margen_por_dia_usd,
           costo_fijo_total_usd / NULLIF(meses_activos, 0)   AS costo_fijo_mes_usd,
           1.0 * dias_trabajados / NULLIF(meses_activos, 0)  AS dias_promedio_mes
    FROM a
)
SELECT
    id_vehiculo, patente, tipo_unidad, meses_activos, dias_trabajados,
    CAST(margen_por_dia_usd AS DECIMAL(10,2)) AS margen_por_dia_usd,
    CAST(costo_fijo_mes_usd AS DECIMAL(10,2)) AS costo_fijo_mes_usd,
    CAST(dias_promedio_mes  AS DECIMAL(5,1))  AS dias_promedio_mes,
    CAST(CASE WHEN margen_por_dia_usd > 0
              THEN costo_fijo_mes_usd / margen_por_dia_usd END AS DECIMAL(6,1)) AS dias_equilibrio_mes,
    CASE WHEN dias_trabajados = 0         THEN N'Sin actividad'
         WHEN margen_por_dia_usd <= 0     THEN N'No cubre costos variables'
         WHEN dias_promedio_mes >= costo_fijo_mes_usd / margen_por_dia_usd
                                          THEN N'Sobre el equilibrio'
         ELSE N'Bajo el equilibrio'
    END AS situacion
FROM b;
GO

/* ---------------------------------------------------------------------
   5. Resultado mensual de la empresa
   Ventas por unidad de negocio, costos por área, amortización y
   resultado. Los costos financieros, los retiros de socios y las
   inversiones se muestran aparte: no son costos de operar el negocio.
   "Ajuste de ingresos" son descuentos otorgados a clientes por fallas
   operativas propias: no son un costo sino una corrección de las ventas.
   Se restan de las ventas (ventas netas = ventas - ajustes).
   Ojo con NOT IN y NULL: si clasificacion fuera NULL, "NULL NOT IN (...)"
   no es verdadero ni falso, y la fila quedaría afuera sin aviso.
   Por eso se usa COALESCE(clasificacion, '') antes de comparar.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_resultado_mensual AS
WITH ventas AS (
    SELECT periodo,
           SUM(CASE WHEN unidad_negocio = N'Transporte' THEN importe_neto ELSE 0 END) AS ventas_transporte,
           SUM(CASE WHEN unidad_negocio = N'Almacenes'  THEN importe_neto ELSE 0 END) AS ventas_almacenes
    FROM dbo.v_ventas_mensual
    GROUP BY periodo
),
costos AS (
    SELECT cm.periodo,
           SUM(CASE WHEN COALESCE(cm.clasificacion, N'') NOT IN (N'Financiero', N'Retiro de socios', N'Inversión', N'Ajuste de ingresos')
                     AND cm.area = N'Flota'      THEN cm.importe ELSE 0 END) AS costo_flota,
           SUM(CASE WHEN COALESCE(cm.clasificacion, N'') NOT IN (N'Financiero', N'Retiro de socios', N'Inversión', N'Ajuste de ingresos')
                     AND cm.area = N'Cámara'     THEN cm.importe ELSE 0 END) AS costo_camara,
           SUM(CASE WHEN COALESCE(cm.clasificacion, N'') NOT IN (N'Financiero', N'Retiro de socios', N'Inversión', N'Ajuste de ingresos')
                     AND cm.area = N'Estructura' THEN cm.importe ELSE 0 END) AS costo_estructura,
           SUM(CASE WHEN cm.clasificacion = N'Ajuste de ingresos' THEN cm.importe ELSE 0 END) AS ajuste_ingresos,
           SUM(CASE WHEN cm.clasificacion = N'Financiero'       THEN cm.importe ELSE 0 END) AS costo_financiero,
           SUM(CASE WHEN cm.clasificacion = N'Retiro de socios' THEN cm.importe ELSE 0 END) AS retiro_socios,
           SUM(CASE WHEN cm.clasificacion = N'Inversión'        THEN cm.importe ELSE 0 END) AS inversion
    FROM dbo.costo_mensual AS cm
    CROSS JOIN dbo.v_parametros AS p
    WHERE cm.periodo <= p.fecha_corte
    GROUP BY cm.periodo
),
amort AS (
    SELECT periodo, SUM(amortizacion) AS amortizacion
    FROM dbo.v_vehiculo_mes
    GROUP BY periodo
),
base AS (
    SELECT c.periodo,
           COALESCE(v.ventas_transporte, 0) AS ventas_transporte,
           COALESCE(v.ventas_almacenes, 0)  AS ventas_almacenes,
           c.ajuste_ingresos,
           c.costo_flota, c.costo_camara, c.costo_estructura,
           COALESCE(a.amortizacion, 0)      AS amortizacion,
           c.costo_financiero, c.retiro_socios, c.inversion,
           d.tipo_cambio
    FROM costos AS c
    LEFT JOIN ventas AS v ON v.periodo = c.periodo
    LEFT JOIN amort  AS a ON a.periodo = c.periodo
    LEFT JOIN dbo.dolar_mensual AS d ON d.periodo = c.periodo
)
SELECT
    periodo,
    ventas_transporte, ventas_almacenes,
    ventas_transporte + ventas_almacenes                   AS ventas_brutas,
    ajuste_ingresos,
    ventas_transporte + ventas_almacenes - ajuste_ingresos AS ventas,
    costo_flota, costo_camara, costo_estructura, amortizacion,
    ventas_transporte + ventas_almacenes - ajuste_ingresos
      - costo_flota - costo_camara - costo_estructura - amortizacion AS resultado_operativo,
    costo_financiero,
    ventas_transporte + ventas_almacenes - ajuste_ingresos
      - costo_flota - costo_camara - costo_estructura - amortizacion
      - costo_financiero                                             AS resultado_antes_retiros,
    retiro_socios, inversion,
    (ventas_transporte + ventas_almacenes - ajuste_ingresos) / tipo_cambio AS ventas_usd,
    (ventas_transporte + ventas_almacenes - ajuste_ingresos
      - costo_flota - costo_camara - costo_estructura - amortizacion) / tipo_cambio AS resultado_operativo_usd
FROM base;
GO

/* ---------------------------------------------------------------------
   6. Primeros resultados
   --------------------------------------------------------------------- */

-- 6.1 Control de supuestos: costos por área y clasificación,
--     asignados o no a un vehículo
SELECT area, clasificacion,
       CASE WHEN id_vehiculo IS NULL THEN 'Sin vehículo' ELSE 'Con vehículo' END AS asignacion,
       COUNT(*) AS filas, SUM(importe) AS importe
FROM dbo.costo_mensual
GROUP BY area, clasificacion,
         CASE WHEN id_vehiculo IS NULL THEN 'Sin vehículo' ELSE 'Con vehículo' END
ORDER BY area, clasificacion, asignacion;

-- 6.2 Exclusiva vs. consolidada, por año
SELECT YEAR(fecha) AS anio, modalidad,
       COUNT(*)                                      AS dias,
       CAST(AVG(1.0 * clientes) AS DECIMAL(5,2))     AS clientes_por_dia,
       CAST(AVG(importe_neto_usd) AS DECIMAL(10,2))  AS ingreso_medio_dia_usd
FROM dbo.v_vehiculo_dia
GROUP BY YEAR(fecha), modalidad
ORDER BY anio, modalidad;

-- 6.3 Rentabilidad por vehículo en el año actual
SELECT patente, tipo_unidad, meses_activos, dias_trabajados, km,
       ingresos_usd, costo_directo_usd, costo_comun_usd, amortizacion_usd, margen_usd, margen_pct,
       ingreso_por_dia_usd, costo_por_km_usd, pct_dias_consolidados
FROM dbo.v_vehiculo_resumen
WHERE anio = (SELECT YEAR(fecha_corte) FROM dbo.v_parametros)
ORDER BY margen_usd DESC;

-- 6.4 Punto de equilibrio
SELECT patente, tipo_unidad, dias_promedio_mes, dias_equilibrio_mes,
       margen_por_dia_usd, costo_fijo_mes_usd, situacion
FROM dbo.v_vehiculo_equilibrio
ORDER BY dias_equilibrio_mes;

-- 6.5 Resultado de la empresa, enero a septiembre de cada año (USD)
SELECT YEAR(periodo)                                   AS anio,
       CAST(SUM(ventas_usd) AS DECIMAL(14,2))          AS ventas_usd,
       CAST(SUM(resultado_operativo_usd) AS DECIMAL(14,2)) AS resultado_operativo_usd,
       CAST(100.0 * SUM(resultado_operativo_usd) / NULLIF(SUM(ventas_usd), 0)
            AS DECIMAL(6,1))                           AS margen_operativo_pct
FROM dbo.v_resultado_mensual
WHERE MONTH(periodo) <= 9
GROUP BY YEAR(periodo)
ORDER BY anio;

-- 6.6 Descuentos por fallas operativas (ajuste de ingresos) por año
SELECT YEAR(periodo) AS anio,
       SUM(ajuste_ingresos) AS ajuste_ingresos,
       CAST(100.0 * SUM(ajuste_ingresos) / NULLIF(SUM(ventas_brutas), 0) AS DECIMAL(5,2)) AS pct_sobre_ventas
FROM dbo.v_resultado_mensual
GROUP BY YEAR(periodo)
ORDER BY anio;

-- 6.7 Cuadre del reparto: lo repartido entre vehículos vs. el total de
--     costos comunes de flota (la diferencia = meses sin días trabajados)
SELECT
    (SELECT SUM(costo_comun) FROM dbo.v_vehiculo_mes)              AS repartido,
    (SELECT SUM(importe) FROM dbo.costo_mensual
      CROSS JOIN dbo.v_parametros AS p
      WHERE area = N'Flota' AND id_vehiculo IS NULL
        AND COALESCE(clasificacion, N'') <> N'Inversión'
        AND periodo <= p.fecha_corte)                              AS total_comunes;
