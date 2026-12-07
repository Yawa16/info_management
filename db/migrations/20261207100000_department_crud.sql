DO $$
BEGIN
  IF to_regclass('public.department') IS NULL
    OR to_regclass('public.app_user') IS NULL
    OR to_regclass('public.user_permission') IS NULL
    OR to_regclass('public.rights') IS NULL
    OR to_regprocedure('public.audit_set_stamp()') IS NULL
    OR to_regprocedure('public.audit_record_change()') IS NULL THEN
    RAISE EXCEPTION 'The Production Department, account, permission, and audit schema is required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'department'
      AND column_name = 'deptcode'
  ) OR NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'department'
      AND column_name = 'deptname'
  ) OR NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'department'
      AND column_name = 'is_deleted'
  ) THEN
    RAISE EXCEPTION 'The Production department table must use deptcode, deptname, and is_deleted.';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.save_department_form(
  p_actor_id uuid,
  p_dept_code text,
  p_dept_name text,
  p_is_edit boolean
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  actor_internal_id bigint;
  department_code text;
  department_name text;
  required_right text;
BEGIN
  SELECT app_user.id, lower(role.name)
    INTO actor_internal_id, actor_role
    FROM public.app_user AS app_user
    JOIN public.role AS role ON role.id = app_user.role_id
   WHERE app_user.auth_user_id = p_actor_id
     AND app_user.status = 'Active'
     AND app_user.approval_status = 'approved'
     AND app_user.is_blocked = false
     AND role.status = 'Active';
  IF actor_internal_id IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid department action actor.';
  END IF;

  department_code := upper(btrim(p_dept_code));
  department_name := btrim(p_dept_name);
  IF department_code IS NULL
    OR length(department_code) NOT BETWEEN 1 AND 3
    OR department_code !~ '^[A-Z0-9]+$'
    OR department_name IS NULL
    OR length(department_name) NOT BETWEEN 1 AND 20
    OR p_is_edit IS NULL THEN
    RAISE EXCEPTION 'Invalid department fields.';
  END IF;

  required_right := CASE WHEN p_is_edit
    THEN 'HR_DEPARTMENT_EDIT'
    ELSE 'HR_DEPARTMENT_ADD'
  END;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
      FROM public.user_permission AS permission
      JOIN public.rights AS right_row ON right_row.id = permission.right_id
     WHERE permission.user_id = actor_internal_id
       AND permission.status = 'Active'
       AND right_row.status = 'Active'
       AND right_row.code = required_right
  ) THEN
    RAISE EXCEPTION 'Department permission required: %.', required_right;
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF NOT p_is_edit THEN
    IF EXISTS (
      SELECT 1 FROM public.department WHERE deptcode = department_code
    ) THEN
      RAISE EXCEPTION 'Department code already exists.';
    END IF;
    BEGIN
      INSERT INTO public.department (deptcode, deptname, is_deleted)
      VALUES (department_code, department_name, false);
    EXCEPTION WHEN unique_violation THEN
      RAISE EXCEPTION 'Department code already exists.';
    END;
  ELSE
    UPDATE public.department
       SET deptname = department_name
     WHERE deptcode = department_code
       AND is_deleted = false;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Department not found or inactive.';
    END IF;
  END IF;
  RETURN department_code;
END;
$$;

CREATE OR REPLACE FUNCTION public.change_department_status(
  p_actor_id uuid,
  p_dept_code text,
  p_operation text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  actor_internal_id bigint;
  department_code text;
BEGIN
  SELECT app_user.id, lower(role.name)
    INTO actor_internal_id, actor_role
    FROM public.app_user AS app_user
    JOIN public.role AS role ON role.id = app_user.role_id
   WHERE app_user.auth_user_id = p_actor_id
     AND app_user.status = 'Active'
     AND app_user.approval_status = 'approved'
     AND app_user.is_blocked = false
     AND role.status = 'Active';
  IF actor_internal_id IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid department action actor.';
  END IF;

  department_code := upper(btrim(p_dept_code));
  IF department_code IS NULL
    OR length(department_code) NOT BETWEEN 1 AND 3
    OR department_code !~ '^[A-Z0-9]+$'
    OR p_operation IS NULL
    OR p_operation NOT IN ('delete', 'restore') THEN
    RAISE EXCEPTION 'Invalid department status action.';
  END IF;
  IF p_operation = 'restore' AND actor_role NOT IN ('admin', 'superadmin') THEN
    RAISE EXCEPTION 'Only managers can restore departments.';
  END IF;
  IF p_operation = 'delete' AND actor_role = 'user' AND NOT EXISTS (
    SELECT 1
      FROM public.user_permission AS permission
      JOIN public.rights AS right_row ON right_row.id = permission.right_id
     WHERE permission.user_id = actor_internal_id
       AND permission.status = 'Active'
       AND right_row.status = 'Active'
       AND right_row.code = 'HR_DEPARTMENT_DELETE'
  ) THEN
    RAISE EXCEPTION 'Department delete permission required.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  UPDATE public.department
     SET is_deleted = (p_operation = 'delete')
   WHERE deptcode = department_code
     AND is_deleted = (p_operation = 'restore');
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Department not found or status already changed.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.save_department_form(uuid, text, text, boolean)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_department_form(uuid, text, text, boolean)
  TO service_role;
REVOKE ALL ON FUNCTION public.change_department_status(uuid, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.change_department_status(uuid, text, text)
  TO service_role;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
      FROM pg_trigger AS trigger_row
     WHERE trigger_row.tgrelid = 'public.department'::regclass
       AND NOT trigger_row.tgisinternal
       AND trigger_row.tgfoid = 'public.audit_set_stamp()'::regprocedure
  ) THEN
    CREATE TRIGGER zz_audit_stamp_department
      BEFORE INSERT OR UPDATE ON public.department
      FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM pg_trigger AS trigger_row
     WHERE trigger_row.tgrelid = 'public.department'::regclass
       AND NOT trigger_row.tgisinternal
       AND trigger_row.tgfoid = 'public.audit_record_change()'::regprocedure
  ) THEN
    CREATE TRIGGER zz_audit_log_department
      AFTER INSERT OR UPDATE OR DELETE ON public.department
      FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('deptcode');
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
