-- Run only against an approved test database after Task S4-DEV-07 migration.
-- This rollback-only verification checks state independence and grants.
BEGIN;

DO $$
BEGIN
  IF to_regclass('public.sales') IS NULL
    OR to_regclass('public.salesdetail') IS NULL
    OR to_regprocedure('public.change_sale_status(uuid,text,text)') IS NULL
    OR to_regprocedure('public.restore_sale_detail(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION 'S4-DEV-07 Sales delete/restore prerequisites are required.';
  END IF;
END;
$$;

DO $$
DECLARE
  manager uuid;
  regular_user uuid;
BEGIN
  SELECT id INTO manager FROM public.profiles
  WHERE role = 'admin' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  SELECT id INTO regular_user FROM public.profiles
  WHERE role = 'user' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  IF manager IS NULL OR regular_user IS NULL THEN
    RAISE EXCEPTION 'Test requires an active Admin and regular user.';
  END IF;

  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.sales'::regclass)
    OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.salesdetail'::regclass) THEN
    RAISE EXCEPTION 'Sales or SalesDetail RLS is disabled.';
  END IF;

  IF has_function_privilege('anon', 'public.change_sale_status(uuid,text,text)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.change_sale_status(uuid,text,text)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.change_sale_status(uuid,text,text)', 'EXECUTE')
    OR has_function_privilege('anon', 'public.restore_sale_detail(uuid,text,text)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.restore_sale_detail(uuid,text,text)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.restore_sale_detail(uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Unexpected S4-DEV-07 RPC privileges.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_trigger AS trigger_row
    WHERE NOT trigger_row.tgisinternal
      AND trigger_row.tgrelid = 'public.sales'::regclass
      AND trigger_row.tgname LIKE 's4_db07%'
  ) THEN
    RAISE EXCEPTION 'Unexpected cascade-style header trigger found.';
  END IF;
END;
$$;

ROLLBACK;
