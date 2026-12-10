DO $$
DECLARE
  sales_right_count integer;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_class
    WHERE oid = 'public.sales'::regclass AND relrowsecurity
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_class
    WHERE oid = 'public.salesdetail'::regclass AND relrowsecurity
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_class
    WHERE oid = 'public.payment'::regclass AND relrowsecurity
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_class
    WHERE oid = 'public.customer'::regclass AND relrowsecurity
  ) THEN
    RAISE EXCEPTION 'Customer, Sales, SalesDetail, and Payment RLS must remain enabled.';
  END IF;

  IF to_regclass('public.transaction_balance_management') IS NULL
    OR to_regclass('public.customer_balance_management') IS NULL THEN
    RAISE EXCEPTION 'Both balance projections must exist.';
  END IF;

  IF has_table_privilege('anon', 'public.transaction_balance_management', 'SELECT')
    OR has_table_privilege('authenticated', 'public.transaction_balance_management', 'SELECT')
    OR NOT has_table_privilege('service_role', 'public.transaction_balance_management', 'SELECT')
    OR has_table_privilege('anon', 'public.customer_balance_management', 'SELECT')
    OR has_table_privilege('authenticated', 'public.customer_balance_management', 'SELECT')
    OR NOT has_table_privilege('service_role', 'public.customer_balance_management', 'SELECT') THEN
    RAISE EXCEPTION 'Balance projections must be available only to the trusted server.';
  END IF;

  SELECT count(*) INTO sales_right_count
  FROM public.rights
  WHERE code = 'SALES_SALE_ADD';
  IF sales_right_count <> 1 THEN
    RAISE EXCEPTION 'The existing Sales module rights must exist.';
  END IF;

  IF EXISTS (
    SELECT trans_no
    FROM public.transaction_balance_management
    GROUP BY trans_no
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Transaction balances must contain one row per transaction.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.transaction_balance_management
    WHERE balance IS DISTINCT FROM sale_total - paid_amount
  ) THEN
    RAISE EXCEPTION 'Transaction balances must equal total minus paid amount.';
  END IF;

  IF EXISTS (
    SELECT cust_no
    FROM public.customer_balance_management
    GROUP BY cust_no
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Customer balances must contain one row per customer.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.customer_balance_management
    WHERE active_total IS NOT NULL
      AND active_balance IS DISTINCT FROM active_total - active_paid_amount
  ) OR EXISTS (
    SELECT 1
    FROM public.customer_balance_management
    WHERE inactive_total IS NOT NULL
      AND inactive_balance IS DISTINCT FROM inactive_total - inactive_paid_amount
  ) THEN
    RAISE EXCEPTION 'Customer balances must aggregate transaction totals minus payments.';
  END IF;

  RAISE NOTICE 'Balance views, RLS, and server-only grants verified.';
END;
$$;
