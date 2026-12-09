DO $$
DECLARE
  function_source text;
  view_source text;
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_class
    WHERE oid = 'public.payment'::regclass
      AND relrowsecurity
  ) THEN
    RAISE EXCEPTION 'RLS must remain enabled on Payment.';
  END IF;

  IF to_regclass('public.payment_management') IS NULL
    OR to_regclass('public.sale_payment_totals') IS NULL
    OR to_regprocedure('public.record_sale_payment(uuid,text,text,date,numeric)') IS NULL THEN
    RAISE EXCEPTION 'Payment views or record RPC are missing.';
  END IF;

  IF has_table_privilege('anon', 'public.payment_management', 'SELECT')
    OR has_table_privilege('authenticated', 'public.payment_management', 'SELECT')
    OR NOT has_table_privilege('service_role', 'public.payment_management', 'SELECT') THEN
    RAISE EXCEPTION 'Payment view access must be limited to the trusted server.';
  END IF;

  IF has_function_privilege(
       'anon',
       'public.record_sale_payment(uuid,text,text,date,numeric)',
       'EXECUTE'
     )
    OR has_function_privilege(
       'authenticated',
       'public.record_sale_payment(uuid,text,text,date,numeric)',
       'EXECUTE'
     )
    OR NOT has_function_privilege(
       'service_role',
       'public.record_sale_payment(uuid,text,text,date,numeric)',
       'EXECUTE'
     ) THEN
    RAISE EXCEPTION 'Payment recording must be restricted to the trusted server.';
  END IF;

  SELECT pg_get_functiondef(
    to_regprocedure('public.record_sale_payment(uuid,text,text,date,numeric)')
  ) INTO function_source;
  IF position('SALES_SALE_ADD' IN function_source) = 0
    OR position('Invalid payment fields.' IN function_source) = 0
    OR position('INSERT INTO public.payment' IN function_source) = 0
    OR position('public.salesdetail' IN function_source) > 0
    OR position('UPDATE public.sales' IN function_source) > 0
    OR position('UPDATE public.salesdetail' IN function_source) > 0 THEN
    RAISE EXCEPTION 'The payment RPC must enforce Sales rights and only insert a payment.';
  END IF;

  SELECT pg_get_viewdef('public.payment_management'::regclass, true)
    INTO view_source;
  IF position('s4_dev03_effective_status' IN view_source) = 0 THEN
    RAISE EXCEPTION 'Payment view must expose effective status for server-side visibility filters.';
  END IF;
  SELECT pg_get_viewdef('public.sale_payment_totals'::regclass, true)
    INTO view_source;
  IF position('sum(' IN lower(view_source)) = 0
    OR position('s4_dev03_effective_status' IN view_source) = 0 THEN
    RAISE EXCEPTION 'Paid totals must aggregate Active payment records.';
  END IF;

  RAISE NOTICE 'Payment recording migration verification passed.';
END;
$$;
