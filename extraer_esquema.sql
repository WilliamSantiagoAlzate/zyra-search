-- =====================================================================
-- extraer_esquema.sql  (PostgreSQL)
-- Saca la estructura de tu base y los valores reales de catálogo
-- (categorías, marcas, colores, tallas...) para:
--   1) llenar mapeo_tienda.yaml
--   2) adaptar vocabulario_canonico.json y las preguntas de prueba
--
-- Solo LEE. Ejecútalo completo:
--   psql -h localhost -U <usuario> -d <base> -f extraer_esquema.sql > esquema_salida.txt
-- (en DBeaver/pgAdmin: "ejecutar script", no sentencia por sentencia)
--
-- Ajusta el esquema si no usas 'public'.
-- =====================================================================

\pset pager off

-- 1) Tablas con número aproximado de filas
SELECT c.relname AS tabla,
       c.reltuples::bigint AS filas_aprox
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public' AND c.relkind = 'r'
ORDER BY c.relname;

-- 2) Columnas de cada tabla
SELECT table_name  AS tabla,
       column_name AS columna,
       data_type   AS tipo,
       is_nullable AS nulo
FROM information_schema.columns
WHERE table_schema = 'public'
ORDER BY table_name, ordinal_position;

-- 3) Llaves foráneas (cómo se relacionan productos, marcas, variantes...)
SELECT tc.table_name   AS tabla,
       kcu.column_name AS columna,
       ccu.table_name  AS tabla_ref,
       ccu.column_name AS columna_ref
FROM information_schema.table_constraints tc
JOIN information_schema.key_column_usage kcu
  ON tc.constraint_name = kcu.constraint_name AND tc.table_schema = kcu.table_schema
JOIN information_schema.constraint_column_usage ccu
  ON tc.constraint_name = ccu.constraint_name AND tc.table_schema = ccu.table_schema
WHERE tc.constraint_type = 'FOREIGN KEY' AND tc.table_schema = 'public'
ORDER BY tc.table_name, kcu.column_name;

-- 4) Valores distintos de columnas de texto con pocos valores (<= 80).
--    Así aparecen solas las listas de categorías, marcas, colores, tallas, géneros...
--    Se EXCLUYEN tablas con datos de personas o transacciones. Revisa la lista
--    'excluir' si tus tablas usan otros nombres.
SET client_min_messages = warning;
DROP TABLE IF EXISTS _valores_catalogo;
CREATE TEMP TABLE _valores_catalogo (
    tabla text, columna text, distintos bigint, valores text
);

DO $$
DECLARE
    r record;
    n bigint;
    v text;
    excluir text[] := ARRAY['%user%', '%usuario%', '%customer%', '%cliente%', '%order%',
                            '%pedido%', '%payment%', '%pago%', '%address%', '%direccion%',
                            '%token%', '%session%', '%sesion%', '%password%', '%role%',
                            '%audit%', '%log%', '%cart%', '%carrito%', '%flyway%', '%liquibase%'];
BEGIN
    FOR r IN
        SELECT c.table_name, c.column_name
        FROM information_schema.columns c
        JOIN information_schema.tables t
          ON t.table_schema = c.table_schema AND t.table_name = c.table_name
        WHERE c.table_schema = 'public'
          AND t.table_type = 'BASE TABLE'
          AND c.data_type IN ('character varying', 'text', 'character', 'USER-DEFINED')
          AND NOT (c.table_name ILIKE ANY (excluir))
        ORDER BY c.table_name, c.ordinal_position
    LOOP
        EXECUTE format('SELECT count(DISTINCT %I) FROM public.%I', r.column_name, r.table_name) INTO n;
        IF n BETWEEN 1 AND 80 THEN
            EXECUTE format(
                'SELECT string_agg(v, '' | '' ORDER BY v) FROM (SELECT DISTINCT %I::text AS v FROM public.%I WHERE %I IS NOT NULL) s',
                r.column_name, r.table_name, r.column_name) INTO v;
            INSERT INTO _valores_catalogo VALUES (r.table_name, r.column_name, n, v);
        END IF;
    END LOOP;
END $$;

SELECT * FROM _valores_catalogo ORDER BY tabla, columna;

-- 5) Muestra de 5 productos (cambia 'products' si tu tabla se llama distinto)
-- SELECT * FROM products LIMIT 5;
