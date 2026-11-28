/* =====================================================================
   Frío Norte · 03_hechos.sql
   Tablas de hechos del modelo (esquema dbo)
     1. servicio       → ingresos 2025 + 2026 unidos y limpios
     2. costo_mensual  → costos 2025 + 2026 en formato largo
     3. km_mensual     → litros, GNC y km estimados por vehículo y mes
   Cada sección termina con sus propios controles.
   Requiere: 01_staging.sql y 02_maestros.sql
   Re-ejecutable: borra y recrea las tablas de hechos.
   ===================================================================== */

USE frio_norte;
GO

/* ---------------------------------------------------------------------
   0. Borrado previo (de hijas a madres)
   cobro y factura se crean en el script 04. servicio apunta a factura
   (id_factura) y cobro apunta a factura, así que el orden es:
   cobro → servicio → factura.
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS dbo.cobro;
DROP TABLE IF EXISTS dbo.servicio;
DROP TABLE IF EXISTS dbo.factura;
DROP TABLE IF EXISTS dbo.costo_mensual;
DROP TABLE IF EXISTS dbo.km_mensual;
GO

/* ---------------------------------------------------------------------
   1. Servicio: una fila por servicio prestado (ingresos 2025 + 2026)

   Reglas de limpieza:
   - Fechas: 2026 viene como aaaa-mm-dd (estilo 23) y 2025 como
     d/m/aaaa (estilo 103). COALESCE prueba uno y, si falla, el otro.
   - Cantidad: valores mal cargados en origen, confirmados con el negocio:
       '1/2' y '1-feb' (el 1/2 que Excel convirtió en fecha) → 0.5
       '1 + 1' (caja + bolsa)                                 → 2
       '11.499.999.999.999.900' (11,5 con error de Excel)      → 11.5
       'X' (marca, no cantidad)                               → NULL
   - Unidad: 58 valores de origen se agrupan en 4 categorías
     (Posición, Hora, Pedido, Bulto). Pallet se usa como sinónimo
     de posición. El valor original queda en unidad_origen.
   - Importes y peajes vacíos → 0.
   - Cliente, vehículo y tipo de servicio se buscan con LEFT JOIN.
     Si alguno no encontrara pareja, el NOT NULL de la tabla haría
     fallar la carga: es preferible un error a perder filas sin aviso.
   --------------------------------------------------------------------- */
CREATE TABLE dbo.servicio (
    id_servicio       INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    anio_origen       SMALLINT      NOT NULL,   -- de qué planilla viene
    id_origen         INT           NOT NULL,   -- número de fila en esa planilla
    fecha             DATE          NOT NULL,
    id_cliente        INT           NOT NULL REFERENCES dbo.cliente (id_cliente),
    id_vehiculo       INT           NULL     REFERENCES dbo.vehiculo (id_vehiculo),
    id_tipo_servicio  TINYINT       NOT NULL REFERENCES dbo.tipo_servicio (id_tipo_servicio),
    tipo_origen       NVARCHAR(50)  NOT NULL,
    zona              NVARCHAR(20)  NULL,
    horas             DECIMAL(6,2)  NULL,
    cantidad          DECIMAL(10,2) NULL,
    unidad            NVARCHAR(10)  NULL,
    unidad_origen     NVARCHAR(50)  NULL,
    importe_neto      DECIMAL(14,2) NOT NULL,
    peajes_factura    DECIMAL(14,2) NOT NULL,   -- peajes que se le cobran al cliente
    -- Datos de facturación y cobro tal como vienen de origen.
    -- El script 04 los usa para construir las tablas factura y cobro.
    ref_factura       NVARCHAR(50)  NULL,
    iva               DECIMAL(14,2) NULL,
    fecha_factura     DATE          NULL,
    situacion         NVARCHAR(20)  NULL,
    fecha_pago        DATE          NULL,
    medio_pago        NVARCHAR(20)  NULL,
    CONSTRAINT uq_servicio_origen UNIQUE (anio_origen, id_origen)
);

WITH ing AS (
    SELECT 2025 AS anio_origen, * FROM stg.ingresos_2025
    UNION ALL
    SELECT 2026, * FROM stg.ingresos_2026
)
INSERT INTO dbo.servicio (
    anio_origen, id_origen, fecha, id_cliente, id_vehiculo, id_tipo_servicio,
    tipo_origen, zona, horas, cantidad, unidad, unidad_origen,
    importe_neto, peajes_factura,
    ref_factura, iva, fecha_factura, situacion, fecha_pago, medio_pago
)
SELECT
    i.anio_origen,
    CAST(i.id_origen AS INT),
    COALESCE(TRY_CONVERT(DATE, i.fecha, 23), TRY_CONVERT(DATE, i.fecha, 103)),
    c.id_cliente,
    v.id_vehiculo,
    o.id_tipo_servicio,
    TRIM(i.tipo_origen),
    NULLIF(TRIM(i.zona), ''),
    TRY_CAST(NULLIF(TRIM(i.horas), '') AS DECIMAL(6,2)),
    CASE TRIM(i.cantidad)
        WHEN N'1/2'   THEN 0.5
        WHEN N'1-feb' THEN 0.5
        WHEN N'1 + 1' THEN 2
        WHEN N'11.499.999.999.999.900' THEN 11.5
        ELSE TRY_CAST(NULLIF(TRIM(i.cantidad), '') AS DECIMAL(10,2))
    END,
    CASE
        WHEN NULLIF(TRIM(i.unidad), '') IS NULL               THEN NULL
        WHEN TRIM(i.unidad) LIKE N'POSICI%'                   THEN N'Posición'
        WHEN TRIM(i.unidad) IN (N'PALLETS', N'PALETS')        THEN N'Posición'
        WHEN TRIM(i.unidad) IN (N'HORA', N'HORAS')            THEN N'Hora'
        WHEN TRIM(i.unidad) = N'PEDIDOS'                      THEN N'Pedido'
        ELSE N'Bulto'
    END,
    NULLIF(TRIM(i.unidad), ''),
    COALESCE(TRY_CAST(NULLIF(TRIM(i.importe_neto), '')    AS DECIMAL(14,2)), 0),
    COALESCE(TRY_CAST(NULLIF(TRIM(i.peajes_factura), '')  AS DECIMAL(14,2)), 0),
    NULLIF(TRIM(i.ref_factura), ''),
    TRY_CAST(NULLIF(TRIM(i.iva), '') AS DECIMAL(14,2)),
    COALESCE(TRY_CONVERT(DATE, NULLIF(TRIM(i.fecha_factura), ''), 23),
             TRY_CONVERT(DATE, NULLIF(TRIM(i.fecha_factura), ''), 103)),
    NULLIF(TRIM(i.situacion), ''),
    COALESCE(TRY_CONVERT(DATE, NULLIF(TRIM(i.fecha_pago), ''), 23),
             TRY_CONVERT(DATE, NULLIF(TRIM(i.fecha_pago), ''), 103)),
    NULLIF(TRIM(i.medio_pago), '')
FROM ing AS i
LEFT JOIN dbo.cliente              AS c ON c.nombre        = TRIM(i.cliente)
LEFT JOIN dbo.vehiculo             AS v ON v.patente       = TRIM(i.patente)
LEFT JOIN dbo.tipo_servicio_origen AS o ON o.codigo_origen = TRIM(i.tipo_origen);
GO

/* 1.1 Control rápido de servicio
   Filas: 8406 (5151 + 3255). El importe tiene que coincidir con staging:
   si difiere, algún importe se perdió en la conversión. */
SELECT
    (SELECT COUNT(*) FROM dbo.servicio)                                   AS filas_servicio,
    (SELECT COUNT(*) FROM stg.ingresos_2025)
  + (SELECT COUNT(*) FROM stg.ingresos_2026)                              AS filas_staging,
    (SELECT SUM(importe_neto) FROM dbo.servicio)                          AS importe_servicio,
    (SELECT SUM(TRY_CAST(importe_neto AS DECIMAL(14,2))) FROM stg.ingresos_2025)
  + (SELECT SUM(TRY_CAST(importe_neto AS DECIMAL(14,2))) FROM stg.ingresos_2026) AS importe_staging;

/* 1.2 Distribución por unidad normalizada */
SELECT unidad, COUNT(*) AS filas
FROM dbo.servicio
GROUP BY unidad
ORDER BY filas DESC;
GO

/* ---------------------------------------------------------------------
   2. Costo mensual: una fila por concepto de costo, mes y (si aplica)
      vehículo. Costos 2025 + 2026.

   Notas:
   - Los rubros, áreas y clasificaciones ya vienen normalizados desde
     la etapa de preparación (Power Query), así que solo se aplica TRIM.
   - id_origen NO es único por año: en 2026 la misma fila de una hoja
     se repite en cada mes (el unpivot la convirtió en 9 filas).
     La clave de origen es año + hoja + fila + período.
   - patente vacía = costo de estructura, no asignado a un vehículo.
   --------------------------------------------------------------------- */
CREATE TABLE dbo.costo_mensual (
    id_costo        INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    anio_origen     SMALLINT      NOT NULL,
    hoja            NVARCHAR(50)  NOT NULL,
    id_origen       INT           NOT NULL,
    periodo         DATE          NOT NULL,   -- siempre día 1 del mes
    rubro           NVARCHAR(60)  NOT NULL,
    concepto        NVARCHAR(100) NULL,
    area            NVARCHAR(20)  NOT NULL,   -- Flota / Estructura / Cámara
    tipo_costo      NVARCHAR(10)  NULL,       -- Fijo / Variable
    clasificacion   NVARCHAR(30)  NULL,
    id_vehiculo     INT           NULL REFERENCES dbo.vehiculo (id_vehiculo),
    importe         DECIMAL(14,2) NOT NULL,
    CONSTRAINT uq_costo_origen UNIQUE (anio_origen, hoja, id_origen, periodo)
);

WITH cos AS (
    SELECT 2025 AS anio_origen, * FROM stg.costos_2025
    UNION ALL
    SELECT 2026, * FROM stg.costos_2026
)
INSERT INTO dbo.costo_mensual (
    anio_origen, hoja, id_origen, periodo, rubro, concepto,
    area, tipo_costo, clasificacion, id_vehiculo, importe
)
SELECT
    c.anio_origen,
    TRIM(c.hoja),
    CAST(c.id_origen AS INT),
    COALESCE(TRY_CONVERT(DATE, c.periodo, 23), TRY_CONVERT(DATE, c.periodo, 103)),
    TRIM(c.rubro),
    NULLIF(TRIM(c.concepto), ''),
    TRIM(c.area),
    NULLIF(TRIM(c.tipo_costo), ''),
    NULLIF(TRIM(c.clasificacion), ''),
    v.id_vehiculo,
    CAST(c.importe AS DECIMAL(14,2))
FROM cos AS c
LEFT JOIN dbo.vehiculo AS v ON v.patente = TRIM(c.patente);
GO

/* 2.1 Control rápido de costo_mensual
   Filas: 2501 (1056 + 1445). Importe: 589820481.69
   (313458556.92 de 2025 + 276361924.77 de 2026, validados en Power Query). */
SELECT
    COUNT(*)                                       AS filas,
    SUM(importe)                                   AS importe_total,
    SUM(CASE WHEN anio_origen = 2025 THEN importe END) AS importe_2025,
    SUM(CASE WHEN anio_origen = 2026 THEN importe END) AS importe_2026,
    SUM(CASE WHEN id_vehiculo IS NULL THEN 1 ELSE 0 END) AS filas_sin_vehiculo  -- esperado 972
FROM dbo.costo_mensual;
GO

/* ---------------------------------------------------------------------
   3. Km mensual: una fila por vehículo y mes.
      Los km son ESTIMADOS: litros × rendimiento del modelo
      (+ 10 km por m³ de GNC). Se declara en el README.

   Clave primaria compuesta: (id_vehiculo, periodo).
   No hace falta un id inventado: la combinación vehículo + mes ya
   identifica cada fila y no puede repetirse.
   --------------------------------------------------------------------- */
CREATE TABLE dbo.km_mensual (
    id_vehiculo  INT            NOT NULL REFERENCES dbo.vehiculo (id_vehiculo),
    periodo      DATE           NOT NULL,   -- siempre día 1 del mes
    litros       DECIMAL(10,2)  NOT NULL,
    m3_gnc       DECIMAL(10,2)  NOT NULL,
    km           DECIMAL(10,1)  NOT NULL,
    fuente       NVARCHAR(50)   NULL,
    CONSTRAINT pk_km_mensual PRIMARY KEY (id_vehiculo, periodo)
);

INSERT INTO dbo.km_mensual (id_vehiculo, periodo, litros, m3_gnc, km, fuente)
SELECT
    v.id_vehiculo,
    COALESCE(TRY_CONVERT(DATE, k.periodo, 23), TRY_CONVERT(DATE, k.periodo, 103)),
    COALESCE(TRY_CAST(NULLIF(TRIM(k.litros), '') AS DECIMAL(10,2)), 0),
    COALESCE(TRY_CAST(NULLIF(TRIM(k.m3_gnc), '') AS DECIMAL(10,2)), 0),
    COALESCE(TRY_CAST(NULLIF(TRIM(k.km), '')     AS DECIMAL(10,1)), 0),
    NULLIF(TRIM(k.fuente), '')
FROM stg.km_mensual AS k
LEFT JOIN dbo.vehiculo AS v ON v.patente = TRIM(k.patente);
GO

/* 3.1 Control rápido de km_mensual
   Filas esperadas: 252. */
SELECT
    COUNT(*)                                   AS filas,
    COUNT(DISTINCT id_vehiculo)                AS vehiculos,
    MIN(periodo)                               AS desde,
    MAX(periodo)                               AS hasta,
    SUM(km)                                    AS km_total,
    SUM(CASE WHEN km = 0 THEN 1 ELSE 0 END)    AS meses_sin_km
FROM dbo.km_mensual;

/* 3.2 Meses en que un vehículo hizo servicios pero no tiene km.
   No es un error de carga: es un dato faltante de origen (sin cargas
   de combustible registradas). Se resuelve en el análisis de flota,
   no acá. Esta consulta solo deja documentado cuántos casos hay. */
SELECT
    v.patente,
    k.periodo,
    COUNT(s.id_servicio) AS servicios_en_el_mes
FROM dbo.km_mensual AS k
JOIN dbo.vehiculo AS v ON v.id_vehiculo = k.id_vehiculo
JOIN dbo.servicio AS s
  ON s.id_vehiculo = k.id_vehiculo
 AND DATEFROMPARTS(YEAR(s.fecha), MONTH(s.fecha), 1) = k.periodo
WHERE k.km = 0
GROUP BY v.patente, k.periodo
ORDER BY v.patente, k.periodo;
