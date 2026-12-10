ALTER TABLE public.employee ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.jobhistory ENABLE ROW LEVEL SECURITY;

INSERT INTO public.rights (code, module_id, action, label, sort_order)
SELECT
  right_seed.code,
  module.id,
  right_seed.action,
  right_seed.label,
  (SELECT coalesce(max(right_row.sort_order), 0)
   FROM public.rights AS right_row
   WHERE right_row.module_id = module.id)
    + row_number() OVER (ORDER BY right_seed.code)::smallint
FROM public.module AS module
CROSS JOIN (
  VALUES
    ('HR_EMPLOYEE_ADD', 'ADD', 'Add Employee'),
    ('HR_EMPLOYEE_EDIT', 'EDIT', 'Edit Employee')
) AS right_seed(code, action, label)
WHERE module.code = 'HUMAN_RESOURCES'
ON CONFLICT (code) DO NOTHING;

DO $$
DECLARE
  legacy_employee boolean;
  legacy_job boolean;
  legacy_department boolean;
  legacy_history boolean;
  employee_no_length integer;
  first_name_length integer;
  last_name_length integer;
BEGIN
  IF to_regclass('public.employee') IS NULL
    OR to_regclass('public.job') IS NULL
    OR to_regclass('public.department') IS NULL
    OR to_regclass('public.jobhistory') IS NULL THEN
    RAISE EXCEPTION 'Employee, Job, Department, and JobHistory tables are required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.module WHERE code = 'HUMAN_RESOURCES'
  ) THEN
    RAISE EXCEPTION 'Human Resources module is missing.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'empno'
  ) INTO legacy_employee;
  IF legacy_employee THEN
    SELECT
      max(character_maximum_length) FILTER (WHERE column_name = 'empno'),
      max(character_maximum_length) FILTER (WHERE column_name = 'firstname'),
      max(character_maximum_length) FILTER (WHERE column_name = 'lastname')
    INTO employee_no_length, first_name_length, last_name_length
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee';
    EXECUTE 'CREATE OR REPLACE VIEW public.employee_form_config
      WITH (security_invoker = true) AS
      SELECT ' || coalesce(employee_no_length, 10) || '::integer AS emp_no_max_length,
             ' || coalesce(first_name_length, 50) || '::integer AS first_name_max_length,
             ' || coalesce(last_name_length, 50) || '::integer AS last_name_max_length';
  ELSE
    SELECT
      max(character_maximum_length) FILTER (WHERE column_name = 'emp_no'),
      max(character_maximum_length) FILTER (WHERE column_name = 'first_name'),
      max(character_maximum_length) FILTER (WHERE column_name = 'last_name')
    INTO employee_no_length, first_name_length, last_name_length
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee';
    EXECUTE 'CREATE OR REPLACE VIEW public.employee_form_config
      WITH (security_invoker = true) AS
      SELECT ' || coalesce(employee_no_length, 10) || '::integer AS emp_no_max_length,
             ' || coalesce(first_name_length, 50) || '::integer AS first_name_max_length,
             ' || coalesce(last_name_length, 50) || '::integer AS last_name_max_length';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'jobcode'
  ) INTO legacy_job;
  IF legacy_job THEN
    EXECUTE 'CREATE OR REPLACE VIEW public.employee_form_jobs
      WITH (security_invoker = true) AS
      SELECT jobcode AS job_code, jobdesc AS job_desc,
             CASE WHEN is_deleted THEN ''Inactive'' ELSE ''Active'' END AS status
      FROM public.job';
  ELSE
    EXECUTE 'CREATE OR REPLACE VIEW public.employee_form_jobs
      WITH (security_invoker = true) AS
      SELECT job_code, job_desc, status FROM public.job';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'department' AND column_name = 'deptcode'
  ) INTO legacy_department;
  IF legacy_department THEN
    EXECUTE 'CREATE OR REPLACE VIEW public.employee_form_departments
      WITH (security_invoker = true) AS
      SELECT deptcode AS dept_code, deptname AS dept_name,
             CASE WHEN is_deleted THEN ''Inactive'' ELSE ''Active'' END AS status
      FROM public.department';
  ELSE
    EXECUTE 'CREATE OR REPLACE VIEW public.employee_form_departments
      WITH (security_invoker = true) AS
      SELECT dept_code, dept_name, status FROM public.department';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = 'empno'
  ) INTO legacy_history;
  IF legacy_history THEN
    EXECUTE 'CREATE OR REPLACE VIEW public.employee_form_current_assignments
      WITH (security_invoker = true) AS
      SELECT emp_no, job_code, dept_code, eff_date, salary
      FROM (
        SELECT history.empno AS emp_no,
               history.jobcode AS job_code,
               history.deptcode AS dept_code,
               history.effdate AS eff_date,
               history.salary,
               row_number() OVER (
                 PARTITION BY history.empno
                 ORDER BY history.effdate DESC, history.jobcode, history.deptcode
               ) AS assignment_rank
        FROM public.jobhistory AS history
        WHERE NOT history.is_deleted
      ) AS current_history
      WHERE assignment_rank = 1';
  ELSE
    EXECUTE 'CREATE OR REPLACE VIEW public.employee_form_current_assignments
      WITH (security_invoker = true) AS
      SELECT emp_no, job_code, dept_code, eff_date, salary
      FROM (
        SELECT history.emp_no,
               history.job_code,
               history.dept_code,
               history.eff_date,
               history.salary,
               row_number() OVER (
                 PARTITION BY history.emp_no
                 ORDER BY history.eff_date DESC, history.job_code, history.dept_code
               ) AS assignment_rank
        FROM public.jobhistory AS history
        WHERE history.status = ''Active''
      ) AS current_history
      WHERE assignment_rank = 1';
  END IF;

  ALTER VIEW public.employee_form_config OWNER TO postgres;
  ALTER VIEW public.employee_form_jobs OWNER TO postgres;
  ALTER VIEW public.employee_form_departments OWNER TO postgres;
  ALTER VIEW public.employee_form_current_assignments OWNER TO postgres;
END;
$$;

REVOKE ALL ON public.employee_form_config FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.employee_form_jobs FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.employee_form_departments FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.employee_form_current_assignments FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.employee_form_config TO service_role;
GRANT SELECT ON public.employee_form_jobs TO service_role;
GRANT SELECT ON public.employee_form_departments TO service_role;
GRANT SELECT ON public.employee_form_current_assignments TO service_role;

CREATE FUNCTION public.save_employee_form(
  p_actor_id uuid,
  p_emp_no text,
  p_first_name text,
  p_last_name text,
  p_gender text,
  p_birth_date date,
  p_hire_date date,
  p_sep_date date,
  p_job_code text,
  p_dept_code text,
  p_eff_date date,
  p_salary numeric,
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
  history_employee_column text;
  history_job_column text;
  history_department_column text;
  history_effective_column text;
  history_active_predicate text;
  legacy_employee boolean;
  legacy_history boolean;
  employee_no_limit integer;
  first_name_limit integer;
  last_name_limit integer;
  job_code_value text;
  department_code_value text;
  latest_job_code text;
  latest_department_code text;
  latest_effective_date date;
  latest_salary numeric;
  latest_max_date date;
  has_latest boolean;
  assignment_changed boolean;
BEGIN
  SELECT role INTO actor_role FROM public.profiles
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
  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = 'empno'
  ) INTO legacy_history;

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

  IF legacy_history THEN
    history_employee_column := 'empno';
    history_job_column := 'jobcode';
    history_department_column := 'deptcode';
    history_effective_column := 'effdate';
    history_active_predicate := 'NOT is_deleted';
  ELSE
    history_employee_column := 'emp_no';
    history_job_column := 'job_code';
    history_department_column := 'dept_code';
    history_effective_column := 'eff_date';
    history_active_predicate := 'status = ''Active''';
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
    OR p_birth_date IS NOT NULL AND (p_birth_date > CURRENT_DATE OR p_birth_date > p_hire_date)
    OR p_sep_date IS NOT NULL AND p_sep_date < p_hire_date
    OR p_job_code IS NULL OR btrim(p_job_code) = ''
    OR p_dept_code IS NULL OR btrim(p_dept_code) = ''
    OR p_eff_date IS NULL OR p_eff_date < p_hire_date
    OR p_salary < 0 OR p_salary > 99999999.99
    OR p_salary IS NULL AND NOT p_is_edit
    OR p_is_edit IS NULL THEN
    RAISE EXCEPTION 'Invalid employee fields.';
  END IF;

  SELECT job_code INTO job_code_value
  FROM public.employee_form_jobs
  WHERE upper(job_code) = upper(btrim(p_job_code)) AND status = 'Active';
  SELECT dept_code INTO department_code_value
  FROM public.employee_form_departments
  WHERE upper(dept_code) = upper(btrim(p_dept_code)) AND status = 'Active';
  IF job_code_value IS NULL OR department_code_value IS NULL THEN
    RAISE EXCEPTION 'Invalid Job or Department: select active records.';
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
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Employee not found or inactive.';
    END IF;
  ELSE
    IF legacy_employee THEN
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
  END IF;

  IF legacy_history THEN
    EXECUTE format(
      'SELECT %I, %I, %I, salary
       FROM public.jobhistory
       WHERE %I = $1 AND %s
       ORDER BY %I DESC, %I, %I
       LIMIT 1',
      history_job_column, history_department_column, history_effective_column,
      history_employee_column, history_active_predicate,
      history_effective_column, history_job_column, history_department_column
    )
    INTO latest_job_code, latest_department_code, latest_effective_date, latest_salary
    USING btrim(p_emp_no);
    EXECUTE format(
      'SELECT max(%I) FROM public.jobhistory WHERE %I = $1 AND %s',
      history_effective_column, history_employee_column, history_active_predicate
    )
    INTO latest_max_date
    USING btrim(p_emp_no);
  ELSE
    EXECUTE format(
      'SELECT %I, %I, %I, salary
       FROM public.jobhistory
       WHERE %I = $1 AND %s
       ORDER BY %I DESC, %I, %I
       LIMIT 1',
      history_job_column, history_department_column, history_effective_column,
      history_employee_column, history_active_predicate,
      history_effective_column, history_job_column, history_department_column
    )
    INTO latest_job_code, latest_department_code, latest_effective_date, latest_salary
    USING btrim(p_emp_no);
    EXECUTE format(
      'SELECT max(%I) FROM public.jobhistory WHERE %I = $1 AND %s',
      history_effective_column, history_employee_column, history_active_predicate
    )
    INTO latest_max_date
    USING btrim(p_emp_no);
  END IF;

  has_latest := latest_effective_date IS NOT NULL;
  assignment_changed := NOT has_latest
    OR latest_job_code IS DISTINCT FROM job_code_value
    OR latest_department_code IS DISTINCT FROM department_code_value
    OR latest_salary IS DISTINCT FROM p_salary
    OR latest_effective_date IS DISTINCT FROM p_eff_date;

  IF assignment_changed THEN
    IF p_salary IS NULL THEN
      RAISE EXCEPTION 'Invalid employee fields.';
    END IF;
    IF latest_max_date IS NOT NULL AND p_eff_date <= latest_max_date THEN
      RAISE EXCEPTION 'Invalid assignment effective date: it must follow the latest active assignment.';
    END IF;

    IF legacy_history THEN
      EXECUTE 'INSERT INTO public.jobhistory
        (empno, jobcode, deptcode, effdate, salary, is_deleted)
        VALUES ($1, $2, $3, $4, $5, false)'
      USING btrim(p_emp_no), job_code_value, department_code_value, p_eff_date, p_salary;
    ELSE
      EXECUTE 'INSERT INTO public.jobhistory
        (emp_no, job_code, dept_code, eff_date, salary, status)
        VALUES ($1, $2, $3, $4, $5, ''Active'')'
      USING btrim(p_emp_no), job_code_value, department_code_value, p_eff_date, p_salary;
    END IF;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.save_employee_form(
  uuid, text, text, text, text, date, date, date, text, text, date, numeric, boolean
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_employee_form(
  uuid, text, text, text, text, date, date, date, text, text, date, numeric, boolean
) TO service_role;

NOTIFY pgrst, 'reload schema';
