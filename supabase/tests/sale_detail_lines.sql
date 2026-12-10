DO $$
DECLARE
  view_source text;
  add_source text;
  edit_source text;
  delete_source text;
BEGIN
  IF to_regclass('public.sales_detail_management') IS NULL THEN
    RAISE EXCEPTION 'sales_detail_management view is missing.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_attribute
    WHERE attrelid = 'public.sales_detail_management'::regclass
      AND attname = 'unit_price'
      AND NOT attisdropped
  ) THEN
    RAISE EXCEPTION 'Sale detail view does not expose unit_price.';
  END IF;

  IF has_table_privilege('anon', 'public.sales_detail_management', 'SELECT')
    OR has_table_privilege('authenticated', 'public.sales_detail_management', 'SELECT')
    OR NOT has_table_privilege('service_role', 'public.sales_detail_management', 'SELECT') THEN
    RAISE EXCEPTION 'Sale detail view privileges must allow only trusted server SELECT.';
  END IF;

  IF to_regprocedure('public.add_sale_detail(uuid,text,text,numeric)') IS NULL
    OR to_regprocedure('public.edit_sale_detail(uuid,text,text,text,numeric)') IS NULL
    OR to_regprocedure('public.delete_sale_detail(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION 'Sale detail RPCs are missing.';
  END IF;

  IF has_function_privilege('anon', 'public.add_sale_detail(uuid,text,text,numeric)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.add_sale_detail(uuid,text,text,numeric)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.add_sale_detail(uuid,text,text,numeric)', 'EXECUTE') THEN
    RAISE EXCEPTION 'add_sale_detail must be server-only.';
  END IF;
  IF has_function_privilege('anon', 'public.edit_sale_detail(uuid,text,text,text,numeric)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.edit_sale_detail(uuid,text,text,text,numeric)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.edit_sale_detail(uuid,text,text,text,numeric)', 'EXECUTE') THEN
    RAISE EXCEPTION 'edit_sale_detail must be server-only.';
  END IF;
  IF has_function_privilege('anon', 'public.delete_sale_detail(uuid,text,text)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.delete_sale_detail(uuid,text,text)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.delete_sale_detail(uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'delete_sale_detail must be server-only.';
  END IF;

  SELECT pg_get_viewdef('public.sales_detail_management'::regclass, true) INTO view_source;
  IF position('get_price_as_of' IN view_source) = 0 THEN
    RAISE EXCEPTION 'Sale detail view must derive effective-dated unit prices.';
  END IF;

  SELECT pg_get_functiondef(to_regprocedure('public.add_sale_detail(uuid,text,text,numeric)')) INTO add_source;
  SELECT pg_get_functiondef(to_regprocedure('public.edit_sale_detail(uuid,text,text,text,numeric)')) INTO edit_source;
  SELECT pg_get_functiondef(to_regprocedure('public.delete_sale_detail(uuid,text,text)')) INTO delete_source;
  IF position('SALES_SALE_DETAIL_ADD' IN add_source) = 0
    OR position('SALES_SALE_DETAIL_EDIT' IN edit_source) = 0
    OR position('SALES_SALE_DETAIL_DELETE' IN delete_source) = 0 THEN
    RAISE EXCEPTION 'Sale detail RPCs must enforce their independent rights.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.rights WHERE code = 'SALES_SALE_DETAIL_VIEW')
    OR NOT EXISTS (SELECT 1 FROM public.rights WHERE code = 'SALES_SALE_DETAIL_ADD')
    OR NOT EXISTS (SELECT 1 FROM public.rights WHERE code = 'SALES_SALE_DETAIL_EDIT')
    OR NOT EXISTS (SELECT 1 FROM public.rights WHERE code = 'SALES_SALE_DETAIL_DELETE') THEN
    RAISE EXCEPTION 'All four Sale Detail rights must exist.';
  END IF;

  RAISE NOTICE 'Sale Detail migration verification passed.';
END;
$$;
