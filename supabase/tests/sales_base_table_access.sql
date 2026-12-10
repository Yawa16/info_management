-- Read-only permission assertions for Sales, SalesDetail, and Payment.
BEGIN;

DO $$
DECLARE
  target_table text;
  table_reference text;
BEGIN
  FOREACH target_table IN ARRAY ARRAY['sales', 'salesdetail', 'payment'] LOOP
    table_reference := format('public.%I', target_table);

    IF NOT (
      SELECT relrowsecurity
      FROM pg_class
      WHERE oid = table_reference::regclass
    ) THEN
      RAISE EXCEPTION 'RLS is not enabled on %.', table_reference;
    END IF;

    IF has_table_privilege('anon', table_reference, 'SELECT')
      OR has_table_privilege('authenticated', table_reference, 'SELECT')
      OR has_table_privilege('public', table_reference, 'SELECT') THEN
      RAISE EXCEPTION 'Direct client SELECT remains granted on %.', table_reference;
    END IF;

    IF NOT has_table_privilege('service_role', table_reference, 'SELECT')
      OR NOT has_table_privilege('service_role', table_reference, 'INSERT')
      OR NOT has_table_privilege('service_role', table_reference, 'UPDATE')
      OR NOT has_table_privilege('service_role', table_reference, 'DELETE') THEN
      RAISE EXCEPTION 'Required server privileges are missing on %.', table_reference;
    END IF;
  END LOOP;
END;
$$;

ROLLBACK;
