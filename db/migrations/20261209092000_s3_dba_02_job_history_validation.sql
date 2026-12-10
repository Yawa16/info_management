-- Sprint 3 DBA-02: enforce one active job-history row per employee/effective date.
-- The deployed Development schema uses legacy column names; canonical names are also supported.

DO $$
DECLARE
    jobhistory_oid REGCLASS := to_regclass('public.jobhistory');
    employee_column TEXT;
    job_column TEXT;
    effective_date_column TEXT;
    salary_column TEXT;
    department_column TEXT;
    active_column TEXT;
    active_predicate TEXT;
    active_column_type TEXT;
    employee_parent_column TEXT;
    job_parent_column TEXT;
    department_parent_column TEXT;
    employee_null_count BIGINT;
    duplicate_summary TEXT;
    child_attnum SMALLINT;
    parent_attnum SMALLINT;
    foreign_key_name TEXT;
    foreign_key_validated BOOLEAN;
    foreign_key RECORD;
    rls_enabled BOOLEAN;
    salary_check_name TEXT;
    salary_check_validated BOOLEAN;
BEGIN
    IF jobhistory_oid IS NULL THEN
        RAISE EXCEPTION 'Cannot validate job history: public.jobhistory does not exist.';
    END IF;

    SELECT relrowsecurity
      INTO rls_enabled
      FROM pg_class
     WHERE oid = jobhistory_oid;
    IF NOT rls_enabled THEN
        RAISE EXCEPTION 'Cannot validate job history: Row Level Security is disabled on public.jobhistory.';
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

    IF employee_column IS NULL OR job_column IS NULL
       OR effective_date_column IS NULL OR salary_column IS NULL
       OR department_column IS NULL OR active_column IS NULL THEN
        RAISE EXCEPTION
            'Cannot validate job history: required employee, job, effective-date, salary, department, or active-state column is missing.';
    END IF;

    IF active_column = 'status' THEN
        active_predicate := format('%I = %L', active_column, 'Active');
    ELSIF active_column_type = 'boolean' THEN
        active_predicate := format('%I IS FALSE', active_column);
    ELSE
        RAISE EXCEPTION 'Cannot validate job history: is_deleted must be boolean.';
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
        RAISE EXCEPTION
            'Cannot validate job history: employee, job, or department reference table/key is missing.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
          FROM pg_constraint AS constraint_row
         WHERE constraint_row.conrelid = jobhistory_oid
           AND constraint_row.contype = 'c'
           AND replace(lower(pg_get_constraintdef(constraint_row.oid)), '"', '')
               ~ 'salary\s*>=\s*0(\.0+)?'
    ) THEN
        ALTER TABLE public.jobhistory
            ADD CONSTRAINT jobhistory_s3_dba02_salary_nonnegative_check
            CHECK (salary >= 0) NOT VALID;
        salary_check_name := 'jobhistory_s3_dba02_salary_nonnegative_check';
        salary_check_validated := FALSE;
    ELSE
        SELECT constraint_row.conname, constraint_row.convalidated
          INTO salary_check_name, salary_check_validated
          FROM pg_constraint AS constraint_row
         WHERE constraint_row.conrelid = jobhistory_oid
           AND constraint_row.contype = 'c'
           AND replace(lower(pg_get_constraintdef(constraint_row.oid)), '"', '')
               ~ 'salary\s*>=\s*0(\.0+)?'
         ORDER BY constraint_row.convalidated DESC
         LIMIT 1;
    END IF;

    IF NOT salary_check_validated THEN
        EXECUTE format(
            'ALTER TABLE public.jobhistory VALIDATE CONSTRAINT %I',
            salary_check_name
        );
    END IF;

    FOR foreign_key IN
        SELECT *
          FROM (VALUES
              ('employee', employee_column, 'employee', employee_parent_column, 'empno'),
              ('job', job_column, 'job', job_parent_column, 'jobcode'),
              ('department', department_column, 'department', department_parent_column, 'deptcode')
          ) AS expected(role, child_column, parent_table, parent_column, short_name)
    LOOP
        SELECT attribute.attnum
          INTO child_attnum
          FROM pg_attribute AS attribute
         WHERE attribute.attrelid = jobhistory_oid
           AND attribute.attname = foreign_key.child_column
           AND NOT attribute.attisdropped;

        SELECT attribute.attnum
          INTO parent_attnum
          FROM pg_attribute AS attribute
         WHERE attribute.attrelid = to_regclass(format('public.%I', foreign_key.parent_table))
           AND attribute.attname = foreign_key.parent_column
           AND NOT attribute.attisdropped;

        SELECT constraint_row.conname, constraint_row.convalidated
          INTO foreign_key_name, foreign_key_validated
          FROM pg_constraint AS constraint_row
         WHERE constraint_row.conrelid = jobhistory_oid
           AND constraint_row.contype = 'f'
           AND constraint_row.conkey = ARRAY[child_attnum]
           AND constraint_row.confrelid =
               to_regclass(format('public.%I', foreign_key.parent_table))
           AND constraint_row.confkey = ARRAY[parent_attnum]
         ORDER BY constraint_row.convalidated DESC
         LIMIT 1;

        IF foreign_key_name IS NULL THEN
            foreign_key_name :=
                'jobhistory_s3_dba02_' || foreign_key.short_name || '_fkey';
            EXECUTE format(
                'ALTER TABLE public.jobhistory ADD CONSTRAINT %I '
                'FOREIGN KEY (%I) REFERENCES public.%I (%I) ON DELETE RESTRICT NOT VALID',
                foreign_key_name,
                foreign_key.child_column,
                foreign_key.parent_table,
                foreign_key.parent_column
            );
            foreign_key_validated := FALSE;
        END IF;

        IF NOT foreign_key_validated THEN
            EXECUTE format(
                'ALTER TABLE public.jobhistory VALIDATE CONSTRAINT %I',
                foreign_key_name
            );
        END IF;
    END LOOP;

    IF EXISTS (
        SELECT 1
          FROM information_schema.columns
         WHERE table_schema = 'public'
           AND table_name = 'jobhistory'
           AND column_name = effective_date_column
           AND is_nullable = 'YES'
    ) THEN
        EXECUTE format(
            'SELECT count(*) FROM public.jobhistory WHERE %I IS NULL',
            effective_date_column
        )
        INTO employee_null_count;

        IF employee_null_count > 0 THEN
            RAISE EXCEPTION
                'Cannot require job-history effective dates: % existing row(s) have NULL effective dates.',
                employee_null_count;
        END IF;

        EXECUTE format(
            'ALTER TABLE public.jobhistory ALTER COLUMN %I SET NOT NULL',
            effective_date_column
        );
    END IF;

    EXECUTE format(
        'SELECT string_agg(format(''employee %%s / date %%s: %%s active rows'', '
        'duplicate_rows.employee_code, duplicate_rows.effective_date, duplicate_rows.row_count), ''; '') '
        'FROM ('
        '  SELECT %1$I::text AS employee_code, %2$I::text AS effective_date, '
        '         count(*)::text AS row_count '
        '  FROM public.jobhistory '
        '  WHERE %3$s '
        '  GROUP BY %1$I, %2$I '
        '  HAVING count(*) > 1'
        ') AS duplicate_rows',
        employee_column,
        effective_date_column,
        active_predicate
    )
    INTO duplicate_summary;

    IF duplicate_summary IS NOT NULL THEN
        RAISE EXCEPTION
            'Cannot add job-history active-date uniqueness; resolve these existing duplicates first: %',
            duplicate_summary;
    END IF;

    EXECUTE format(
        'CREATE UNIQUE INDEX jobhistory_active_employee_effective_date_uidx '
        'ON public.jobhistory (%I, %I) WHERE %s',
        employee_column,
        effective_date_column,
        active_predicate
    );

    COMMENT ON INDEX public.jobhistory_active_employee_effective_date_uidx IS
        'S3-DBA-02: prevents active job-history rows from sharing an employee and effective date; soft-deleted rows are excluded.';
END;
$$;

    CREATE OR REPLACE FUNCTION public.reject_duplicate_active_jobhistory_date()
    RETURNS TRIGGER
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path = pg_catalog, public
    AS $$
    DECLARE
        employee_column TEXT;
        job_column TEXT;
        effective_date_column TEXT;
        active_column TEXT;
        active_column_type TEXT;
        active_predicate TEXT;
        new_row JSONB := to_jsonb(NEW);
        old_row JSONB;
        employee_value TEXT;
        effective_date_value DATE;
        old_employee_value TEXT;
        old_job_value TEXT;
        old_effective_date_value DATE;
        duplicate_exists BOOLEAN;
        active_row BOOLEAN;
    BEGIN
        SELECT column_name
          INTO employee_column
          FROM information_schema.columns
         WHERE table_schema = TG_TABLE_SCHEMA
           AND table_name = TG_TABLE_NAME
           AND column_name IN ('emp_no', 'empno')
         ORDER BY CASE column_name WHEN 'emp_no' THEN 1 ELSE 2 END
         LIMIT 1;

        SELECT column_name
          INTO job_column
          FROM information_schema.columns
         WHERE table_schema = TG_TABLE_SCHEMA
           AND table_name = TG_TABLE_NAME
           AND column_name IN ('job_code', 'jobcode')
         ORDER BY CASE column_name WHEN 'job_code' THEN 1 ELSE 2 END
         LIMIT 1;

        SELECT column_name
          INTO effective_date_column
          FROM information_schema.columns
         WHERE table_schema = TG_TABLE_SCHEMA
           AND table_name = TG_TABLE_NAME
           AND column_name IN ('eff_date', 'effdate', 'effDate')
         ORDER BY CASE column_name
             WHEN 'eff_date' THEN 1
             WHEN 'effdate' THEN 2
             ELSE 3
         END
         LIMIT 1;

        SELECT column_name, data_type
          INTO active_column, active_column_type
          FROM information_schema.columns
         WHERE table_schema = TG_TABLE_SCHEMA
           AND table_name = TG_TABLE_NAME
           AND column_name IN ('status', 'is_deleted')
         ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
         LIMIT 1;

        IF employee_column IS NULL OR job_column IS NULL
           OR effective_date_column IS NULL OR active_column IS NULL THEN
            RAISE EXCEPTION 'Cannot validate duplicate job-history dates: required columns are missing.';
        END IF;

        employee_value := new_row ->> employee_column;
        effective_date_value := (new_row ->> effective_date_column)::DATE;
        IF active_column = 'status' THEN
            active_row := new_row ->> active_column = 'Active';
            active_predicate := format('candidate.%I = %L', active_column, 'Active');
        ELSIF active_column_type = 'boolean' THEN
            active_row := NOT coalesce((new_row ->> active_column)::BOOLEAN, FALSE);
            active_predicate := format('candidate.%I IS FALSE', active_column);
        ELSE
            RAISE EXCEPTION 'Cannot validate duplicate job-history dates: is_deleted must be boolean.';
        END IF;

        IF NOT active_row OR employee_value IS NULL OR effective_date_value IS NULL THEN
            RETURN NEW;
        END IF;

        PERFORM pg_advisory_xact_lock(
            hashtextextended(
                TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME || ':' ||
                employee_value || ':' || effective_date_value::TEXT,
                0
            )
        );

        IF TG_OP = 'UPDATE' THEN
            old_row := to_jsonb(OLD);
            old_employee_value := old_row ->> employee_column;
            old_job_value := old_row ->> job_column;
            old_effective_date_value := (old_row ->> effective_date_column)::DATE;
        END IF;

        EXECUTE format(
            'SELECT EXISTS ('
            '  SELECT 1 FROM %I.%I AS candidate '
            '  WHERE candidate.%I = $1 '
            '    AND candidate.%I = $2 '
            '    AND %s '
            '    AND ($3 IS NULL OR NOT ('
            '      candidate.%I = $3 AND candidate.%I = $4 AND candidate.%I = $5'
            '    ))'
            ')',
            TG_TABLE_SCHEMA,
            TG_TABLE_NAME,
            employee_column,
            effective_date_column,
            active_predicate,
            employee_column,
            job_column,
            effective_date_column
        )
        INTO duplicate_exists
        USING employee_value,
              effective_date_value,
              old_employee_value,
              old_job_value,
              old_effective_date_value;

        IF duplicate_exists THEN
            RAISE EXCEPTION USING
                ERRCODE = '23505',
                MESSAGE = 'An active job-history entry already exists for this employee and effective date.',
                CONSTRAINT = 'jobhistory_active_employee_effective_date_uidx';
        END IF;

        RETURN NEW;
    END;
    $$;

    DROP TRIGGER IF EXISTS jobhistory_s3_dba02_duplicate_date_message ON public.jobhistory;
    CREATE TRIGGER jobhistory_s3_dba02_duplicate_date_message
    BEFORE INSERT OR UPDATE ON public.jobhistory
    FOR EACH ROW
    EXECUTE FUNCTION public.reject_duplicate_active_jobhistory_date();

    COMMENT ON FUNCTION public.reject_duplicate_active_jobhistory_date() IS
        'Raises a clear unique-violation message for duplicate active employee/effective-date job-history rows; the unique index remains the final integrity guard.';
