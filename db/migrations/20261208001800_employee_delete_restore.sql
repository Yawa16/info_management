DO $$
DECLARE
  has_legacy_employee boolean;
  has_normalized_employee boolean;
BEGIN
  SELECT
    EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'empno'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'is_deleted'
    ),
    EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'emp_no'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'status'
    )
  INTO has_legacy_employee, has_normalized_employee;

  IF to_regclass('public.employee') IS NULL
    OR NOT (has_legacy_employee OR has_normalized_employee) THEN
    RAISE EXCEPTION 'Unsupported public.employee schema for soft delete and restore.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.rights WHERE code = 'HR_EMPLOYEE_DELETE') THEN
    RAISE EXCEPTION 'HR_EMPLOYEE_DELETE right is missing.';
  END IF;
END;
$$;

DROP TRIGGER IF EXISTS employee_bu_check ON public.employee;

CREATE OR REPLACE FUNCTION public.soft_delete_employee(
  p_actor_id uuid,
  p_emp_no text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  legacy_employee boolean;
  affected_rows bigint;
BEGIN
  SELECT role INTO actor_role FROM public.profiles
  WHERE id = p_actor_id AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid employee action actor.';
  END IF;
  IF p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$' THEN
    RAISE EXCEPTION 'Invalid employee number.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1 FROM public.user_rights user_right
    JOIN public.rights right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id AND right_row.code = 'HR_EMPLOYEE_DELETE'
  ) THEN
    RAISE EXCEPTION 'Employee delete permission required.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'empno'
  ) INTO legacy_employee;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF legacy_employee THEN
    UPDATE public.employee SET is_deleted = true
    WHERE empno = btrim(p_emp_no) AND NOT is_deleted;
  ELSE
    UPDATE public.employee SET status = 'Inactive'
    WHERE emp_no = btrim(p_emp_no) AND status = 'Active';
  END IF;
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  IF affected_rows <> 1 THEN
    RAISE EXCEPTION 'Employee not found or already inactive.';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.restore_employee(
  p_actor_id uuid,
  p_emp_no text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  legacy_employee boolean;
  affected_rows bigint;
BEGIN
  SELECT role INTO actor_role FROM public.profiles
  WHERE id = p_actor_id AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid employee action actor.';
  END IF;
  IF actor_role NOT IN ('admin', 'superadmin') THEN
    RAISE EXCEPTION 'Only managers can restore employees.';
  END IF;
  IF p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$' THEN
    RAISE EXCEPTION 'Invalid employee number.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'empno'
  ) INTO legacy_employee;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF legacy_employee THEN
    UPDATE public.employee SET is_deleted = false
    WHERE empno = btrim(p_emp_no) AND is_deleted;
  ELSE
    UPDATE public.employee SET status = 'Active'
    WHERE emp_no = btrim(p_emp_no) AND status = 'Inactive';
  END IF;
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  IF affected_rows <> 1 THEN
    RAISE EXCEPTION 'Employee not found or already active.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.soft_delete_employee(uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.restore_employee(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.soft_delete_employee(uuid, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.restore_employee(uuid, text) TO service_role;

NOTIFY pgrst, 'reload schema';
