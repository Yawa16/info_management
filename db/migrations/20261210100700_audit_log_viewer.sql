DO $$
BEGIN
  IF to_regclass('public.audit_log') IS NULL
    OR to_regclass('public.profiles') IS NULL
    OR to_regclass('public.rights') IS NULL
    OR to_regclass('public.module') IS NULL THEN
    RAISE EXCEPTION 'Audit log, profiles, rights, and module prerequisites are required.';
  END IF;
END;
$$;

ALTER TABLE public.audit_log ENABLE ROW LEVEL SECURITY;

INSERT INTO public.module (code, name, sort_order, stamp)
VALUES ('SYSTEM', 'System', 99, 'CREATED system 2026-12-10 10:00 AM')
ON CONFLICT (code) DO UPDATE
SET name = EXCLUDED.name,
    status = 'Active';

INSERT INTO public.rights (code, module_id, action, label, sort_order, stamp)
SELECT 'SYSTEM_AUDIT_LOG_VIEW',
       module.id,
       'VIEW',
       'View Audit Log',
       1,
       'CREATED system 2026-12-10 10:00 AM'
FROM public.module AS module
WHERE module.code = 'SYSTEM'
ON CONFLICT (code) DO UPDATE
SET module_id = EXCLUDED.module_id,
    action = EXCLUDED.action,
    label = EXCLUDED.label,
    sort_order = EXCLUDED.sort_order,
    status = 'Active';

CREATE OR REPLACE VIEW public.audit_log_management
WITH (security_invoker = true)
AS
SELECT id,
       table_name,
       record_key,
       action,
       app_user,
       db_user,
       occurred_at,
       old_values,
       new_values
FROM public.audit_log;

ALTER VIEW public.audit_log_management OWNER TO postgres;
REVOKE ALL ON TABLE public.audit_log_management FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.audit_log_management TO service_role;

CREATE OR REPLACE FUNCTION public.list_audit_log(
  p_actor_id uuid,
  p_search text DEFAULT NULL,
  p_table_name text DEFAULT NULL,
  p_action text DEFAULT NULL,
  p_actor text DEFAULT NULL,
  p_from timestamptz DEFAULT NULL,
  p_to timestamptz DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
  id bigint,
  table_name text,
  record_key text,
  action text,
  app_user text,
  db_user text,
  occurred_at timestamptz,
  old_values jsonb,
  new_values jsonb
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
BEGIN
  SELECT role
    INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');

  IF actor_role IS DISTINCT FROM 'superadmin' THEN
    RAISE EXCEPTION 'Only Superadmins can view the Audit Log.';
  END IF;

  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 200 THEN
    RAISE EXCEPTION 'Invalid Audit Log limit.';
  END IF;
  IF p_offset IS NULL OR p_offset < 0 THEN
    RAISE EXCEPTION 'Invalid Audit Log offset.';
  END IF;
  IF p_action IS NOT NULL
    AND btrim(p_action) NOT IN ('CREATED', 'EDITED', 'DELETED', 'RESTORED') THEN
    RAISE EXCEPTION 'Invalid Audit Log action.';
  END IF;
  IF p_from IS NOT NULL AND p_to IS NOT NULL AND p_from > p_to THEN
    RAISE EXCEPTION 'Invalid Audit Log date range.';
  END IF;

  RETURN QUERY
  SELECT audit_row.id,
         audit_row.table_name,
         audit_row.record_key,
         audit_row.action,
         audit_row.app_user,
         audit_row.db_user,
         audit_row.occurred_at,
         audit_row.old_values,
         audit_row.new_values
  FROM public.audit_log AS audit_row
  WHERE (p_search IS NULL OR btrim(p_search) = ''
         OR audit_row.table_name ILIKE '%' || btrim(p_search) || '%'
         OR audit_row.record_key ILIKE '%' || btrim(p_search) || '%'
         OR audit_row.app_user ILIKE '%' || btrim(p_search) || '%'
         OR audit_row.db_user ILIKE '%' || btrim(p_search) || '%')
    AND (p_table_name IS NULL OR btrim(p_table_name) = ''
         OR audit_row.table_name = btrim(p_table_name))
    AND (p_action IS NULL OR btrim(p_action) = ''
         OR audit_row.action = btrim(p_action))
    AND (p_actor IS NULL OR btrim(p_actor) = ''
         OR audit_row.app_user = btrim(p_actor))
    AND (p_from IS NULL OR audit_row.occurred_at >= p_from)
    AND (p_to IS NULL OR audit_row.occurred_at <= p_to)
  ORDER BY audit_row.occurred_at DESC, audit_row.id DESC
  LIMIT p_limit
  OFFSET p_offset;
END;
$$;

COMMENT ON VIEW public.audit_log_management IS
  'Server-controlled Audit Log projection; direct public access is revoked.';
COMMENT ON FUNCTION public.list_audit_log(uuid, text, text, text, text, timestamptz, timestamptz, integer, integer) IS
  'Returns filtered audit rows only to an approved Superadmin holding SYSTEM_AUDIT_LOG_VIEW.';

REVOKE ALL ON TABLE public.audit_log FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.audit_log_management FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.list_audit_log(uuid, text, text, text, text, timestamptz, timestamptz, integer, integer)
  FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.audit_log_management TO service_role;
GRANT SELECT ON TABLE public.audit_log TO service_role;
GRANT EXECUTE ON FUNCTION public.list_audit_log(uuid, text, text, text, text, timestamptz, timestamptz, integer, integer)
  TO service_role;

NOTIFY pgrst, 'reload schema';
