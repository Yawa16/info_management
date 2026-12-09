-- Run after 20261210100200_sales_header_create.sql on an approved test database.
-- Catalog-only verification: this script does not create or alter business data.
BEGIN;

DO $$
DECLARE
  sales_rls_enabled boolean;
  sales_detail_rls_enabled boolean;
  sales_view_is_invoker boolean;
  create_function_is_definer boolean;
  create_function_has_fixed_search_path boolean;
  create_function_source text;
  sales_view_source text;
BEGIN
  SELECT relrowsecurity
    INTO sales_rls_enabled
  FROM pg_class
  WHERE oid = 'public.sales'::regclass;

  IF sales_rls_enabled IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Row Level Security must remain enabled on Sales.';
  END IF;

  SELECT relrowsecurity
    INTO sales_detail_rls_enabled
  FROM pg_class
  WHERE oid = 'public.salesdetail'::regclass;

  IF sales_detail_rls_enabled IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Row Level Security must remain enabled on Sale Detail.';
  END IF;

  SELECT 'security_invoker=true' = ANY(coalesce(reloptions, ARRAY[]::text[]))
    INTO sales_view_is_invoker
  FROM pg_class
  WHERE oid = 'public.sales_management'::regclass;

  IF sales_view_is_invoker IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'The Sales management view must preserve underlying RLS.';
  END IF;

  SELECT pg_get_viewdef('public.sales_management'::regclass, true)
    INTO sales_view_source;
  IF position('salesdetail' IN sales_view_source) = 0
    OR position('get_price_as_of' IN sales_view_source) = 0 THEN
    RAISE EXCEPTION 'Sale totals must derive from detail lines using sale-date pricing.';
  END IF;

  IF has_table_privilege('anon', 'public.sales_management', 'SELECT')
    OR has_table_privilege('authenticated', 'public.sales_management', 'SELECT')
    OR NOT has_table_privilege('service_role', 'public.sales_management', 'SELECT') THEN
    RAISE EXCEPTION 'Only the guarded server role may read the Sales management view directly.';
  END IF;

  IF has_sequence_privilege('anon', 'public.sales_trans_no_seq', 'USAGE')
    OR has_sequence_privilege('authenticated', 'public.sales_trans_no_seq', 'USAGE')
    OR has_sequence_privilege('service_role', 'public.sales_trans_no_seq', 'USAGE') THEN
    RAISE EXCEPTION 'The transaction-number sequence must not be directly exposed.';
  END IF;

  SELECT prosecdef, proconfig @> ARRAY['search_path=pg_catalog, public'], pg_get_functiondef(oid)
    INTO create_function_is_definer, create_function_has_fixed_search_path, create_function_source
  FROM pg_proc
  WHERE oid = 'public.create_sale_header(uuid,date,text,text)'::regprocedure;

  IF create_function_is_definer IS DISTINCT FROM true
    OR create_function_has_fixed_search_path IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Sale creation must use a fixed-search-path SECURITY DEFINER function.';
  END IF;

  IF has_function_privilege('anon', 'public.create_sale_header(uuid,date,text,text)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.create_sale_header(uuid,date,text,text)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.create_sale_header(uuid,date,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Only the server role may invoke the Sale creation RPC.';
  END IF;

  IF position('SALES_SALE_ADD' IN create_function_source) = 0
    OR position('user_rights' IN create_function_source) = 0
    OR position('public.customer' IN create_function_source) = 0
    OR position('public.employee' IN create_function_source) = 0 THEN
    RAISE EXCEPTION 'Sale creation must enforce Add Sale and validate active customer and employee references.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.rights WHERE code = 'SALES_SALE_ADD'
  ) THEN
    RAISE EXCEPTION 'The Add Sale permission must exist.';
  END IF;
END;
$$;

ROLLBACK;
