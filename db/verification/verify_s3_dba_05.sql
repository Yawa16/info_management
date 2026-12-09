WITH expected_department (code, name, is_inactive) AS (
    VALUES
        ('D-001', 'Engineering', FALSE),
        ('D-002', 'Sales', FALSE),
        ('D-003', 'Human Resources', FALSE),
        ('D-004', 'Finance', TRUE)
),
actual_department AS (
    SELECT COALESCE(row_data ->> 'dept_code', row_data ->> 'deptcode') AS code,
           COALESCE(row_data ->> 'dept_name', row_data ->> 'deptname') AS name,
           CASE
               WHEN row_data ? 'status' THEN row_data ->> 'status' = 'Active'
               WHEN row_data ? 'is_deleted'
                   THEN NOT COALESCE((row_data ->> 'is_deleted')::BOOLEAN, FALSE)
               ELSE FALSE
           END AS is_active,
           row_data ->> 'stamp' AS stamp
    FROM (
        SELECT to_jsonb(department) AS row_data
        FROM public.department AS department
    ) AS department_rows
),
expected_job (code, name, is_inactive) AS (
    VALUES
        ('J-001', 'Software Engineer', FALSE),
        ('J-002', 'Sales Manager', FALSE),
        ('J-003', 'HR Specialist', FALSE),
        ('J-004', 'Accountant', TRUE)
),
actual_job AS (
    SELECT COALESCE(row_data ->> 'job_code', row_data ->> 'jobcode') AS code,
           COALESCE(row_data ->> 'job_desc', row_data ->> 'jobdesc') AS name,
           CASE
               WHEN row_data ? 'status' THEN row_data ->> 'status' = 'Active'
               WHEN row_data ? 'is_deleted'
                   THEN NOT COALESCE((row_data ->> 'is_deleted')::BOOLEAN, FALSE)
               ELSE FALSE
           END AS is_active,
           row_data ->> 'stamp' AS stamp
    FROM (
        SELECT to_jsonb(job) AS row_data
        FROM public.job AS job
    ) AS job_rows
),
expected_employee (
    code, last_name, first_name, gender, birth_date, hire_date,
    separation_date, is_inactive
) AS (
    VALUES
        ('E-001', 'Santos', 'Maria', 'F', '1990-05-12', '2020-03-01', NULL::TEXT, FALSE),
        ('E-002', 'Reyes', 'Juan', 'M', '1988-11-03', '2019-07-15', NULL::TEXT, FALSE),
        ('E-003', 'Cruz', 'Ana', 'F', '1995-02-20', '2021-01-10', NULL::TEXT, FALSE),
        ('E-004', 'Garcia', 'Pedro', 'M', '1985-08-30', '2018-05-01', '2025-12-31', TRUE)
),
actual_employee AS (
    SELECT COALESCE(row_data ->> 'emp_no', row_data ->> 'empno') AS code,
           COALESCE(row_data ->> 'last_name', row_data ->> 'lastname') AS last_name,
           COALESCE(row_data ->> 'first_name', row_data ->> 'firstname') AS first_name,
           row_data ->> 'gender' AS gender,
           COALESCE(row_data ->> 'birth_date', row_data ->> 'birthdate') AS birth_date,
           COALESCE(row_data ->> 'hire_date', row_data ->> 'hiredate') AS hire_date,
           COALESCE(row_data ->> 'sep_date', row_data ->> 'sepdate') AS separation_date,
           CASE
               WHEN row_data ? 'status' THEN row_data ->> 'status' = 'Active'
               WHEN row_data ? 'is_deleted'
                   THEN NOT COALESCE((row_data ->> 'is_deleted')::BOOLEAN, FALSE)
               ELSE FALSE
           END AS is_active,
           row_data ->> 'stamp' AS stamp
    FROM (
        SELECT to_jsonb(employee) AS row_data
        FROM public.employee AS employee
    ) AS employee_rows
),
expected_history (employee_code, job_code, effective_date, salary, department_code) AS (
    VALUES
        ('E-001', 'J-001', '2020-03-01', 45000.00::NUMERIC, 'D-001'),
        ('E-001', 'J-001', '2023-01-01', 52000.00::NUMERIC, 'D-001'),
        ('E-002', 'J-002', '2019-07-15', 68000.00::NUMERIC, 'D-002'),
        ('E-003', 'J-003', '2021-01-10', 54000.00::NUMERIC, 'D-003')
),
actual_history AS (
    SELECT COALESCE(row_data ->> 'emp_no', row_data ->> 'empno') AS employee_code,
           COALESCE(row_data ->> 'job_code', row_data ->> 'jobcode') AS job_code,
           COALESCE(row_data ->> 'eff_date', row_data ->> 'effdate') AS effective_date,
           (row_data ->> 'salary')::NUMERIC AS salary,
           COALESCE(row_data ->> 'dept_code', row_data ->> 'deptcode') AS department_code,
           CASE
               WHEN row_data ? 'status' THEN row_data ->> 'status' = 'Active'
               WHEN row_data ? 'is_deleted'
                   THEN NOT COALESCE((row_data ->> 'is_deleted')::BOOLEAN, FALSE)
               ELSE FALSE
           END AS is_active,
           row_data ->> 'stamp' AS stamp
    FROM (
        SELECT to_jsonb(jobhistory) AS row_data
        FROM public.jobhistory AS jobhistory
    ) AS history_rows
),
checks AS (
    SELECT 'department ' || expected.code AS check_name,
           COALESCE(
               actual.name = expected.name
               AND actual.is_active = NOT expected.is_inactive
               AND actual.stamp ~ (
                   CASE WHEN expected.is_inactive THEN '^DELETED ' ELSE '^CREATED ' END
                   || '[A-Za-z0-9_.-]+ [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{1,2}:[0-9]{2} (AM|PM)$'
               ),
               FALSE
           ) AS passed
    FROM expected_department AS expected
    LEFT JOIN actual_department AS actual USING (code)

    UNION ALL

    SELECT 'job ' || expected.code AS check_name,
           COALESCE(
               actual.name = expected.name
               AND actual.is_active = NOT expected.is_inactive
               AND actual.stamp ~ (
                   CASE WHEN expected.is_inactive THEN '^DELETED ' ELSE '^CREATED ' END
                   || '[A-Za-z0-9_.-]+ [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{1,2}:[0-9]{2} (AM|PM)$'
               ),
               FALSE
           ) AS passed
    FROM expected_job AS expected
    LEFT JOIN actual_job AS actual USING (code)

    UNION ALL

    SELECT 'employee ' || expected.code AS check_name,
           COALESCE(
               actual.last_name = expected.last_name
               AND actual.first_name = expected.first_name
               AND actual.gender = expected.gender
               AND actual.birth_date = expected.birth_date
               AND actual.hire_date = expected.hire_date
               AND actual.separation_date IS NOT DISTINCT FROM expected.separation_date
               AND actual.is_active = NOT expected.is_inactive
               AND actual.stamp ~ (
                   CASE WHEN expected.is_inactive THEN '^DELETED ' ELSE '^CREATED ' END
                   || '[A-Za-z0-9_.-]+ [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{1,2}:[0-9]{2} (AM|PM)$'
               ),
               FALSE
           ) AS passed
    FROM expected_employee AS expected
    LEFT JOIN actual_employee AS actual USING (code)

    UNION ALL

    SELECT 'job history ' || expected.employee_code || ' ' || expected.effective_date AS check_name,
           COALESCE(
               actual.job_code = expected.job_code
               AND actual.effective_date = expected.effective_date
               AND actual.salary = expected.salary
               AND actual.department_code = expected.department_code
               AND actual.is_active
               AND actual.stamp ~ '^CREATED [A-Za-z0-9_.-]+ [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{1,2}:[0-9]{2} (AM|PM)$',
               FALSE
           ) AS passed
    FROM expected_history AS expected
    LEFT JOIN actual_history AS actual
      ON actual.employee_code = expected.employee_code
     AND actual.job_code = expected.job_code
     AND actual.effective_date = expected.effective_date

    UNION ALL

    SELECT 'E-001 job history dates are ordered',
           ARRAY(
               SELECT history.effective_date
               FROM actual_history AS history
               WHERE history.employee_code = 'E-001'
                 AND history.is_active
               ORDER BY history.effective_date
           ) = ARRAY['2020-03-01', '2023-01-01']

    UNION ALL

    SELECT 'E-004 separation and inactive status are separate facts',
           COALESCE(
               employee.separation_date = '2025-12-31'
               AND NOT employee.is_active,
               FALSE
           )
    FROM actual_employee AS employee
    WHERE employee.code = 'E-004'

    UNION ALL

    SELECT 'no E-004 job-history rows',
           NOT EXISTS (
               SELECT 1
               FROM actual_history
               WHERE employee_code = 'E-004'
           )

    UNION ALL

    SELECT 'active demo job-history effective dates are unique',
           NOT EXISTS (
               SELECT 1
               FROM actual_history
               WHERE employee_code IN ('E-001', 'E-002', 'E-003')
                 AND is_active
               GROUP BY employee_code, effective_date
               HAVING COUNT(*) > 1
           )

    UNION ALL

    SELECT 'S3-DBA-02 active employee/effective-date uniqueness exists',
           COALESCE((
               SELECT index_row.indisunique AND index_row.indpred IS NOT NULL
               FROM pg_index AS index_row
               WHERE index_row.indexrelid =
                     to_regclass('public.jobhistory_active_employee_effective_date_uidx')
                 AND index_row.indrelid = 'public.jobhistory'::REGCLASS
           ), FALSE)

    UNION ALL

    SELECT 'S3-DBA-03 nullable, unique employee link has restrictive foreign key',
           COALESCE((
               SELECT column_info.is_nullable = 'YES'
               FROM information_schema.columns AS column_info
               WHERE column_info.table_schema = 'public'
                 AND column_info.table_name = 'profiles'
                 AND column_info.column_name = 'empno'
           ), FALSE)
           AND EXISTS (
               SELECT 1
               FROM pg_constraint AS constraint_row
               WHERE constraint_row.conrelid = 'public.profiles'::REGCLASS
                 AND constraint_row.conname = 'profiles_empno_key'
                 AND constraint_row.contype = 'u'
           )
           AND EXISTS (
               SELECT 1
               FROM pg_constraint AS constraint_row
               WHERE constraint_row.conrelid = 'public.profiles'::REGCLASS
                 AND constraint_row.conname = 'profiles_empno_fkey'
                 AND constraint_row.contype = 'f'
                 AND constraint_row.confrelid = 'public.employee'::REGCLASS
                 AND constraint_row.confdeltype = 'r'
           )

    UNION ALL

    SELECT 'RLS remains enabled on profiles',
           COALESCE((
               SELECT relation.relrowsecurity
               FROM pg_class AS relation
               WHERE relation.oid = 'public.profiles'::REGCLASS
           ), FALSE)

    UNION ALL

    SELECT 'employee/job/department foreign keys exist',
           COUNT(DISTINCT constraint_row.confrelid) = 3
    FROM pg_constraint AS constraint_row
    WHERE constraint_row.conrelid = 'public.jobhistory'::REGCLASS
      AND constraint_row.contype = 'f'
      AND constraint_row.confrelid = ANY(ARRAY[
          'public.employee'::REGCLASS,
          'public.job'::REGCLASS,
          'public.department'::REGCLASS
      ])

    UNION ALL

    SELECT 'RLS remains enabled on HR tables',
           BOOL_AND(relation.relrowsecurity)
    FROM pg_class AS relation
    WHERE relation.oid = ANY(ARRAY[
        'public.department'::REGCLASS,
        'public.job'::REGCLASS,
        'public.employee'::REGCLASS,
        'public.jobhistory'::REGCLASS
    ])
)
SELECT check_name, passed
FROM checks
ORDER BY check_name;
