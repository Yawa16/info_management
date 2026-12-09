-- The base schema requires RLS; restore the intended setting where Development drifted.
ALTER TABLE public.payment ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.salesdetail ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
    legacy_employee BOOLEAN;
    legacy_job BOOLEAN;
    legacy_department BOOLEAN;
    legacy_history BOOLEAN;
    employee_code_column TEXT;
    employee_first_name_column TEXT;
    employee_last_name_column TEXT;
    employee_gender_column TEXT;
    job_code_column TEXT;
    department_code_column TEXT;
    history_employee_column TEXT;
    history_job_column TEXT;
    history_department_column TEXT;
    history_effective_date_column TEXT;
    history_status_column TEXT;
    employee_status_column TEXT;
    job_status_column TEXT;
    department_status_column TEXT;
    trigram_operator_class TEXT;
    target RECORD;
    column_number SMALLINT;
    index_exists BOOLEAN;
    index_name TEXT;
    index_definition TEXT;
    index_is_constraint BOOLEAN;
    index_is_partial BOOLEAN;
    index_has_include BOOLEAN;
BEGIN
    IF to_regclass('public.employee') IS NULL
       OR to_regclass('public.job') IS NULL
       OR to_regclass('public.department') IS NULL
       OR to_regclass('public.jobhistory') IS NULL
       OR to_regclass('public.profiles') IS NULL THEN
        RAISE EXCEPTION
            'S3-DBA-06 requires public employee, job, department, jobhistory, and profiles tables.';
    END IF;

    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'empno'
    ) INTO legacy_employee;
    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'jobcode'
    ) INTO legacy_job;
    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'department' AND column_name = 'deptcode'
    ) INTO legacy_department;
    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = 'empno'
    ) INTO legacy_history;

    employee_code_column := CASE WHEN legacy_employee THEN 'empno' ELSE 'emp_no' END;
    employee_first_name_column := CASE WHEN legacy_employee THEN 'firstname' ELSE 'first_name' END;
    employee_last_name_column := CASE WHEN legacy_employee THEN 'lastname' ELSE 'last_name' END;
    employee_gender_column := 'gender';
    job_code_column := CASE WHEN legacy_job THEN 'jobcode' ELSE 'job_code' END;
    department_code_column := CASE WHEN legacy_department THEN 'deptcode' ELSE 'dept_code' END;
    history_employee_column := CASE WHEN legacy_history THEN 'empno' ELSE 'emp_no' END;
    history_job_column := CASE WHEN legacy_history THEN 'jobcode' ELSE 'job_code' END;
    history_department_column := CASE WHEN legacy_history THEN 'deptcode' ELSE 'dept_code' END;
    history_effective_date_column := CASE WHEN legacy_history THEN 'effdate' ELSE 'eff_date' END;
    history_status_column := CASE WHEN legacy_history THEN 'is_deleted' ELSE 'status' END;
    employee_status_column := CASE WHEN legacy_employee THEN 'is_deleted' ELSE 'status' END;
    job_status_column := CASE WHEN legacy_job THEN 'is_deleted' ELSE 'status' END;
    department_status_column := CASE WHEN legacy_department THEN 'is_deleted' ELSE 'status' END;

    IF legacy_employee THEN
        EXECUTE 'CREATE OR REPLACE VIEW public.employee_management
          WITH (security_invoker = true) AS
          SELECT empno AS emp_no,
                 lastname AS last_name,
                 firstname AS first_name,
                 gender,
                 birthdate AS birth_date,
                 hiredate AS hire_date,
                 sepdate AS sep_date,
                 CASE WHEN is_deleted THEN ''Inactive'' ELSE ''Active'' END AS status,
                 stamp,
                 gender::text AS gender_search
          FROM public.employee';
    ELSE
        EXECUTE 'CREATE OR REPLACE VIEW public.employee_management
          WITH (security_invoker = true) AS
          SELECT emp_no, last_name, first_name, gender, birth_date, hire_date,
                 sep_date, status, stamp, gender::text AS gender_search
          FROM public.employee';
    END IF;
    EXECUTE 'ALTER VIEW public.employee_management OWNER TO postgres';
    EXECUTE 'REVOKE ALL ON public.employee_management FROM PUBLIC, anon, authenticated';
    EXECUTE 'GRANT SELECT ON public.employee_management TO service_role';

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
                     ORDER BY history.effdate DESC
                   ) AS assignment_rank
            FROM public.jobhistory AS history
            WHERE history.is_deleted IS FALSE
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
                     ORDER BY history.eff_date DESC
                   ) AS assignment_rank
            FROM public.jobhistory AS history
            WHERE history.status = ''Active''
          ) AS current_history
          WHERE assignment_rank = 1';
    END IF;
    EXECUTE 'ALTER VIEW public.employee_form_current_assignments OWNER TO postgres';
    EXECUTE 'REVOKE ALL ON public.employee_form_current_assignments FROM PUBLIC, anon, authenticated';
    EXECUTE 'GRANT SELECT ON public.employee_form_current_assignments TO service_role';

    IF EXISTS (
        SELECT 1
        FROM pg_class AS relation
        JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
        WHERE namespace.nspname = 'public'
          AND relation.relkind IN ('r', 'p')
          AND NOT relation.relispartition
          AND NOT relation.relrowsecurity
    ) THEN
        RAISE EXCEPTION 'S3-DBA-06 requires Row Level Security enabled on every public base table.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_index AS index_row
        JOIN pg_class AS index_relation ON index_relation.oid = index_row.indexrelid
        JOIN pg_am AS access_method ON access_method.oid = index_relation.relam
        JOIN LATERAL unnest(index_row.indkey) WITH ORDINALITY AS index_key(attnum, key_position)
          ON index_key.key_position = 1
        JOIN pg_attribute AS indexed_column
          ON indexed_column.attrelid = index_row.indrelid
         AND indexed_column.attnum = index_key.attnum
        WHERE index_row.indrelid = 'public.profiles'::regclass
          AND index_row.indisunique
          AND index_row.indisvalid
          AND index_row.indpred IS NULL
          AND index_row.indnkeyatts = 1
          AND access_method.amname = 'btree'
          AND indexed_column.attname = 'empno'
    ) THEN
        RAISE EXCEPTION
            'S3-DBA-06 requires the S3-DBA-03 unique profiles.empno account-to-employee index.';
    END IF;

    EXECUTE 'CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA public';

    SELECT format('%I.%I', operator_schema.nspname, operator_class.opcname)
      INTO trigram_operator_class
      FROM pg_opclass AS operator_class
      JOIN pg_am AS access_method ON access_method.oid = operator_class.opcmethod
      JOIN pg_namespace AS operator_schema ON operator_schema.oid = operator_class.opcnamespace
     WHERE operator_class.opcname = 'gin_trgm_ops'
       AND access_method.amname = 'gin'
     ORDER BY (operator_schema.nspname = 'public') DESC
     LIMIT 1;

    IF trigram_operator_class IS NULL THEN
        RAISE EXCEPTION 'S3-DBA-06 requires the pg_trgm GIN operator class.';
    END IF;

    FOR target IN
        SELECT *
        FROM (VALUES
            (history_employee_column, 'jobhistory_employee_fk_idx'::TEXT),
            (history_job_column, 'jobhistory_job_fk_idx'::TEXT),
            (history_department_column, 'jobhistory_department_fk_idx'::TEXT)
        ) AS foreign_key_columns(column_name, index_name)
    LOOP
        SELECT attribute.attnum
          INTO column_number
          FROM pg_attribute AS attribute
         WHERE attribute.attrelid = 'public.jobhistory'::regclass
           AND attribute.attname = target.column_name
           AND attribute.attnum > 0
           AND NOT attribute.attisdropped;

        IF column_number IS NULL THEN
            RAISE EXCEPTION 'S3-DBA-06 cannot find public.jobhistory.% for its foreign-key index.',
                target.column_name;
        END IF;

        SELECT EXISTS (
            SELECT 1
            FROM pg_index AS index_row
            JOIN pg_class AS index_relation ON index_relation.oid = index_row.indexrelid
            JOIN pg_am AS access_method ON access_method.oid = index_relation.relam
            JOIN LATERAL unnest(index_row.indkey) WITH ORDINALITY AS index_key(attnum, key_position)
              ON index_key.key_position = 1
            WHERE index_row.indrelid = 'public.jobhistory'::regclass
              AND index_row.indisvalid
              AND index_row.indpred IS NULL
              AND index_row.indnkeyatts >= 1
              AND access_method.amname = 'btree'
              AND index_key.attnum = column_number
        ) INTO index_exists;

        IF NOT index_exists THEN
            EXECUTE format(
                'CREATE INDEX %I ON public.jobhistory USING btree (%I)',
                target.index_name,
                target.column_name
            );
            EXECUTE format(
                'COMMENT ON INDEX public.%I IS %L',
                target.index_name,
                'Supports restrictive child-row checks and joins for the jobhistory foreign key.'
            );
        END IF;
    END LOOP;

    SELECT index_relation.relname,
           pg_get_indexdef(index_row.indexrelid),
           EXISTS (
               SELECT 1 FROM pg_constraint AS constraint_row
               WHERE constraint_row.conindid = index_row.indexrelid
           ),
           index_row.indpred IS NOT NULL,
           index_row.indnatts > index_row.indnkeyatts
      INTO index_name,
           index_definition,
           index_is_constraint,
           index_is_partial,
           index_has_include
      FROM pg_index AS index_row
      JOIN pg_class AS index_relation ON index_relation.oid = index_row.indexrelid
      JOIN pg_am AS access_method ON access_method.oid = index_relation.relam
     WHERE index_row.indrelid = 'public.jobhistory'::regclass
       AND index_row.indisunique
       AND index_row.indisvalid
       AND index_row.indnkeyatts = 2
       AND access_method.amname = 'btree'
       AND (
           index_row.indpred IS NULL
           OR (
               legacy_history
               AND pg_get_expr(index_row.indpred, index_row.indrelid)
                   ~* 'is_deleted[[:space:]]+IS[[:space:]]+FALSE'
           )
           OR (
               NOT legacy_history
               AND pg_get_expr(index_row.indpred, index_row.indrelid)
                   ~* 'status[[:space:]]*=[[:space:]]*''Active'''
           )
       )
       AND EXISTS (
           SELECT 1
           FROM unnest(index_row.indkey) WITH ORDINALITY AS index_key(attnum, key_position)
           JOIN pg_attribute AS indexed_column
             ON indexed_column.attrelid = index_row.indrelid
            AND indexed_column.attnum = index_key.attnum
           WHERE index_key.key_position = 1
             AND indexed_column.attname = history_employee_column
       )
       AND EXISTS (
           SELECT 1
           FROM unnest(index_row.indkey) WITH ORDINALITY AS index_key(attnum, key_position)
           JOIN pg_attribute AS indexed_column
             ON indexed_column.attrelid = index_row.indrelid
            AND indexed_column.attnum = index_key.attnum
           WHERE index_key.key_position = 2
             AND indexed_column.attname = history_effective_date_column
       )
     ORDER BY index_relation.relname = 'jobhistory_active_employee_effective_date_uidx' DESC
     LIMIT 1;

    IF index_name IS NULL THEN
        RAISE EXCEPTION
            'S3-DBA-06 requires the S3-DBA-02 unique active jobhistory index on employee and effective date.';
    END IF;

    IF index_definition !~* format('%s[[:space:]]+DESC', history_effective_date_column) THEN
        IF index_is_constraint OR index_has_include THEN
            RAISE EXCEPTION
                'S3-DBA-06 cannot safely change the ascending current-assignment index %.',
                index_name;
        END IF;

        EXECUTE format('DROP INDEX public.%I', index_name);
        IF index_is_partial AND legacy_history THEN
            EXECUTE format(
                'CREATE UNIQUE INDEX %I ON public.jobhistory (%I, %I DESC)
                 WHERE is_deleted IS FALSE',
                index_name,
                history_employee_column,
                history_effective_date_column
            );
        ELSIF index_is_partial THEN
            EXECUTE format(
                'CREATE UNIQUE INDEX %I ON public.jobhistory (%I, %I DESC)
                 WHERE status = ''Active''',
                index_name,
                history_employee_column,
                history_effective_date_column
            );
        ELSE
            EXECUTE format(
                'CREATE UNIQUE INDEX %I ON public.jobhistory (%I, %I DESC)',
                index_name,
                history_employee_column,
                history_effective_date_column
            );
        END IF;
    END IF;
    EXECUTE format(
        'COMMENT ON INDEX public.%I IS %L',
        index_name,
        'Preserves active employee/effective-date uniqueness and supports descending current-assignment lookup.'
    );

    IF legacy_employee THEN
        EXECUTE format(
            'CREATE INDEX IF NOT EXISTS employee_legacy_status_empno_idx
               ON public.employee ((CASE WHEN is_deleted THEN ''Inactive'' ELSE ''Active'' END), %I)',
            employee_code_column
        );
        EXECUTE format(
            'COMMENT ON INDEX public.%I IS %L',
            'employee_legacy_status_empno_idx',
            'Supports employee status filters and empno ordering in employee_management.'
        );
    ELSE
        SELECT attribute.attnum
          INTO column_number
          FROM pg_attribute AS attribute
         WHERE attribute.attrelid = 'public.employee'::regclass
           AND attribute.attname = employee_status_column;
        SELECT EXISTS (
            SELECT 1
            FROM pg_index AS index_row
            JOIN pg_class AS index_relation ON index_relation.oid = index_row.indexrelid
            JOIN pg_am AS access_method ON access_method.oid = index_relation.relam
            JOIN LATERAL unnest(index_row.indkey) WITH ORDINALITY AS index_key(attnum, key_position)
              ON index_key.key_position = 1
            WHERE index_row.indrelid = 'public.employee'::regclass
              AND index_row.indisvalid
              AND index_row.indpred IS NULL
              AND access_method.amname = 'btree'
              AND index_key.attnum = column_number
        ) INTO index_exists;
        IF NOT index_exists THEN
            EXECUTE format(
                'CREATE INDEX employee_status_empno_idx ON public.employee (%I, %I)',
                employee_status_column,
                employee_code_column
            );
        END IF;
    END IF;

    IF legacy_job THEN
        EXECUTE format(
            'CREATE INDEX IF NOT EXISTS job_legacy_status_code_idx
               ON public.job ((CASE WHEN is_deleted THEN ''Inactive'' ELSE ''Active'' END), %I)',
            job_code_column
        );
        EXECUTE format(
            'COMMENT ON INDEX public.%I IS %L',
            'job_legacy_status_code_idx',
            'Supports active job-option filtering and job-code ordering in the Employee form.'
        );
    ELSE
        SELECT attribute.attnum
          INTO column_number
          FROM pg_attribute AS attribute
         WHERE attribute.attrelid = 'public.job'::regclass
           AND attribute.attname = job_status_column;
        SELECT EXISTS (
            SELECT 1
            FROM pg_index AS index_row
            JOIN pg_class AS index_relation ON index_relation.oid = index_row.indexrelid
            JOIN pg_am AS access_method ON access_method.oid = index_relation.relam
            JOIN LATERAL unnest(index_row.indkey) WITH ORDINALITY AS index_key(attnum, key_position)
              ON index_key.key_position = 1
            WHERE index_row.indrelid = 'public.job'::regclass
              AND index_row.indisvalid
              AND index_row.indpred IS NULL
              AND access_method.amname = 'btree'
              AND index_key.attnum = column_number
        ) INTO index_exists;
        IF NOT index_exists THEN
            EXECUTE format(
                'CREATE INDEX job_status_code_idx ON public.job (%I, %I)',
                job_status_column,
                job_code_column
            );
        END IF;
    END IF;

    IF legacy_department THEN
        EXECUTE format(
            'CREATE INDEX IF NOT EXISTS department_legacy_status_code_idx
               ON public.department ((CASE WHEN is_deleted THEN ''Inactive'' ELSE ''Active'' END), %I)',
            department_code_column
        );
        EXECUTE format(
            'COMMENT ON INDEX public.%I IS %L',
            'department_legacy_status_code_idx',
            'Supports active department-option filtering and department-code ordering in the Employee form.'
        );
    ELSE
        SELECT attribute.attnum
          INTO column_number
          FROM pg_attribute AS attribute
         WHERE attribute.attrelid = 'public.department'::regclass
           AND attribute.attname = department_status_column;
        SELECT EXISTS (
            SELECT 1
            FROM pg_index AS index_row
            JOIN pg_class AS index_relation ON index_relation.oid = index_row.indexrelid
            JOIN pg_am AS access_method ON access_method.oid = index_relation.relam
            JOIN LATERAL unnest(index_row.indkey) WITH ORDINALITY AS index_key(attnum, key_position)
              ON index_key.key_position = 1
            WHERE index_row.indrelid = 'public.department'::regclass
              AND index_row.indisvalid
              AND index_row.indpred IS NULL
              AND access_method.amname = 'btree'
              AND index_key.attnum = column_number
        ) INTO index_exists;
        IF NOT index_exists THEN
            EXECUTE format(
                'CREATE INDEX department_status_code_idx ON public.department (%I, %I)',
                department_status_column,
                department_code_column
            );
        END IF;
    END IF;

    IF NOT legacy_history THEN
        SELECT attribute.attnum
          INTO column_number
          FROM pg_attribute AS attribute
         WHERE attribute.attrelid = 'public.jobhistory'::regclass
           AND attribute.attname = history_status_column;
        SELECT EXISTS (
            SELECT 1
            FROM pg_index AS index_row
            JOIN pg_class AS index_relation ON index_relation.oid = index_row.indexrelid
            JOIN pg_am AS access_method ON access_method.oid = index_relation.relam
            JOIN LATERAL unnest(index_row.indkey) WITH ORDINALITY AS index_key(attnum, key_position)
              ON index_key.key_position = 1
            WHERE index_row.indrelid = 'public.jobhistory'::regclass
              AND index_row.indisvalid
              AND index_row.indpred IS NULL
              AND access_method.amname = 'btree'
              AND index_key.attnum = column_number
        ) INTO index_exists;
        IF NOT index_exists THEN
            EXECUTE format(
                'CREATE INDEX jobhistory_status_idx ON public.jobhistory (%I)',
                history_status_column
            );
        END IF;
    END IF;

    FOR target IN
        SELECT *
        FROM (VALUES
            (employee_code_column, FALSE),
            (employee_last_name_column, FALSE),
            (employee_first_name_column, FALSE),
            (employee_gender_column, TRUE)
        ) AS search_columns(column_name, use_text_expression)
    LOOP
        SELECT attribute.attnum
          INTO column_number
          FROM pg_attribute AS attribute
         WHERE attribute.attrelid = 'public.employee'::regclass
           AND attribute.attname = target.column_name
           AND attribute.attnum > 0
           AND NOT attribute.attisdropped;

        IF column_number IS NULL THEN
            RAISE EXCEPTION 'S3-DBA-06 cannot find public.employee.% for employee search indexing.',
                target.column_name;
        END IF;

        IF target.use_text_expression THEN
            EXECUTE format(
                'CREATE INDEX IF NOT EXISTS employee_search_gender_trgm_idx
                   ON public.employee USING gin ((%I::text) %s)',
                target.column_name,
                trigram_operator_class
            );
            EXECUTE format(
                'COMMENT ON INDEX public.%I IS %L',
                'employee_search_gender_trgm_idx',
                'Supports substring ILIKE search through employee_management.gender_search.'
            );
            CONTINUE;
        END IF;

        SELECT EXISTS (
            SELECT 1
            FROM pg_index AS index_row
            JOIN pg_class AS index_relation ON index_relation.oid = index_row.indexrelid
            JOIN pg_am AS access_method ON access_method.oid = index_relation.relam
            JOIN LATERAL unnest(index_row.indkey) WITH ORDINALITY AS index_key(attnum, key_position)
              ON index_key.key_position = 1
            JOIN LATERAL unnest(index_row.indclass) WITH ORDINALITY AS index_operator(operator_oid, key_position)
              ON index_operator.key_position = index_key.key_position
            JOIN pg_opclass AS operator_class ON operator_class.oid = index_operator.operator_oid
            WHERE index_row.indrelid = 'public.employee'::regclass
              AND index_row.indisvalid
              AND access_method.amname = 'gin'
              AND index_key.attnum = column_number
              AND operator_class.opcname = 'gin_trgm_ops'
        ) INTO index_exists;

        IF NOT index_exists THEN
            index_name := format('employee_search_%s_trgm_idx', target.column_name);
            EXECUTE format(
                'CREATE INDEX %I ON public.employee USING gin (%I %s)',
                index_name,
                target.column_name,
                trigram_operator_class
            );
            EXECUTE format(
                'COMMENT ON INDEX public.%I IS %L',
                index_name,
                'Supports substring ILIKE search in the Employee Management list.'
            );
        END IF;
    END LOOP;
END;
$$;
