-- Sprint 3 DBA-01: current employee job and department views.
-- The migration runner wraps this file and its history insert in one transaction.

INSERT INTO public.rights (code, module_id, action, label, sort_order, status)
SELECT 'HR_EMPLOYEE_READ', module.id, 'READ', 'View Employees', 15, 'Active'
FROM public.module AS module
WHERE module.code = 'HUMAN_RESOURCES'
ON CONFLICT (code) DO NOTHING;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.rights AS rights
        JOIN public.module AS module ON module.id = rights.module_id
        WHERE rights.code = 'HR_EMPLOYEE_READ'
          AND module.code = 'HUMAN_RESOURCES'
    ) THEN
        RAISE EXCEPTION 'Cannot add HR_EMPLOYEE_READ: the Human Resources module is missing.';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.current_app_access_role()
RETURNS TEXT
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT role.name
    FROM public.app_user AS app_user
    JOIN public.role AS role
      ON role.id = app_user.role_id
     AND role.status = 'Active'
    WHERE (
              app_user.email = lower(btrim(current_setting('app.current_user', TRUE)))
              OR app_user.auth_user_id::TEXT =
                 lower(btrim(current_setting('app.current_user', TRUE)))
          )
      AND app_user.status = 'Active'
      AND app_user.approval_status = 'approved'
      AND app_user.is_blocked = FALSE
    LIMIT 1;
$$;

COMMENT ON FUNCTION public.current_app_access_role() IS
    'Returns the active, approved, unblocked application role for the trusted transaction-local email or Supabase Auth UUID.';

CREATE OR REPLACE FUNCTION public.current_app_has_right(required_right_code TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    actor_email TEXT;
    actor_role TEXT;
    actor_identity TEXT := lower(btrim(current_setting('app.current_user', TRUE)));
BEGIN
    IF required_right_code IS NULL OR required_right_code NOT IN (
        'CUSTOMER_ADD', 'CUSTOMER_EDIT', 'CUSTOMER_DELETE',
        'PRODUCT_ADD', 'PRODUCT_EDIT', 'PRODUCT_DELETE',
        'PRODUCT_PRICE_ADD', 'PRODUCT_PRICE_EDIT', 'PRODUCT_PRICE_DELETE',
        'HR_EMPLOYEE_READ', 'HR_JOB_HISTORY_VIEW'
    ) THEN
        RETURN FALSE;
    END IF;

    SELECT app_user.email, role.name
      INTO actor_email, actor_role
      FROM public.app_user AS app_user
      JOIN public.role AS role
        ON role.id = app_user.role_id
       AND role.status = 'Active'
     WHERE (
               app_user.email = actor_identity
               OR app_user.auth_user_id::TEXT = actor_identity
           )
       AND app_user.status = 'Active'
       AND app_user.approval_status = 'approved'
       AND app_user.is_blocked = FALSE
     LIMIT 1;

    IF actor_role = 'Superadmin' THEN
        RETURN TRUE;
    END IF;

    IF actor_role IS NULL OR actor_role NOT IN ('Admin', 'User') THEN
        RETURN FALSE;
    END IF;

    RETURN EXISTS (
        SELECT 1
          FROM public.v_user_effective_rights AS effective_right
         WHERE effective_right.email = actor_email
           AND effective_right.right_code = required_right_code
           AND effective_right.granted = TRUE
    );
END;
$$;

COMMENT ON FUNCTION public.current_app_has_right(TEXT) IS
    'Checks approved Customer, Product, and HR read rights for the trusted transaction-local application identity; Superadmin receives implicit grants.';

DO $$
DECLARE
    employee_code_column TEXT;
    employee_first_name_column TEXT;
    employee_last_name_column TEXT;
    employee_hire_date_column TEXT;
    employee_sep_date_column TEXT;
    employee_status_column TEXT;
    employee_status_expression TEXT;
    jobhistory_employee_column TEXT;
    jobhistory_job_column TEXT;
    jobhistory_eff_date_column TEXT;
    jobhistory_department_column TEXT;
    jobhistory_status_column TEXT;
    jobhistory_status_expression TEXT;
    job_code_column TEXT;
    job_description_column TEXT;
    job_status_column TEXT;
    job_status_expression TEXT;
    department_code_column TEXT;
    department_name_column TEXT;
    department_status_column TEXT;
    department_status_expression TEXT;
    application_roles TEXT;
BEGIN
    SELECT column_name INTO employee_code_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('emp_no', 'empno')
    ORDER BY CASE column_name WHEN 'emp_no' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO employee_first_name_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('first_name', 'firstname')
    ORDER BY CASE column_name WHEN 'first_name' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO employee_last_name_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('last_name', 'lastname')
    ORDER BY CASE column_name WHEN 'last_name' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO employee_hire_date_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('hire_date', 'hiredate')
    ORDER BY CASE column_name WHEN 'hire_date' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO employee_sep_date_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('sep_date', 'sepdate')
    ORDER BY CASE column_name WHEN 'sep_date' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO employee_status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO jobhistory_employee_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory'
      AND column_name IN ('emp_no', 'empno')
    ORDER BY CASE column_name WHEN 'emp_no' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO jobhistory_job_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory'
      AND column_name IN ('job_code', 'jobcode')
    ORDER BY CASE column_name WHEN 'job_code' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO jobhistory_eff_date_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory'
      AND column_name IN ('eff_date', 'effdate')
    ORDER BY CASE column_name WHEN 'eff_date' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO jobhistory_department_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory'
      AND column_name IN ('dept_code', 'deptcode')
    ORDER BY CASE column_name WHEN 'dept_code' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO jobhistory_status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO job_code_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'job'
      AND column_name IN ('job_code', 'jobcode')
    ORDER BY CASE column_name WHEN 'job_code' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO job_description_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'job'
      AND column_name IN ('job_desc', 'jobdesc')
    ORDER BY CASE column_name WHEN 'job_desc' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO job_status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'job'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO department_code_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'department'
      AND column_name IN ('dept_code', 'deptcode')
    ORDER BY CASE column_name WHEN 'dept_code' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO department_name_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'department'
      AND column_name IN ('dept_name', 'deptname')
    ORDER BY CASE column_name WHEN 'dept_name' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO department_status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'department'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    IF employee_code_column IS NULL OR employee_first_name_column IS NULL
       OR employee_last_name_column IS NULL OR employee_hire_date_column IS NULL
       OR employee_sep_date_column IS NULL OR employee_status_column IS NULL
       OR jobhistory_employee_column IS NULL OR jobhistory_job_column IS NULL
       OR jobhistory_eff_date_column IS NULL OR jobhistory_department_column IS NULL
       OR jobhistory_status_column IS NULL OR job_code_column IS NULL
       OR job_description_column IS NULL OR job_status_column IS NULL
       OR department_code_column IS NULL OR department_name_column IS NULL
       OR department_status_column IS NULL THEN
        RAISE EXCEPTION
            'Cannot create current employee views: a required canonical or legacy HR column is missing.';
    END IF;

    employee_status_expression := CASE
        WHEN employee_status_column = 'status'
            THEN 'employee.status'
        ELSE 'CASE WHEN COALESCE(employee.is_deleted, FALSE) THEN ''Inactive'' ELSE ''Active'' END'
    END;
    jobhistory_status_expression := CASE
        WHEN jobhistory_status_column = 'status'
            THEN 'jobhistory.status'
        ELSE 'CASE WHEN COALESCE(jobhistory.is_deleted, FALSE) THEN ''Inactive'' ELSE ''Active'' END'
    END;
    job_status_expression := CASE
        WHEN job_status_column = 'status'
            THEN 'job.status'
        ELSE 'CASE WHEN COALESCE(job.is_deleted, FALSE) THEN ''Inactive'' ELSE ''Active'' END'
    END;
    department_status_expression := CASE
        WHEN department_status_column = 'status'
            THEN 'department.status'
        ELSE 'CASE WHEN COALESCE(department.is_deleted, FALSE) THEN ''Inactive'' ELSE ''Active'' END'
    END;

    SELECT string_agg(quote_ident(rolname), ', ' ORDER BY rolname)
      INTO application_roles
      FROM pg_roles
     WHERE rolname IN ('authenticated', 'hope_app');

    IF application_roles IS NULL THEN
        RAISE EXCEPTION 'Cannot create employee read policies: authenticated/hope_app database roles are missing.';
    END IF;

    ALTER TABLE public.employee ENABLE ROW LEVEL SECURITY;
    ALTER TABLE public.jobhistory ENABLE ROW LEVEL SECURITY;
    ALTER TABLE public.job ENABLE ROW LEVEL SECURITY;
    ALTER TABLE public.department ENABLE ROW LEVEL SECURITY;

    DROP POLICY IF EXISTS s3_dba01_employee_read ON public.employee;
    EXECUTE format(
        'CREATE POLICY s3_dba01_employee_read ON public.employee FOR SELECT TO %s
         USING (
             public.current_app_has_right(''HR_EMPLOYEE_READ'')
             AND (
                 public.current_app_access_role() IN (''Admin'', ''Superadmin'')
                 OR (
                     public.current_app_access_role() = ''User''
                     AND (%s) = ''Active''
                 )
             )
         )',
        application_roles, employee_status_expression
    );

    DROP POLICY IF EXISTS s3_dba01_jobhistory_read ON public.jobhistory;
    EXECUTE format(
        'CREATE POLICY s3_dba01_jobhistory_read ON public.jobhistory FOR SELECT TO %s
         USING (
             public.current_app_has_right(''HR_EMPLOYEE_READ'')
             AND (%s) = ''Active''
         )',
        application_roles, jobhistory_status_expression
    );

    DROP POLICY IF EXISTS s3_dba01_job_read ON public.job;
    EXECUTE format(
        'CREATE POLICY s3_dba01_job_read ON public.job FOR SELECT TO %s
         USING (
             public.current_app_has_right(''HR_EMPLOYEE_READ'')
             AND (
                 public.current_app_access_role() IN (''Admin'', ''Superadmin'')
                 OR (
                     public.current_app_access_role() = ''User''
                     AND (%s) = ''Active''
                 )
             )
         )',
        application_roles, job_status_expression
    );

    DROP POLICY IF EXISTS s3_dba01_department_read ON public.department;
    EXECUTE format(
        'CREATE POLICY s3_dba01_department_read ON public.department FOR SELECT TO %s
         USING (
             public.current_app_has_right(''HR_EMPLOYEE_READ'')
             AND (
                 public.current_app_access_role() IN (''Admin'', ''Superadmin'')
                 OR (
                     public.current_app_access_role() = ''User''
                     AND (%s) = ''Active''
                 )
             )
         )',
        application_roles, department_status_expression
    );

    EXECUTE format($view$
        CREATE VIEW public.v_employee_current_user
        WITH (security_invoker = TRUE, security_barrier = TRUE)
        AS
        SELECT employee.%1$I AS emp_no,
               employee.%2$I AS first_name,
               employee.%3$I AS last_name,
               employee.%4$I AS hire_date,
               employee.%5$I AS sep_date,
               job.%6$I AS job_code,
               job.%7$I AS job_desc,
               department.%8$I AS dept_code,
               department.%9$I AS dept_name
        FROM public.employee AS employee
        LEFT JOIN LATERAL (
            SELECT jobhistory.%11$I AS job_code,
                   jobhistory.%12$I AS dept_code
            FROM public.jobhistory AS jobhistory
            WHERE jobhistory.%10$I = employee.%1$I
              AND (%13$s) = 'Active'
              AND jobhistory.%14$I <= CURRENT_DATE
            ORDER BY jobhistory.%14$I DESC, jobhistory.%11$I ASC
            LIMIT 1
        ) AS current_assignment ON TRUE
        LEFT JOIN public.job AS job
          ON job.%6$I = current_assignment.job_code
        LEFT JOIN public.department AS department
          ON department.%8$I = current_assignment.dept_code
        WHERE public.current_app_access_role() = 'User'
          AND public.current_app_has_right('HR_EMPLOYEE_READ')
          AND (%15$s) = 'Active'
    $view$,
        employee_code_column, employee_first_name_column, employee_last_name_column,
        employee_hire_date_column, employee_sep_date_column, job_code_column,
        job_description_column, department_code_column, department_name_column,
        jobhistory_employee_column, jobhistory_job_column, jobhistory_department_column,
        jobhistory_status_expression, jobhistory_eff_date_column,
        employee_status_expression
    );

    EXECUTE format($view$
        CREATE VIEW public.v_employee_current_admin
        WITH (security_invoker = TRUE, security_barrier = TRUE)
        AS
        SELECT employee.%1$I AS emp_no,
               employee.%2$I AS first_name,
               employee.%3$I AS last_name,
               employee.%4$I AS hire_date,
               employee.%5$I AS sep_date,
               job.%6$I AS job_code,
               job.%7$I AS job_desc,
               department.%8$I AS dept_code,
               department.%9$I AS dept_name,
               (%13$s) AS status,
               employee.stamp
        FROM public.employee AS employee
        LEFT JOIN LATERAL (
            SELECT jobhistory.%11$I AS job_code,
                   jobhistory.%12$I AS dept_code
            FROM public.jobhistory AS jobhistory
            WHERE jobhistory.%10$I = employee.%1$I
              AND (%14$s) = 'Active'
              AND jobhistory.%15$I <= CURRENT_DATE
            ORDER BY jobhistory.%15$I DESC, jobhistory.%11$I ASC
            LIMIT 1
        ) AS current_assignment ON TRUE
        LEFT JOIN public.job AS job
          ON job.%6$I = current_assignment.job_code
        LEFT JOIN public.department AS department
          ON department.%8$I = current_assignment.dept_code
        WHERE public.current_app_access_role() IN ('Admin', 'Superadmin')
          AND public.current_app_has_right('HR_EMPLOYEE_READ')
    $view$,
        employee_code_column, employee_first_name_column, employee_last_name_column,
        employee_hire_date_column, employee_sep_date_column, job_code_column,
        job_description_column, department_code_column, department_name_column,
        jobhistory_employee_column, jobhistory_job_column, jobhistory_department_column,
        employee_status_expression, jobhistory_status_expression,
        jobhistory_eff_date_column
    );

    IF EXISTS (
        SELECT 1
        FROM pg_class
        WHERE oid = to_regclass('public.employee_active')
          AND relkind = 'v'
    ) THEN
        REVOKE ALL ON TABLE public.employee_active FROM PUBLIC;
        EXECUTE format(
            'REVOKE ALL ON TABLE public.employee_active FROM %s',
            application_roles
        );
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
            REVOKE ALL ON TABLE public.employee_active FROM anon;
        END IF;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM pg_class
        WHERE oid = to_regclass('public.jobhistory_active')
          AND relkind = 'v'
    ) THEN
        EXECUTE format($view$
            CREATE OR REPLACE VIEW public.jobhistory_active
            WITH (security_barrier = TRUE)
            AS
            SELECT jobhistory.%1$I AS empno,
                   jobhistory.%2$I AS jobcode,
                   jobhistory.%3$I AS effdate,
                   jobhistory.salary,
                   jobhistory.%4$I AS deptcode,
                   (%5$s) = 'Inactive' AS is_deleted,
                   jobhistory.stamp
            FROM public.jobhistory AS jobhistory
            WHERE (%5$s) = 'Active'
              AND public.current_app_has_right('HR_JOB_HISTORY_VIEW')
        $view$,
            jobhistory_employee_column, jobhistory_job_column,
            jobhistory_eff_date_column, jobhistory_department_column,
            jobhistory_status_expression
        );
        REVOKE ALL ON TABLE public.jobhistory_active FROM PUBLIC;
        EXECUTE format(
            'REVOKE ALL ON TABLE public.jobhistory_active FROM %s',
            application_roles
        );
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
            REVOKE ALL ON TABLE public.jobhistory_active FROM anon;
        END IF;
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
            GRANT SELECT ON TABLE public.jobhistory_active TO authenticated;
        END IF;
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hope_app') THEN
            GRANT SELECT ON TABLE public.jobhistory_active TO hope_app;
        END IF;
    END IF;

    REVOKE SELECT ON TABLE public.jobhistory FROM PUBLIC;
    REVOKE SELECT (salary) ON TABLE public.jobhistory FROM PUBLIC;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE SELECT ON TABLE public.jobhistory FROM anon;
        REVOKE SELECT (salary) ON TABLE public.jobhistory FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE SELECT ON TABLE public.jobhistory FROM authenticated;
        REVOKE SELECT (salary) ON TABLE public.jobhistory FROM authenticated;
        EXECUTE format(
            'GRANT SELECT (%I, %I, %I, %I, %I) ON TABLE public.jobhistory TO authenticated',
            jobhistory_employee_column, jobhistory_job_column,
            jobhistory_eff_date_column, jobhistory_department_column,
            jobhistory_status_column
        );
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hope_app') THEN
        REVOKE SELECT ON TABLE public.jobhistory FROM hope_app;
        REVOKE SELECT (salary) ON TABLE public.jobhistory FROM hope_app;
        EXECUTE format(
            'GRANT SELECT (%I, %I, %I, %I, %I) ON TABLE public.jobhistory TO hope_app',
            jobhistory_employee_column, jobhistory_job_column,
            jobhistory_eff_date_column, jobhistory_department_column,
            jobhistory_status_column
        );
    END IF;

    REVOKE ALL ON TABLE
        public.v_employee_current_user,
        public.v_employee_current_admin
    FROM PUBLIC;

    EXECUTE format(
        'GRANT SELECT ON TABLE public.v_employee_current_user,
         public.v_employee_current_admin TO %s',
        application_roles
    );
END;
$$;

COMMENT ON VIEW public.v_employee_current_user IS
    'Security-invoker employee list for Users: active employees and their latest active job-history assignment effective today or earlier; omits Status, Stamp, and salary.';
COMMENT ON VIEW public.v_employee_current_admin IS
    'Security-invoker employee list for Admin and Superadmin: all employee records with Status and Stamp and their latest active job-history assignment effective today or earlier; omits salary.';

NOTIFY pgrst, 'reload schema';
