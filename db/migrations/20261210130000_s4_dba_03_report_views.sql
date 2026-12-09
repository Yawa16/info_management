CREATE OR REPLACE VIEW public.v_report_sale_totals
WITH (security_invoker = TRUE, security_barrier = TRUE)
AS
SELECT line.trans_no,
       line.cust_no,
       line.sales_date,
       CASE
           WHEN COUNT(*) = COUNT(line.line_total) THEN SUM(line.line_total)
           ELSE NULL
       END AS sale_total
FROM public.v_saleline AS line
GROUP BY line.trans_no, line.cust_no, line.sales_date;

CREATE OR REPLACE VIEW public.v_report_product_master_list
WITH (security_invoker = TRUE, security_barrier = TRUE)
AS
SELECT current_price.prod_code,
       current_price.description,
       current_price.unit,
       current_price.current_price
FROM public.product AS product
JOIN public.v_product_current_price AS current_price
  ON current_price.prod_code = product.prod_code
WHERE product.status = 'Active';

CREATE OR REPLACE VIEW public.v_report_active_employees
WITH (security_invoker = TRUE, security_barrier = TRUE)
AS
SELECT employee.emp_no,
       employee.last_name,
       employee.first_name,
       employee.gender,
       employee.birth_date,
       employee.hire_date,
       employee.sep_date
FROM public.employee_management AS employee
WHERE employee.status = 'Active'
  AND (employee.sep_date IS NULL OR employee.sep_date >= CURRENT_DATE);

CREATE OR REPLACE VIEW public.v_report_all_employees
WITH (security_invoker = TRUE, security_barrier = TRUE)
AS
SELECT employee.emp_no,
       employee.last_name,
       employee.first_name,
       employee.gender,
       employee.birth_date,
       employee.hire_date,
       employee.sep_date
FROM public.employee_management AS employee
WHERE employee.status = 'Active';

DO $migration$
DECLARE
    history_employee_column TEXT;
    history_job_column TEXT;
    history_effective_date_column TEXT;
    history_department_column TEXT;
    history_status_column TEXT;
    history_status_type TEXT;
    history_active_predicate TEXT;
    job_code_column TEXT;
    job_description_column TEXT;
    department_code_column TEXT;
    department_name_column TEXT;
BEGIN
    SELECT column_name INTO history_employee_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'jobhistory'
      AND column_name IN ('emp_no', 'empno')
    ORDER BY CASE column_name WHEN 'emp_no' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO history_job_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'jobhistory'
      AND column_name IN ('job_code', 'jobcode')
    ORDER BY CASE column_name WHEN 'job_code' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO history_effective_date_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'jobhistory'
      AND column_name IN ('eff_date', 'effdate')
    ORDER BY CASE column_name WHEN 'eff_date' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO history_department_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'jobhistory'
      AND column_name IN ('dept_code', 'deptcode')
    ORDER BY CASE column_name WHEN 'dept_code' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name, data_type
      INTO history_status_column, history_status_type
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'jobhistory'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO job_code_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'job'
      AND column_name IN ('job_code', 'jobcode')
    ORDER BY CASE column_name WHEN 'job_code' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO job_description_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'job'
      AND column_name IN ('job_desc', 'jobdesc')
    ORDER BY CASE column_name WHEN 'job_desc' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO department_code_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'department'
      AND column_name IN ('dept_code', 'deptcode')
    ORDER BY CASE column_name WHEN 'dept_code' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO department_name_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'department'
      AND column_name IN ('dept_name', 'deptname')
    ORDER BY CASE column_name WHEN 'dept_name' THEN 1 ELSE 2 END
    LIMIT 1;

    IF history_employee_column IS NULL
       OR history_job_column IS NULL
       OR history_effective_date_column IS NULL
       OR history_department_column IS NULL
       OR history_status_column IS NULL
       OR job_code_column IS NULL
       OR job_description_column IS NULL
       OR department_code_column IS NULL
       OR department_name_column IS NULL
       OR NOT EXISTS (
           SELECT 1
           FROM information_schema.columns
           WHERE table_schema = 'public'
             AND table_name = 'jobhistory'
             AND column_name = 'salary'
       ) THEN
        RAISE EXCEPTION
            'Cannot create v_report_employee_job_history: required HR columns are missing.';
    END IF;

    IF history_status_column = 'status'
       AND history_status_type IN ('character varying', 'character', 'text') THEN
        history_active_predicate := 'history.status = ''Active''';
    ELSIF history_status_column = 'is_deleted'
       AND history_status_type = 'boolean' THEN
        history_active_predicate := 'NOT history.is_deleted';
    ELSE
        RAISE EXCEPTION
            'Cannot create v_report_employee_job_history: unsupported JobHistory status column.';
    END IF;

    EXECUTE format($view_ddl$
        CREATE OR REPLACE VIEW public.v_report_employee_job_history
        WITH (security_invoker = TRUE, security_barrier = TRUE)
        AS
        SELECT employee.emp_no,
               history.%1$I AS eff_date,
               history.%2$I AS job_code,
               job.%4$I AS job_desc,
               history.%3$I AS dept_code,
               department.%5$I AS dept_name,
               history.salary
        FROM public.jobhistory AS history
        JOIN public.employee_management AS employee
          ON employee.emp_no::TEXT = history.%6$I::TEXT
        LEFT JOIN public.job AS job
          ON job.%7$I::TEXT = history.%2$I::TEXT
        LEFT JOIN public.department AS department
          ON department.%8$I::TEXT = history.%3$I::TEXT
        WHERE employee.status = 'Active'
          AND %9$s
    $view_ddl$,
        history_effective_date_column,
        history_job_column,
        history_department_column,
        job_description_column,
        department_name_column,
        history_employee_column,
        job_code_column,
        department_code_column,
        history_active_predicate
    );
END;
$migration$;

COMMENT ON VIEW public.v_report_sale_totals IS
    'Sale totals derived from v_saleline; incomplete totals remain NULL instead of becoming partial sums.';
COMMENT ON VIEW public.v_report_product_master_list IS
    'Active products with current prices derived as of CURRENT_DATE.';
COMMENT ON VIEW public.v_report_active_employees IS
    'Active employee records whose separation date is NULL or has not passed.';
COMMENT ON VIEW public.v_report_all_employees IS
    'All visible active employee records, including separated employees; soft-deleted records are excluded.';
COMMENT ON VIEW public.v_report_employee_job_history IS
    'Active job-history rows for visible active employee records, with normalized job and department labels.';

REVOKE ALL ON public.v_report_sale_totals,
              public.v_report_product_master_list,
              public.v_report_active_employees,
              public.v_report_all_employees,
              public.v_report_employee_job_history
FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.v_report_sale_totals,
                public.v_report_product_master_list,
                public.v_report_active_employees,
                public.v_report_all_employees,
                public.v_report_employee_job_history
TO service_role;
