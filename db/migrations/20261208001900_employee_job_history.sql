DO $$
DECLARE
  legacy_history boolean;
  legacy_job boolean;
  legacy_department boolean;
  history_employee_column text;
  history_job_column text;
  history_department_column text;
  history_effective_column text;
  history_status_expression text;
  history_active_predicate text;
  job_code_column text;
  job_description_column text;
  department_code_column text;
  department_name_column text;
BEGIN
  IF to_regclass('public.employee') IS NULL
    OR to_regclass('public.jobhistory') IS NULL
    OR to_regclass('public.job') IS NULL
    OR to_regclass('public.department') IS NULL
    OR to_regclass('public.employee_form_jobs') IS NULL
    OR to_regclass('public.employee_form_departments') IS NULL
    OR to_regclass('public.employee_form_current_assignments') IS NULL THEN
    RAISE EXCEPTION 'Employee, JobHistory, Job, Department, and Employee form schemas are required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM public.rights
    WHERE code IN ('HR_JOB_HISTORY_ADD', 'HR_JOB_HISTORY_EDIT', 'HR_JOB_HISTORY_DELETE')
    GROUP BY code
    HAVING count(*) = 1
  ) OR (
    SELECT count(DISTINCT code)
    FROM public.rights
    WHERE code IN ('HR_JOB_HISTORY_ADD', 'HR_JOB_HISTORY_EDIT', 'HR_JOB_HISTORY_DELETE')
  ) <> 3 THEN
    RAISE EXCEPTION 'All three HR Job History action rights are required.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = 'empno'
  ) INTO legacy_history;
  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'jobcode'
  ) INTO legacy_job;
  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'department' AND column_name = 'deptcode'
  ) INTO legacy_department;

  IF legacy_history THEN
    history_employee_column := 'empno';
    history_job_column := 'jobcode';
    history_department_column := 'deptcode';
    history_effective_column := 'effdate';
    history_status_expression := 'CASE WHEN h.is_deleted THEN ''Inactive'' ELSE ''Active'' END';
    history_active_predicate := 'NOT is_deleted';
  ELSE
    history_employee_column := 'emp_no';
    history_job_column := 'job_code';
    history_department_column := 'dept_code';
    history_effective_column := 'eff_date';
    history_status_expression := 'h.status';
    history_active_predicate := 'status = ''Active''';
  END IF;
  IF legacy_job THEN
    job_code_column := 'jobcode';
    job_description_column := 'jobdesc';
  ELSE
    job_code_column := 'job_code';
    job_description_column := 'job_desc';
  END IF;
  IF legacy_department THEN
    department_code_column := 'deptcode';
    department_name_column := 'deptname';
  ELSE
    department_code_column := 'dept_code';
    department_name_column := 'dept_name';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = 'stamp'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = 'salary'
  ) THEN
    RAISE EXCEPTION 'JobHistory must include stamp and salary columns.';
  END IF;

  EXECUTE format(
    'CREATE OR REPLACE VIEW public.employee_job_history_management
       WITH (security_invoker = true) AS
     WITH normalized_history AS (
       SELECT h.%I::text AS emp_no,
              h.%I::date AS effective_date,
              h.%I::text AS job_code,
              h.%I::text AS dept_code,
              h.salary::numeric AS salary,
              %s AS status,
              h.stamp::text AS stamp
       FROM public.jobhistory AS h
     ),
     current_history AS (
       SELECT emp_no, effective_date, job_code
       FROM (
         SELECT emp_no, effective_date, job_code,
                row_number() OVER (
                  PARTITION BY emp_no
                  ORDER BY effective_date DESC, job_code, dept_code
                ) AS assignment_rank
         FROM normalized_history
         WHERE status = ''Active'' AND effective_date <= CURRENT_DATE
       ) AS ranked_history
       WHERE assignment_rank = 1
     )
     SELECT history.emp_no,
            history.effective_date,
            history.job_code,
            job.%I::text AS job_desc,
            history.dept_code,
            department.%I::text AS dept_name,
            history.salary,
            history.status,
            history.stamp,
            current_history.emp_no IS NOT NULL AS is_current
     FROM normalized_history AS history
     LEFT JOIN public.job AS job ON job.%I::text = history.job_code
     LEFT JOIN public.department AS department ON department.%I::text = history.dept_code
     LEFT JOIN current_history
       ON current_history.emp_no = history.emp_no
      AND current_history.effective_date = history.effective_date
      AND current_history.job_code = history.job_code',
    history_employee_column, history_effective_column, history_job_column,
    history_department_column, history_status_expression,
    job_description_column, department_name_column,
    job_code_column, department_code_column
  );
  ALTER VIEW public.employee_job_history_management OWNER TO postgres;

  EXECUTE format(
    'CREATE OR REPLACE VIEW public.employee_form_current_assignments
       WITH (security_invoker = true) AS
     SELECT emp_no, job_code, dept_code, eff_date, salary
     FROM (
       SELECT history.%I AS emp_no,
              history.%I AS job_code,
              history.%I AS dept_code,
              history.%I AS eff_date,
              history.salary,
              row_number() OVER (
                PARTITION BY history.%I
                ORDER BY history.%I DESC, history.%I, history.%I
              ) AS assignment_rank
       FROM public.jobhistory AS history
       WHERE %s AND history.%I <= CURRENT_DATE
     ) AS current_history
     WHERE assignment_rank = 1',
    history_employee_column, history_job_column, history_department_column,
    history_effective_column, history_employee_column, history_effective_column,
    history_job_column, history_department_column, history_active_predicate,
    history_effective_column
  );
  ALTER VIEW public.employee_form_current_assignments OWNER TO postgres;
END;
$$;

REVOKE ALL ON public.employee_job_history_management FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.employee_job_history_management TO service_role;
REVOKE ALL ON public.employee_form_current_assignments FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.employee_form_current_assignments TO service_role;

CREATE OR REPLACE FUNCTION public.manage_employee_job_history(
  p_actor_id uuid,
  p_operation text,
  p_emp_no text,
  p_original_job_code text,
  p_original_eff_date date,
  p_job_code text,
  p_dept_code text,
  p_eff_date date,
  p_salary numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  operation_name text := lower(btrim(coalesce(p_operation, '')));
  required_right text;
  legacy_employee boolean;
  legacy_history boolean;
  employee_no_column text;
  employee_hire_column text;
  employee_active_predicate text;
  history_employee_column text;
  history_job_column text;
  history_department_column text;
  history_effective_column text;
  history_active_predicate text;
  employee_no_value text;
  employee_hire_date date;
  original_job_code text;
  original_department_code text;
  job_code_value text;
  department_code_value text;
  duplicate_date boolean;
  affected_rows bigint;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid Employee Job History actor.';
  END IF;

  required_right := CASE operation_name
    WHEN 'add' THEN 'HR_JOB_HISTORY_ADD'
    WHEN 'edit' THEN 'HR_JOB_HISTORY_EDIT'
    WHEN 'delete' THEN 'HR_JOB_HISTORY_DELETE'
    ELSE NULL
  END;
  IF required_right IS NULL THEN
    RAISE EXCEPTION 'Invalid Employee Job History action.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND right_row.code = required_right
  ) THEN
    RAISE EXCEPTION 'Job History permission required.';
  END IF;

  IF p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$' THEN
    RAISE EXCEPTION 'Invalid Employee Job History key.';
  END IF;
  IF operation_name = 'add' AND (
    p_original_job_code IS NOT NULL OR p_original_eff_date IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Invalid Employee Job History key.';
  END IF;
  IF operation_name IN ('edit', 'delete') AND (
    p_original_job_code IS NULL
    OR btrim(p_original_job_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'
    OR p_original_eff_date IS NULL
    OR NOT isfinite(p_original_eff_date)
  ) THEN
    RAISE EXCEPTION 'Invalid Employee Job History key.';
  END IF;
  IF operation_name = 'delete' THEN
    IF p_job_code IS NOT NULL OR p_dept_code IS NOT NULL
      OR p_eff_date IS NOT NULL OR p_salary IS NOT NULL THEN
      RAISE EXCEPTION 'Invalid Employee Job History action.';
    END IF;
  ELSIF p_job_code IS NULL
    OR btrim(p_job_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'
    OR p_dept_code IS NULL
    OR btrim(p_dept_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'
    OR p_eff_date IS NULL
    OR NOT isfinite(p_eff_date)
    OR p_salary IS NULL
    OR p_salary < 0
    OR p_salary > 99999999.99
    OR p_salary <> round(p_salary, 2)
    OR p_salary::text IN ('NaN', 'Infinity', '-Infinity') THEN
    RAISE EXCEPTION 'Invalid Employee Job History fields.';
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
    employee_hire_column := 'hiredate';
    employee_active_predicate := 'NOT is_deleted';
  ELSE
    employee_no_column := 'emp_no';
    employee_hire_column := 'hire_date';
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

  EXECUTE format(
    'SELECT %I::text, %I::date
     FROM public.employee
     WHERE upper(%I::text) = upper($1) AND %s
     FOR UPDATE',
    employee_no_column, employee_hire_column, employee_no_column, employee_active_predicate
  )
  INTO employee_no_value, employee_hire_date
  USING btrim(p_emp_no);
  IF employee_no_value IS NULL OR employee_hire_date IS NULL THEN
    RAISE EXCEPTION 'Employee not found or inactive.';
  END IF;

  IF operation_name IN ('edit', 'delete') THEN
    EXECUTE format(
      'SELECT %I::text, %I::text
       FROM public.jobhistory
       WHERE %I = $1
         AND upper(%I::text) = upper($2)
         AND %I = $3
         AND %s
       FOR UPDATE',
      history_job_column, history_department_column,
      history_employee_column, history_job_column,
      history_effective_column, history_active_predicate
    )
    INTO original_job_code, original_department_code
    USING employee_no_value, btrim(p_original_job_code), p_original_eff_date;
    IF original_job_code IS NULL THEN
      RAISE EXCEPTION 'Employee Job History record not found or inactive.';
    END IF;
  END IF;

  IF operation_name = 'delete' THEN
    PERFORM set_config('app.current_user', p_actor_id::text, true);
    IF legacy_history THEN
      EXECUTE format(
        'UPDATE public.jobhistory SET is_deleted = true
         WHERE %I = $1 AND upper(%I::text) = upper($2) AND %I = $3 AND %s',
        history_employee_column, history_job_column,
        history_effective_column, history_active_predicate
      )
      USING employee_no_value, btrim(p_original_job_code), p_original_eff_date;
    ELSE
      EXECUTE format(
        'UPDATE public.jobhistory SET status = ''Inactive''
         WHERE %I = $1 AND upper(%I::text) = upper($2) AND %I = $3 AND %s',
        history_employee_column, history_job_column,
        history_effective_column, history_active_predicate
      )
      USING employee_no_value, btrim(p_original_job_code), p_original_eff_date;
    END IF;
    GET DIAGNOSTICS affected_rows = ROW_COUNT;
    IF affected_rows <> 1 THEN
      RAISE EXCEPTION 'Employee Job History record not found or already inactive.';
    END IF;
    RETURN;
  END IF;

  IF p_eff_date < employee_hire_date THEN
    RAISE EXCEPTION 'Invalid effective date: it must be on or after the employee hire date.';
  END IF;

  SELECT job_code INTO job_code_value
  FROM public.employee_form_jobs
  WHERE upper(job_code) = upper(btrim(p_job_code)) AND status = 'Active';
  IF job_code_value IS NULL AND operation_name = 'edit'
    AND upper(btrim(p_job_code)) = upper(original_job_code) THEN
    job_code_value := original_job_code;
  END IF;
  SELECT dept_code INTO department_code_value
  FROM public.employee_form_departments
  WHERE upper(dept_code) = upper(btrim(p_dept_code)) AND status = 'Active';
  IF department_code_value IS NULL AND operation_name = 'edit'
    AND upper(btrim(p_dept_code)) = upper(original_department_code) THEN
    department_code_value := original_department_code;
  END IF;
  IF job_code_value IS NULL OR department_code_value IS NULL THEN
    RAISE EXCEPTION 'Invalid Job History Job or Department.';
  END IF;

  IF operation_name = 'add' THEN
    EXECUTE format(
      'SELECT EXISTS (
         SELECT 1 FROM public.jobhistory
         WHERE %I = $1 AND %I = $2
       )',
      history_employee_column, history_effective_column
    )
    INTO duplicate_date
    USING employee_no_value, p_eff_date;
  ELSE
    EXECUTE format(
      'SELECT EXISTS (
         SELECT 1 FROM public.jobhistory
         WHERE %I = $1 AND %I = $2
           AND NOT (upper(%I::text) = upper($3) AND %I = $4)
       )',
      history_employee_column, history_effective_column,
      history_job_column, history_effective_column
    )
    INTO duplicate_date
    USING employee_no_value, p_eff_date, btrim(p_original_job_code), p_original_eff_date;
  END IF;
  IF duplicate_date THEN
    RAISE EXCEPTION 'A Job History record already exists for that effective date.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF operation_name = 'add' THEN
    IF legacy_history THEN
      EXECUTE 'INSERT INTO public.jobhistory
        (empno, jobcode, deptcode, effdate, salary, is_deleted)
        VALUES ($1, $2, $3, $4, $5, false)'
      USING employee_no_value, job_code_value, department_code_value, p_eff_date, p_salary;
    ELSE
      EXECUTE 'INSERT INTO public.jobhistory
        (emp_no, job_code, dept_code, eff_date, salary, status)
        VALUES ($1, $2, $3, $4, $5, ''Active'')'
      USING employee_no_value, job_code_value, department_code_value, p_eff_date, p_salary;
    END IF;
    RETURN;
  END IF;

  EXECUTE format(
    'UPDATE public.jobhistory
     SET %I = $1, %I = $2, %I = $3, salary = $4
     WHERE %I = $5
       AND upper(%I::text) = upper($6)
       AND %I = $7
       AND %s',
    history_job_column, history_department_column, history_effective_column,
    history_employee_column, history_job_column,
    history_effective_column, history_active_predicate
  )
  USING job_code_value, department_code_value, p_eff_date, p_salary,
        employee_no_value, btrim(p_original_job_code), p_original_eff_date;
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  IF affected_rows <> 1 THEN
    RAISE EXCEPTION 'Employee Job History record not found or inactive.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.manage_employee_job_history(
  uuid, text, text, text, date, text, text, date, numeric
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.manage_employee_job_history(
  uuid, text, text, text, date, text, text, date, numeric
) TO service_role;

NOTIFY pgrst, 'reload schema';
