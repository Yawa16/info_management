CREATE FUNCTION public.save_employee_record(
  p_actor_id uuid,
  p_emp_no text,
  p_first_name text,
  p_last_name text,
  p_gender text,
  p_birth_date date,
  p_hire_date date,
  p_sep_date date,
  p_is_edit boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  required_right text;
  employee_no_column text;
  first_name_column text;
  last_name_column text;
  birth_date_column text;
  hire_date_column text;
  sep_date_column text;
  employee_active_predicate text;
  legacy_employee boolean;
  employee_no_limit integer;
  first_name_limit integer;
  last_name_limit integer;
  affected_rows bigint;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid employee action actor.';
  END IF;
  IF p_is_edit IS NULL THEN
    RAISE EXCEPTION 'Invalid employee action.';
  END IF;

  required_right := CASE WHEN p_is_edit THEN 'HR_EMPLOYEE_EDIT' ELSE 'HR_EMPLOYEE_ADD' END;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1 FROM public.user_rights user_right
    JOIN public.rights right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id AND right_row.code = required_right
  ) THEN
    RAISE EXCEPTION 'Employee permission required.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'empno'
  ) INTO legacy_employee;

  IF legacy_employee THEN
    employee_no_column := 'empno';
    first_name_column := 'firstname';
    last_name_column := 'lastname';
    birth_date_column := 'birthdate';
    hire_date_column := 'hiredate';
    sep_date_column := 'sepdate';
    employee_active_predicate := 'NOT is_deleted';
  ELSE
    employee_no_column := 'emp_no';
    first_name_column := 'first_name';
    last_name_column := 'last_name';
    birth_date_column := 'birth_date';
    hire_date_column := 'hire_date';
    sep_date_column := 'sep_date';
    employee_active_predicate := 'status = ''Active''';
  END IF;

  SELECT
    max(character_maximum_length) FILTER (WHERE column_name = employee_no_column),
    max(character_maximum_length) FILTER (WHERE column_name = first_name_column),
    max(character_maximum_length) FILTER (WHERE column_name = last_name_column)
  INTO employee_no_limit, first_name_limit, last_name_limit
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'employee';

  IF p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]*$'
    OR length(btrim(p_emp_no)) > coalesce(employee_no_limit, 10)
    OR p_first_name IS NULL OR length(btrim(p_first_name)) = 0
    OR length(btrim(p_first_name)) > coalesce(first_name_limit, 50)
    OR p_last_name IS NULL OR length(btrim(p_last_name)) = 0
    OR length(btrim(p_last_name)) > coalesce(last_name_limit, 50)
    OR p_gender IS NULL OR upper(btrim(p_gender)) NOT IN ('M', 'F')
    OR p_hire_date IS NULL
    OR (p_birth_date IS NOT NULL AND (p_birth_date > CURRENT_DATE OR p_birth_date > p_hire_date))
    OR (p_sep_date IS NOT NULL AND p_sep_date < p_hire_date) THEN
    RAISE EXCEPTION 'Invalid employee fields.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);

  IF p_is_edit THEN
    EXECUTE format(
      'UPDATE public.employee
       SET %I = $1, %I = $2, gender = $3, %I = $4, %I = $5, %I = $6
       WHERE %I = $7 AND %s',
      first_name_column, last_name_column, birth_date_column, hire_date_column,
      sep_date_column, employee_no_column, employee_active_predicate
    )
    USING btrim(p_first_name), btrim(p_last_name), upper(btrim(p_gender)),
          p_birth_date, p_hire_date, p_sep_date, btrim(p_emp_no);
    GET DIAGNOSTICS affected_rows = ROW_COUNT;
    IF affected_rows <> 1 THEN
      RAISE EXCEPTION 'Employee not found or inactive.';
    END IF;
  ELSIF legacy_employee THEN
    EXECUTE format(
      'INSERT INTO public.employee
         (%I, %I, %I, gender, %I, %I, %I, is_deleted)
       VALUES ($1, $2, $3, $4, $5, $6, $7, false)',
      employee_no_column, last_name_column, first_name_column,
      birth_date_column, hire_date_column, sep_date_column
    )
    USING btrim(p_emp_no), btrim(p_last_name), btrim(p_first_name),
          upper(btrim(p_gender)), p_birth_date, p_hire_date, p_sep_date;
  ELSE
    EXECUTE format(
      'INSERT INTO public.employee
         (%I, %I, %I, gender, %I, %I, %I, status)
       VALUES ($1, $2, $3, $4, $5, $6, $7, ''Active'')',
      employee_no_column, last_name_column, first_name_column,
      birth_date_column, hire_date_column, sep_date_column
    )
    USING btrim(p_emp_no), btrim(p_last_name), btrim(p_first_name),
          upper(btrim(p_gender)), p_birth_date, p_hire_date, p_sep_date;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.save_employee_record(
  uuid, text, text, text, text, date, date, date, boolean
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_employee_record(
  uuid, text, text, text, text, date, date, date, boolean
) TO service_role;

NOTIFY pgrst, 'reload schema';
