-- Rollback-only verification for S3-DBA-01.
BEGIN;

DO $$
DECLARE
    active_user_id BIGINT;
    active_user_email TEXT;
    active_admin_id BIGINT;
    active_admin_email TEXT;
    superadmin_id BIGINT;
    superadmin_email TEXT;
    employee_template JSONB;
    jobhistory_template JSONB;
    employee_code_column TEXT;
    employee_first_name_column TEXT;
    employee_last_name_column TEXT;
    employee_hire_date_column TEXT;
    employee_sep_date_column TEXT;
    employee_status_column TEXT;
    jobhistory_employee_column TEXT;
    jobhistory_job_column TEXT;
    jobhistory_eff_date_column TEXT;
    jobhistory_department_column TEXT;
    jobhistory_status_column TEXT;
    job_code_column TEXT;
    job_status_column TEXT;
    department_code_column TEXT;
    department_status_column TEXT;
    employee_status_patch JSONB;
    jobhistory_active_patch JSONB;
    jobhistory_inactive_patch JSONB;
    job_old TEXT;
    job_new TEXT;
    department_old TEXT;
    department_new TEXT;
    test_prefix TEXT;
    test_active_employee TEXT;
    test_no_history_employee TEXT;
    test_inactive_employee TEXT;
    employee_read_right_id BIGINT;
    history_view_right_id BIGINT;
    employee_record JSONB;
    jobhistory_record JSONB;
    stamp_value TEXT := 'CREATED verify_s3_dba_01 test';
BEGIN
    SELECT app_user.id, app_user.email
      INTO active_user_id, active_user_email
      FROM public.app_user AS app_user
      JOIN public.role AS role ON role.id = app_user.role_id
     WHERE role.name = 'User'
       AND app_user.status = 'Active'
       AND app_user.approval_status = 'approved'
       AND app_user.is_blocked = FALSE
     ORDER BY app_user.id
     LIMIT 1;

    SELECT app_user.id, app_user.email
      INTO active_admin_id, active_admin_email
      FROM public.app_user AS app_user
      JOIN public.role AS role ON role.id = app_user.role_id
     WHERE role.name = 'Admin'
       AND app_user.status = 'Active'
       AND app_user.approval_status = 'approved'
       AND app_user.is_blocked = FALSE
     ORDER BY app_user.id
     LIMIT 1;

    SELECT app_user.id, app_user.email
      INTO superadmin_id, superadmin_email
      FROM public.app_user AS app_user
      JOIN public.role AS role ON role.id = app_user.role_id
     WHERE role.name = 'Superadmin'
       AND app_user.status = 'Active'
       AND app_user.approval_status = 'approved'
       AND app_user.is_blocked = FALSE
     ORDER BY app_user.id
     LIMIT 1;

    IF active_user_id IS NULL OR active_admin_id IS NULL OR superadmin_id IS NULL THEN
        RAISE EXCEPTION
            'Verification requires an active approved User, Admin, and Superadmin account.';
    END IF;

    SELECT rights.id
      INTO employee_read_right_id
      FROM public.rights AS rights
      JOIN public.module AS module ON module.id = rights.module_id
     WHERE rights.code = 'HR_EMPLOYEE_READ'
       AND module.code = 'HUMAN_RESOURCES'
       AND rights.status = 'Active';

    IF employee_read_right_id IS NULL THEN
        RAISE EXCEPTION 'HR_EMPLOYEE_READ is missing or inactive.';
    END IF;

    SELECT rights.id
      INTO history_view_right_id
      FROM public.rights AS rights
      JOIN public.module AS module ON module.id = rights.module_id
     WHERE rights.code = 'HR_JOB_HISTORY_VIEW'
       AND module.code = 'HUMAN_RESOURCES'
       AND rights.status = 'Active';

    IF history_view_right_id IS NULL THEN
        RAISE EXCEPTION 'HR_JOB_HISTORY_VIEW is missing or inactive.';
    END IF;

    INSERT INTO public.user_permission (
        user_id, right_id, granted_by, status, stamp
    )
    VALUES
        (active_user_id, employee_read_right_id, superadmin_id, 'Active', stamp_value),
        (active_admin_id, employee_read_right_id, superadmin_id, 'Active', stamp_value)
    ON CONFLICT (user_id, right_id) DO UPDATE
       SET granted_by = EXCLUDED.granted_by,
           granted_at = CURRENT_TIMESTAMP,
           status = 'Active',
           stamp = EXCLUDED.stamp;

    UPDATE public.user_permission
       SET status = 'Inactive',
           granted_by = superadmin_id,
           stamp = stamp_value
     WHERE user_id IN (active_user_id, active_admin_id)
       AND right_id = history_view_right_id;

    SELECT to_jsonb(employee) INTO employee_template
    FROM public.employee AS employee
    LIMIT 1;
    SELECT to_jsonb(jobhistory) INTO jobhistory_template
    FROM public.jobhistory AS jobhistory
    LIMIT 1;

    IF employee_template IS NULL OR jobhistory_template IS NULL THEN
        RAISE EXCEPTION
            'Verification needs at least one existing employee and job-history row to clone transactionally.';
    END IF;

    SELECT column_name INTO employee_code_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('emp_no', 'empno')
    ORDER BY CASE column_name WHEN 'emp_no' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO employee_first_name_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('first_name', 'firstname')
    ORDER BY CASE column_name WHEN 'first_name' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO employee_last_name_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('last_name', 'lastname')
    ORDER BY CASE column_name WHEN 'last_name' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO employee_hire_date_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('hire_date', 'hiredate')
    ORDER BY CASE column_name WHEN 'hire_date' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO employee_sep_date_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('sep_date', 'sepdate')
    ORDER BY CASE column_name WHEN 'sep_date' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO employee_status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END LIMIT 1;

    SELECT column_name INTO jobhistory_employee_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory'
      AND column_name IN ('emp_no', 'empno')
    ORDER BY CASE column_name WHEN 'emp_no' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO jobhistory_job_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory'
      AND column_name IN ('job_code', 'jobcode')
    ORDER BY CASE column_name WHEN 'job_code' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO jobhistory_eff_date_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory'
      AND column_name IN ('eff_date', 'effdate')
    ORDER BY CASE column_name WHEN 'eff_date' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO jobhistory_department_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory'
      AND column_name IN ('dept_code', 'deptcode')
    ORDER BY CASE column_name WHEN 'dept_code' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO jobhistory_status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'jobhistory'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END LIMIT 1;

    SELECT column_name INTO job_code_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'job'
      AND column_name IN ('job_code', 'jobcode')
    ORDER BY CASE column_name WHEN 'job_code' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO job_status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'job'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO department_code_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'department'
      AND column_name IN ('dept_code', 'deptcode')
    ORDER BY CASE column_name WHEN 'dept_code' THEN 1 ELSE 2 END LIMIT 1;
    SELECT column_name INTO department_status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'department'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END LIMIT 1;

    IF employee_code_column IS NULL OR employee_first_name_column IS NULL
       OR employee_last_name_column IS NULL OR employee_hire_date_column IS NULL
       OR employee_sep_date_column IS NULL OR employee_status_column IS NULL
       OR jobhistory_employee_column IS NULL OR jobhistory_job_column IS NULL
       OR jobhistory_eff_date_column IS NULL OR jobhistory_department_column IS NULL
       OR jobhistory_status_column IS NULL OR job_code_column IS NULL
       OR job_status_column IS NULL OR department_code_column IS NULL
       OR department_status_column IS NULL THEN
        RAISE EXCEPTION 'The deployed HR schema has an unsupported column layout.';
    END IF;

    IF employee_status_column = 'status' THEN
        employee_status_patch := jsonb_build_object('status', 'Active');
    ELSE
        employee_status_patch := jsonb_build_object('is_deleted', FALSE);
    END IF;
    IF jobhistory_status_column = 'status' THEN
        jobhistory_active_patch := jsonb_build_object('status', 'Active');
        jobhistory_inactive_patch := jsonb_build_object('status', 'Inactive');
    ELSE
        jobhistory_active_patch := jsonb_build_object('is_deleted', FALSE);
        jobhistory_inactive_patch := jsonb_build_object('is_deleted', TRUE);
    END IF;

    EXECUTE format(
        'SELECT to_jsonb(job) ->> %L FROM public.job AS job
         WHERE %s ORDER BY job.%I LIMIT 1 OFFSET 0',
        job_code_column,
        CASE WHEN job_status_column = 'status'
             THEN 'job.status = ''Active'''
             ELSE 'COALESCE(job.is_deleted, FALSE) = FALSE' END,
        job_code_column
    ) INTO job_old;
    EXECUTE format(
        'SELECT to_jsonb(job) ->> %L FROM public.job AS job
         WHERE %s ORDER BY job.%I LIMIT 1 OFFSET 1',
        job_code_column,
        CASE WHEN job_status_column = 'status'
             THEN 'job.status = ''Active'''
             ELSE 'COALESCE(job.is_deleted, FALSE) = FALSE' END,
        job_code_column
    ) INTO job_new;
    EXECUTE format(
        'SELECT to_jsonb(department) ->> %L FROM public.department AS department
         WHERE %s ORDER BY department.%I LIMIT 1 OFFSET 0',
        department_code_column,
        CASE WHEN department_status_column = 'status'
             THEN 'department.status = ''Active'''
             ELSE 'COALESCE(department.is_deleted, FALSE) = FALSE' END,
        department_code_column
    ) INTO department_old;
    EXECUTE format(
        'SELECT to_jsonb(department) ->> %L FROM public.department AS department
         WHERE %s ORDER BY department.%I LIMIT 1 OFFSET 1',
        department_code_column,
        CASE WHEN department_status_column = 'status'
             THEN 'department.status = ''Active'''
             ELSE 'COALESCE(department.is_deleted, FALSE) = FALSE' END,
        department_code_column
    ) INTO department_new;

    IF job_old IS NULL OR job_new IS NULL OR department_old IS NULL OR department_new IS NULL THEN
        RAISE EXCEPTION
            'Verification requires two active jobs and two active departments.';
    END IF;

    test_prefix := 'S' || upper(substr(md5(clock_timestamp()::TEXT || random()::TEXT), 1, 3));
    test_active_employee := test_prefix || 'A';
    test_no_history_employee := test_prefix || 'N';
    test_inactive_employee := test_prefix || 'I';

    employee_record := employee_template
        || jsonb_build_object(
            employee_code_column, test_active_employee,
            employee_first_name_column, 'S3',
            employee_last_name_column, 'TEST',
            employee_hire_date_column, CURRENT_DATE - 30,
            employee_sep_date_column, NULL,
            'stamp', stamp_value
        )
        || employee_status_patch;
    EXECUTE 'INSERT INTO public.employee SELECT (jsonb_populate_record(NULL::public.employee, $1)).*'
        USING employee_record;

    employee_record := employee_template
        || jsonb_build_object(
            employee_code_column, test_no_history_employee,
            employee_first_name_column, 'S3',
            employee_last_name_column, 'TEST',
            employee_hire_date_column, CURRENT_DATE - 30,
            employee_sep_date_column, NULL,
            'stamp', stamp_value
        )
        || employee_status_patch;
    EXECUTE 'INSERT INTO public.employee SELECT (jsonb_populate_record(NULL::public.employee, $1)).*'
        USING employee_record;

    employee_record := employee_template
        || jsonb_build_object(
            employee_code_column, test_inactive_employee,
            employee_first_name_column, 'S3',
            employee_last_name_column, 'TEST',
            employee_hire_date_column, CURRENT_DATE - 30,
            employee_sep_date_column, NULL,
            'stamp', stamp_value
        );
    IF employee_status_column = 'status' THEN
        employee_record := employee_record || jsonb_build_object('status', 'Inactive');
    ELSE
        employee_record := employee_record || jsonb_build_object('is_deleted', TRUE);
    END IF;
    EXECUTE 'INSERT INTO public.employee SELECT (jsonb_populate_record(NULL::public.employee, $1)).*'
        USING employee_record;

    PERFORM set_config('s3_dba01.test_user', active_user_email, TRUE);
    PERFORM set_config('s3_dba01.test_admin', active_admin_email, TRUE);
    PERFORM set_config('s3_dba01.test_superadmin', superadmin_email, TRUE);
    PERFORM set_config('s3_dba01.active_employee', test_active_employee, TRUE);
    PERFORM set_config('s3_dba01.no_history_employee', test_no_history_employee, TRUE);
    PERFORM set_config('s3_dba01.inactive_employee', test_inactive_employee, TRUE);
    PERFORM set_config('s3_dba01.expected_job', job_new, TRUE);
    PERFORM set_config('s3_dba01.expected_department', department_new, TRUE);

    FOR employee_record IN
        SELECT jsonb_build_object(
            jobhistory_employee_column, test_active_employee,
            jobhistory_job_column, assignment.job_code,
            jobhistory_eff_date_column, assignment.eff_date,
            jobhistory_department_column, assignment.dept_code,
            'salary', 999999,
            'stamp', stamp_value
        ) || assignment.status_patch
        FROM (
            SELECT job_old AS job_code, CURRENT_DATE - 10 AS eff_date,
                   department_old AS dept_code, jobhistory_active_patch AS status_patch
            UNION ALL
            SELECT job_new, CURRENT_DATE, department_new, jobhistory_active_patch
            UNION ALL
            SELECT job_old, CURRENT_DATE - 1, department_old, jobhistory_inactive_patch
            UNION ALL
            SELECT job_old, CURRENT_DATE + 1, department_old, jobhistory_active_patch
        ) AS assignment
    LOOP
        jobhistory_record := jobhistory_template || employee_record;
        EXECUTE 'INSERT INTO public.jobhistory SELECT (jsonb_populate_record(NULL::public.jobhistory, $1)).*'
            USING jobhistory_record;
    END LOOP;
END;
$$;

SELECT set_config('app.current_user', current_setting('s3_dba01.test_user'), TRUE);
SET LOCAL ROLE authenticated;

DO $$
DECLARE
    active_employee TEXT := current_setting('s3_dba01.active_employee');
    no_history_employee TEXT := current_setting('s3_dba01.no_history_employee');
    inactive_employee TEXT := current_setting('s3_dba01.inactive_employee');
    employee_code_column TEXT;
    inactive_row_visible BOOLEAN;
    employee_row RECORD;
BEGIN
    SELECT * INTO employee_row
    FROM public.v_employee_current_user
    WHERE emp_no = active_employee;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'User view omitted an active employee with an applicable assignment.';
    END IF;

    IF employee_row.job_code <> current_setting('s3_dba01.expected_job')
       OR employee_row.dept_code <> current_setting('s3_dba01.expected_department') THEN
        RAISE EXCEPTION
            'User view did not select the active job row effective today or its department.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.v_employee_current_user
        WHERE emp_no = no_history_employee
          AND (job_code IS NOT NULL OR job_desc IS NOT NULL
               OR dept_code IS NOT NULL OR dept_name IS NOT NULL)
    ) OR NOT EXISTS (
        SELECT 1 FROM public.v_employee_current_user
        WHERE emp_no = no_history_employee
          AND job_code IS NULL AND job_desc IS NULL
          AND dept_code IS NULL AND dept_name IS NULL
    ) THEN
        RAISE EXCEPTION 'User view did not retain the employee without job history with empty job/department.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.v_employee_current_user WHERE emp_no = inactive_employee
    ) THEN
        RAISE EXCEPTION 'User can see an inactive employee through a view or the base table.';
    END IF;

    SELECT column_name INTO employee_code_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'employee'
      AND column_name IN ('emp_no', 'empno')
    ORDER BY CASE column_name WHEN 'emp_no' THEN 1 ELSE 2 END
    LIMIT 1;
    EXECUTE format(
        'SELECT EXISTS (SELECT 1 FROM public.employee WHERE %I = $1)',
        employee_code_column
    ) INTO inactive_row_visible USING inactive_employee;
    IF inactive_row_visible THEN
        RAISE EXCEPTION 'RLS allows a User to read an inactive employee from the base table.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.v_employee_current_admin WHERE emp_no = active_employee
    ) THEN
        RAISE EXCEPTION 'User can read the Admin employee view.';
    END IF;

    IF to_regclass('public.jobhistory_active') IS NOT NULL
       AND EXISTS (
           SELECT 1 FROM public.jobhistory_active
           WHERE empno = active_employee
       ) THEN
        RAISE EXCEPTION 'Employee Read alone incorrectly grants salary-bearing job-history access.';
    END IF;

    RAISE NOTICE 'PASS: User sees the latest eligible assignment, no-history employee, and active records only.';
END;
$$;

RESET ROLE;
SELECT set_config('app.current_user', current_setting('s3_dba01.test_admin'), TRUE);
SET LOCAL ROLE authenticated;

DO $$
DECLARE
    inactive_employee TEXT := current_setting('s3_dba01.inactive_employee');
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.v_employee_current_admin
        WHERE emp_no = inactive_employee
          AND status = 'Inactive'
          AND sep_date IS NULL
          AND stamp IS NOT NULL
    ) THEN
        RAISE EXCEPTION 'Admin view did not show inactive record Status/Stamp separately from separation date.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.v_employee_current_user
        WHERE emp_no = current_setting('s3_dba01.active_employee')
    ) THEN
        RAISE EXCEPTION 'Admin context leaked into the User-only employee view.';
    END IF;

    IF to_regclass('public.jobhistory_active') IS NOT NULL
       AND EXISTS (
           SELECT 1 FROM public.jobhistory_active
           WHERE empno = current_setting('s3_dba01.active_employee')
       ) THEN
        RAISE EXCEPTION 'Employee Read alone incorrectly grants salary-bearing job-history access to Admin.';
    END IF;

    RAISE NOTICE 'PASS: Admin sees inactive employee Status/Stamp without conflating separation date.';
END;
$$;

RESET ROLE;
SELECT set_config('app.current_user', current_setting('s3_dba01.test_superadmin'), TRUE);
SET LOCAL ROLE authenticated;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.v_employee_current_admin
        WHERE emp_no = current_setting('s3_dba01.inactive_employee')
          AND status = 'Inactive'
    ) THEN
        RAISE EXCEPTION 'Superadmin did not receive the implicit Employee Read permission.';
    END IF;

    IF to_regclass('public.jobhistory_active') IS NOT NULL
       AND NOT EXISTS (
           SELECT 1 FROM public.jobhistory_active
           WHERE empno = current_setting('s3_dba01.active_employee')
             AND salary = 999999
       ) THEN
        RAISE EXCEPTION 'Salary-bearing job-history view did not honor Superadmin access.';
    END IF;

    RAISE NOTICE 'PASS: Superadmin receives employee admin-view access.';
END;
$$;

RESET ROLE;
DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name IN ('v_employee_current_user', 'v_employee_current_admin')
          AND column_name = 'salary'
    ) THEN
        RAISE EXCEPTION 'Salary is exposed by an employee current-assignment view.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'v_employee_current_user'
          AND column_name IN ('status', 'stamp')
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'v_employee_current_admin'
          AND column_name = 'status'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'v_employee_current_admin'
          AND column_name = 'stamp'
    ) THEN
        RAISE EXCEPTION 'User/Admin employee-view Status/Stamp projections are incorrect.';
    END IF;

    IF has_column_privilege('authenticated', 'public.jobhistory', 'salary', 'SELECT') THEN
        RAISE EXCEPTION 'Authenticated users retain direct SELECT permission on jobhistory.salary.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_class
        WHERE oid IN (
            'public.v_employee_current_user'::regclass,
            'public.v_employee_current_admin'::regclass
        )
        GROUP BY relnamespace
        HAVING bool_and(reloptions @> ARRAY['security_invoker=true'])
    ) THEN
        RAISE EXCEPTION 'Employee current views must use security_invoker.';
    END IF;

    IF to_regclass('public.jobhistory_active') IS NOT NULL
       AND has_table_privilege('anon', 'public.jobhistory_active', 'SELECT') THEN
        RAISE EXCEPTION 'Anonymous access to the salary-bearing legacy jobhistory view remains enabled.';
    END IF;

    RAISE NOTICE 'PASS: Employee views are security-invoker, omit salary, and preserve role-specific projections.';
END;
$$;

ROLLBACK;
