DO $seed$
DECLARE
    department_code_column TEXT;
    department_name_column TEXT;
    job_code_column TEXT;
    job_name_column TEXT;
    employee_code_column TEXT;
    employee_last_name_column TEXT;
    employee_first_name_column TEXT;
    employee_birth_date_column TEXT;
    employee_hire_date_column TEXT;
    employee_separation_date_column TEXT;
    history_employee_column TEXT;
    history_job_column TEXT;
    history_effective_date_column TEXT;
    history_department_column TEXT;
    status_column TEXT;
    status_type TEXT;
    active_value TEXT;
    inactive_value TEXT;
    state_column_count INTEGER;
    column_spec RECORD;
    fixture RECORD;
    fixture_matches BOOLEAN;
    status_expression TEXT;
    stamp_pattern TEXT;
    stamp_column CONSTANT TEXT := 'stamp';
BEGIN
    PERFORM set_config('app.current_user', 'system', TRUE);

    IF to_regclass('public.department') IS NULL
       OR to_regclass('public.job') IS NULL
       OR to_regclass('public.employee') IS NULL
       OR to_regclass('public.jobhistory') IS NULL THEN
        RAISE EXCEPTION 'S3-DBA-05 requires department, job, employee, and jobhistory tables.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM pg_class AS relation
        JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
        WHERE namespace.nspname = 'public'
          AND relation.relname IN ('department', 'job', 'employee', 'jobhistory')
          AND NOT relation.relrowsecurity
    ) THEN
        RAISE EXCEPTION 'S3-DBA-05 requires Row Level Security on all HR tables.';
    END IF;

    SELECT column_info.column_name
      INTO department_code_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'department'
       AND column_info.column_name IN ('dept_code', 'deptcode')
     ORDER BY CASE column_info.column_name WHEN 'dept_code' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO department_name_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'department'
       AND column_info.column_name IN ('dept_name', 'deptname')
     ORDER BY CASE column_info.column_name WHEN 'dept_name' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO job_code_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'job'
       AND column_info.column_name IN ('job_code', 'jobcode')
     ORDER BY CASE column_info.column_name WHEN 'job_code' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO job_name_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'job'
       AND column_info.column_name IN ('job_desc', 'jobdesc')
     ORDER BY CASE column_info.column_name WHEN 'job_desc' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO employee_code_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'employee'
       AND column_info.column_name IN ('emp_no', 'empno')
     ORDER BY CASE column_info.column_name WHEN 'emp_no' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO employee_last_name_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'employee'
       AND column_info.column_name IN ('last_name', 'lastname')
     ORDER BY CASE column_info.column_name WHEN 'last_name' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO employee_first_name_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'employee'
       AND column_info.column_name IN ('first_name', 'firstname')
     ORDER BY CASE column_info.column_name WHEN 'first_name' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO employee_birth_date_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'employee'
       AND column_info.column_name IN ('birth_date', 'birthdate')
     ORDER BY CASE column_info.column_name WHEN 'birth_date' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO employee_hire_date_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'employee'
       AND column_info.column_name IN ('hire_date', 'hiredate')
     ORDER BY CASE column_info.column_name WHEN 'hire_date' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO employee_separation_date_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'employee'
       AND column_info.column_name IN ('sep_date', 'sepdate')
     ORDER BY CASE column_info.column_name WHEN 'sep_date' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO history_employee_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'jobhistory'
       AND column_info.column_name IN ('emp_no', 'empno')
     ORDER BY CASE column_info.column_name WHEN 'emp_no' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO history_job_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'jobhistory'
       AND column_info.column_name IN ('job_code', 'jobcode')
     ORDER BY CASE column_info.column_name WHEN 'job_code' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO history_effective_date_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'jobhistory'
       AND column_info.column_name IN ('eff_date', 'effdate')
     ORDER BY CASE column_info.column_name WHEN 'eff_date' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_info.column_name
      INTO history_department_column
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'jobhistory'
       AND column_info.column_name IN ('dept_code', 'deptcode')
     ORDER BY CASE column_info.column_name WHEN 'dept_code' THEN 1 ELSE 2 END
     LIMIT 1;

    IF department_code_column IS NULL OR department_name_column IS NULL
       OR job_code_column IS NULL OR job_name_column IS NULL
       OR employee_code_column IS NULL OR employee_last_name_column IS NULL
       OR employee_first_name_column IS NULL OR employee_birth_date_column IS NULL
       OR employee_hire_date_column IS NULL OR employee_separation_date_column IS NULL
       OR history_employee_column IS NULL OR history_job_column IS NULL
       OR history_effective_date_column IS NULL OR history_department_column IS NULL
       OR NOT EXISTS (
           SELECT 1 FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'gender'
       )
       OR NOT EXISTS (
           SELECT 1 FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = 'salary'
       )
       OR NOT EXISTS (
           SELECT 1 FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'department' AND column_name = stamp_column
       )
       OR NOT EXISTS (
           SELECT 1 FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'job' AND column_name = stamp_column
       )
       OR NOT EXISTS (
           SELECT 1 FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = stamp_column
       )
       OR NOT EXISTS (
           SELECT 1 FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = stamp_column
       ) THEN
        RAISE EXCEPTION 'S3-DBA-05 could not identify the required HR columns.';
    END IF;

    SELECT column_info.column_name, column_info.data_type
      INTO status_column, status_type
      FROM information_schema.columns AS column_info
     WHERE column_info.table_schema = 'public'
       AND column_info.table_name = 'department'
       AND column_info.column_name IN ('status', 'is_deleted')
     ORDER BY CASE column_info.column_name WHEN 'status' THEN 1 ELSE 2 END
     LIMIT 1;

    IF status_column = 'status'
       AND status_type IN ('character varying', 'character', 'text') THEN
        active_value := quote_literal('Active');
        inactive_value := quote_literal('Inactive');
    ELSIF status_column = 'is_deleted' AND status_type = 'boolean' THEN
        active_value := 'FALSE';
        inactive_value := 'TRUE';
    ELSE
        RAISE EXCEPTION 'S3-DBA-05 requires a supported status or boolean is_deleted column.';
    END IF;

    FOR column_spec IN
        SELECT table_name
        FROM (VALUES ('job'), ('employee'), ('jobhistory')) AS tables(table_name)
    LOOP
        SELECT count(*)::INTEGER
          INTO state_column_count
          FROM information_schema.columns
         WHERE table_schema = 'public'
           AND table_name = column_spec.table_name
           AND column_name IN ('status', 'is_deleted');

        IF state_column_count <> 1
           OR NOT EXISTS (
               SELECT 1
                 FROM information_schema.columns
                WHERE table_schema = 'public'
                  AND table_name = column_spec.table_name
                  AND column_name = status_column
           ) THEN
            RAISE EXCEPTION
                'S3-DBA-05 requires the same single status column convention on public.%.',
                column_spec.table_name;
        END IF;
    END LOOP;

    FOR column_spec IN
        SELECT *
        FROM (VALUES
            ('department', department_code_column),
            ('job', job_code_column),
            ('employee', employee_code_column),
            ('jobhistory', history_department_column),
            ('jobhistory', history_job_column)
        ) AS required(table_name, column_name)
    LOOP
        SELECT column_info.data_type,
               column_info.character_maximum_length
          INTO status_type, state_column_count
          FROM information_schema.columns AS column_info
         WHERE column_info.table_schema = 'public'
           AND column_info.table_name = column_spec.table_name
           AND column_info.column_name = column_spec.column_name;

        IF status_type NOT IN ('character varying', 'character', 'text')
           OR (state_column_count IS NOT NULL AND state_column_count < 5) THEN
            RAISE EXCEPTION
                'Apply the S3-DBA-05 code-width migration before seeding; public.%.% must hold 5 characters.',
                column_spec.table_name,
                column_spec.column_name;
        END IF;
    END LOOP;

    FOR fixture IN
        SELECT *
        FROM (VALUES
            ('D-001', 'Engineering', FALSE),
            ('D-002', 'Sales', FALSE),
            ('D-003', 'Human Resources', FALSE),
            ('D-004', 'Finance', TRUE)
        ) AS expected(code, name, is_inactive)
    LOOP
        status_expression := CASE WHEN fixture.is_inactive THEN inactive_value ELSE active_value END;
        stamp_pattern := CASE
            WHEN fixture.is_inactive THEN '^DELETED '
            ELSE '^CREATED '
        END || '[A-Za-z0-9_.-]+ [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{1,2}:[0-9]{2} (AM|PM)$';

        EXECUTE format(
            'INSERT INTO public.department (%I, %I, %I) '
            'VALUES ($1, $2, %s) ON CONFLICT (%I) DO NOTHING',
            department_code_column,
            department_name_column,
            status_column,
            active_value,
            department_code_column
        )
        USING fixture.code, fixture.name;

        IF fixture.is_inactive THEN
            EXECUTE format(
                'UPDATE public.department SET %I = %s '
                'WHERE %I = $1 AND %I = %s',
                status_column,
                inactive_value,
                department_code_column,
                status_column,
                active_value
            )
            USING fixture.code;
        END IF;

        EXECUTE format(
            'SELECT EXISTS (SELECT 1 FROM public.department '
            'WHERE %I = $1 AND %I = $2 AND %I = %s AND %I ~ $3)',
            department_code_column,
            department_name_column,
            status_column,
            status_expression,
            stamp_column
        )
        INTO fixture_matches
        USING fixture.code, fixture.name, stamp_pattern;
        IF NOT fixture_matches THEN
            RAISE EXCEPTION
                'Existing department key % conflicts with the fictional HR demo data.',
                fixture.code;
        END IF;
    END LOOP;

    FOR fixture IN
        SELECT *
        FROM (VALUES
            ('J-001', 'Software Engineer', FALSE),
            ('J-002', 'Sales Manager', FALSE),
            ('J-003', 'HR Specialist', FALSE),
            ('J-004', 'Accountant', TRUE)
        ) AS expected(code, name, is_inactive)
    LOOP
        status_expression := CASE WHEN fixture.is_inactive THEN inactive_value ELSE active_value END;
        stamp_pattern := CASE
            WHEN fixture.is_inactive THEN '^DELETED '
            ELSE '^CREATED '
        END || '[A-Za-z0-9_.-]+ [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{1,2}:[0-9]{2} (AM|PM)$';

        EXECUTE format(
            'INSERT INTO public.job (%I, %I, %I) '
            'VALUES ($1, $2, %s) ON CONFLICT (%I) DO NOTHING',
            job_code_column,
            job_name_column,
            status_column,
            active_value,
            job_code_column
        )
        USING fixture.code, fixture.name;

        IF fixture.is_inactive THEN
            EXECUTE format(
                'UPDATE public.job SET %I = %s '
                'WHERE %I = $1 AND %I = %s',
                status_column,
                inactive_value,
                job_code_column,
                status_column,
                active_value
            )
            USING fixture.code;
        END IF;

        EXECUTE format(
            'SELECT EXISTS (SELECT 1 FROM public.job '
            'WHERE %I = $1 AND %I = $2 AND %I = %s AND %I ~ $3)',
            job_code_column,
            job_name_column,
            status_column,
            status_expression,
            stamp_column
        )
        INTO fixture_matches
        USING fixture.code, fixture.name, stamp_pattern;
        IF NOT fixture_matches THEN
            RAISE EXCEPTION
                'Existing job key % conflicts with the fictional HR demo data.',
                fixture.code;
        END IF;
    END LOOP;

    FOR fixture IN
        SELECT *
        FROM (VALUES
            ('E-001', 'Santos', 'Maria', 'F', DATE '1990-05-12', DATE '2020-03-01', NULL::DATE, FALSE),
            ('E-002', 'Reyes', 'Juan', 'M', DATE '1988-11-03', DATE '2019-07-15', NULL::DATE, FALSE),
            ('E-003', 'Cruz', 'Ana', 'F', DATE '1995-02-20', DATE '2021-01-10', NULL::DATE, FALSE),
            ('E-004', 'Garcia', 'Pedro', 'M', DATE '1985-08-30', DATE '2018-05-01', DATE '2025-12-31', TRUE)
        ) AS expected(code, last_name, first_name, gender, birth_date, hire_date, separation_date, is_inactive)
    LOOP
        status_expression := CASE WHEN fixture.is_inactive THEN inactive_value ELSE active_value END;
        stamp_pattern := CASE
            WHEN fixture.is_inactive THEN '^DELETED '
            ELSE '^CREATED '
        END || '[A-Za-z0-9_.-]+ [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{1,2}:[0-9]{2} (AM|PM)$';

        EXECUTE format(
            'INSERT INTO public.employee (%I, %I, %I, gender, %I, %I, %I, %I) '
            'VALUES ($1, $2, $3, $4, $5, $6, $7, %s) '
            'ON CONFLICT (%I) DO NOTHING',
            employee_code_column,
            employee_last_name_column,
            employee_first_name_column,
            employee_birth_date_column,
            employee_hire_date_column,
            employee_separation_date_column,
            status_column,
            active_value,
            employee_code_column
        )
        USING fixture.code,
              fixture.last_name,
              fixture.first_name,
              fixture.gender,
              fixture.birth_date,
              fixture.hire_date,
              fixture.separation_date;

        IF fixture.is_inactive THEN
            EXECUTE format(
                'UPDATE public.employee SET %I = %s '
                'WHERE %I = $1 AND %I = %s',
                status_column,
                inactive_value,
                employee_code_column,
                status_column,
                active_value
            )
            USING fixture.code;
        END IF;

        EXECUTE format(
            'SELECT EXISTS (SELECT 1 FROM public.employee '
            'WHERE %I = $1 AND %I = $2 AND %I = $3 AND gender = $4 '
            'AND %I = $5 AND %I = $6 AND %I IS NOT DISTINCT FROM $7 '
            'AND %I = %s AND %I ~ $8)',
            employee_code_column,
            employee_last_name_column,
            employee_first_name_column,
            employee_birth_date_column,
            employee_hire_date_column,
            employee_separation_date_column,
            status_column,
            status_expression,
            stamp_column
        )
        INTO fixture_matches
        USING fixture.code,
              fixture.last_name,
              fixture.first_name,
              fixture.gender,
              fixture.birth_date,
              fixture.hire_date,
              fixture.separation_date,
              stamp_pattern;
        IF NOT fixture_matches THEN
            RAISE EXCEPTION
                'Existing employee key % conflicts with the fictional HR demo data.',
                fixture.code;
        END IF;
    END LOOP;

    FOR fixture IN
        SELECT *
        FROM (VALUES
            ('E-001', 'J-001', DATE '2020-03-01', 45000.00::NUMERIC, 'D-001'),
            ('E-001', 'J-001', DATE '2023-01-01', 52000.00::NUMERIC, 'D-001'),
            ('E-002', 'J-002', DATE '2019-07-15', 68000.00::NUMERIC, 'D-002'),
            ('E-003', 'J-003', DATE '2021-01-10', 54000.00::NUMERIC, 'D-003')
        ) AS expected(employee_code, job_code, effective_date, salary_amount, department_code)
    LOOP
        status_expression := active_value;

        EXECUTE format(
            'INSERT INTO public.jobhistory (%I, %I, %I, salary, %I, %I) '
            'SELECT $1, $2, $3, $4, $5, %s '
            'WHERE NOT EXISTS (SELECT 1 FROM public.jobhistory '
            'WHERE %I = $1 AND %I = $2 AND %I = $3) '
            'ON CONFLICT (%I, %I, %I) DO NOTHING',
            history_employee_column,
            history_job_column,
            history_effective_date_column,
            history_department_column,
            status_column,
            active_value,
            history_employee_column,
            history_job_column,
            history_effective_date_column,
            history_employee_column,
            history_job_column,
            history_effective_date_column
        )
        USING fixture.employee_code,
              fixture.job_code,
              fixture.effective_date,
              fixture.salary_amount,
              fixture.department_code;

        EXECUTE format(
            'SELECT EXISTS (SELECT 1 FROM public.jobhistory '
            'WHERE %I = $1 AND %I = $2 AND %I = $3 AND salary = $4 '
            'AND %I = $5 AND %I = %s AND %I ~ $6)',
            history_employee_column,
            history_job_column,
            history_effective_date_column,
            history_department_column,
            status_column,
            status_expression,
            stamp_column
        )
        INTO fixture_matches
        USING fixture.employee_code,
              fixture.job_code,
              fixture.effective_date,
              fixture.salary_amount,
              fixture.department_code,
              '^CREATED [A-Za-z0-9_.-]+ [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{1,2}:[0-9]{2} (AM|PM)$';
        IF NOT fixture_matches THEN
            RAISE EXCEPTION
                'Existing job-history key % / % / % conflicts with the fictional HR demo data.',
                fixture.employee_code,
                fixture.job_code,
                fixture.effective_date;
        END IF;
    END LOOP;
END;
$seed$;
