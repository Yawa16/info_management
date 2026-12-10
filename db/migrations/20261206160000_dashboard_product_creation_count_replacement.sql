CREATE OR REPLACE FUNCTION public.count_products_created_between(
    p_start TIMESTAMPTZ,
    p_end TIMESTAMPTZ
)
RETURNS BIGINT
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT count(*)
    FROM public.audit_log
    WHERE table_name = 'product'
      AND action = 'CREATED'
      AND occurred_at >= p_start
      AND occurred_at < p_end;
$$;

COMMENT ON FUNCTION public.count_products_created_between(TIMESTAMPTZ, TIMESTAMPTZ)
IS 'Returns only an aggregate count of Product creation audit events in the given time window for the trusted server.';

REVOKE ALL ON FUNCTION public.count_products_created_between(TIMESTAMPTZ, TIMESTAMPTZ)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.count_products_created_between(TIMESTAMPTZ, TIMESTAMPTZ)
TO service_role;
