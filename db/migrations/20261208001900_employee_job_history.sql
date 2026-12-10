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
  job_code_column text;
  job_description_column text;
  department_code_column text;
  department_name_column text;
BEGIN
  IF to_regclass('public.employee') IS NULL
    OR to_regclass('public.jobhistory') IS NULL
    OR to_regclass('public.job') IS NULL
    OR to_regclass('public.department') IS NULL
    OR to_regclass('public.profiles') IS NULL
    OR to_regclass('public.user_rights') IS NULL
    OR to_regclass('public.rights') IS NULL
    OR to_regclass('public.employee_management') IS NULL
    OR to_regclass('public.employee_form_jobs') IS NULL
    OR to_regclass('public.employee_form_departments') IS NULL THEN
    RAISE EXCEPTION 'Employee, JobHistory, Job, Department, permission, and employee form schemas are required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.rights
    WHERE code IN ('HR_JOB_HISTORY_VIEW', 'HR_JOB_HISTORY_ADD', 'HR_JOB_HISTORY_EDIT', 'HR_JOB_HISTORY_DELETE')
    GROUP BY code
    HAVING count(*) = 1
  ) OR (
    SELECT count(DISTINCT code) FROM public.rights
    WHERE code IN ('HR_JOB_HISTORY_VIEW', 'HR_JOB_HISTORY_ADD', 'HR_JOB_HISTORY_EDIT', 'HR_JOB_HISTORY_DELETE')
  ) <> 4 THEN
    RAISE EXCEPTION 'All four HR Job History rights are required.';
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
  ELSE
    history_employee_column := 'emp_no';
    history_job_column := 'job_code';
    history_department_column := 'dept_code';
    history_effective_column := 'eff_date';
    history_status_expression := 'h.status';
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
       SELECT ranked_history.emp_no, ranked_history.effective_date, ranked_history.job_code
         FROM (
           SELECT normalized_history.emp_no,
                  normalized_history.effective_date,
                  normalized_history.job_code,
                  row_number() OVER (
                    PARTITION BY normalized_history.emp_no
                    ORDER BY normalized_history.effective_date DESC,
                             normalized_history.job_code,
                             normalized_history.dept_code
                  ) AS assignment_rank
             FROM normalized_history
            WHERE normalized_history.status = ''Active''
              AND normalized_history.effective_date <= CURRENT_DATE
         ) AS ranked_history
        WHERE ranked_history.assignment_rank = 1
     )
     SELECT history.emp_no,
            history.effective_date,
            history.job_code,
            j.%I::text AS job_desc,
            history.dept_code,
            d.%I::text AS dept_name,
            history.salary,
            history.status,
            history.stamp,
            current_history.emp_no IS NOT NULL AS is_current
       FROM normalized_history AS history
       LEFT JOIN public.job AS j ON j.%I = history.job_code
       LEFT JOIN public.department AS d ON d.%I = history.dept_code
       LEFT JOIN current_history
         ON current_history.emp_no = history.emp_no
        AND current_history.effective_date = history.effective_date
        AND current_history.job_code = history.job_code',
    history_employee_column, history_effective_column, history_job_column,
    history_department_column, history_status_expression,
    job_description_column, department_name_column, job_code_column,
    department_code_column
  );
  ALTER VIEW public.employee_job_history_management OWNER TO postgres;
END;
$$;

REVOKE ALL ON public.employee_job_history_management FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.employee_job_history_management TO service_role;

CREATE OR REPLACE FUNCTION public.save_employee_job_history(
  p_actor_id uuid,
  p_emp_no text,
  p_original_eff_date date,
  p_eff_date date,
  p_job_code text,
  p_dept_code text,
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
  history_employee_column text;
  history_job_column text;
  history_department_column text;
  history_effective_column text;
  history_active_predicate text;
  legacy_history boolean;
  employee_hire_date date;
  job_code_value text;
  department_code_value text;
  affected_rows bigint;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid Employee Job History actor.';
  END IF;
  IF p_is_edit IS NULL OR (p_is_edit AND p_original_eff_date IS NULL)
    OR (NOT p_is_edit AND p_original_eff_date IS NOT NULL) THEN
    RAISE EXCEPTION 'Invalid Employee Job History action.';
  END IF;

  required_right := CASE WHEN p_is_edit THEN 'HR_JOB_HISTORY_EDIT' ELSE 'HR_JOB_HISTORY_ADD' END;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND right_row.code = required_right
  ) THEN
    RAISE EXCEPTION 'Job History permission required.';
  END IF;

  IF p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'
    OR p_eff_date IS NULL
    OR p_job_code IS NULL OR btrim(p_job_code) = ''
    OR p_dept_code IS NULL OR btrim(p_dept_code) = ''
    OR p_salary IS NULL OR p_salary < 0 OR p_salary > 99999999.99 THEN
    RAISE EXCEPTION 'Invalid Employee Job History fields.';
  END IF;

  SELECT hire_date INTO employee_hire_date
  FROM public.employee_management
  WHERE upper(emp_no) = upper(btrim(p_emp_no)) AND status = 'Active';
  IF employee_hire_date IS NULL THEN
    RAISE EXCEPTION 'Employee not found or inactive.';
  END IF;
  IF p_eff_date < employee_hire_date THEN
    RAISE EXCEPTION 'Invalid effective date: it must be on or after the employee hire date.';
  END IF;

  SELECT job_code INTO job_code_value
  FROM public.employee_form_jobs
  WHERE upper(job_code) = upper(btrim(p_job_code)) AND status = 'Active';
  SELECT dept_code INTO department_code_value
  FROM public.employee_form_departments
  WHERE upper(dept_code) = upper(btrim(p_dept_code)) AND status = 'Active';
  IF job_code_value IS NULL OR department_code_value IS NULL THEN
    RAISE EXCEPTION 'Invalid Job History Job or Department.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = 'empno'
  ) INTO legacy_history;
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

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF p_is_edit THEN
    EXECUTE format(
      'UPDATE public.jobhistory
       SET %I = $1, %I = $2, %I = $3, salary = $4
       WHERE %I = $5 AND %I = $6 AND %s',
      history_job_column, history_department_column, history_effective_column,
      history_employee_column, history_effective_column, history_active_predicate
    )
    USING job_code_value, department_code_value, p_eff_date, p_salary,
          btrim(p_emp_no), p_original_eff_date;
    GET DIAGNOSTICS affected_rows = ROW_COUNT;
    IF affected_rows <> 1 THEN
      RAISE EXCEPTION 'Employee Job History record not found or inactive.';
    END IF;
  ELSE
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

CREATE OR REPLACE FUNCTION public.soft_delete_employee_job_history(
  p_actor_id uuid,
  p_emp_no text,
  p_eff_date date
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  history_employee_column text;
  history_effective_column text;
  history_active_predicate text;
  legacy_history boolean;
  affected_rows bigint;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid Employee Job History actor.';
  END IF;
  IF p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'
    OR p_eff_date IS NULL THEN
    RAISE EXCEPTION 'Invalid Employee Job History key.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND right_row.code = 'HR_JOB_HISTORY_DELETE'
  ) THEN
    RAISE EXCEPTION 'Job History delete permission required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.employee_management
    WHERE upper(emp_no) = upper(btrim(p_emp_no)) AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Employee not found or inactive.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = 'empno'
  ) INTO legacy_history;
  IF legacy_history THEN
    history_employee_column := 'empno';
    history_effective_column := 'effdate';
    history_active_predicate := 'NOT is_deleted';
  ELSE
    history_employee_column := 'emp_no';
    history_effective_column := 'eff_date';
    history_active_predicate := 'status = ''Active''';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF legacy_history THEN
    EXECUTE format(
      'UPDATE public.jobhistory SET is_deleted = true
       WHERE %I = $1 AND %I = $2 AND %s',
      history_employee_column, history_effective_column, history_active_predicate
    )
    USING btrim(p_emp_no), p_eff_date;
  ELSE
    EXECUTE format(
      'UPDATE public.jobhistory SET status = ''Inactive''
       WHERE %I = $1 AND %I = $2 AND %s',
      history_employee_column, history_effective_column, history_active_predicate
    )
    USING btrim(p_emp_no), p_eff_date;
  END IF;
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  IF affected_rows <> 1 THEN
    RAISE EXCEPTION 'Employee Job History record not found or already inactive.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.save_employee_job_history(uuid, text, date, date, text, text, numeric, boolean)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.soft_delete_employee_job_history(uuid, text, date)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_employee_job_history(uuid, text, date, date, text, text, numeric, boolean)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.soft_delete_employee_job_history(uuid, text, date)
  TO service_role;

NOTIFY pgrst, 'reload schema';
