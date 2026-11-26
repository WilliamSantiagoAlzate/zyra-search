-- =====================================================================
-- consulta_referencia.sql
-- Ejemplo de la consulta que el backend arma a partir de mapeo_tienda.yaml.
-- NO se ejecuta tal cual: es la "plantilla" que el query builder debe reproducir.
-- Los :parametros van como parámetros de JDBC (NamedParameterJdbcTemplate),
-- NUNCA concatenados en el texto del SQL.
--
-- Pregunta de ejemplo:
--   "Tenis Nike rojos talla 42 para hombre de menos de 700 mil, que haya en stock"
-- JSON del modelo:
--   {"categoria":["tenis"], "marca":["nike"], "color":["rojo"], "talla":["42"],
--    "genero":"hombre", "precio_max":700000, "solo_disponibles":true, ...}
-- Después del normalizador (vocabulario_canonico.json):
--   :categoria_slugs = {hombre-calzado-lifestyle, hombre-calzado-running, ...}
--   :marca_slugs     = {nike}
--   :color_slugs     = {rojo, rojo-carmesi, rojo-ladrillo}
--   :tallas          = {42}
--   :generos         = {HOMBRE, UNISEX}
--   :precio_max      = 700000
--
-- Regla clave: los filtros de VARIANTE (color, talla, precio, stock) van en el
-- MISMO EXISTS, para que coincidan en la misma variante. Si fueran EXISTS
-- separados, "rojo talla 42" encontraría un tenis rojo en talla 40 que además
-- tiene una variante blanca en talla 42.
--
-- Cada bloque marcado [si ...] solo se agrega cuando ese filtro viene en el JSON.
-- =====================================================================

WITH RECURSIVE cat_filtro AS (            -- [si categoria] slugs + todas sus subcategorías
    SELECT id FROM categories WHERE slug = ANY(:categoria_slugs) AND is_active
    UNION
    SELECT c.id FROM categories c JOIN cat_filtro f ON c.parent_id = f.id WHERE c.is_active
)
SELECT p.id,
       p.name,
       p.slug,
       b.name                AS marca,
       c.name                AS categoria,
       p.gender              AS genero,
       p.base_price          AS precio,
       p.compare_at_price    AS precio_antes,
       (SELECT MIN(COALESCE(v2.price_override, p.base_price))
          FROM product_variants v2
         WHERE v2.product_id = p.id AND v2.is_active)          AS precio_desde,
       (SELECT i.url FROM product_images i
         WHERE i.product_id = p.id
         ORDER BY i.is_primary DESC, i.sort_order
         LIMIT 1)                                               AS imagen
FROM products p
JOIN brands     b ON b.id = p.brand_id    AND b.is_active
JOIN categories c ON c.id = p.category_id AND c.is_active
WHERE p.status = 'ACTIVE'                                       -- condición base
  AND p.published_at IS NOT NULL AND p.published_at <= now()    -- condición base
  AND EXISTS (SELECT 1 FROM product_variants va                 -- condición base: al menos una variante activa
               WHERE va.product_id = p.id AND va.is_active)

  AND p.category_id IN (SELECT id FROM cat_filtro)              -- [si categoria]
  AND b.slug   = ANY(:marca_slugs)                              -- [si marca]
  AND p.gender = ANY(:generos)                                  -- [si genero]

  AND EXISTS (                                                  -- [si color, talla, precio o solo_disponibles]
        SELECT 1
          FROM product_variants v
          JOIN colors co ON co.id = v.color_id
          JOIN sizes  s  ON s.id  = v.size_id
         WHERE v.product_id = p.id
           AND v.is_active
           AND co.slug  = ANY(:color_slugs)                     -- [si color]
           AND s.label  = ANY(:tallas)                          -- [si talla]
           AND COALESCE(v.price_override, p.base_price) <= :precio_max   -- [si precio_max]
           AND v.stock > 0                                      -- [si solo_disponibles]
      )

ORDER BY p.is_featured DESC, p.published_at DESC                -- orden por defecto
LIMIT :limite;

-- ---------------------------------------------------------------------
-- Otros bloques que el query builder agrega según el JSON:
--
-- [si deporte]  categorías del deporte O la palabra en nombre/descripción:
--   AND ( p.category_id IN (SELECT id FROM cat_deporte)         -- CTE igual a cat_filtro
--         OR translate(lower(p.name || ' ' || p.description), 'áéíóúüñ', 'aeiouun') LIKE ANY(:deporte_patrones) )
--   -- :deporte_patrones = {%futbol%, %microfutbol%, %futsal%}
--
-- [si texto_libre]  cada palabra debe aparecer (AND), sin tildes ni mayúsculas:
--   AND translate(lower(p.name || ' ' || p.description || ' ' || coalesce(p.material,'')),
--                 'áéíóúüñ', 'aeiouun') LIKE :palabra_1
--   AND ... LIKE :palabra_2          -- :palabra_n = '%' || palabra normalizada en Java || '%'
--   (escapar % y _ que vengan del usuario)
--
-- [si en_oferta]       AND p.compare_at_price > p.base_price
-- [si precio_min]      dentro del EXISTS: AND COALESCE(v.price_override, p.base_price) >= :precio_min
-- [si excluir.marca]   AND NOT (b.slug = ANY(:excluir_marca_slugs))
-- [si excluir.categoria] AND p.category_id NOT IN (SELECT id FROM cat_excluir)
-- [si excluir.color]   AND NOT EXISTS (SELECT 1 FROM product_variants vx JOIN colors cx ON cx.id = vx.color_id
--                                       WHERE vx.product_id = p.id AND vx.is_active
--                                         AND cx.slug = ANY(:excluir_color_slugs))
--
-- Orden:
--   precio_asc   -> ORDER BY precio_desde ASC
--   precio_desc  -> ORDER BY precio_desde DESC
--   mas_nuevos   -> ORDER BY p.published_at DESC
--   mas_vendidos -> ORDER BY p.is_featured DESC, p.published_at DESC   (aproximación: no hay datos de ventas)
-- ---------------------------------------------------------------------
