-- Sprint 2 DBA-06: accelerate substring search while retaining existing
-- status, code-order, and effective-price indexes.
DO $$
DECLARE
    trigram_schema TEXT;
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_available_extensions
        WHERE name = 'pg_trgm'
    ) THEN
        RAISE NOTICE
            'pg_trgm is unavailable; retaining the existing status/code indexes. See db/s2-dba-06-search-performance.md for the prefix-search fallback.';
        RETURN;
    END IF;

    EXECUTE 'CREATE EXTENSION IF NOT EXISTS pg_trgm';

    SELECT namespace.nspname
    INTO trigram_schema
    FROM pg_extension AS extension
    JOIN pg_namespace AS namespace
      ON namespace.oid = extension.extnamespace
    WHERE extension.extname = 'pg_trgm';

    IF trigram_schema IS NULL THEN
        RAISE EXCEPTION
            'pg_trgm is available but its installed schema could not be determined.';
    END IF;

    EXECUTE format(
        'CREATE INDEX IF NOT EXISTS customer_search_trgm_gin_idx
         ON public.customer USING GIN (
             cust_no %1$I.%2$I,
             cust_name %1$I.%2$I,
             address %1$I.%2$I
         )',
        trigram_schema,
        'gin_trgm_ops'
    );
    COMMENT ON INDEX public.customer_search_trgm_gin_idx IS
        'Supports case-insensitive substring searches on Customer code, name, and address.';

    EXECUTE format(
        'CREATE INDEX IF NOT EXISTS product_search_trgm_gin_idx
         ON public.product USING GIN (
             prod_code %1$I.%2$I,
             description %1$I.%2$I
         )',
        trigram_schema,
        'gin_trgm_ops'
    );
    COMMENT ON INDEX public.product_search_trgm_gin_idx IS
        'Supports case-insensitive substring searches on Product code and description.';
END;
$$;
