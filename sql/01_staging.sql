/* =====================================================================
   Frío Norte Logística Integral · Portfolio de análisis de datos
   01_staging.sql — Crea la base y carga los CSV en tablas staging

   Staging = copia fiel de los CSV, sin transformar. Todas las columnas
   son texto (NVARCHAR): los tipos de datos se asignan en el paso de
   limpieza, donde se controla cada conversión.

   Antes de ejecutar:
   1. Los 8 CSV tienen que estar en C:\da_portfolio\frio_norte\csv\
      (si están en otra carpeta, reemplazá la ruta con Ctrl+H).
   2. Ejecutá todo el script con F5.
   ===================================================================== */

-- 1. Base de datos y esquema ------------------------------------------
IF DB_ID('frio_norte') IS NULL
    CREATE DATABASE frio_norte;
GO

USE frio_norte;
GO

-- Las tablas staging viven en su propio esquema, separadas del modelo
IF SCHEMA_ID('stg') IS NULL
    EXEC('CREATE SCHEMA stg');
GO

-- 2. Tablas staging ----------------------------------------------------
-- DROP + CREATE: el script se puede volver a correr desde cero

DROP TABLE IF EXISTS stg.ingresos_2025;
DROP TABLE IF EXISTS stg.ingresos_2026;
DROP TABLE IF EXISTS stg.costos_2025;
DROP TABLE IF EXISTS stg.costos_2026;
DROP TABLE IF EXISTS stg.clientes;
DROP TABLE IF EXISTS stg.vehiculos;
DROP TABLE IF EXISTS stg.km_mensual;
DROP TABLE IF EXISTS stg.dolar_mensual;
GO

CREATE TABLE stg.ingresos_2025 (
    id_origen        NVARCHAR(20),
    fecha            NVARCHAR(20),
    tipo_origen      NVARCHAR(50),
    cliente          NVARCHAR(100),
    patente          NVARCHAR(20),
    zona             NVARCHAR(50),
    horas            NVARCHAR(20),
    cantidad         NVARCHAR(50),
    unidad           NVARCHAR(100),
    importe_neto     NVARCHAR(30),
    peajes_factura   NVARCHAR(30),
    ref_factura      NVARCHAR(100),
    iva              NVARCHAR(30),
    fecha_factura    NVARCHAR(20),
    situacion        NVARCHAR(50),
    fecha_pago       NVARCHAR(20),
    medio_pago       NVARCHAR(50)
);

-- Misma estructura que 2025: los dos CSV tienen las mismas 17 columnas
SELECT TOP 0 * INTO stg.ingresos_2026 FROM stg.ingresos_2025;

CREATE TABLE stg.costos_2025 (
    id_origen      NVARCHAR(20),
    periodo        NVARCHAR(20),
    hoja           NVARCHAR(100),
    rubro          NVARCHAR(100),
    concepto       NVARCHAR(200),
    area           NVARCHAR(50),
    tipo_costo     NVARCHAR(20),
    clasificacion  NVARCHAR(50),
    patente        NVARCHAR(20),
    importe        NVARCHAR(30)
);

SELECT TOP 0 * INTO stg.costos_2026 FROM stg.costos_2025;

CREATE TABLE stg.clientes (
    cliente                 NVARCHAR(100),
    rubro                   NVARCHAR(100),
    plazo_pago_dias         NVARCHAR(10),
    base_plazo              NVARCHAR(50),
    frecuencia_facturacion  NVARCHAR(50),
    paga_parciales          NVARCHAR(10),
    medio_pago_habitual     NVARCHAR(50),
    estado_declarado        NVARCHAR(20),
    relacion_declarada      NVARCHAR(20),
    regimen_frio            NVARCHAR(20),
    modalidad               NVARCHAR(50)
);

CREATE TABLE stg.vehiculos (
    patente               NVARCHAR(20),
    marca                 NVARCHAR(50),
    modelo                NVARCHAR(100),
    anio_modelo           NVARCHAR(10),
    tipo_unidad           NVARCHAR(20),
    vida_util_anios       NVARCHAR(10),
    valor_reposicion_usd  NVARCHAR(20),
    combustible           NVARCHAR(50),
    rendimiento_km_l      NVARCHAR(10),
    fecha_alta            NVARCHAR(20),
    fecha_alta_estimada   NVARCHAR(10),
    estado                NVARCHAR(20),
    inoperativa_desde     NVARCHAR(20),
    fecha_baja            NVARCHAR(20)
);

CREATE TABLE stg.km_mensual (
    patente  NVARCHAR(20),
    periodo  NVARCHAR(20),
    litros   NVARCHAR(20),
    m3_gnc   NVARCHAR(20),
    km       NVARCHAR(20),
    fuente   NVARCHAR(100)
);

CREATE TABLE stg.dolar_mensual (
    periodo      NVARCHAR(20),
    tipo_cambio  NVARCHAR(20),
    fuente       NVARCHAR(100)
);
GO

-- 3. Carga de los CSV --------------------------------------------------
-- FORMAT = 'CSV'       : interpreta el archivo como CSV estándar
-- FIELDTERMINATOR = ';': Excel en español separa con punto y coma
-- FIRSTROW = 2         : saltea la fila de encabezados
-- ROWTERMINATOR = '\n' : cada fila termina con un salto de línea
-- CODEPAGE = '65001'   : UTF-8, para que se lean bien acentos y eñes
-- TABLOCK              : bloquea la tabla durante la carga (más rápida)

BULK INSERT stg.ingresos_2025 FROM 'C:\da_portfolio\frio_norte\csv\ingresos_2025_frionorte.csv'
WITH (FORMAT = 'CSV', FIELDTERMINATOR = ';', ROWTERMINATOR = '\n', FIRSTROW = 2, CODEPAGE = '65001', TABLOCK);

BULK INSERT stg.ingresos_2026 FROM 'C:\da_portfolio\frio_norte\csv\ingresos_2026_frionorte.csv'
WITH (FORMAT = 'CSV', FIELDTERMINATOR = ';', ROWTERMINATOR = '\n', FIRSTROW = 2, CODEPAGE = '65001', TABLOCK);

BULK INSERT stg.costos_2025 FROM 'C:\da_portfolio\frio_norte\csv\costos_2025_frionorte.csv'
WITH (FORMAT = 'CSV', FIELDTERMINATOR = ';', ROWTERMINATOR = '\n', FIRSTROW = 2, CODEPAGE = '65001', TABLOCK);

BULK INSERT stg.costos_2026 FROM 'C:\da_portfolio\frio_norte\csv\costos_2026_frionorte.csv'
WITH (FORMAT = 'CSV', FIELDTERMINATOR = ';', ROWTERMINATOR = '\n', FIRSTROW = 2, CODEPAGE = '65001', TABLOCK);

BULK INSERT stg.clientes FROM 'C:\da_portfolio\frio_norte\csv\clientes_frionorte.csv'
WITH (FORMAT = 'CSV', FIELDTERMINATOR = ';', ROWTERMINATOR = '\n', FIRSTROW = 2, CODEPAGE = '65001', TABLOCK);

BULK INSERT stg.vehiculos FROM 'C:\da_portfolio\frio_norte\csv\vehiculos_frionorte.csv'
WITH (FORMAT = 'CSV', FIELDTERMINATOR = ';', ROWTERMINATOR = '\n', FIRSTROW = 2, CODEPAGE = '65001', TABLOCK);

BULK INSERT stg.km_mensual FROM 'C:\da_portfolio\frio_norte\csv\km_mensual_frionorte.csv'
WITH (FORMAT = 'CSV', FIELDTERMINATOR = ';', ROWTERMINATOR = '\n', FIRSTROW = 2, CODEPAGE = '65001', TABLOCK);

BULK INSERT stg.dolar_mensual FROM 'C:\da_portfolio\frio_norte\csv\dolar_mensual_frionorte.csv'
WITH (FORMAT = 'CSV', FIELDTERMINATOR = ';', ROWTERMINATOR = '\n', FIRSTROW = 2, CODEPAGE = '65001', TABLOCK);
GO

-- 4. Control de carga --------------------------------------------------
-- Cada tabla tiene que tener exactamente las filas de su CSV
SELECT tabla, filas, esperado,
       CASE WHEN filas = esperado THEN 'OK' ELSE 'REVISAR' END AS control
FROM (
    SELECT 'ingresos_2025' AS tabla, COUNT(*) AS filas, 5151 AS esperado FROM stg.ingresos_2025
    UNION ALL SELECT 'ingresos_2026', COUNT(*), 3255 FROM stg.ingresos_2026
    UNION ALL SELECT 'costos_2025',   COUNT(*), 1056 FROM stg.costos_2025
    UNION ALL SELECT 'costos_2026',   COUNT(*), 1445 FROM stg.costos_2026
    UNION ALL SELECT 'clientes',      COUNT(*),   70 FROM stg.clientes
    UNION ALL SELECT 'vehiculos',     COUNT(*),   12 FROM stg.vehiculos
    UNION ALL SELECT 'km_mensual',    COUNT(*),  252 FROM stg.km_mensual
    UNION ALL SELECT 'dolar_mensual', COUNT(*),   21 FROM stg.dolar_mensual
) AS c;

-- Control de acentos: tiene que mostrar "Almacén Moreira" y "Ñandubay" bien escritos
SELECT cliente FROM stg.clientes WHERE cliente LIKE N'Almac%' OR cliente LIKE N'%andubay';
