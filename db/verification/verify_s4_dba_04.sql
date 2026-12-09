DO $verify$
DECLARE
    audit_log_rls BOOLEAN;
    policy_roles NAME[];
    policy_command TEXT;
    policy_permissive TEXT;
    policy_qual TEXT;
    function_volatility "char";
    function_security_definer BOOLEAN;
    function_result TEXT;
BEGIN
    SELECT relrowsecurity
      INTO audit_log_rls
      FROM pg_class
     WHERE oid = 'public.audit_log'::REGCLASS;

    IF audit_log_rls IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'Row Level Security must remain enabled on public.audit_log.';
    END IF;

    SELECT cmd, roles, permissive, qual
      INTO policy_command, policy_roles, policy_permissive, policy_qual
      FROM pg_policies
     WHERE schemaname = 'public'
       AND tablename = 'audit_log'
       AND policyname = 'audit_log_active_superadmin_read';

    IF NOT FOUND
       OR policy_command <> 'SELECT'
       OR policy_roles <> ARRAY['authenticated']::NAME[]
       OR policy_permissive <> 'PERMISSIVE'
       OR COALESCE(LOWER(policy_qual), '') NOT LIKE '%superadmin%'
       OR COALESCE(LOWER(policy_qual), '') NOT LIKE '%approval_status%'
       OR COALESCE(LOWER(policy_qual), '') NOT LIKE '%is_blocked%'
       OR COALESCE(LOWER(policy_qual), '') NOT LIKE '%auth.uid%' THEN
        RAISE EXCEPTION 'Audit log RLS must allow only active, unblocked Superadmins.';
    END IF;

    SELECT procedure.provolatile,
           procedure.prosecdef,
           pg_get_function_result(procedure.oid)
      INTO function_volatility, function_security_definer, function_result
      FROM pg_proc AS procedure
      JOIN pg_namespace AS schema
        ON schema.oid = procedure.pronamespace
     WHERE schema.nspname = 'public'
       AND procedure.oid = to_regprocedure(
           'public.get_audit_log_filtered(date,date,text,text,text,integer,integer)'
       );

    IF NOT FOUND
       OR function_volatility <> 's'
       OR function_security_definer IS DISTINCT FROM FALSE
       OR function_result ILIKE '%db_user%' THEN
        RAISE EXCEPTION 'Audit query must be STABLE, invoker-secure, and omit db_user.';
    END IF;

    IF NOT has_column_privilege('authenticated', 'public.audit_log', 'id', 'SELECT')
       OR NOT has_column_privilege('authenticated', 'public.audit_log', 'old_values', 'SELECT')
       OR has_column_privilege('authenticated', 'public.audit_log', 'db_user', 'SELECT')
       OR has_column_privilege('anon', 'public.audit_log', 'id', 'SELECT')
       OR has_column_privilege('anon', 'public.audit_log', 'db_user', 'SELECT')
       OR has_column_privilege('service_role', 'public.audit_log', 'id', 'SELECT')
       OR has_column_privilege('service_role', 'public.audit_log', 'db_user', 'SELECT')
       OR has_table_privilege('anon', 'public.audit_log', 'SELECT')
       OR has_table_privilege('service_role', 'public.audit_log', 'SELECT') THEN
        RAISE EXCEPTION 'Audit log column grants expose more than the authenticated Superadmin viewer needs.';
    END IF;

    IF NOT has_function_privilege(
           'authenticated',
           'public.get_audit_log_filtered(date,date,text,text,text,integer,integer)',
           'EXECUTE'
       )
       OR has_function_privilege(
           'anon',
           'public.get_audit_log_filtered(date,date,text,text,text,integer,integer)',
           'EXECUTE'
       )
       OR has_function_privilege(
           'service_role',
           'public.get_audit_log_filtered(date,date,text,text,text,integer,integer)',
           'EXECUTE'
       ) THEN
        RAISE EXCEPTION 'Only authenticated callers should be able to invoke the audit query.';
    END IF;

    IF POSITION('password_hash' IN pg_get_functiondef(
           'public.get_audit_log_filtered(date,date,text,text,text,integer,integer)'::REGPROCEDURE
       )) = 0
       OR POSITION('raw_token' IN pg_get_functiondef(
           'public.get_audit_log_filtered(date,date,text,text,text,integer,integer)'::REGPROCEDURE
       )) = 0 THEN
        RAISE EXCEPTION 'Audit query must defensively remove credential fields from JSON values.';
    END IF;

    RAISE NOTICE 'S4-DBA-04 audit query metadata and RLS checks passed.';
END;
$verify$;
