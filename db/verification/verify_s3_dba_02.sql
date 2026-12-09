-- Rollback-only verification for S3-DBA-02.
-- Run only against an approved Development database after applying the migration.
BEGIN;

DO $$
DECLARE
    jobhistory_oid REGCLASS := to_regclass('public.jobhistory');
    employee_column TEXT;
    job_column TEXT;
    effective_date_column TEXT;
    salary_column TEXT;
    department_column TEXT;
    active_column TEXT;
    active_column_type TEXT;
    stamp_column TEXT;
    employee_parent_column TEXT;
    job_parent_column TEXT;
    department_parent_column TEXT;
    active_value TEXT;
    inactive_value TEXT;
    update_active_sql TEXT;
    employee_value TEXT;
    first_job_value TEXT;
    second_job_value TEXT;
    department_value TEXT;
    missing_value TEXT;
    missing_value_length INTEGER;
    test_date DATE := CURRENT_DATE + 10000;
    active_duplicate_rejected BOOLEAN := FALSE;
    restore_duplicate_rejected BOOLEAN := FALSE;
    validation_message TEXT;
    null_date_rejected BOOLEAN := FALSE;
    negative_salary_rejected BOOLEAN := FALSE;
    employee_fk_rejected BOOLEAN := FALSE;
    job_fk_rejected BOOLEAN := FALSE;
    department_fk_rejected BOOLEAN := FALSE;
    index_is_unique BOOLEAN;
    duplicate_trigger_is_secdef BOOLEAN;
    trigger_owner_bypasses_rls BOOLEAN;
    foreign_key_count INTEGER;
    rls_enabled BOOLEAN;
    candidate_date_in_use BOOLEAN;
    insert_sql TEXT;
BEGIN
    IF jobhistory_oid IS NULL THEN
        RAISE EXCEPTION 'Verification requires public.jobhistory.';
    END IF;

    SELECT column_name
      INTO employee_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'jobhistory'
       AND column_name IN ('emp_no', 'empno')
     ORDER BY CASE column_name WHEN 'emp_no' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_name
      INTO job_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'jobhistory'
       AND column_name IN ('job_code', 'jobcode')
     ORDER BY CASE column_name WHEN 'job_code' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_name
      INTO effective_date_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'jobhistory'
       AND column_name IN ('eff_date', 'effdate', 'effDate')
     ORDER BY CASE column_name
         WHEN 'eff_date' THEN 1
         WHEN 'effdate' THEN 2
         ELSE 3
     END
     LIMIT 1;
    SELECT column_name
      INTO salary_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'jobhistory'
       AND column_name = 'salary';
    SELECT column_name
      INTO department_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'jobhistory'
       AND column_name IN ('dept_code', 'deptcode')
     ORDER BY CASE column_name WHEN 'dept_code' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_name, data_type
      INTO active_column, active_column_type
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'jobhistory'
       AND column_name IN ('status', 'is_deleted')
     ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_name
      INTO stamp_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'jobhistory'
       AND column_name = 'stamp';

    IF employee_column IS NULL OR job_column IS NULL
       OR effective_date_column IS NULL OR salary_column IS NULL
       OR department_column IS NULL OR active_column IS NULL
       OR stamp_column IS NULL THEN
        RAISE EXCEPTION 'Verification could not identify required job-history columns.';
    END IF;

    SELECT column_name
      INTO employee_parent_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'employee'
       AND column_name IN ('emp_no', 'empno')
     ORDER BY CASE column_name WHEN 'emp_no' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_name
      INTO job_parent_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'job'
       AND column_name IN ('job_code', 'jobcode')
     ORDER BY CASE column_name WHEN 'job_code' THEN 1 ELSE 2 END
     LIMIT 1;
    SELECT column_name
      INTO department_parent_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'department'
       AND column_name IN ('dept_code', 'deptcode')
     ORDER BY CASE column_name WHEN 'dept_code' THEN 1 ELSE 2 END
     LIMIT 1;
    IF employee_parent_column IS NULL OR job_parent_column IS NULL
       OR department_parent_column IS NULL THEN
        RAISE EXCEPTION 'Verification could not identify employee, job, and department keys.';
    END IF;

    IF active_column = 'status' THEN
        active_value := quote_literal('Active');
        inactive_value := quote_literal('Inactive');
        update_active_sql := format('UPDATE public.jobhistory SET %I = %L', active_column, 'Active');
    ELSIF active_column_type = 'boolean' THEN
        active_value := 'FALSE';
        inactive_value := 'TRUE';
        update_active_sql := format('UPDATE public.jobhistory SET %I = FALSE', active_column);
    ELSE
        RAISE EXCEPTION 'Verification found an unsupported job-history active-state column.';
    END IF;

    SELECT relrowsecurity
      INTO rls_enabled
      FROM pg_class
     WHERE oid = jobhistory_oid;
    IF NOT rls_enabled THEN
        RAISE EXCEPTION 'Row Level Security is not enabled on public.jobhistory.';
    END IF;

    SELECT index_row.indisunique
      INTO index_is_unique
      FROM pg_index AS index_row
     WHERE index_row.indexrelid =
           to_regclass('public.jobhistory_active_employee_effective_date_uidx');
    IF index_is_unique IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'The active employee/effective-date unique index is missing.';
    END IF;

    SELECT function_row.prosecdef,
           owner_role.rolsuper OR owner_role.rolbypassrls
               OR (function_row.proowner = relation_row.relowner
                   AND NOT relation_row.relforcerowsecurity)
      INTO duplicate_trigger_is_secdef, trigger_owner_bypasses_rls
      FROM pg_proc AS function_row
      JOIN pg_roles AS owner_role ON owner_role.oid = function_row.proowner
      JOIN pg_class AS relation_row ON relation_row.oid = jobhistory_oid
     WHERE function_row.oid =
           to_regprocedure('public.reject_duplicate_active_jobhistory_date()');
    IF duplicate_trigger_is_secdef IS DISTINCT FROM TRUE
       OR trigger_owner_bypasses_rls IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'The duplicate-message trigger must run with a role that can inspect rows protected by RLS.';
    END IF;

    SELECT count(*)::INTEGER
      INTO foreign_key_count
      FROM pg_constraint AS constraint_row
     WHERE constraint_row.conrelid = jobhistory_oid
       AND constraint_row.contype = 'f'
       AND constraint_row.confrelid IN (
           to_regclass('public.employee'),
           to_regclass('public.job'),
           to_regclass('public.department')
       );
    IF foreign_key_count < 3 THEN
        RAISE EXCEPTION 'Employee, Job, and Department foreign keys are not all present.';
    END IF;

    IF EXISTS (
        SELECT 1
          FROM information_schema.columns
         WHERE table_schema = 'public'
           AND table_name = 'jobhistory'
           AND column_name = effective_date_column
           AND is_nullable <> 'NO'
    ) THEN
        RAISE EXCEPTION 'The job-history effective date is nullable.';
    END IF;

    EXECUTE format(
        'SELECT %I FROM public.employee ORDER BY 1 LIMIT 1',
        employee_parent_column
    )
    INTO employee_value;
    EXECUTE format(
        'SELECT %I FROM public.job ORDER BY 1 LIMIT 1',
        job_parent_column
    )
    INTO first_job_value;
    EXECUTE format(
        'SELECT %I FROM public.job WHERE %I <> $1 ORDER BY %I LIMIT 1',
        job_parent_column,
        job_parent_column,
        job_parent_column
    )
    INTO second_job_value
    USING first_job_value;

    EXECUTE format(
        'SELECT %I FROM public.department ORDER BY 1 LIMIT 1',
        department_parent_column
    )
    INTO department_value;

    IF employee_value IS NULL OR first_job_value IS NULL
       OR second_job_value IS NULL OR department_value IS NULL THEN
        RAISE EXCEPTION
            'Verification requires one employee, two distinct jobs, and one department.';
    END IF;

    insert_sql := format(
        'INSERT INTO public.jobhistory (%I, %I, %I, %I, %I, %I, %I) '
        'VALUES ($1, $2, $3, $4, $5, %s, $6)',
        employee_column,
        job_column,
        effective_date_column,
        salary_column,
        department_column,
        active_column,
        stamp_column,
        active_value
    );

    LOOP
        EXECUTE format(
            'SELECT EXISTS (SELECT 1 FROM public.jobhistory WHERE %I = $1 AND %I = ANY($2))',
            employee_column,
            effective_date_column
        )
        INTO candidate_date_in_use
        USING employee_value, ARRAY[
            test_date,
            test_date + 1,
            test_date + 2,
            test_date + 3,
            test_date + 4
        ];
        EXIT WHEN NOT candidate_date_in_use;
        test_date := test_date + 10;
    END LOOP;

    EXECUTE insert_sql USING employee_value, first_job_value, test_date, 0, department_value, 'S3-DBA-02 verification';

    BEGIN
        EXECUTE insert_sql USING employee_value, second_job_value, test_date, 0, department_value, 'S3-DBA-02 verification';
        RAISE EXCEPTION 'A second active entry for the same employee/date was accepted.';
    EXCEPTION
        WHEN unique_violation THEN
            GET STACKED DIAGNOSTICS validation_message = MESSAGE_TEXT;
            IF validation_message <>
               'An active job-history entry already exists for this employee and effective date.' THEN
                RAISE EXCEPTION 'Duplicate insert returned an unclear validation message: %', validation_message;
            END IF;
            active_duplicate_rejected := TRUE;
    END;

    EXECUTE format(
        'INSERT INTO public.jobhistory (%I, %I, %I, %I, %I, %I, %I) '
        'VALUES ($1, $2, $3, 0, $4, %s, $5)',
        employee_column,
        job_column,
        effective_date_column,
        salary_column,
        department_column,
        active_column,
        stamp_column,
        inactive_value
    )
    USING employee_value, first_job_value, test_date + 1, department_value, 'S3-DBA-02 verification';

    EXECUTE insert_sql USING employee_value, second_job_value, test_date + 1, 0, department_value, 'S3-DBA-02 verification';

    BEGIN
        EXECUTE format(
            '%s WHERE %I = $1 AND %I = $2 AND %I = $3',
            update_active_sql,
            employee_column,
            job_column,
            effective_date_column
        )
        USING employee_value, first_job_value, test_date + 1;
        RAISE EXCEPTION 'Restoring a colliding job-history entry was accepted.';
    EXCEPTION
        WHEN unique_violation THEN
            GET STACKED DIAGNOSTICS validation_message = MESSAGE_TEXT;
            IF validation_message <>
               'An active job-history entry already exists for this employee and effective date.' THEN
                RAISE EXCEPTION 'Conflicting restore returned an unclear validation message: %', validation_message;
            END IF;
            restore_duplicate_rejected := TRUE;
    END;

    BEGIN
        EXECUTE insert_sql USING employee_value, first_job_value, NULL::DATE, 0, department_value, 'S3-DBA-02 verification';
        RAISE EXCEPTION 'A NULL effective date was accepted.';
    EXCEPTION
        WHEN not_null_violation THEN
            null_date_rejected := TRUE;
    END;

    BEGIN
        EXECUTE insert_sql USING employee_value, first_job_value, test_date + 2, -1, department_value, 'S3-DBA-02 verification';
        RAISE EXCEPTION 'A negative salary was accepted.';
    EXCEPTION
        WHEN check_violation THEN
            negative_salary_rejected := TRUE;
    END;

    SELECT coalesce(character_maximum_length, 12)
      INTO missing_value_length
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'employee'
       AND column_name = employee_parent_column;
    missing_value := substr(md5(random()::TEXT), 1, missing_value_length);
    LOOP
        EXECUTE format(
            'SELECT EXISTS (SELECT 1 FROM public.employee WHERE %I = $1)',
            employee_parent_column
        )
        INTO candidate_date_in_use
        USING missing_value;
        EXIT WHEN NOT candidate_date_in_use;
        missing_value := substr(md5(random()::TEXT), 1, missing_value_length);
    END LOOP;
    BEGIN
        EXECUTE insert_sql USING missing_value, first_job_value, test_date + 2, 0, department_value, 'S3-DBA-02 verification';
        RAISE EXCEPTION 'A job-history row with an invalid employee was accepted.';
    EXCEPTION
        WHEN foreign_key_violation THEN
            employee_fk_rejected := TRUE;
    END;

    SELECT coalesce(character_maximum_length, 12)
      INTO missing_value_length
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'job'
       AND column_name = job_parent_column;
    missing_value := substr(md5(random()::TEXT), 1, missing_value_length);
    LOOP
        EXECUTE format(
            'SELECT EXISTS (SELECT 1 FROM public.job WHERE %I = $1)',
            job_parent_column
        )
        INTO candidate_date_in_use
        USING missing_value;
        EXIT WHEN NOT candidate_date_in_use;
        missing_value := substr(md5(random()::TEXT), 1, missing_value_length);
    END LOOP;
    BEGIN
        EXECUTE insert_sql USING employee_value, missing_value, test_date + 3, 0, department_value, 'S3-DBA-02 verification';
        RAISE EXCEPTION 'A job-history row with an invalid job was accepted.';
    EXCEPTION
        WHEN foreign_key_violation THEN
            job_fk_rejected := TRUE;
    END;

    SELECT coalesce(character_maximum_length, 12)
      INTO missing_value_length
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'department'
       AND column_name = department_parent_column;
    missing_value := substr(md5(random()::TEXT), 1, missing_value_length);
    LOOP
        EXECUTE format(
            'SELECT EXISTS (SELECT 1 FROM public.department WHERE %I = $1)',
            department_parent_column
        )
        INTO candidate_date_in_use
        USING missing_value;
        EXIT WHEN NOT candidate_date_in_use;
        missing_value := substr(md5(random()::TEXT), 1, missing_value_length);
    END LOOP;
    BEGIN
        EXECUTE insert_sql USING employee_value, first_job_value, test_date + 4, 0, missing_value, 'S3-DBA-02 verification';
        RAISE EXCEPTION 'A job-history row with an invalid department was accepted.';
    EXCEPTION
        WHEN foreign_key_violation THEN
            department_fk_rejected := TRUE;
    END;

    IF NOT active_duplicate_rejected OR NOT restore_duplicate_rejected
       OR NOT null_date_rejected OR NOT negative_salary_rejected
       OR NOT employee_fk_rejected OR NOT job_fk_rejected OR NOT department_fk_rejected THEN
        RAISE EXCEPTION 'One or more job-history validation checks did not reject invalid data.';
    END IF;

    RAISE NOTICE 'PASS: duplicate active employee/effective-date rows are rejected.';
    RAISE NOTICE 'PASS: soft-deleted rows do not block new rows; colliding restores are rejected.';
    RAISE NOTICE 'PASS: required effective date, nonnegative salary, all foreign keys, and RLS are enforced.';
END;
$$;

ROLLBACK;
