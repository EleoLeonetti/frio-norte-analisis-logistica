/* =====================================================================
   Frío Norte · 06_proyecto1_tesoreria.sql
   Proyecto 1: Tesorería, facturación, cobranzas y morosidad.
   Crea VISTAS (consultas guardadas). No copian datos: se recalculan
   cada vez que se consultan. Power BI se conecta a estas vistas.

     0. v_parametros           → fecha de corte del análisis
     1. v_flujo_cobros_mensual → cuánto entró a caja por mes y medio
     2. v_facturacion_mensual  → cuánto se facturó por mes, cliente y unidad
     3. v_factura_estado       → estado de cada factura a la fecha de corte
     4. v_deuda_antiguedad     → deuda abierta por tramos de vencimiento
     5. v_cliente_cobranza     → comportamiento de pago por cliente
     6. Primeros resultados
   Los importes en dólares usan dbo.dolar_mensual (tipo de cambio oficial
   promedio del mes, BCRA del cobro o de la factura).

   Requiere: scripts 01 a 05.
   Re-ejecutable: CREATE OR ALTER crea la vista o la reemplaza.

   Criterio general: todo se mira como una FOTO AL 30/09/2026.
   Una factura emitida o un cobro recibido después de esa fecha no
   existe todavía para el análisis.
   ===================================================================== */

USE frio_norte;
GO

/* ---------------------------------------------------------------------
   0. Parámetros
   Una vista no admite variables (DECLARE). Para tener la fecha de corte
   en un solo lugar se guarda en esta vista de una fila, y las demás la
   usan con CROSS JOIN (que pega esa única fila a todas las filas).
   Si mañana cambia la fecha de corte, se cambia solo acá.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_parametros AS
SELECT CAST('2026-09-30' AS DATE) AS fecha_corte;
GO

/* ---------------------------------------------------------------------
   1. Flujo de cobros mensual
   Solo lo que entró a caja: excluye los descuentos (ingresa_caja = 0).
   Incluye id_cliente (tomado de la factura) para que el filtro de
   cliente de Power BI también afecte a los cobros.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_flujo_cobros_mensual AS
SELECT
    DATEFROMPARTS(YEAR(c.fecha_cobro), MONTH(c.fecha_cobro), 1) AS periodo,
    f.id_cliente,
    COALESCE(c.medio_pago, N'Sin dato')                         AS medio_pago,
    COUNT(*)                                                    AS cobros,
    SUM(c.importe)                                              AS importe,
    SUM(c.importe / d.tipo_cambio)                              AS importe_usd
FROM dbo.cobro AS c
JOIN dbo.factura AS f ON f.id_factura = c.id_factura
CROSS JOIN dbo.v_parametros AS p
LEFT JOIN dbo.dolar_mensual AS d
       ON d.periodo = DATEFROMPARTS(YEAR(c.fecha_cobro), MONTH(c.fecha_cobro), 1)
WHERE c.ingresa_caja = 1
  AND c.fecha_cobro <= p.fecha_corte
GROUP BY DATEFROMPARTS(YEAR(c.fecha_cobro), MONTH(c.fecha_cobro), 1),
         f.id_cliente,
         COALESCE(c.medio_pago, N'Sin dato');
GO

/* ---------------------------------------------------------------------
   2. Facturación mensual
   Por mes de factura, cliente y tipo de servicio. Se arma desde servicio
   (y no desde factura) porque la unidad de negocio es de cada servicio:
   una misma factura puede tener transporte y cámara.
   total_usd (con peajes e IVA) se compara con los cobros, que también
   incluyen todo; importe_neto_usd es la venta propiamente dicha.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_facturacion_mensual AS
SELECT
    DATEFROMPARTS(YEAR(f.fecha_factura), MONTH(f.fecha_factura), 1) AS periodo,
    s.id_cliente,
    t.unidad_negocio,
    t.familia,
    COUNT(*)                                                  AS servicios,
    SUM(s.importe_neto)                                       AS importe_neto,
    SUM(s.peajes_factura)                                     AS peajes,
    SUM(COALESCE(s.iva, 0))                                   AS iva,
    SUM(s.importe_neto + s.peajes_factura + COALESCE(s.iva, 0)) AS total,
    SUM(s.importe_neto / d.tipo_cambio)                       AS importe_neto_usd,
    SUM((s.importe_neto + s.peajes_factura + COALESCE(s.iva, 0))
        / d.tipo_cambio)                                      AS total_usd
FROM dbo.servicio      AS s
JOIN dbo.factura       AS f ON f.id_factura       = s.id_factura
JOIN dbo.tipo_servicio AS t ON t.id_tipo_servicio = s.id_tipo_servicio
CROSS JOIN dbo.v_parametros AS p
LEFT JOIN dbo.dolar_mensual AS d
       ON d.periodo = DATEFROMPARTS(YEAR(f.fecha_factura), MONTH(f.fecha_factura), 1)
WHERE f.fecha_factura <= p.fecha_corte
GROUP BY DATEFROMPARTS(YEAR(f.fecha_factura), MONTH(f.fecha_factura), 1),
         s.id_cliente, t.unidad_negocio, t.familia;
GO

/* ---------------------------------------------------------------------
   3. Estado de cada factura a la fecha de corte
   - cobrado: incluye descuentos, porque también cancelan deuda.
   - Estado: Cobrada (saldo ≤ 0,01), Parcial (cobró algo) o Pendiente.
   - dias_cobro: de la factura al último cobro (solo cobradas).
   - cobrada_en_plazo: 1 si el último cobro fue hasta el vencimiento.
   - dias_vencida: días entre el vencimiento y la fecha de corte
     (solo con saldo). Negativo = todavía no venció.
   Una vista puede tener un CTE, pero no ORDER BY.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_factura_estado AS
WITH c AS (
    SELECT cb.id_factura,
           SUM(cb.importe)    AS cobrado,
           MAX(cb.fecha_cobro) AS fecha_ultimo_cobro,
           COUNT(*)           AS cantidad_cobros
    FROM dbo.cobro AS cb
    CROSS JOIN dbo.v_parametros AS p
    WHERE cb.fecha_cobro <= p.fecha_corte
    GROUP BY cb.id_factura
),
base AS (
    SELECT f.id_factura, f.nro_factura, f.id_cliente,
           f.fecha_factura, f.fecha_vencimiento, f.total,
           COALESCE(c.cobrado, 0)             AS cobrado,
           f.total - COALESCE(c.cobrado, 0)   AS saldo,
           COALESCE(c.cantidad_cobros, 0)     AS cantidad_cobros,
           c.fecha_ultimo_cobro,
           p.fecha_corte
    FROM dbo.factura AS f
    CROSS JOIN dbo.v_parametros AS p
    LEFT JOIN c ON c.id_factura = f.id_factura
    WHERE f.fecha_factura <= p.fecha_corte
)
SELECT
    id_factura, nro_factura, id_cliente, fecha_factura, fecha_vencimiento,
    total, cobrado, saldo, cantidad_cobros, fecha_ultimo_cobro,
    CASE WHEN saldo <= 0.01 THEN N'Cobrada'
         WHEN cobrado > 0   THEN N'Parcial'
         ELSE N'Pendiente'
    END AS estado,
    CASE WHEN saldo <= 0.01 AND fecha_ultimo_cobro IS NOT NULL
         THEN DATEDIFF(DAY, fecha_factura, fecha_ultimo_cobro)
    END AS dias_cobro,
    CASE WHEN saldo > 0.01 OR fecha_ultimo_cobro IS NULL THEN NULL
         WHEN fecha_ultimo_cobro <= fecha_vencimiento    THEN 1
         ELSE 0
    END AS cobrada_en_plazo,
    CASE WHEN saldo > 0.01
         THEN DATEDIFF(DAY, fecha_vencimiento, fecha_corte)
    END AS dias_vencida
FROM base;
GO

/* ---------------------------------------------------------------------
   4. Antigüedad de la deuda (aging)
   Solo facturas con saldo. orden_tramo sirve para ordenar los tramos
   en Power BI (si no, los ordena alfabéticamente).
   Esta vista se construye sobre otra vista (v_factura_estado).
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_deuda_antiguedad AS
SELECT
    fe.id_factura, fe.nro_factura, fe.id_cliente, cl.nombre AS cliente,
    fe.fecha_factura, fe.fecha_vencimiento, fe.estado, fe.saldo, fe.dias_vencida,
    CASE WHEN fe.dias_vencida <= 0  THEN N'No vencida'
         WHEN fe.dias_vencida <= 30 THEN N'1 a 30 días'
         WHEN fe.dias_vencida <= 60 THEN N'31 a 60 días'
         WHEN fe.dias_vencida <= 90 THEN N'61 a 90 días'
         ELSE N'Más de 90 días'
    END AS tramo,
    CASE WHEN fe.dias_vencida <= 0  THEN 0
         WHEN fe.dias_vencida <= 30 THEN 1
         WHEN fe.dias_vencida <= 60 THEN 2
         WHEN fe.dias_vencida <= 90 THEN 3
         ELSE 4
    END AS orden_tramo
FROM dbo.v_factura_estado AS fe
JOIN dbo.cliente          AS cl ON cl.id_cliente = fe.id_cliente
WHERE fe.saldo > 0.01;
GO

/* ---------------------------------------------------------------------
   5. Cobranza por cliente
   - dias_cobro_promedio: ponderado por importe. Una factura grande que
     tardó 60 días pesa más que una chica que tardó 5.
   - pct_fuera_de_plazo: sobre las facturas cobradas.
   - 100.0 (con decimal) evita la división entera: 3 / 4 = 0 en SQL
     Server, pero 100.0 * 3 / 4 = 75.0.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.v_cliente_cobranza AS
SELECT
    cl.id_cliente,
    cl.nombre                AS cliente,
    cl.plazo_pago_dias,
    COUNT(*)                 AS facturas,
    SUM(fe.total)            AS facturado,
    SUM(CASE WHEN fe.estado = N'Cobrada' THEN 1 ELSE 0 END) AS facturas_cobradas,
    CAST(SUM(CASE WHEN fe.estado = N'Cobrada' THEN fe.dias_cobro * fe.total END)
         / NULLIF(SUM(CASE WHEN fe.estado = N'Cobrada' THEN fe.total END), 0)
         AS DECIMAL(8,1))    AS dias_cobro_promedio,
    CAST(100.0 * SUM(CASE WHEN fe.cobrada_en_plazo = 0 THEN 1 ELSE 0 END)
         / NULLIF(SUM(CASE WHEN fe.cobrada_en_plazo IS NOT NULL THEN 1 ELSE 0 END), 0)
         AS DECIMAL(5,1))    AS pct_fuera_de_plazo,
    SUM(CASE WHEN fe.saldo > 0.01 THEN fe.saldo ELSE 0 END)           AS deuda_abierta,
    SUM(CASE WHEN fe.saldo > 0.01 AND fe.dias_vencida > 0
             THEN fe.saldo ELSE 0 END)                                AS deuda_vencida
FROM dbo.v_factura_estado AS fe
JOIN dbo.cliente          AS cl ON cl.id_cliente = fe.id_cliente
GROUP BY cl.id_cliente, cl.nombre, cl.plazo_pago_dias;
GO

/* ---------------------------------------------------------------------
   6. Primeros resultados (las vistas no tienen ORDER BY: se ordena
      al consultarlas)
   --------------------------------------------------------------------- */

-- 6.1 Flujo de cobros por mes (todos los medios)
SELECT periodo, SUM(cobros) AS cobros, SUM(importe) AS importe,
       CAST(SUM(importe_usd) AS DECIMAL(14,2)) AS importe_usd
FROM dbo.v_flujo_cobros_mensual
GROUP BY periodo
ORDER BY periodo;

-- 6.2 Estado de las facturas a la fecha de corte
SELECT estado, COUNT(*) AS facturas, SUM(total) AS total, SUM(saldo) AS saldo
FROM dbo.v_factura_estado
GROUP BY estado;

-- 6.3 Deuda abierta por tramo
SELECT tramo, COUNT(*) AS facturas, SUM(saldo) AS saldo
FROM dbo.v_deuda_antiguedad
GROUP BY tramo, orden_tramo
ORDER BY orden_tramo;

-- 6.4 Los 10 clientes con más deuda vencida
SELECT TOP 10 cliente, plazo_pago_dias, dias_cobro_promedio,
       pct_fuera_de_plazo, deuda_abierta, deuda_vencida
FROM dbo.v_cliente_cobranza
ORDER BY deuda_vencida DESC;

-- 6.5 Cobros posteriores a la fecha de corte (quedan fuera de la foto)
SELECT COUNT(*) AS cobros, SUM(importe) AS importe,
       MIN(fecha_cobro) AS desde, MAX(fecha_cobro) AS hasta
FROM dbo.cobro
WHERE fecha_cobro > (SELECT fecha_corte FROM dbo.v_parametros);
