\set ON_ERROR_STOP on

BEGIN;

\ir ../migrations/20261209094000_s3_dba_04_child_delete_checks.sql

DO $$
DECLARE
    manager_id UUID;
    employee_with_history TEXT;
    employee_with_sales TEXT;
    department_with_history TEXT;
    job_with_history TEXT;
    test_employee TEXT;
    test_department TEXT;
    test_job TEXT;
    candidate TEXT;
    history_before JSONB;
    history_after JSONB;
    fk_name TEXT;
    affected_rows INTEGER;
BEGIN
    IF EXISTS (
        SELECT 1
          FROM (VALUES
              ('employee'),
              ('department'),
              ('job'),
              ('jobhistory'),
              ('sales')
          ) AS expected(table_name)
         WHERE NOT COALESCE((
             SELECT relation.relrowsecurity
               FROM pg_class AS relation
               JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
              WHERE namespace.nspname = 'public'
                AND relation.relname = expected.table_name
         ), FALSE)
    ) THEN
        RAISE EXCEPTION 'RLS must be enabled for employee, department, job, jobhistory, and sales.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
         WHERE conrelid = 'public.jobhistory'::regclass
           AND conname = 'jobhistory_empno_fkey'
           AND confrelid = 'public.employee'::regclass
           AND contype = 'f' AND convalidated AND NOT condeferrable
           AND confdeltype IN ('a', 'r')
    ) OR NOT EXISTS (
        SELECT 1 FROM pg_constraint
         WHERE conrelid = 'public.jobhistory'::regclass
           AND conname = 'jobhistory_deptcode_fkey'
           AND confrelid = 'public.department'::regclass
           AND contype = 'f' AND convalidated AND NOT condeferrable
           AND confdeltype IN ('a', 'r')
    ) OR NOT EXISTS (
        SELECT 1 FROM pg_constraint
         WHERE conrelid = 'public.jobhistory'::regclass
           AND conname = 'jobhistory_jobcode_fkey'
           AND confrelid = 'public.job'::regclass
           AND contype = 'f' AND convalidated AND NOT condeferrable
           AND confdeltype IN ('a', 'r')
    ) OR NOT EXISTS (
        SELECT 1 FROM pg_constraint
         WHERE conrelid = 'public.sales'::regclass
           AND conname = 'sales_empno_fkey'
           AND confrelid = 'public.employee'::regclass
           AND contype = 'f' AND convalidated AND NOT condeferrable
           AND confdeltype IN ('a', 'r')
    ) THEN
        RAISE EXCEPTION 'Validated non-cascading employee, department, job, or sales foreign key is missing.';
    END IF;

    SELECT id
      INTO manager_id
      FROM public.profiles
     WHERE role IN ('admin', 'superadmin')
       AND NOT is_blocked
       AND approval_status IN ('active', 'approved')
     ORDER BY CASE role WHEN 'superadmin' THEN 0 ELSE 1 END, id
     LIMIT 1;

    SELECT employee.empno
      INTO employee_with_history
      FROM public.employee AS employee
     WHERE EXISTS (
               SELECT 1 FROM public.jobhistory AS history
                WHERE history.empno = employee.empno
                  AND NOT history.is_deleted
           )
       AND NOT EXISTS (
               SELECT 1 FROM public.sales AS sales
                WHERE sales.empno = employee.empno
           )
       AND NOT EXISTS (
               SELECT 1 FROM public.app_user AS app_user
                WHERE app_user.employee_id = employee.empno
           )
       AND NOT EXISTS (
               SELECT 1 FROM public.profiles AS profile
                WHERE to_jsonb(profile) ->> 'empno' = employee.empno
           )
     ORDER BY employee.empno
     LIMIT 1;

    SELECT employee.empno
      INTO employee_with_sales
      FROM public.employee AS employee
     WHERE EXISTS (
               SELECT 1 FROM public.jobhistory AS history
                WHERE history.empno = employee.empno
           )
       AND EXISTS (
               SELECT 1 FROM public.sales AS sales
                WHERE sales.empno = employee.empno
           )
       AND NOT EXISTS (
               SELECT 1 FROM public.app_user AS app_user
                WHERE app_user.employee_id = employee.empno
           )
       AND NOT EXISTS (
               SELECT 1 FROM public.profiles AS profile
                WHERE to_jsonb(profile) ->> 'empno' = employee.empno
           )
     ORDER BY employee.empno
     LIMIT 1;

    SELECT history.deptcode
      INTO department_with_history
      FROM public.jobhistory AS history
      JOIN public.department AS department ON department.deptcode = history.deptcode
     WHERE NOT history.is_deleted
       AND NOT department.is_deleted
     ORDER BY history.deptcode
     LIMIT 1;

    SELECT history.jobcode
      INTO job_with_history
      FROM public.jobhistory AS history
      JOIN public.job AS job ON job.jobcode = history.jobcode
     WHERE NOT history.is_deleted
       AND NOT job.is_deleted
     ORDER BY history.jobcode
     LIMIT 1;

    IF manager_id IS NULL
       OR employee_with_history IS NULL
       OR employee_with_sales IS NULL
       OR department_with_history IS NULL
       OR job_with_history IS NULL THEN
        RAISE EXCEPTION 'Development data lacks an authorized manager or the required active child fixtures.';
    END IF;

    LOOP
        candidate := 'T' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 4));
        EXIT WHEN NOT EXISTS (SELECT 1 FROM public.employee WHERE empno = candidate);
    END LOOP;
    test_employee := candidate;

    LOOP
        candidate := 'T' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 2));
        EXIT WHEN NOT EXISTS (SELECT 1 FROM public.department WHERE deptcode = candidate);
    END LOOP;
    test_department := candidate;

    LOOP
        candidate := 'J' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 3));
        EXIT WHEN NOT EXISTS (SELECT 1 FROM public.job WHERE jobcode = candidate);
    END LOOP;
    test_job := candidate;

    INSERT INTO public.employee (empno) VALUES (test_employee);
    INSERT INTO public.department (deptcode) VALUES (test_department);
    INSERT INTO public.job (jobcode) VALUES (test_job);

    SELECT jsonb_agg(to_jsonb(history) ORDER BY history.empno, history.jobcode, history.effdate)
      INTO history_before
      FROM public.jobhistory AS history
     WHERE history.empno = employee_with_history;
    IF history_before IS NULL THEN
        RAISE EXCEPTION 'The employee preservation fixture has no job-history rows.';
    END IF;

    PERFORM public.soft_delete_employee(manager_id, employee_with_history);
    SELECT jsonb_agg(to_jsonb(history) ORDER BY history.empno, history.jobcode, history.effdate)
      INTO history_after
      FROM public.jobhistory AS history
     WHERE history.empno = employee_with_history;
    IF history_after IS DISTINCT FROM history_before
       OR NOT EXISTS (
           SELECT 1 FROM public.employee
            WHERE empno = employee_with_history AND is_deleted
       ) THEN
        RAISE EXCEPTION 'Employee soft deletion changed job history or failed to mark the employee inactive.';
    END IF;
    PERFORM public.restore_employee(manager_id, employee_with_history);
    SELECT jsonb_agg(to_jsonb(history) ORDER BY history.empno, history.jobcode, history.effdate)
      INTO history_after
      FROM public.jobhistory AS history
     WHERE history.empno = employee_with_history;
    IF history_after IS DISTINCT FROM history_before THEN
        RAISE EXCEPTION 'Employee restoration changed job history.';
    END IF;

    BEGIN
        UPDATE public.department SET is_deleted = TRUE
         WHERE deptcode = department_with_history;
        RAISE EXCEPTION 'A department with active job history was unexpectedly soft-deleted.';
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM NOT LIKE 'Cannot delete department row:%' THEN
                RAISE;
            END IF;
    END;

    BEGIN
        UPDATE public.job SET is_deleted = TRUE
         WHERE jobcode = job_with_history;
        RAISE EXCEPTION 'A job with active job history was unexpectedly soft-deleted.';
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM NOT LIKE 'Cannot delete job row:%' THEN
                RAISE;
            END IF;
    END;

    BEGIN
        DELETE FROM public.employee WHERE empno = employee_with_history;
        RAISE EXCEPTION 'The physical employee delete guard did not reject deletion.';
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM <> 'Hard delete/truncate not allowed on employee. Use UPDATE ... SET is_deleted = true.' THEN
                RAISE;
            END IF;
    END;
    BEGIN
        DELETE FROM public.department WHERE deptcode = department_with_history;
        RAISE EXCEPTION 'The physical department delete guard did not reject deletion.';
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM <> 'Hard delete/truncate not allowed on department. Use UPDATE ... SET is_deleted = true.' THEN
                RAISE;
            END IF;
    END;
    BEGIN
        DELETE FROM public.job WHERE jobcode = job_with_history;
        RAISE EXCEPTION 'The physical job delete guard did not reject deletion.';
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM <> 'Hard delete/truncate not allowed on job. Use UPDATE ... SET is_deleted = true.' THEN
                RAISE;
            END IF;
    END;

    EXECUTE 'ALTER TABLE public.employee DISABLE TRIGGER employee_bd_block';
    BEGIN
        DELETE FROM public.employee WHERE empno = employee_with_history;
        RAISE EXCEPTION 'The employee job-history foreign key did not reject deletion.';
    EXCEPTION
        WHEN foreign_key_violation THEN
            GET STACKED DIAGNOSTICS fk_name = CONSTRAINT_NAME;
            IF fk_name <> 'jobhistory_empno_fkey' THEN
                RAISE EXCEPTION 'Expected jobhistory_empno_fkey, received %.', fk_name;
            END IF;
    END;
    EXECUTE 'ALTER TABLE public.employee ENABLE TRIGGER employee_bd_block';

    EXECUTE 'ALTER TABLE public.department DISABLE TRIGGER department_bd_block';
    BEGIN
        DELETE FROM public.department WHERE deptcode = department_with_history;
        RAISE EXCEPTION 'The department job-history foreign key did not reject deletion.';
    EXCEPTION
        WHEN foreign_key_violation THEN
            GET STACKED DIAGNOSTICS fk_name = CONSTRAINT_NAME;
            IF fk_name <> 'jobhistory_deptcode_fkey' THEN
                RAISE EXCEPTION 'Expected jobhistory_deptcode_fkey, received %.', fk_name;
            END IF;
    END;
    EXECUTE 'ALTER TABLE public.department ENABLE TRIGGER department_bd_block';

    EXECUTE 'ALTER TABLE public.job DISABLE TRIGGER job_bd_block';
    BEGIN
        DELETE FROM public.job WHERE jobcode = job_with_history;
        RAISE EXCEPTION 'The job job-history foreign key did not reject deletion.';
    EXCEPTION
        WHEN foreign_key_violation THEN
            GET STACKED DIAGNOSTICS fk_name = CONSTRAINT_NAME;
            IF fk_name <> 'jobhistory_jobcode_fkey' THEN
                RAISE EXCEPTION 'Expected jobhistory_jobcode_fkey, received %.', fk_name;
            END IF;
    END;
    EXECUTE 'ALTER TABLE public.job ENABLE TRIGGER job_bd_block';

    BEGIN
        EXECUTE 'ALTER TABLE public.employee DISABLE TRIGGER employee_bd_block';
        EXECUTE 'ALTER TABLE public.jobhistory DISABLE TRIGGER USER';
        DELETE FROM public.jobhistory WHERE empno = employee_with_sales;
        BEGIN
            DELETE FROM public.employee WHERE empno = employee_with_sales;
            RAISE EXCEPTION 'The sales employee foreign key did not reject deletion.';
        EXCEPTION
            WHEN foreign_key_violation THEN
                GET STACKED DIAGNOSTICS fk_name = CONSTRAINT_NAME;
                IF fk_name <> 'sales_empno_fkey' THEN
                    RAISE EXCEPTION 'Expected sales_empno_fkey, received %.', fk_name;
                END IF;
        END;
        RAISE EXCEPTION 'S3DBA04_ROLLBACK_SALES_FK_TEST';
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM <> 'S3DBA04_ROLLBACK_SALES_FK_TEST' THEN
                RAISE;
            END IF;
    END;

    PERFORM public.soft_delete_employee(manager_id, test_employee);
    IF NOT EXISTS (
        SELECT 1 FROM public.employee WHERE empno = test_employee AND is_deleted
    ) THEN
        RAISE EXCEPTION 'A childless employee did not follow the supported soft-delete behavior.';
    END IF;
    UPDATE public.department SET is_deleted = TRUE WHERE deptcode = test_department;
    IF NOT EXISTS (
        SELECT 1 FROM public.department WHERE deptcode = test_department AND is_deleted
    ) THEN
        RAISE EXCEPTION 'A childless department did not follow the supported soft-delete behavior.';
    END IF;
    UPDATE public.job SET is_deleted = TRUE WHERE jobcode = test_job;
    IF NOT EXISTS (
        SELECT 1 FROM public.job WHERE jobcode = test_job AND is_deleted
    ) THEN
        RAISE EXCEPTION 'A childless job did not follow the supported soft-delete behavior.';
    END IF;

    BEGIN
        DELETE FROM public.employee WHERE empno = test_employee;
        RAISE EXCEPTION 'The childless employee physical delete guard did not run.';
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM <> 'Hard delete/truncate not allowed on employee. Use UPDATE ... SET is_deleted = true.' THEN
                RAISE;
            END IF;
    END;
    BEGIN
        DELETE FROM public.department WHERE deptcode = test_department;
        RAISE EXCEPTION 'The childless department physical delete guard did not run.';
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM <> 'Hard delete/truncate not allowed on department. Use UPDATE ... SET is_deleted = true.' THEN
                RAISE;
            END IF;
    END;
    BEGIN
        DELETE FROM public.job WHERE jobcode = test_job;
        RAISE EXCEPTION 'The childless job physical delete guard did not run.';
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM <> 'Hard delete/truncate not allowed on job. Use UPDATE ... SET is_deleted = true.' THEN
                RAISE;
            END IF;
    END;

    EXECUTE 'ALTER TABLE public.employee DISABLE TRIGGER employee_bd_block';
    DELETE FROM public.employee WHERE empno = test_employee;
    GET DIAGNOSTICS affected_rows = ROW_COUNT;
    IF affected_rows <> 1 THEN
        RAISE EXCEPTION 'The childless employee was unexpectedly blocked by a foreign key.';
    END IF;
    EXECUTE 'ALTER TABLE public.employee ENABLE TRIGGER employee_bd_block';

    EXECUTE 'ALTER TABLE public.department DISABLE TRIGGER department_bd_block';
    DELETE FROM public.department WHERE deptcode = test_department;
    GET DIAGNOSTICS affected_rows = ROW_COUNT;
    IF affected_rows <> 1 THEN
        RAISE EXCEPTION 'The childless department was unexpectedly blocked by a foreign key.';
    END IF;
    EXECUTE 'ALTER TABLE public.department ENABLE TRIGGER department_bd_block';

    EXECUTE 'ALTER TABLE public.job DISABLE TRIGGER job_bd_block';
    DELETE FROM public.job WHERE jobcode = test_job;
    GET DIAGNOSTICS affected_rows = ROW_COUNT;
    IF affected_rows <> 1 THEN
        RAISE EXCEPTION 'The childless job was unexpectedly blocked by a foreign key.';
    END IF;
    EXECUTE 'ALTER TABLE public.job ENABLE TRIGGER job_bd_block';
END;
$$;

ROLLBACK;
