/* =====================================================================
   Frío Norte · 04_facturas_cobros.sql
   Reconstruye facturas y cobros a partir de dbo.servicio
     1. factura  → una fila por comprobante
     2. servicio → se le agrega id_factura (vínculo con factura)
     3. cobro    → una fila por factura + fecha de pago + medio de pago
     4. controles
   Requiere: 03_hechos.sql
   Re-ejecutable: deshace el vínculo servicio → factura y recrea todo.

   Reglas:
   - Total de factura = neto + peajes facturados + IVA.
   - Vencimiento = fecha de factura + plazo de pago del cliente
     (todos los clientes tienen plazo "Desde factura").
   - Un cobro agrupa los servicios de una factura pagados la misma fecha
     con el mismo medio. Si una factura tiene varias fechas de pago,
     se cobró en partes.
   - "Descuento" cancela deuda pero no entra dinero: ingresa_caja = 0.
   - Ninguna factura se cobra antes de emitirse (regla del negocio).
     Si la fecha de pago es anterior a la fecha de factura, es un error
     de carga: se toma la fecha de factura como fecha de cobro
     (3 casos: 1, 8 y 86 días antes).
   - Servicios sin fecha de pago (PENDIENTE, SALDO DEUDOR) = deuda abierta.
   ===================================================================== */

USE frio_norte;
GO

/* ---------------------------------------------------------------------
   0. Borrado previo
   servicio depende de factura (por la columna id_factura). Antes de
   borrar factura hay que quitar esa restricción y la columna.
   OBJECT_ID(..., 'F') busca una clave foránea con ese nombre.
   COL_LENGTH devuelve NULL si la columna no existe.
   --------------------------------------------------------------------- */
IF OBJECT_ID('dbo.fk_servicio_factura', 'F') IS NOT NULL
    ALTER TABLE dbo.servicio DROP CONSTRAINT fk_servicio_factura;

IF COL_LENGTH('dbo.servicio', 'id_factura') IS NOT NULL
    ALTER TABLE dbo.servicio DROP COLUMN id_factura;

DROP TABLE IF EXISTS dbo.cobro;
DROP TABLE IF EXISTS dbo.factura;
GO

/* ---------------------------------------------------------------------
   1. Factura
   --------------------------------------------------------------------- */
CREATE TABLE dbo.factura (
    id_factura          INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    nro_factura         NVARCHAR(20)  NOT NULL UNIQUE,
    id_cliente          INT           NOT NULL REFERENCES dbo.cliente (id_cliente),
    fecha_factura       DATE          NULL,
    fecha_vencimiento   DATE          NULL,
    cantidad_servicios  SMALLINT      NOT NULL,
    importe_neto        DECIMAL(14,2) NOT NULL,
    peajes_factura      DECIMAL(14,2) NOT NULL,
    iva                 DECIMAL(14,2) NOT NULL,
    total               DECIMAL(14,2) NOT NULL
);

INSERT INTO dbo.factura (
    nro_factura, id_cliente, fecha_factura, fecha_vencimiento,
    cantidad_servicios, importe_neto, peajes_factura, iva, total
)
SELECT
    s.ref_factura,
    s.id_cliente,
    s.fecha_factura,
    DATEADD(DAY, c.plazo_pago_dias, s.fecha_factura),
    COUNT(*),
    SUM(s.importe_neto),
    SUM(s.peajes_factura),
    SUM(COALESCE(s.iva, 0)),
    SUM(s.importe_neto + s.peajes_factura + COALESCE(s.iva, 0))
FROM dbo.servicio AS s
JOIN dbo.cliente  AS c ON c.id_cliente = s.id_cliente
WHERE s.ref_factura IS NOT NULL
GROUP BY s.ref_factura, s.id_cliente, s.fecha_factura, c.plazo_pago_dias;
-- Si una factura tuviera dos clientes o dos fechas, saldría dos veces
-- y el UNIQUE de nro_factura haría fallar la carga (verificado: no pasa).
GO

/* ---------------------------------------------------------------------
   2. Vínculo servicio → factura
   ALTER TABLE agrega la columna y su clave foránea.
   El UPDATE va en otro lote (después de GO) porque SQL Server revisa
   las columnas antes de ejecutar: en el mismo lote, id_factura
   todavía "no existe".
   --------------------------------------------------------------------- */
ALTER TABLE dbo.servicio
    ADD id_factura INT NULL
        CONSTRAINT fk_servicio_factura REFERENCES dbo.factura (id_factura);
GO

UPDATE s
SET    s.id_factura = f.id_factura
FROM   dbo.servicio AS s
JOIN   dbo.factura  AS f ON f.nro_factura = s.ref_factura;
GO

/* ---------------------------------------------------------------------
   3. Cobro
   --------------------------------------------------------------------- */
CREATE TABLE dbo.cobro (
    id_cobro            INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    id_factura          INT           NOT NULL REFERENCES dbo.factura (id_factura),
    fecha_cobro         DATE          NOT NULL,
    medio_pago          NVARCHAR(20)  NULL,
    ingresa_caja        BIT           NOT NULL,   -- 0 = Descuento (no entra dinero)
    cantidad_servicios  SMALLINT      NOT NULL,
    importe             DECIMAL(14,2) NOT NULL
);

INSERT INTO dbo.cobro (
    id_factura, fecha_cobro, medio_pago, ingresa_caja, cantidad_servicios, importe
)
SELECT
    s.id_factura,
    CASE WHEN s.fecha_pago < s.fecha_factura THEN s.fecha_factura
         ELSE s.fecha_pago END,
    s.medio_pago,
    CASE WHEN s.medio_pago = N'Descuento' THEN 0 ELSE 1 END,
    COUNT(*),
    SUM(s.importe_neto + s.peajes_factura + COALESCE(s.iva, 0))
FROM dbo.servicio AS s
WHERE s.id_factura IS NOT NULL
  AND s.fecha_pago IS NOT NULL
GROUP BY s.id_factura,
         CASE WHEN s.fecha_pago < s.fecha_factura THEN s.fecha_factura
              ELSE s.fecha_pago END,
         s.medio_pago;
GO

/* ---------------------------------------------------------------------
   4. Controles
   --------------------------------------------------------------------- */

/* 4.1 Filas y vínculo
   facturas: 1351 (894 de 2025 + 457 de 2026)
   servicios_sin_factura: 15 (septiembre 2026, pendientes de facturar) */
SELECT
    (SELECT COUNT(*) FROM dbo.factura)                               AS facturas,
    (SELECT COUNT(*) FROM dbo.cobro)                                 AS cobros,
    (SELECT COUNT(*) FROM dbo.servicio WHERE id_factura IS NULL)     AS servicios_sin_factura;

/* 4.2 Cuadre: lo facturado = lo cobrado + lo que queda abierto.
   diferencia tiene que dar 0. */
WITH abierto AS (
    SELECT SUM(importe_neto + peajes_factura + COALESCE(iva, 0)) AS importe
    FROM dbo.servicio
    WHERE id_factura IS NOT NULL AND fecha_pago IS NULL
)
SELECT
    (SELECT SUM(total)   FROM dbo.factura)                     AS facturado,
    (SELECT SUM(importe) FROM dbo.cobro)                       AS cobrado,
    (SELECT importe      FROM abierto)                         AS abierto,
    (SELECT SUM(total)   FROM dbo.factura)
  - (SELECT SUM(importe) FROM dbo.cobro)
  - (SELECT importe      FROM abierto)                         AS diferencia;

/* 4.3 Situación de origen vs. fecha de pago.
   Lo esperado: COBRADO siempre con fecha; PENDIENTE y SALDO DEUDOR sin
   fecha. Cualquier otra combinación es una inconsistencia de origen. */
SELECT situacion,
       CASE WHEN fecha_pago IS NULL THEN 'Sin fecha de pago' ELSE 'Con fecha de pago' END AS pago,
       COUNT(*) AS servicios
FROM dbo.servicio
WHERE id_factura IS NOT NULL
GROUP BY situacion,
         CASE WHEN fecha_pago IS NULL THEN 'Sin fecha de pago' ELSE 'Con fecha de pago' END
ORDER BY situacion, pago;

/* 4.4 Cobros por medio de pago */
SELECT medio_pago, ingresa_caja, COUNT(*) AS cobros, SUM(importe) AS importe
FROM dbo.cobro
GROUP BY medio_pago, ingresa_caja
ORDER BY importe DESC;
