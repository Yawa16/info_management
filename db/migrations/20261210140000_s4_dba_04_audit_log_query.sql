DO $preflight$
BEGIN
    IF to_regclass('public.audit_log') IS NULL
       OR to_regclass('public.profiles') IS NULL
       OR to_regprocedure('auth.uid()') IS NULL THEN
        RAISE EXCEPTION
            'S4-DBA-04 requires the audit log and authenticated profiles schema.';
    END IF;

    IF NOT (
        SELECT relrowsecurity
        FROM pg_class
        WHERE oid = 'public.audit_log'::REGCLASS
    ) THEN
        RAISE EXCEPTION 'S4-DBA-04 requires Row Level Security on public.audit_log.';
    END IF;

    IF NOT (
        SELECT relrowsecurity
        FROM pg_class
        WHERE oid = 'public.profiles'::REGCLASS
    ) THEN
        RAISE EXCEPTION 'S4-DBA-04 requires Row Level Security on public.profiles.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'profiles'
          AND column_name = 'is_blocked'
    ) THEN
        RAISE EXCEPTION 'S4-DBA-04 requires the active Superadmin profile fields.';
    END IF;
END;
$preflight$;

DO $policy$
DECLARE
    existing_command TEXT;
    existing_roles NAME[];
    existing_permissive TEXT;
    existing_qual TEXT;
BEGIN
    SELECT cmd, roles, permissive, qual
      INTO existing_command, existing_roles, existing_permissive, existing_qual
      FROM pg_policies
     WHERE schemaname = 'public'
       AND tablename = 'audit_log'
       AND policyname = 'audit_log_active_superadmin_read';

    IF FOUND THEN
        IF existing_command <> 'SELECT'
           OR existing_roles <> ARRAY['authenticated']::NAME[]
           OR existing_permissive <> 'PERMISSIVE'
           OR COALESCE(LOWER(existing_qual), '') NOT LIKE '%superadmin%'
           OR COALESCE(LOWER(existing_qual), '') NOT LIKE '%approval_status%'
           OR COALESCE(LOWER(existing_qual), '') NOT LIKE '%is_blocked%'
           OR COALESCE(LOWER(existing_qual), '') NOT LIKE '%auth.uid%' THEN
            RAISE EXCEPTION
                'Existing audit_log_active_superadmin_read policy differs from the required restriction.';
        END IF;
    ELSE
        EXECUTE $create_policy$
            CREATE POLICY audit_log_active_superadmin_read
            ON public.audit_log
            FOR SELECT
            TO authenticated
            USING (
                EXISTS (
                    SELECT 1
                    FROM public.profiles AS audit_actor
                    WHERE audit_actor.id = (SELECT auth.uid())
                      AND audit_actor.role = 'superadmin'
                      AND audit_actor.approval_status IN ('active', 'approved')
                      AND audit_actor.is_blocked IS FALSE
                )
            )
        $create_policy$;
    END IF;
END;
$policy$;

REVOKE ALL ON TABLE public.audit_log
FROM PUBLIC, anon, authenticated, service_role;
REVOKE SELECT (
    id,
    table_name,
    record_key,
    action,
    app_user,
    db_user,
    occurred_at,
    old_values,
    new_values
)
ON TABLE public.audit_log
FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT (
    id,
    table_name,
    record_key,
    action,
    app_user,
    occurred_at,
    old_values,
    new_values
)
ON TABLE public.audit_log
TO authenticated;

CREATE OR REPLACE FUNCTION public.get_audit_log_filtered(
    p_start_date DATE DEFAULT NULL,
    p_end_date DATE DEFAULT NULL,
    p_actor TEXT DEFAULT NULL,
    p_entity TEXT DEFAULT NULL,
    p_action TEXT DEFAULT NULL,
    p_page_size INTEGER DEFAULT 50,
    p_page_offset INTEGER DEFAULT 0
)
RETURNS TABLE (
    id BIGINT,
    table_name TEXT,
    record_key TEXT,
    action TEXT,
    app_user TEXT,
    occurred_at TIMESTAMPTZ,
    old_values JSONB,
    new_values JSONB
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog, public, auth
AS $function$
DECLARE
    actor_filter TEXT := NULLIF(BTRIM(p_actor), '');
    entity_filter TEXT := NULLIF(BTRIM(p_entity), '');
    action_filter TEXT := NULLIF(UPPER(BTRIM(p_action)), '');
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.profiles AS actor
        WHERE actor.id = auth.uid()
          AND actor.role = 'superadmin'
          AND actor.approval_status IN ('active', 'approved')
          AND actor.is_blocked IS FALSE
    ) THEN
        RAISE EXCEPTION 'Only an active, unblocked Superadmin can read audit events.'
            USING ERRCODE = '42501';
    END IF;

    IF p_start_date IS NOT NULL
       AND p_end_date IS NOT NULL
       AND p_start_date > p_end_date THEN
        RAISE EXCEPTION 'Audit date range start must not be after its end.'
            USING ERRCODE = '22023';
    END IF;

    IF p_page_size IS NULL OR p_page_size NOT BETWEEN 1 AND 100 THEN
        RAISE EXCEPTION 'Audit page size must be between 1 and 100.'
            USING ERRCODE = '22023';
    END IF;

    IF p_page_offset IS NULL OR p_page_offset < 0 THEN
        RAISE EXCEPTION 'Audit page offset must not be negative.'
            USING ERRCODE = '22023';
    END IF;

    IF action_filter IS NOT NULL
       AND action_filter NOT IN ('CREATED', 'EDITED', 'DELETED', 'RESTORED') THEN
        RAISE EXCEPTION 'Unsupported audit action filter.'
            USING ERRCODE = '22023';
    END IF;

    RETURN QUERY
    SELECT audit.id,
           audit.table_name,
           audit.record_key,
           audit.action,
           audit.app_user,
           audit.occurred_at,
           audit.old_values
               - ARRAY['password_hash', 'token_hash', 'password', 'token', 'raw_token'],
           audit.new_values
               - ARRAY['password_hash', 'token_hash', 'password', 'token', 'raw_token']
    FROM public.audit_log AS audit
    WHERE (p_start_date IS NULL
           OR audit.occurred_at >=
              (p_start_date::TIMESTAMP AT TIME ZONE 'Asia/Manila'))
      AND (p_end_date IS NULL
           OR audit.occurred_at <
              ((p_end_date + 1)::TIMESTAMP AT TIME ZONE 'Asia/Manila'))
      AND (actor_filter IS NULL
           OR LOWER(audit.app_user) = LOWER(actor_filter))
      AND (entity_filter IS NULL
           OR LOWER(audit.table_name) = LOWER(entity_filter))
      AND (action_filter IS NULL
           OR audit.action = action_filter)
    ORDER BY audit.occurred_at DESC, audit.id DESC
    LIMIT p_page_size
    OFFSET p_page_offset;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_audit_log_filtered(
    DATE, DATE, TEXT, TEXT, TEXT, INTEGER, INTEGER
) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_audit_log_filtered(
    DATE, DATE, TEXT, TEXT, TEXT, INTEGER, INTEGER
) TO authenticated;

COMMENT ON FUNCTION public.get_audit_log_filtered(
    DATE, DATE, TEXT, TEXT, TEXT, INTEGER, INTEGER
) IS
    'Read-only, RLS-enforced audit search for active Superadmins; filters by inclusive Manila date range, actor, entity table, and action, with stable pagination.';
