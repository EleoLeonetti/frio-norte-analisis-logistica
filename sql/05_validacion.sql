/* =====================================================================
   Frío Norte · 05_validacion.sql
   Validación integral del modelo. No crea ni modifica nada: solo consulta.
     1. Resumen de controles (una fila por control, estado OK / REVISAR)
     2. Detalle de los controles de negocio (para investigar los REVISAR)
   Requiere: scripts 01 a 04.

   Tipos de control:
     C = Carga      → los datos llegaron completos (filas, importes, cuadres)
     I = Integridad → las relaciones entre tablas son coherentes
     N = Negocio    → los datos tienen sentido en la realidad de la empresa
   En los de negocio, REVISAR no siempre es un error: puede ser un caso
   real que hay que entender y documentar.
   Estados: OK = coincide con lo esperado · REVISAR = no coincide ·
            INFO = control informativo, sin valor esperado.
   Excepciones conocidas y documentadas:
     N07 → servicios bonificados: el negocio decidió no cobrarlos (INFO).
     N08 → km/día se evalúa solo en meses con 10 o más días trabajados.
           Jornada típica: hasta 180 km; jornada larga: hasta 260 km.
           Fuera de 80–260 = REVISAR. Excepciones conocidas (2):
           AE892LM 01/2025 (268) y KDP418 11/2025 (302): movimientos a
           taller u otros traslados sin servicio registrado.
     N09 → OSN934, diciembre 2025: servicios sin cargas de combustible.
     N10 → costos variables en meses sin servicios: mantenimiento con la
           unidad parada en taller (esperable), y combustible / peajes de
           traslados sin servicio registrado o puesta en marcha de una
           unidad nueva. Son costos reales del vehículo. Informativo.
     N11 → meses con menos de 10 días trabajados: el km/día no es
           confiable (combustible cargado para viajes sin servicio, o
           usado en otro mes). Informativo.
   ===================================================================== */

USE frio_norte;
GO

/* ---------------------------------------------------------------------
   1. Resumen de controles

   vm = actividad por vehículo y mes: días trabajados y servicios.
   Solo cuenta servicios reales (es_servicio = 1): excluye el recupero de
   peajes, que se registra a fin de mes y no es un día de trabajo.
   El CTE vale para toda la instrucción, incluida la tabla derivada.
   --------------------------------------------------------------------- */
WITH vm AS (
    SELECT s.id_vehiculo,
           DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1) AS periodo,
           COUNT(DISTINCT s.fecha) AS dias,
           COUNT(*)                AS servicios
    FROM dbo.servicio      AS s
    JOIN dbo.tipo_servicio AS t ON t.id_tipo_servicio = s.id_tipo_servicio
    WHERE s.id_vehiculo IS NOT NULL
      AND t.es_servicio = 1
    GROUP BY s.id_vehiculo, DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1)
)
SELECT id, control, valor, esperado,
       CASE WHEN esperado IS NULL  THEN 'INFO'
            WHEN valor = esperado  THEN 'OK'
            ELSE 'REVISAR' END AS estado
FROM (
    -- ---------- Carga ----------
    SELECT 'C01', 'Filas de servicio',
           CAST((SELECT COUNT(*) FROM dbo.servicio) AS DECIMAL(18,2)), 8406
    UNION ALL
    SELECT 'C02', 'Filas de costo_mensual',
           (SELECT COUNT(*) FROM dbo.costo_mensual), 2501
    UNION ALL
    SELECT 'C03', 'Filas de km_mensual',
           (SELECT COUNT(*) FROM dbo.km_mensual), 252
    UNION ALL
    SELECT 'C04', 'Filas de factura',
           (SELECT COUNT(*) FROM dbo.factura), 1351
    UNION ALL
    SELECT 'C05', 'Importe total de costos',
           (SELECT SUM(importe) FROM dbo.costo_mensual), 589820481.69
    UNION ALL
    SELECT 'C06', 'Cuadre: servicios facturados - total facturas',
           (SELECT SUM(importe_neto + peajes_factura + COALESCE(iva, 0))
              FROM dbo.servicio WHERE id_factura IS NOT NULL)
         - (SELECT SUM(total) FROM dbo.factura), 0
    UNION ALL
    SELECT 'C07', 'Cuadre: facturado - cobrado - abierto',
           (SELECT SUM(total) FROM dbo.factura)
         - (SELECT SUM(importe) FROM dbo.cobro)
         - (SELECT SUM(importe_neto + peajes_factura + COALESCE(iva, 0))
              FROM dbo.servicio WHERE id_factura IS NOT NULL AND fecha_pago IS NULL), 0

    UNION ALL
    SELECT 'C08', 'Filas de dolar_mensual',
           (SELECT COUNT(*) FROM dbo.dolar_mensual), 21

    -- ---------- Integridad ----------
    UNION ALL
    SELECT 'I01', 'Servicios sin factura antes de septiembre 2026',
           (SELECT COUNT(*) FROM dbo.servicio
             WHERE id_factura IS NULL AND fecha < '2026-09-01'), 0
    UNION ALL
    SELECT 'I02', 'Facturas sin servicios',
           (SELECT COUNT(*) FROM dbo.factura AS f
             WHERE NOT EXISTS (SELECT 1 FROM dbo.servicio AS s
                                WHERE s.id_factura = f.id_factura)), 0
    UNION ALL
    SELECT 'I03', 'Servicios COBRADO sin fecha de pago',
           (SELECT COUNT(*) FROM dbo.servicio
             WHERE situacion = N'COBRADO' AND fecha_pago IS NULL), 0
    UNION ALL
    SELECT 'I04', 'Meses con servicios o costos sin cotización del dólar',
           (SELECT COUNT(*) FROM (
                SELECT DATEFROMPARTS(YEAR(fecha), MONTH(fecha), 1) AS periodo FROM dbo.servicio
                UNION
                SELECT periodo FROM dbo.costo_mensual
            ) AS m
             WHERE NOT EXISTS (SELECT 1 FROM dbo.dolar_mensual AS d
                                WHERE d.periodo = m.periodo)), 0

    -- ---------- Negocio ----------
    UNION ALL
    SELECT 'N01', 'Servicios antes del alta del vehículo',
           (SELECT COUNT(*) FROM dbo.servicio AS s
              JOIN dbo.vehiculo AS v ON v.id_vehiculo = s.id_vehiculo
             WHERE s.fecha < v.fecha_alta), 0
    UNION ALL
    SELECT 'N02', 'Servicios después de la baja del vehículo',
           (SELECT COUNT(*) FROM dbo.servicio AS s
              JOIN dbo.vehiculo AS v ON v.id_vehiculo = s.id_vehiculo
             WHERE s.fecha > v.fecha_baja), 0
    UNION ALL
    SELECT 'N03', 'Servicios con vehículo inoperativo',
           (SELECT COUNT(*) FROM dbo.servicio AS s
              JOIN dbo.vehiculo AS v ON v.id_vehiculo = s.id_vehiculo
             WHERE s.fecha >= v.inoperativa_desde), 0
    UNION ALL
    SELECT 'N04', 'Cobros anteriores a la fecha de factura',
           (SELECT COUNT(*) FROM dbo.cobro AS c
              JOIN dbo.factura AS f ON f.id_factura = c.id_factura
             WHERE c.fecha_cobro < f.fecha_factura), 0
    UNION ALL
    SELECT 'N05', 'Facturas con vencimiento anterior a la factura',
           (SELECT COUNT(*) FROM dbo.factura
             WHERE fecha_vencimiento < fecha_factura), 0
    UNION ALL
    SELECT 'N06', 'Servicios con importe negativo',
           (SELECT COUNT(*) FROM dbo.servicio
             WHERE importe_neto < 0 OR peajes_factura < 0), 0
    UNION ALL
    SELECT 'N07', 'Servicios bonificados (sin importe ni peajes)',
           (SELECT COUNT(*) FROM dbo.servicio AS s
              JOIN dbo.tipo_servicio AS t ON t.id_tipo_servicio = s.id_tipo_servicio
             WHERE t.es_servicio = 1 AND s.importe_neto = 0 AND s.peajes_factura = 0), NULL
    UNION ALL
    SELECT 'N08', 'Vehículo-mes (10+ días) con km/día fuera de 80 a 260',
           (SELECT COUNT(*) FROM vm
              JOIN dbo.km_mensual AS k
                ON k.id_vehiculo = vm.id_vehiculo AND k.periodo = vm.periodo
             WHERE k.km > 0
               AND vm.dias >= 10
               AND k.km / vm.dias NOT BETWEEN 80 AND 260), 2   -- excepciones conocidas
    UNION ALL
    SELECT 'N09', 'Vehículo-mes con servicios y sin km',
           (SELECT COUNT(*) FROM vm
              JOIN dbo.km_mensual AS k
                ON k.id_vehiculo = vm.id_vehiculo AND k.periodo = vm.periodo
             WHERE k.km = 0), 1   -- excepción conocida: OSN934, 12/2025
    UNION ALL
    SELECT 'N10', 'Vehículo-mes con costos variables y sin servicios',
           (SELECT COUNT(*) FROM (
                SELECT DISTINCT cm.id_vehiculo, cm.periodo
                FROM dbo.costo_mensual AS cm
                WHERE cm.id_vehiculo IS NOT NULL
                  AND cm.tipo_costo = N'Variable'
                  AND cm.importe > 0
                  AND NOT EXISTS (SELECT 1 FROM vm
                                   WHERE vm.id_vehiculo = cm.id_vehiculo
                                     AND vm.periodo = cm.periodo)
            ) AS x), NULL
    UNION ALL
    SELECT 'N11', 'Vehículo-mes con menos de 10 días trabajados',
           (SELECT COUNT(*) FROM vm WHERE vm.dias < 10), NULL
) AS v (id, control, valor, esperado)
ORDER BY id;
GO

/* ---------------------------------------------------------------------
   2. Detalle de los controles de negocio
   Ejecutar la consulta del control que haya dado REVISAR.
   --------------------------------------------------------------------- */

-- N01 / N02 / N03: servicios fuera del período activo del vehículo
SELECT v.patente, v.estado, v.fecha_alta, v.inoperativa_desde, v.fecha_baja,
       MIN(s.fecha) AS primer_servicio_fuera,
       MAX(s.fecha) AS ultimo_servicio_fuera,
       COUNT(*)     AS servicios
FROM dbo.servicio AS s
JOIN dbo.vehiculo AS v ON v.id_vehiculo = s.id_vehiculo
WHERE s.fecha < v.fecha_alta
   OR s.fecha > v.fecha_baja
   OR s.fecha >= v.inoperativa_desde
GROUP BY v.patente, v.estado, v.fecha_alta, v.inoperativa_desde, v.fecha_baja
ORDER BY v.patente;

-- N04: cobros anteriores a la factura (días de diferencia)
SELECT f.nro_factura, f.fecha_factura, c.fecha_cobro,
       DATEDIFF(DAY, c.fecha_cobro, f.fecha_factura) AS dias_antes,
       c.medio_pago, c.importe
FROM dbo.cobro   AS c
JOIN dbo.factura AS f ON f.id_factura = c.id_factura
WHERE c.fecha_cobro < f.fecha_factura
ORDER BY dias_antes DESC;

-- N07: servicios bonificados (el negocio decidió no cobrarlos)
SELECT s.anio_origen, s.id_origen, s.fecha, cl.nombre AS cliente,
       s.tipo_origen, s.cantidad, s.unidad
FROM dbo.servicio      AS s
JOIN dbo.tipo_servicio AS t  ON t.id_tipo_servicio = s.id_tipo_servicio
JOIN dbo.cliente       AS cl ON cl.id_cliente = s.id_cliente
WHERE t.es_servicio = 1 AND s.importe_neto = 0 AND s.peajes_factura = 0
ORDER BY s.fecha;

-- N08 / N09: km por día trabajado (meses con 10+ días) y meses sin km
WITH vm AS (
    SELECT s.id_vehiculo,
           DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1) AS periodo,
           COUNT(DISTINCT s.fecha) AS dias
    FROM dbo.servicio      AS s
    JOIN dbo.tipo_servicio AS t ON t.id_tipo_servicio = s.id_tipo_servicio
    WHERE s.id_vehiculo IS NOT NULL AND t.es_servicio = 1
    GROUP BY s.id_vehiculo, DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1)
)
SELECT v.patente, vm.periodo, vm.dias, k.km,
       CAST(k.km / vm.dias AS DECIMAL(8,1)) AS km_por_dia
FROM vm
JOIN dbo.km_mensual AS k ON k.id_vehiculo = vm.id_vehiculo AND k.periodo = vm.periodo
JOIN dbo.vehiculo   AS v ON v.id_vehiculo = vm.id_vehiculo
WHERE k.km = 0
   OR (vm.dias >= 10 AND k.km / vm.dias NOT BETWEEN 80 AND 260)
ORDER BY km_por_dia;

-- N10: costos variables en meses sin servicios
SELECT v.patente, cm.periodo, cm.rubro, SUM(cm.importe) AS importe
FROM dbo.costo_mensual AS cm
JOIN dbo.vehiculo      AS v ON v.id_vehiculo = cm.id_vehiculo
WHERE cm.tipo_costo = N'Variable'
  AND cm.importe > 0
  AND NOT EXISTS (SELECT 1
                  FROM dbo.servicio      AS s
                  JOIN dbo.tipo_servicio AS t ON t.id_tipo_servicio = s.id_tipo_servicio
                  WHERE s.id_vehiculo = cm.id_vehiculo
                    AND t.es_servicio = 1
                    AND DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1) = cm.periodo)
GROUP BY v.patente, cm.periodo, cm.rubro
ORDER BY v.patente, cm.periodo;
