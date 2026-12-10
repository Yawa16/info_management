-- Run only against an approved test database after applying the Employee
-- delete/restore migration. Employee and JobHistory changes roll back.
BEGIN;

DO $$
DECLARE
  manager uuid;
  regular_user uuid;
  delete_right bigint;
  active_job text;
  active_department text;
  test_emp_no text;
  history_before jsonb;
  history_after jsonb;
  employee_status text;
  employee_sep_date date;
  employee_stamp text;
  stamp_actor text;
  rejected boolean;
BEGIN
  SELECT id INTO manager FROM public.profiles
  WHERE role = 'admin' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  SELECT id INTO regular_user FROM public.profiles
  WHERE role = 'user' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  SELECT id INTO delete_right FROM public.rights
  WHERE code = 'HR_EMPLOYEE_DELETE' AND status = 'Active';
  SELECT job_code INTO active_job
  FROM public.employee_form_jobs WHERE status = 'Active' ORDER BY job_code LIMIT 1;
  SELECT dept_code INTO active_department
  FROM public.employee_form_departments WHERE status = 'Active' ORDER BY dept_code LIMIT 1;

  IF manager IS NULL OR regular_user IS NULL OR delete_right IS NULL
    OR active_job IS NULL OR active_department IS NULL THEN
    RAISE EXCEPTION 'Test requires an active Admin and User, Employee Delete right, and active Job/Department.';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.employee'::regclass)
    OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.jobhistory'::regclass) THEN
    RAISE EXCEPTION 'Employee and JobHistory RLS must remain enabled.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename IN ('employee', 'jobhistory')
      AND cmd <> 'SELECT'
  ) THEN
    RAISE EXCEPTION 'Employee and JobHistory must not have direct-client write policies.';
  END IF;

  SELECT 'T' || upper(substr(md5(random()::text), 1, 4))
  INTO test_emp_no;
  WHILE EXISTS (
    SELECT 1 FROM public.employee_management WHERE emp_no = test_emp_no
  ) LOOP
    SELECT 'T' || upper(substr(md5(random()::text), 1, 4))
    INTO test_emp_no;
  END LOOP;

  PERFORM public.save_employee_form(
    manager, test_emp_no, 'Delete', 'Restore', 'F',
    '1990-01-01', '2020-01-01', NULL, active_job, active_department,
    '2020-01-01', 45000, false
  );
  PERFORM public.save_employee_form(
    manager, test_emp_no, 'Delete', 'Restore', 'F',
    '1990-01-01', '2020-01-01', '2022-01-01', active_job, active_department,
    '2020-01-01', 45000, true
  );
  SELECT status, sep_date INTO employee_status, employee_sep_date
  FROM public.employee_management WHERE emp_no = test_emp_no;
  IF employee_status <> 'Active' OR employee_sep_date <> '2022-01-01' THEN
    RAISE EXCEPTION 'Editing a separation date changed Employee record status or failed to save the date.';
  END IF;

  SELECT to_jsonb(history) INTO history_before
  FROM public.jobhistory history
  WHERE coalesce(to_jsonb(history) ->> 'emp_no', to_jsonb(history) ->> 'empno') = test_emp_no;
  IF history_before IS NULL THEN
    RAISE EXCEPTION 'Employee JobHistory fixture was not created.';
  END IF;

  DELETE FROM public.user_rights
  WHERE user_id = regular_user AND right_id = delete_right;
  rejected := false;
  BEGIN
    PERFORM public.soft_delete_employee(regular_user, test_emp_no);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Employee delete permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Delete without HR_EMPLOYEE_DELETE was accepted.'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.employee_management
    WHERE emp_no = test_emp_no AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Refused delete changed the Employee.';
  END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, delete_right, manager);
  PERFORM public.soft_delete_employee(regular_user, test_emp_no);

  SELECT status, sep_date, stamp
  INTO employee_status, employee_sep_date, employee_stamp
  FROM public.employee_management WHERE emp_no = test_emp_no;
  stamp_actor := public.audit_user();
  IF employee_status <> 'Inactive'
    OR employee_sep_date <> '2022-01-01'
    OR employee_stamp IS NULL
    OR employee_stamp NOT LIKE ('DELETED ' || stamp_actor || ' %') THEN
    RAISE EXCEPTION 'Soft delete state mismatch: status %, separation date %, stamp %.',
      employee_status, employee_sep_date, employee_stamp;
  END IF;
  SELECT to_jsonb(history) INTO history_after
  FROM public.jobhistory history
  WHERE coalesce(to_jsonb(history) ->> 'emp_no', to_jsonb(history) ->> 'empno') = test_emp_no;
  IF history_after IS DISTINCT FROM history_before THEN
    RAISE EXCEPTION 'Soft delete changed or removed the Employee JobHistory row.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.restore_employee(regular_user, test_emp_no);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Only managers can restore employees.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Restore by a regular User was accepted.'; END IF;

  PERFORM public.restore_employee(manager, test_emp_no);
  SELECT status, sep_date, stamp
  INTO employee_status, employee_sep_date, employee_stamp
  FROM public.employee_management WHERE emp_no = test_emp_no;
  stamp_actor := public.audit_user();
  IF employee_status <> 'Active'
    OR employee_sep_date <> '2022-01-01'
    OR employee_stamp IS NULL
    OR employee_stamp NOT LIKE ('RESTORED ' || stamp_actor || ' %') THEN
    RAISE EXCEPTION 'Restore did not reactivate the Employee or preserve its separation date and stamp.';
  END IF;
  SELECT to_jsonb(history) INTO history_after
  FROM public.jobhistory history
  WHERE coalesce(to_jsonb(history) ->> 'emp_no', to_jsonb(history) ->> 'empno') = test_emp_no;
  IF history_after IS DISTINCT FROM history_before THEN
    RAISE EXCEPTION 'Restore changed or removed the Employee JobHistory row.';
  END IF;

  IF has_function_privilege('anon', 'public.soft_delete_employee(uuid,text)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.soft_delete_employee(uuid,text)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.soft_delete_employee(uuid,text)', 'EXECUTE')
    OR has_function_privilege('anon', 'public.restore_employee(uuid,text)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.restore_employee(uuid,text)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.restore_employee(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Unexpected Employee delete/restore RPC privileges.';
  END IF;
END;
$$;

ROLLBACK;
