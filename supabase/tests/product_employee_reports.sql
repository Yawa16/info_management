DO $$
DECLARE
  right_count integer;
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_class
    WHERE oid = 'public.product'::regclass
      AND relrowsecurity
  ) OR NOT EXISTS (
    SELECT 1
    FROM pg_class
    WHERE oid = 'public.pricehist'::regclass
      AND relrowsecurity
  ) OR NOT EXISTS (
    SELECT 1
    FROM pg_class
    WHERE oid = 'public.employee'::regclass
      AND relrowsecurity
  ) THEN
    RAISE EXCEPTION 'Product, PriceHist, and Employee RLS must remain enabled.';
  END IF;

  IF to_regclass('public.employee_management') IS NULL THEN
    RAISE EXCEPTION 'The employee_management projection is required.';
  END IF;

  IF has_table_privilege('anon', 'public.employee_management', 'SELECT')
    OR has_table_privilege('authenticated', 'public.employee_management', 'SELECT')
    OR NOT has_table_privilege('service_role', 'public.employee_management', 'SELECT') THEN
    RAISE EXCEPTION 'Employee report source access must remain restricted to the trusted server.';
  END IF;

  SELECT count(*)
    INTO right_count
  FROM public.rights
  WHERE code IN (
    'REPORT_PRODUCT_MASTER_LIST',
    'REPORT_ACTIVE_EMPLOYEES',
    'REPORT_ALL_EMPLOYEES'
  );
  IF right_count <> 3 THEN
    RAISE EXCEPTION 'The three report-specific rights must exist.';
  END IF;

  RAISE NOTICE 'Product and employee report prerequisites verified.';
END;
$$;
