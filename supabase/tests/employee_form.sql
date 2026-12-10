-- Run only against an approved test database after applying the Employee form and
-- Employee record form migrations.
-- Employee, JobHistory, and permission changes are rolled back.
BEGIN;

DO $$
DECLARE
  manager uuid;
  regular_user uuid;
  add_right bigint;
  edit_right bigint;
  active_job text;
  active_department text;
  test_emp_no text;
  basic_emp_no text;
  regular_actor text;
  current_stamp text;
  assignment_count integer;
  basic_assignment_count integer;
  rejected boolean;
BEGIN
  SELECT id INTO manager FROM public.profiles
  WHERE role = 'admin' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  SELECT id INTO regular_user FROM public.profiles
  WHERE role = 'user' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  SELECT id INTO add_right FROM public.rights WHERE code = 'HR_EMPLOYEE_ADD' AND status = 'Active';
  SELECT id INTO edit_right FROM public.rights WHERE code = 'HR_EMPLOYEE_EDIT' AND status = 'Active';
  SELECT job_code INTO active_job
  FROM public.employee_form_jobs WHERE status = 'Active' ORDER BY job_code LIMIT 1;
  SELECT dept_code INTO active_department
  FROM public.employee_form_departments WHERE status = 'Active' ORDER BY dept_code LIMIT 1;

  IF manager IS NULL OR regular_user IS NULL OR add_right IS NULL OR edit_right IS NULL
    OR active_job IS NULL OR active_department IS NULL THEN
    RAISE EXCEPTION 'Test requires active Admin and User accounts, Employee Add/Edit rights, and active Job/Department records.';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.employee'::regclass)
    OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.jobhistory'::regclass) THEN
    RAISE EXCEPTION 'Employee and JobHistory RLS must remain enabled.';
  END IF;

  PERFORM set_config('app.current_user', regular_user::text, true);
  regular_actor := public.audit_user();

  SELECT 'T' || upper(substr(md5(random()::text), 1, 4))
  INTO test_emp_no;
  WHILE EXISTS (
    SELECT 1 FROM public.employee_management WHERE emp_no = test_emp_no
  ) LOOP
    SELECT 'T' || upper(substr(md5(random()::text), 1, 4))
    INTO test_emp_no;
  END LOOP;

  DELETE FROM public.user_rights
  WHERE user_id = regular_user AND right_id IN (add_right, edit_right);
  rejected := false;
  BEGIN
    PERFORM public.save_employee_form(
      regular_user, test_emp_no, 'Form', 'Employee', 'F',
      '1990-01-01', '2020-01-01', NULL, active_job, active_department,
      '2020-01-01', 45000, false
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Employee permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Employee creation without Add Employee right was accepted.'; END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, add_right, manager);
  PERFORM public.save_employee_form(
    regular_user, test_emp_no, 'Form', 'Employee', 'F',
    '1990-01-01', '2020-01-01', NULL, active_job, active_department,
    '2020-01-01', 45000, false
  );
  SELECT stamp INTO current_stamp FROM public.employee_management
  WHERE emp_no = test_emp_no AND status = 'Active';
  IF current_stamp IS NULL OR current_stamp NOT LIKE ('CREATED ' || regular_actor || ' %') THEN
    RAISE EXCEPTION 'Created Employee status or system stamp was incorrect.';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM public.employee_form_current_assignments
    WHERE emp_no = test_emp_no
      AND job_code = active_job
      AND dept_code = active_department
      AND eff_date = '2020-01-01'
      AND salary = 45000
  ) THEN
    RAISE EXCEPTION 'Initial valid Job/Department assignment was not created.';
  END IF;

  DELETE FROM public.user_rights
  WHERE user_id = regular_user AND right_id = edit_right;
  rejected := false;
  BEGIN
    PERFORM public.save_employee_form(
      regular_user, test_emp_no, 'Edited', 'Employee', 'F',
      '1990-01-01', '2020-01-01', NULL, active_job, active_department,
      '2020-01-01', 45000, true
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Employee permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Employee edit without Edit Employee right was accepted.'; END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, edit_right, manager);

  rejected := false;
  BEGIN
    PERFORM public.save_employee_form(
      regular_user, test_emp_no, 'Edited', 'Employee', 'F',
      '1990-01-01', '2020-01-01', '2019-12-31', active_job, active_department,
      '2020-01-01', 45000, true
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invalid employee fields.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Separation before hire date was accepted.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.save_employee_form(
      regular_user, test_emp_no, 'Edited', 'Employee', 'F',
      '1990-01-01', '2020-01-01', NULL, 'NO_SUCH_JOB', active_department,
      '2021-01-01', 46000, true
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'Invalid Job or Department:%' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Invalid Job reference was accepted.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.save_employee_form(
      regular_user, test_emp_no, 'Edited', 'Employee', 'F',
      '1990-01-01', '2020-01-01', NULL, active_job, 'NO_SUCH_DEPARTMENT',
      '2021-01-01', 46000, true
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'Invalid Job or Department:%' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Invalid Department reference was accepted.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.save_employee_form(
      regular_user, test_emp_no, 'Edited', 'Employee', 'F',
      '1990-01-01', '2020-01-01', NULL, active_job, active_department,
      '2020-01-01', 46000, true
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'Invalid assignment effective date:%' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'A changed assignment using an old effective date was accepted.'; END IF;

  PERFORM public.save_employee_form(
    regular_user, test_emp_no, 'Edited', 'Employee', 'F',
    '1990-01-01', '2020-01-01', NULL, active_job, active_department,
    '2021-01-01', 46000, true
  );
  SELECT count(*) INTO assignment_count
  FROM public.employee_form_current_assignments
  WHERE emp_no = test_emp_no;
  IF assignment_count <> 1 THEN
    RAISE EXCEPTION 'Expected one current Employee assignment after editing.';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM public.employee_form_current_assignments
    WHERE emp_no = test_emp_no AND eff_date = '2021-01-01' AND salary = 46000
  ) THEN
    RAISE EXCEPTION 'Edited JobHistory assignment did not preserve the new effective date and salary.';
  END IF;
  SELECT stamp INTO current_stamp FROM public.employee_management
  WHERE emp_no = test_emp_no AND status = 'Active';
  IF current_stamp IS NULL OR current_stamp NOT LIKE ('EDITED ' || regular_actor || ' %') THEN
    RAISE EXCEPTION 'Edited Employee system stamp was incorrect.';
  END IF;

  IF has_function_privilege(
    'anon',
    'public.save_employee_form(uuid,text,text,text,text,date,date,date,text,text,date,numeric,boolean)',
    'EXECUTE'
  ) OR has_function_privilege(
    'authenticated',
    'public.save_employee_form(uuid,text,text,text,text,date,date,date,text,text,date,numeric,boolean)',
    'EXECUTE'
  ) OR NOT has_function_privilege(
    'service_role',
    'public.save_employee_form(uuid,text,text,text,text,date,date,date,text,text,date,numeric,boolean)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Unexpected Employee form RPC privileges.';
  END IF;

  SELECT 'B' || upper(substr(md5(random()::text), 1, 4))
  INTO basic_emp_no;
  WHILE EXISTS (
    SELECT 1 FROM public.employee_management WHERE emp_no = basic_emp_no
  ) LOOP
    SELECT 'B' || upper(substr(md5(random()::text), 1, 4))
    INTO basic_emp_no;
  END LOOP;

  DELETE FROM public.user_rights
  WHERE user_id = regular_user AND right_id = add_right;
  rejected := false;
  BEGIN
    PERFORM public.save_employee_record(
      regular_user, basic_emp_no, 'Basic', 'Employee', 'M',
      '1992-01-01', '2020-01-01', NULL, false
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Employee permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Employee record creation without Add Employee right was accepted.'; END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, add_right, manager);
  PERFORM public.save_employee_record(
    regular_user, basic_emp_no, 'Basic', 'Employee', 'M',
    '1992-01-01', '2020-01-01', NULL, false
  );
  IF NOT EXISTS (
    SELECT 1 FROM public.employee_management
    WHERE emp_no = basic_emp_no AND status = 'Active' AND first_name = 'Basic'
  ) THEN
    RAISE EXCEPTION 'Employee-only creation did not save an active Employee.';
  END IF;
  SELECT stamp INTO current_stamp FROM public.employee_management
  WHERE emp_no = basic_emp_no AND status = 'Active';
  IF current_stamp IS NULL OR current_stamp NOT LIKE ('CREATED ' || regular_actor || ' %') THEN
    RAISE EXCEPTION 'Employee-only creation did not preserve the audit stamp.';
  END IF;
  SELECT count(*) INTO basic_assignment_count
  FROM public.employee_form_current_assignments
  WHERE emp_no = basic_emp_no;
  IF basic_assignment_count <> 0 THEN
    RAISE EXCEPTION 'Employee-only creation unexpectedly created Job History.';
  END IF;

  DELETE FROM public.user_rights
  WHERE user_id = regular_user AND right_id = edit_right;
  rejected := false;
  BEGIN
    PERFORM public.save_employee_record(
      regular_user, basic_emp_no, 'Edited', 'Employee', 'M',
      '1992-01-01', '2020-01-01', NULL, true
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Employee permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Employee record edit without Edit Employee right was accepted.'; END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, edit_right, manager);
  PERFORM public.save_employee_record(
    regular_user, basic_emp_no, 'Edited', 'Employee', 'M',
    '1992-01-01', '2020-01-01', NULL, true
  );
  IF NOT EXISTS (
    SELECT 1 FROM public.employee_management
    WHERE emp_no = basic_emp_no AND first_name = 'Edited'
  ) THEN
    RAISE EXCEPTION 'Employee-only edit did not save Employee details.';
  END IF;
  SELECT stamp INTO current_stamp FROM public.employee_management
  WHERE emp_no = basic_emp_no AND status = 'Active';
  IF current_stamp IS NULL OR current_stamp NOT LIKE ('EDITED ' || regular_actor || ' %') THEN
    RAISE EXCEPTION 'Employee-only edit did not preserve the audit stamp.';
  END IF;
  SELECT count(*) INTO basic_assignment_count
  FROM public.employee_form_current_assignments
  WHERE emp_no = basic_emp_no;
  IF basic_assignment_count <> 0 THEN
    RAISE EXCEPTION 'Employee-only edit unexpectedly created Job History.';
  END IF;

  IF has_function_privilege(
    'anon',
    'public.save_employee_record(uuid,text,text,text,text,date,date,date,boolean)',
    'EXECUTE'
  ) OR has_function_privilege(
    'authenticated',
    'public.save_employee_record(uuid,text,text,text,text,date,date,date,boolean)',
    'EXECUTE'
  ) OR NOT has_function_privilege(
    'service_role',
    'public.save_employee_record(uuid,text,text,text,text,date,date,date,boolean)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Unexpected Employee record RPC privileges.';
  END IF;
END;
$$;

ROLLBACK;
