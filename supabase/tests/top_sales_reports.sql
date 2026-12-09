DO $$
DECLARE
  right_count integer;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_class WHERE oid = 'public.sales'::regclass AND relrowsecurity
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_class WHERE oid = 'public.salesdetail'::regclass AND relrowsecurity
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_class WHERE oid = 'public.product'::regclass AND relrowsecurity
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_class WHERE oid = 'public.pricehist'::regclass AND relrowsecurity
  ) THEN
    RAISE EXCEPTION 'Sales, SalesDetail, Product, and PriceHist RLS must remain enabled.';
  END IF;

  IF to_regclass('public.sales_management') IS NULL
    OR to_regclass('public.sales_detail_management') IS NULL
    OR to_regprocedure('public.get_price_as_of(text,date)') IS NULL THEN
    RAISE EXCEPTION 'The existing sales and effective-price report sources are required.';
  END IF;

  IF has_table_privilege('anon', 'public.sales_management', 'SELECT')
    OR has_table_privilege('authenticated', 'public.sales_management', 'SELECT')
    OR NOT has_table_privilege('service_role', 'public.sales_management', 'SELECT')
    OR has_table_privilege('anon', 'public.sales_detail_management', 'SELECT')
    OR has_table_privilege('authenticated', 'public.sales_detail_management', 'SELECT')
    OR NOT has_table_privilege('service_role', 'public.sales_detail_management', 'SELECT') THEN
    RAISE EXCEPTION 'Sales report sources must remain available only to the trusted server.';
  END IF;

  SELECT count(*)
    INTO right_count
  FROM public.rights
  WHERE code IN ('REPORT_TOP_CUSTOMERS', 'REPORT_TOP_PRODUCTS', 'REPORT_TOP_SALES');
  IF right_count <> 3 THEN
    RAISE EXCEPTION 'The three Top report rights must exist.';
  END IF;

  RAISE NOTICE 'Top sales report prerequisites verified.';
END;
$$;
