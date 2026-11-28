/* =====================================================================
   Frío Norte Logística Integral · Portfolio de análisis de datos
   02_maestros.sql — Tablas maestras del modelo (esquema dbo)

   Toma los datos crudos de staging (stg) y crea las tablas maestras
   con tipos de datos correctos, claves primarias y relaciones:
     - regimen_frio         Refrigerada / Congelada y su capacidad
     - cliente              70 clientes con sus condiciones comerciales
     - vehiculo             12 unidades propias (2025-2026)
     - tipo_servicio        catálogo unificado de servicios
     - tipo_servicio_origen equivalencia código original -> catálogo
     - calendario           un registro por día, 2025-2026
     - dolar_mensual        tipo de cambio oficial promedio por mes (BCRA)
     - feriado              feriados nacionales y días no laborables 2025-2026

   Requiere: 01_staging.sql ejecutado.
   Re-ejecutable: borra y recrea todo el modelo en orden. Después de
   correrlo, hay que volver a correr los scripts siguientes (03 en adelante).
   ===================================================================== */

USE frio_norte;
GO

-- 0. Borrado previo en orden de dependencias ---------------------------
-- Una tabla no se puede borrar mientras otra la referencie con una clave
-- foránea: primero se borran las que "apuntan" (hechos), después las
-- referenciadas (maestras). Las tablas de hechos se crean en el script 03;
-- figuran acá para que el modelo se pueda reconstruir desde cero.

DROP TABLE IF EXISTS dbo.cobro;
DROP TABLE IF EXISTS dbo.servicio;
DROP TABLE IF EXISTS dbo.factura;
DROP TABLE IF EXISTS dbo.costo_mensual;
DROP TABLE IF EXISTS dbo.km_mensual;
DROP TABLE IF EXISTS dbo.posicion_mensual;
DROP TABLE IF EXISTS dbo.tipo_servicio_origen;
DROP TABLE IF EXISTS dbo.tipo_servicio;
DROP TABLE IF EXISTS dbo.cliente;
DROP TABLE IF EXISTS dbo.vehiculo;
DROP TABLE IF EXISTS dbo.regimen_frio;
DROP TABLE IF EXISTS dbo.calendario;
DROP TABLE IF EXISTS dbo.dolar_mensual;
DROP TABLE IF EXISTS dbo.feriado;
GO

-- 1. Régimen de frío ---------------------------------------------------
-- Tabla chica y fija: los valores se escriben a mano (no vienen de un CSV).
-- Capacidad estimada por la empresa, en posiciones de 1 m²:
-- cámara 1 refrigerada (10) y cámaras 2 y 3 en congelado (18 cada una).

CREATE TABLE dbo.regimen_frio (
    id_regimen            TINYINT       NOT NULL PRIMARY KEY,
    nombre                NVARCHAR(20)  NOT NULL UNIQUE,
    capacidad_posiciones  SMALLINT      NOT NULL
);

INSERT INTO dbo.regimen_frio (id_regimen, nombre, capacidad_posiciones)
VALUES (1, N'Refrigerada', 10),
       (2, N'Congelada',   36);
GO

-- 2. Cliente -----------------------------------------------------------
-- IDENTITY(1,1): SQL Server numera los clientes solo (1, 2, 3...).
-- El régimen de frío pasa de texto a una clave foránea (id_regimen):
-- "No usa" queda como NULL, porque no corresponde a ningún régimen.

CREATE TABLE dbo.cliente (
    id_cliente              INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    nombre                  NVARCHAR(100) NOT NULL UNIQUE,
    rubro                   NVARCHAR(100) NULL,
    plazo_pago_dias         SMALLINT      NOT NULL,
    base_plazo              NVARCHAR(30)  NOT NULL,
    frecuencia_facturacion  NVARCHAR(30)  NOT NULL,
    paga_parciales          BIT           NOT NULL,
    medio_pago_habitual     NVARCHAR(30)  NOT NULL,
    estado_declarado        NVARCHAR(10)  NOT NULL,
    relacion_declarada      NVARCHAR(15)  NOT NULL,
    id_regimen              TINYINT       NULL
        REFERENCES dbo.regimen_frio (id_regimen),
    modalidad               NVARCHAR(30)  NOT NULL
);

INSERT INTO dbo.cliente (nombre, rubro, plazo_pago_dias, base_plazo,
                         frecuencia_facturacion, paga_parciales, medio_pago_habitual,
                         estado_declarado, relacion_declarada, id_regimen, modalidad)
SELECT
    TRIM(c.cliente),
    TRIM(c.rubro),
    CAST(c.plazo_pago_dias AS SMALLINT),
    TRIM(c.base_plazo),
    TRIM(c.frecuencia_facturacion),
    CASE WHEN TRIM(c.paga_parciales) = N'Sí' THEN 1 ELSE 0 END,
    TRIM(c.medio_pago_habitual),
    TRIM(c.estado_declarado),
    TRIM(c.relacion_declarada),
    r.id_regimen,                        -- NULL cuando el cliente "No usa" cámara
    TRIM(c.modalidad)
FROM stg.clientes AS c
LEFT JOIN dbo.regimen_frio AS r
    ON r.nombre = TRIM(c.regimen_frio);
GO

-- 3. Vehículo ----------------------------------------------------------
-- Conversiones de texto a tipo:
--   TRY_CAST(x AS DECIMAL)        número con punto decimal
--   TRY_CONVERT(DATE, x, 23)      fecha en formato aaaa-mm-dd (estilo 23)
-- TRY_ devuelve NULL si el valor no se puede convertir, en lugar de
-- cortar el script con un error. Los NULL inesperados se revisan al final.

CREATE TABLE dbo.vehiculo (
    id_vehiculo           INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    patente               NVARCHAR(10)  NOT NULL UNIQUE,
    marca                 NVARCHAR(30)  NOT NULL,
    modelo                NVARCHAR(60)  NOT NULL,
    anio_modelo           SMALLINT      NOT NULL,
    tipo_unidad           NVARCHAR(10)  NOT NULL,      -- Chica / Grande
    vida_util_anios       TINYINT       NOT NULL,
    valor_reposicion_usd  DECIMAL(12,2) NOT NULL,
    combustible           NVARCHAR(30)  NOT NULL,
    rendimiento_km_l      DECIMAL(4,1)  NOT NULL,
    fecha_alta            DATE          NULL,
    fecha_alta_estimada   BIT           NOT NULL,
    estado                NVARCHAR(15)  NOT NULL,      -- Operativa / Inoperativa / Vendida
    inoperativa_desde     DATE          NULL,
    fecha_baja            DATE          NULL
);

INSERT INTO dbo.vehiculo (patente, marca, modelo, anio_modelo, tipo_unidad,
                          vida_util_anios, valor_reposicion_usd, combustible,
                          rendimiento_km_l, fecha_alta, fecha_alta_estimada,
                          estado, inoperativa_desde, fecha_baja)
SELECT
    TRIM(v.patente),
    TRIM(v.marca),
    TRIM(v.modelo),
    TRY_CAST(v.anio_modelo AS SMALLINT),
    TRIM(v.tipo_unidad),
    TRY_CAST(v.vida_util_anios AS TINYINT),
    TRY_CAST(v.valor_reposicion_usd AS DECIMAL(12,2)),
    TRIM(v.combustible),
    TRY_CAST(v.rendimiento_km_l AS DECIMAL(4,1)),
    COALESCE(TRY_CONVERT(DATE, NULLIF(TRIM(v.fecha_alta), ''), 23),
             TRY_CONVERT(DATE, NULLIF(TRIM(v.fecha_alta), ''), 103),
             TRY_CONVERT(DATE, NULLIF(TRIM(v.fecha_alta), ''), 120)),
    CASE WHEN TRIM(v.fecha_alta_estimada) = N'Sí' THEN 1 ELSE 0 END,
    TRIM(v.estado),
    COALESCE(TRY_CONVERT(DATE, NULLIF(TRIM(v.inoperativa_desde), ''), 23),
             TRY_CONVERT(DATE, NULLIF(TRIM(v.inoperativa_desde), ''), 103),
             TRY_CONVERT(DATE, NULLIF(TRIM(v.inoperativa_desde), ''), 120)),
    COALESCE(TRY_CONVERT(DATE, NULLIF(TRIM(v.fecha_baja), ''), 23),
             TRY_CONVERT(DATE, NULLIF(TRIM(v.fecha_baja), ''), 103),
             TRY_CONVERT(DATE, NULLIF(TRIM(v.fecha_baja), ''), 120))
FROM stg.vehiculos AS v;
GO

-- 4. Catálogo de servicios ---------------------------------------------
-- Dos tablas:
--   tipo_servicio         los 12 servicios normalizados, con nombre claro
--   tipo_servicio_origen  cada código de las planillas (16, porque 2025 y
--                         2026 escriben algunos distinto) apunta a uno de ellos
-- Así, "CARG Y DESC" (2026) y "CARGA Y DESC" (2025) terminan en el mismo
-- servicio, "Ingreso a cámara", sin perder el código original.

CREATE TABLE dbo.tipo_servicio (
    id_tipo_servicio  TINYINT       NOT NULL PRIMARY KEY,
    nombre            NVARCHAR(50)  NOT NULL UNIQUE,
    familia           NVARCHAR(30)  NOT NULL,     -- Transporte / Cámara / Administrativo / Recupero de gastos
    unidad_negocio    NVARCHAR(20)  NOT NULL,     -- Transporte / Almacenes
    es_servicio       BIT           NOT NULL      -- 0 = recupero de gastos, no es un servicio vendido
);

INSERT INTO dbo.tipo_servicio (id_tipo_servicio, nombre, familia, unidad_negocio, es_servicio)
VALUES ( 1, N'Jornada de reparto',          N'Transporte',         N'Transporte', 1),
       ( 2, N'Entrega puntual',             N'Transporte',         N'Transporte', 1),
       ( 3, N'Entrega conectada',           N'Transporte',         N'Transporte', 1),
       ( 4, N'Segunda vuelta',              N'Transporte',         N'Transporte', 1),
       ( 5, N'Retiro / retorno cargado',    N'Transporte',         N'Transporte', 1),
       ( 6, N'Ingreso a cámara',            N'Cámara',             N'Almacenes',  1),
       ( 7, N'Preparación / salida',        N'Cámara',             N'Almacenes',  1),
       ( 8, N'Almacenamiento',              N'Cámara',             N'Almacenes',  1),
       ( 9, N'Cross-docking',               N'Cámara',             N'Almacenes',  1),
       (10, N'Hora de operario de cámara',  N'Cámara',             N'Almacenes',  1),
       (11, N'Gestión administrativa',      N'Administrativo',     N'Almacenes',  1),
       (12, N'Recupero de peajes',          N'Recupero de gastos', N'Transporte', 0);

CREATE TABLE dbo.tipo_servicio_origen (
    codigo_origen     NVARCHAR(50) NOT NULL PRIMARY KEY,
    id_tipo_servicio  TINYINT      NOT NULL
        REFERENCES dbo.tipo_servicio (id_tipo_servicio)
);

INSERT INTO dbo.tipo_servicio_origen (codigo_origen, id_tipo_servicio)
VALUES (N'REPARTO',         1),
       (N'ENTREGA',         2),
       (N'CONECTADO',       3),
       (N'2DA VUELTA',      4),
       (N'VUELTA CARGADO',  5),
       (N'RETIRO',          5),   -- 2025
       (N'CARG Y DESC',     6),   -- 2026
       (N'CARGA Y DESC',    6),   -- 2025
       (N'PICKING',         7),
       (N'ALMACENAMIENTO',  8),
       (N'CROSS-DOCKING',   9),   -- 2026
       (N'TRASBORDO',       9),   -- 2025
       (N'HORA CAMARA',    10),
       (N'HORA ADMIN',     11),
       (N'GASTOS ADMIN',   11),
       (N'TELEPASE',       12);
GO

-- 5. Calendario --------------------------------------------------------
-- Un registro por día, del 01/01/2025 al 31/12/2026: cubre el período
-- analizado y los cobros posteriores. GENERATE_SERIES (SQL Server 2022+)
-- genera los números 0, 1, 2... que se suman a la fecha inicial.
-- Los nombres de mes y día se escriben con CHOOSE para no depender del
-- idioma configurado en el servidor.

CREATE TABLE dbo.calendario (
    fecha             DATE         NOT NULL PRIMARY KEY,
    anio              SMALLINT     NOT NULL,
    mes               TINYINT      NOT NULL,
    nombre_mes        NVARCHAR(12) NOT NULL,
    periodo           DATE         NOT NULL,      -- primer día del mes
    trimestre         TINYINT      NOT NULL,
    dia_semana        TINYINT      NOT NULL,      -- 1 = lunes ... 7 = domingo
    nombre_dia        NVARCHAR(10) NOT NULL,
    es_fin_de_semana  BIT          NOT NULL,
    es_feriado        BIT          NOT NULL DEFAULT 0
);

INSERT INTO dbo.calendario (fecha, anio, mes, nombre_mes, periodo, trimestre,
                            dia_semana, nombre_dia, es_fin_de_semana)
SELECT
    d.fecha,
    YEAR(d.fecha),
    MONTH(d.fecha),
    CHOOSE(MONTH(d.fecha), N'Enero', N'Febrero', N'Marzo', N'Abril', N'Mayo', N'Junio',
           N'Julio', N'Agosto', N'Septiembre', N'Octubre', N'Noviembre', N'Diciembre'),
    DATEFROMPARTS(YEAR(d.fecha), MONTH(d.fecha), 1),
    DATEPART(QUARTER, d.fecha),
    d.dia_semana,
    CHOOSE(d.dia_semana, N'Lunes', N'Martes', N'Miércoles', N'Jueves', N'Viernes', N'Sábado', N'Domingo'),
    CASE WHEN d.dia_semana IN (6, 7) THEN 1 ELSE 0 END
FROM (
    SELECT
        DATEADD(DAY, s.value, CAST('2025-01-01' AS DATE)) AS fecha,
        -- Día de la semana con lunes = 1, sin importar la configuración regional:
        -- el 01/01/2024 fue lunes, y se cuentan los días transcurridos desde entonces.
        DATEDIFF(DAY, '2024-01-01', DATEADD(DAY, s.value, CAST('2025-01-01' AS DATE))) % 7 + 1 AS dia_semana
    FROM GENERATE_SERIES(0, DATEDIFF(DAY, '2025-01-01', '2026-12-31')) AS s
) AS d;
GO

-- 5b. Feriados ------------------------------------------------------------
-- Feriados nacionales (Ley 27.399) en su fecha efectiva, es decir, ya
-- trasladados cuando corresponde, y días no laborables nacionales.
-- Diferencia clave:
--   Feriado (inamovible o trasladable): descanso obligatorio.
--   No laborable (turístico o Jueves Santo): cada empleador decide si
--   se trabaja. Por eso NO se marca como feriado en el calendario.
-- Fuente: calendario oficial de feriados (argentina.gob.ar), según el
-- listado publicado por Chequeado para 2025 y 2026.
CREATE TABLE dbo.feriado (
    fecha   DATE          NOT NULL PRIMARY KEY,
    nombre  NVARCHAR(100) NOT NULL,
    tipo    NVARCHAR(30)  NOT NULL
        CHECK (tipo IN (N'Inamovible', N'Trasladable', N'No laborable'))
);

INSERT INTO dbo.feriado (fecha, nombre, tipo) VALUES
-- 2025
('2025-01-01', N'Año Nuevo', N'Inamovible'),
('2025-03-03', N'Carnaval', N'Inamovible'),
('2025-03-04', N'Carnaval', N'Inamovible'),
('2025-03-24', N'Día Nacional de la Memoria por la Verdad y la Justicia', N'Inamovible'),
('2025-04-02', N'Día del Veterano y de los Caídos en la Guerra de Malvinas', N'Inamovible'),
('2025-04-17', N'Jueves Santo', N'No laborable'),
('2025-04-18', N'Viernes Santo', N'Inamovible'),
('2025-05-01', N'Día del Trabajador', N'Inamovible'),
('2025-05-02', N'Día no laborable con fines turísticos', N'No laborable'),
('2025-05-25', N'Día de la Revolución de Mayo', N'Inamovible'),
('2025-06-16', N'Paso a la Inmortalidad del Gral. Martín Miguel de Güemes (del 17/6)', N'Trasladable'),
('2025-06-20', N'Paso a la Inmortalidad del Gral. Manuel Belgrano', N'Inamovible'),
('2025-07-09', N'Día de la Independencia', N'Inamovible'),
('2025-08-15', N'Día no laborable con fines turísticos', N'No laborable'),
('2025-08-17', N'Paso a la Inmortalidad del Gral. José de San Martín (domingo, no se trasladó)', N'Trasladable'),
('2025-10-10', N'Día del Respeto a la Diversidad Cultural (del 12/10)', N'Trasladable'),
('2025-11-21', N'Día no laborable con fines turísticos', N'No laborable'),
('2025-11-24', N'Día de la Soberanía Nacional (del 20/11)', N'Trasladable'),
('2025-12-08', N'Día de la Inmaculada Concepción de María', N'Inamovible'),
('2025-12-25', N'Navidad', N'Inamovible'),
-- 2026
('2026-01-01', N'Año Nuevo', N'Inamovible'),
('2026-02-16', N'Carnaval', N'Inamovible'),
('2026-02-17', N'Carnaval', N'Inamovible'),
('2026-03-23', N'Día no laborable con fines turísticos', N'No laborable'),
('2026-03-24', N'Día Nacional de la Memoria por la Verdad y la Justicia', N'Inamovible'),
('2026-04-02', N'Día del Veterano y de los Caídos en la Guerra de Malvinas (y Jueves Santo)', N'Inamovible'),
('2026-04-03', N'Viernes Santo', N'Inamovible'),
('2026-05-01', N'Día del Trabajador', N'Inamovible'),
('2026-05-25', N'Día de la Revolución de Mayo', N'Inamovible'),
('2026-06-15', N'Paso a la Inmortalidad del Gral. Martín Miguel de Güemes (del 17/6)', N'Trasladable'),
('2026-06-20', N'Paso a la Inmortalidad del Gral. Manuel Belgrano', N'Inamovible'),
('2026-07-09', N'Día de la Independencia', N'Inamovible'),
('2026-07-10', N'Día no laborable con fines turísticos', N'No laborable'),
('2026-08-17', N'Paso a la Inmortalidad del Gral. José de San Martín', N'Trasladable'),
('2026-10-12', N'Día del Respeto a la Diversidad Cultural', N'Trasladable'),
('2026-11-23', N'Día de la Soberanía Nacional (del 20/11)', N'Trasladable'),
('2026-12-07', N'Día no laborable con fines turísticos', N'No laborable'),
('2026-12-08', N'Día de la Inmaculada Concepción de María', N'Inamovible'),
('2026-12-25', N'Navidad', N'Inamovible');

-- Marca en el calendario: solo feriados (no los días no laborables).
-- UPDATE con JOIN: pone es_feriado = 1 en los días que figuran en feriado.
UPDATE c
SET    c.es_feriado = 1
FROM   dbo.calendario AS c
JOIN   dbo.feriado    AS f ON f.fecha = c.fecha
WHERE  f.tipo IN (N'Inamovible', N'Trasladable');
GO

-- 5c. Dólar mensual ------------------------------------------------------
-- Tipo de Cambio Nominal Promedio Mensual (TCNPM) publicado por el BCRA,
-- calculado sobre el tipo de cambio de referencia de la Comunicación A 3500
-- (mayorista). Fuente oficial. Sirve para expresar importes en dólares y
-- comparar años sin el efecto de la inflación, y para las amortizaciones.
-- Una fila por mes; periodo = día 1 del mes (igual que calendario.periodo).
CREATE TABLE dbo.dolar_mensual (
    periodo      DATE          NOT NULL PRIMARY KEY,
    tipo_cambio  DECIMAL(10,4) NOT NULL CHECK (tipo_cambio > 0),
    fuente       NVARCHAR(100) NOT NULL
);

INSERT INTO dbo.dolar_mensual (periodo, tipo_cambio, fuente)
SELECT TRY_CONVERT(DATE, TRIM(d.periodo), 23),
       TRY_CAST(TRIM(d.tipo_cambio) AS DECIMAL(10,4)),
       TRIM(d.fuente)
FROM stg.dolar_mensual AS d;
GO

-- 6. Controles ---------------------------------------------------------

-- 6.1 Filas por tabla
SELECT tabla, filas, esperado,
       CASE WHEN filas = esperado THEN 'OK' ELSE 'REVISAR' END AS control
FROM (
    SELECT 'regimen_frio' AS tabla, COUNT(*) AS filas, 2 AS esperado FROM dbo.regimen_frio
    UNION ALL SELECT 'cliente',              COUNT(*),  70 FROM dbo.cliente
    UNION ALL SELECT 'vehiculo',             COUNT(*),  12 FROM dbo.vehiculo
    UNION ALL SELECT 'tipo_servicio',        COUNT(*),  12 FROM dbo.tipo_servicio
    UNION ALL SELECT 'tipo_servicio_origen', COUNT(*),  16 FROM dbo.tipo_servicio_origen
    UNION ALL SELECT 'calendario',           COUNT(*), 730 FROM dbo.calendario
    UNION ALL SELECT 'dolar_mensual',        COUNT(*),  21 FROM dbo.dolar_mensual
    UNION ALL SELECT 'feriado',              COUNT(*),  39 FROM dbo.feriado
    UNION ALL SELECT 'calendario: feriados', SUM(CAST(es_feriado AS INT)), 32 FROM dbo.calendario
) AS c;

-- 6.2 Conversiones fallidas: valores que había en staging y quedaron NULL
SELECT 'vehiculo' AS tabla, patente AS registro, 'algún campo no convirtió' AS problema
FROM dbo.vehiculo
WHERE anio_modelo IS NULL OR vida_util_anios IS NULL
   OR valor_reposicion_usd IS NULL OR rendimiento_km_l IS NULL
   OR fecha_alta IS NULL
   OR (estado = N'Vendida'     AND fecha_baja IS NULL)
   OR (estado = N'Inoperativa' AND inoperativa_desde IS NULL);
-- Resultado esperado: ninguna fila

-- 6.3 Régimen de frío: los clientes que usan cámara tienen que tener régimen
SELECT r.nombre AS regimen, COUNT(*) AS clientes
FROM dbo.cliente AS c
LEFT JOIN dbo.regimen_frio AS r ON r.id_regimen = c.id_regimen
GROUP BY r.nombre;
-- Resultado esperado: Congelada 19, Refrigerada 4, NULL (no usa cámara) 47

-- 6.4 Códigos de servicio en staging que no están en el catálogo
SELECT DISTINCT TRIM(i.tipo_origen) AS codigo_sin_catalogo
FROM (SELECT tipo_origen FROM stg.ingresos_2025
      UNION ALL
      SELECT tipo_origen FROM stg.ingresos_2026) AS i
LEFT JOIN dbo.tipo_servicio_origen AS t
    ON t.codigo_origen = TRIM(i.tipo_origen)
WHERE t.codigo_origen IS NULL;
-- Resultado esperado: ninguna fila

-- 6.5 Calendario: el primer día tiene que ser miércoles y el último jueves
SELECT fecha, nombre_dia FROM dbo.calendario
WHERE fecha IN ('2025-01-01', '2026-12-31');

-- 6.6 Feriados por año y tipo (2025: 12 inamovibles, 4 trasladables, 4 no laborables;
--     2026: 12 inamovibles, 4 trasladables, 3 no laborables)
SELECT YEAR(fecha) AS anio, tipo, COUNT(*) AS dias
FROM dbo.feriado
GROUP BY YEAR(fecha), tipo
ORDER BY anio, tipo;
