-- =====================================================================
-- crear_rol_lectura.sql
-- Crea el usuario que usará nl-search: solo lectura, solo catálogo.
-- Ejecútalo UNA vez con tu usuario administrador (postgres), en la base de
-- la tienda, desde el PSQL Tool de pgAdmin:
--     \i 'C:/ruta/a/nl-search/crear_rol_lectura.sql'
-- Cambia la contraseña antes de ejecutarlo.
-- =====================================================================

CREATE ROLE nlq_reader LOGIN PASSWORD 'CAMBIA_ESTA_CLAVE';

-- Conectarse a ESTA base (current_database() evita escribir el nombre)
DO $$ BEGIN
  EXECUTE format('GRANT CONNECT ON DATABASE %I TO nlq_reader', current_database());
END $$;

GRANT USAGE ON SCHEMA public TO nlq_reader;

-- Solo las tablas de catálogo. Nada de flyway_schema_history ni tablas futuras.
GRANT SELECT ON products, product_variants, product_images,
                categories, brands, colors, sizes
             TO nlq_reader;

-- Protecciones a nivel de sesión
ALTER ROLE nlq_reader SET default_transaction_read_only = on;
ALTER ROLE nlq_reader SET statement_timeout = '3s';
ALTER ROLE nlq_reader CONNECTION LIMIT 10;

-- Verificación (debe listar solo las 7 tablas con SELECT):
SELECT table_name, privilege_type
FROM information_schema.role_table_grants
WHERE grantee = 'nlq_reader'
ORDER BY table_name;
