-- Run after the Employee form, Task 5 soft-delete, and Job History rights
-- migrations are applied to an approved test database. All changes roll back.
BEGIN;

DO $$
DECLARE
  manager uuid := gen_random_uuid();
  regular_user uuid := gen_random_uuid();
  manager_email text := gen_random_uuid()::text || '@example.test';
  regular_user_email text := gen_random_uuid()::text || '@example.test';
  add_right bigint;
  edit_right bigint;
  delete_right bigint;
  employee_delete_right bigint;
  active_job text;
  active_department text;
  employee_no_limit integer;
  test_emp_no text;
  rejected boolean;
  assignment_date date;
  assignment_salary numeric;
  retained_count integer;
  ordered_dates date[];
  history_before jsonb;
  history_after jsonb;
  deleted_stamp text;
BEGIN
  SELECT id INTO add_right FROM public.rights WHERE code = 'HR_JOB_HISTORY_ADD';
  SELECT id INTO edit_right FROM public.rights WHERE code = 'HR_JOB_HISTORY_EDIT';
  SELECT id INTO delete_right FROM public.rights WHERE code = 'HR_JOB_HISTORY_DELETE';
  SELECT id INTO employee_delete_right FROM public.rights WHERE code = 'HR_EMPLOYEE_DELETE';
  SELECT job_code INTO active_job
  FROM public.employee_form_jobs
  WHERE status = 'Active'
  ORDER BY job_code
  LIMIT 1;
  SELECT dept_code INTO active_department
  FROM public.employee_form_departments
  WHERE status = 'Active'
  ORDER BY dept_code
  LIMIT 1;
  SELECT emp_no_max_length INTO employee_no_limit
  FROM public.employee_form_config;

  IF add_right IS NULL OR edit_right IS NULL OR delete_right IS NULL
    OR employee_delete_right IS NULL OR active_job IS NULL OR active_department IS NULL
    OR employee_no_limit IS NULL OR employee_no_limit < 2 THEN
    RAISE EXCEPTION 'Test requires Employee and Job History rights, an active Job and Department, and an Employee number width of at least two characters.';
  END IF;
  IF to_regprocedure('public.save_employee_form(uuid,text,text,text,text,date,date,date,text,text,date,numeric,boolean)') IS NULL
    OR to_regprocedure('public.soft_delete_employee(uuid,text)') IS NULL
    OR to_regprocedure('public.manage_employee_job_history(uuid,text,text,text,date,text,text,date,numeric)') IS NULL THEN
    RAISE EXCEPTION 'Employee form, Task 5 soft-delete, and Job History CRUD migrations must be applied first.';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.employee'::regclass)
    OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.jobhistory'::regclass) THEN
    RAISE EXCEPTION 'Employee and JobHistory RLS must remain enabled.';
  END IF;

  INSERT INTO auth.users (
    id,
    aud,
    role,
    email,
    encrypted_password,
    email_confirmed_at,
    created_at,
    updated_at,
    raw_app_meta_data,
    raw_user_meta_data
  )
  VALUES
    (
      manager,
      'authenticated',
      'authenticated',
      manager_email,
      '',
      now(),
      now(),
      now(),
      '{}'::jsonb,
      '{}'::jsonb
    ),
    (
      regular_user,
      'authenticated',
      'authenticated',
      regular_user_email,
      '',
      now(),
      now(),
      now(),
      '{}'::jsonb,
      '{}'::jsonb
    );
  INSERT INTO public.profiles (
    id,
    first_name,
    last_name,
    email,
    role,
    approval_status,
    is_blocked
  )
  VALUES
    (manager, 'Test', 'Admin', manager_email, 'admin', 'approved', false),
    (regular_user, 'Test', 'User', regular_user_email, 'user', 'approved', false);

  DELETE FROM public.user_rights
  WHERE user_id = regular_user AND right_id IN (add_right, edit_right, delete_right);
  rejected := false;
  BEGIN
    PERFORM public.manage_employee_job_history(
      regular_user, 'add', 'T0000001', NULL, NULL,
      active_job, active_department, '2024-01-01', 42000
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Job History permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN
    RAISE EXCEPTION 'Direct Job History Add without its right was accepted.';
  END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, add_right, manager);
  SELECT 'T' || upper(substr(md5(random()::text), 1, least(7, employee_no_limit - 1)))
  INTO test_emp_no;
  WHILE EXISTS (
    SELECT 1 FROM public.employee_management WHERE emp_no = test_emp_no
  ) LOOP
    SELECT 'T' || upper(substr(md5(random()::text), 1, least(7, employee_no_limit - 1)))
    INTO test_emp_no;
  END LOOP;

  PERFORM public.save_employee_form(
    manager, test_emp_no, 'History', 'Employee', 'F',
    '1980-01-01', '2000-01-01', NULL, active_job, active_department,
    '2000-01-01', 40000, false
  );

  rejected := false;
  BEGIN
    PERFORM public.manage_employee_job_history(
      regular_user, 'add', test_emp_no, NULL, NULL,
      active_job, active_department, '1999-12-31', 41000
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'Invalid effective date:%' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'A Job History date before hire was accepted.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.manage_employee_job_history(
      regular_user, 'add', test_emp_no, NULL, NULL,
      'ZZTEST999', active_department, '2001-01-01', 41000
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invalid Job History Job or Department.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'An invalid Job reference was accepted.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.manage_employee_job_history(
      regular_user, 'add', test_emp_no, NULL, NULL,
      active_job, 'YYTEST999', '2001-01-01', 41000
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invalid Job History Job or Department.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'An invalid Department reference was accepted.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.manage_employee_job_history(
      regular_user, 'add', test_emp_no, NULL, NULL,
      active_job, active_department, '2001-01-01', -1
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invalid Employee Job History fields.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'A negative salary was accepted.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.manage_employee_job_history(
      regular_user, 'add', test_emp_no, NULL, NULL,
      active_job, active_department, '2000-01-01', 41000
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'A Job History record already exists for that effective date.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'A duplicate effective date was accepted.'; END IF;

  PERFORM public.manage_employee_job_history(
    regular_user, 'add', test_emp_no, NULL, NULL,
    active_job, active_department, '2010-01-01', 45000
  );
  PERFORM public.manage_employee_job_history(
    regular_user, 'add', test_emp_no, NULL, NULL,
    active_job, active_department, CURRENT_DATE - 1, 52000
  );
  PERFORM public.manage_employee_job_history(
    regular_user, 'add', test_emp_no, NULL, NULL,
    active_job, active_department, CURRENT_DATE + 10, 53000
  );

  SELECT array_agg(effective_date ORDER BY effective_date)
  INTO ordered_dates
  FROM public.employee_job_history_management
  WHERE emp_no = test_emp_no;
  IF ordered_dates IS DISTINCT FROM ARRAY[
    DATE '2000-01-01', DATE '2010-01-01', CURRENT_DATE - 1, CURRENT_DATE + 10
  ] THEN
    RAISE EXCEPTION 'Job History entries were not retained in effective-date order.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.employee_job_history_management
    WHERE emp_no = test_emp_no AND effective_date = CURRENT_DATE - 1 AND is_current
  ) OR EXISTS (
    SELECT 1 FROM public.employee_job_history_management
    WHERE emp_no = test_emp_no AND effective_date = CURRENT_DATE + 10 AND is_current
  ) THEN
    RAISE EXCEPTION 'Current assignment selection did not exclude future Job History.';
  END IF;
  SELECT eff_date, salary INTO assignment_date, assignment_salary
  FROM public.employee_form_current_assignments
  WHERE emp_no = test_emp_no;
  IF assignment_date <> CURRENT_DATE - 1 OR assignment_salary <> 52000 THEN
    RAISE EXCEPTION 'The current Employee assignment did not use the latest applicable history.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.manage_employee_job_history(
      regular_user, 'edit', test_emp_no, active_job, '2010-01-01',
      active_job, active_department, CURRENT_DATE, 60000
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Job History permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Direct Job History Edit without its right was accepted.'; END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, edit_right, manager);
  PERFORM public.manage_employee_job_history(
    regular_user, 'edit', test_emp_no, active_job, '2010-01-01',
    active_job, active_department, CURRENT_DATE, 60000
  );
  IF NOT EXISTS (
    SELECT 1 FROM public.employee_job_history_management
    WHERE emp_no = test_emp_no AND effective_date = CURRENT_DATE
      AND salary = 60000 AND is_current
  ) THEN
    RAISE EXCEPTION 'Job History edit did not update its effective date, salary, or current assignment.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.manage_employee_job_history(
      regular_user, 'delete', test_emp_no, active_job, CURRENT_DATE,
      NULL, NULL, NULL, NULL
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Job History permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Direct Job History Delete without its right was accepted.'; END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, delete_right, manager);
  PERFORM public.manage_employee_job_history(
    regular_user, 'delete', test_emp_no, active_job, CURRENT_DATE,
    NULL, NULL, NULL, NULL
  );
  SELECT stamp INTO deleted_stamp
  FROM public.employee_job_history_management
  WHERE emp_no = test_emp_no AND effective_date = CURRENT_DATE AND status = 'Inactive';
  IF deleted_stamp IS NULL OR deleted_stamp NOT LIKE 'DELETED %' THEN
    RAISE EXCEPTION 'Soft-deleted Job History was not retained with its deletion stamp.';
  END IF;
  SELECT count(*) INTO retained_count
  FROM public.employee_job_history_management
  WHERE emp_no = test_emp_no;
  IF retained_count <> 4 THEN
    RAISE EXCEPTION 'Soft-deleting Job History removed its audit record.';
  END IF;
  SELECT eff_date, salary INTO assignment_date, assignment_salary
  FROM public.employee_form_current_assignments
  WHERE emp_no = test_emp_no;
  IF assignment_date <> CURRENT_DATE - 1 OR assignment_salary <> 52000 THEN
    RAISE EXCEPTION 'Deleting the current Job History entry did not restore the previous applicable assignment.';
  END IF;

  SELECT jsonb_agg(to_jsonb(history) ORDER BY effective_date, job_code)
  INTO history_before
  FROM public.employee_job_history_management AS history
  WHERE emp_no = test_emp_no;
  rejected := false;
  BEGIN
    PERFORM public.soft_delete_employee(regular_user, test_emp_no);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Employee delete permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN
    RAISE EXCEPTION 'Employee deletion without its right was accepted.';
  END IF;
  PERFORM public.soft_delete_employee(manager, test_emp_no);
  SELECT jsonb_agg(to_jsonb(history) ORDER BY effective_date, job_code)
  INTO history_after
  FROM public.employee_job_history_management AS history
  WHERE emp_no = test_emp_no;
  IF history_before IS DISTINCT FROM history_after THEN
    RAISE EXCEPTION 'Employee soft deletion changed or removed its Job History records.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.employee_management
    WHERE emp_no = test_emp_no AND status = 'Inactive'
  ) THEN
    RAISE EXCEPTION 'The employee soft-delete fixture did not become inactive.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.manage_employee_job_history(
      regular_user, 'add', test_emp_no, NULL, NULL,
      active_job, active_department, CURRENT_DATE + 11, 54000
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Employee not found or inactive.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Job History was changed after Employee soft deletion.'; END IF;

  IF has_function_privilege(
    'anon',
    'public.manage_employee_job_history(uuid,text,text,text,date,text,text,date,numeric)',
    'EXECUTE'
  ) OR has_function_privilege(
    'authenticated',
    'public.manage_employee_job_history(uuid,text,text,text,date,text,text,date,numeric)',
    'EXECUTE'
  ) OR NOT has_function_privilege(
    'service_role',
    'public.manage_employee_job_history(uuid,text,text,text,date,text,text,date,numeric)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Unexpected Job History RPC privileges.';
  END IF;
END;
$$;

ROLLBACK;
