-- Run only against an approved test database after the S4-DEV-08 migration.
-- This rollback-only verification checks read-only access and RPC privileges.
BEGIN;

DO $$
DECLARE
  superadmin uuid;
  regular_user uuid;
  rejected boolean;
BEGIN
  IF to_regclass('public.audit_log') IS NULL
    OR to_regprocedure('public.list_audit_log(uuid,text,text,text,text,timestamptz,timestamptz,integer,integer)') IS NULL THEN
    RAISE EXCEPTION 'Audit Log and S4-DEV-08 RPC prerequisites are required.';
  END IF;

  SELECT id INTO superadmin FROM public.profiles
  WHERE role = 'superadmin' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  SELECT id INTO regular_user FROM public.profiles
  WHERE role = 'user' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  IF superadmin IS NULL OR regular_user IS NULL THEN
    RAISE EXCEPTION 'Test requires an active Superadmin and regular user.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.rights
    WHERE code = 'SYSTEM_AUDIT_LOG_VIEW' AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'SYSTEM_AUDIT_LOG_VIEW right is missing.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.list_audit_log(regular_user, NULL, NULL, NULL, NULL, NULL, NULL, 50, 0);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Only Superadmins can view the Audit Log.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Regular user Audit Log access was accepted.'; END IF;

  PERFORM public.list_audit_log(superadmin, NULL, NULL, NULL, NULL, NULL, NULL, 50, 0);

  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.audit_log'::regclass) THEN
    RAISE EXCEPTION 'Audit Log RLS is disabled.';
  END IF;
  IF has_function_privilege('anon', 'public.list_audit_log(uuid,text,text,text,text,timestamptz,timestamptz,integer,integer)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.list_audit_log(uuid,text,text,text,text,timestamptz,timestamptz,integer,integer)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.list_audit_log(uuid,text,text,text,text,timestamptz,timestamptz,integer,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Unexpected Audit Log RPC privileges.';
  END IF;
  IF has_table_privilege('anon', 'public.audit_log', 'SELECT')
    OR has_table_privilege('authenticated', 'public.audit_log', 'SELECT') THEN
    RAISE EXCEPTION 'Audit Log table is directly readable by public roles.';
  END IF;
END;
$$;

ROLLBACK;
