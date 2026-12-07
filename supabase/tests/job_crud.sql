-- Run only against an approved test database after applying the Job migration.
-- Job and rights changes are rolled back.
BEGIN;

DO $$
DECLARE
  manager uuid;
  regular_user uuid;
  add_right bigint;
  edit_right bigint;
  delete_right bigint;
  read_right bigint;
  test_job_code text := 'T' || upper(substr(md5(random()::text), 1, 3));
  current_stamp text;
  regular_actor text;
  manager_actor text;
  rejected boolean;
BEGIN
  SELECT id INTO manager FROM public.profiles
  WHERE role = 'admin' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  SELECT id INTO regular_user FROM public.profiles
  WHERE role = 'user' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  SELECT id INTO add_right FROM public.rights WHERE code = 'HR_JOB_ADD';
  SELECT id INTO edit_right FROM public.rights WHERE code = 'HR_JOB_EDIT';
  SELECT id INTO delete_right FROM public.rights WHERE code = 'HR_JOB_DELETE';
  SELECT id INTO read_right FROM public.rights WHERE code = 'HR_JOB_READ';
  IF manager IS NULL OR regular_user IS NULL OR add_right IS NULL
    OR edit_right IS NULL OR delete_right IS NULL OR read_right IS NULL THEN
    RAISE EXCEPTION 'Test requires active Admin and User accounts and all Job rights.';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.job'::regclass) THEN
    RAISE EXCEPTION 'Job RLS is disabled.';
  END IF;

  PERFORM set_config('app.current_user', regular_user::text, true);
  regular_actor := public.audit_user();
  PERFORM set_config('app.current_user', manager::text, true);
  manager_actor := public.audit_user();

  DELETE FROM public.user_rights
  WHERE user_id = regular_user AND right_id IN (add_right, edit_right, delete_right);
  rejected := false;
  BEGIN
    PERFORM public.save_job_form(regular_user, test_job_code, 'Unauthorized Job', false);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Job permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Job creation without Add Job right was accepted.'; END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, add_right, manager);
  PERFORM public.save_job_form(regular_user, test_job_code, 'Job CRUD test', false);
  SELECT stamp INTO current_stamp FROM public.job_management
  WHERE job_code = test_job_code AND status = 'Active';
  IF current_stamp IS NULL OR current_stamp NOT LIKE ('CREATED ' || regular_actor || ' %') THEN
    RAISE EXCEPTION 'Created job status or stamp was incorrect.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.save_job_form(regular_user, test_job_code, 'Unauthorized edit', true);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Job permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Job edit without Edit Job right was accepted.'; END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, edit_right, manager);
  PERFORM public.save_job_form(regular_user, test_job_code, 'Job CRUD edited', true);
  SELECT stamp INTO current_stamp FROM public.job_management
  WHERE job_code = test_job_code AND job_desc = 'Job CRUD edited';
  IF current_stamp IS NULL OR current_stamp NOT LIKE ('EDITED ' || regular_actor || ' %') THEN
    RAISE EXCEPTION 'Edited job or stamp was incorrect.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.save_job_form(regular_user, test_job_code, ' ', true);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invalid job fields.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Empty job description was accepted.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.change_job_status(regular_user, test_job_code, 'delete');
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Job delete permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Job delete without Delete Job right was accepted.'; END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, delete_right, manager);
  PERFORM public.change_job_status(regular_user, test_job_code, 'delete');
  SELECT stamp INTO current_stamp FROM public.job_management
  WHERE job_code = test_job_code AND status = 'Inactive';
  IF current_stamp IS NULL OR current_stamp NOT LIKE ('DELETED ' || regular_actor || ' %') THEN
    RAISE EXCEPTION 'Soft-deleted job or stamp was incorrect.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.change_job_status(regular_user, test_job_code, 'restore');
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Only managers can restore jobs.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Regular User restore was accepted.'; END IF;

  PERFORM public.change_job_status(manager, test_job_code, 'restore');
  SELECT stamp INTO current_stamp FROM public.job_management
  WHERE job_code = test_job_code AND status = 'Active';
  IF current_stamp IS NULL OR current_stamp NOT LIKE ('RESTORED ' || manager_actor || ' %') THEN
    RAISE EXCEPTION 'Restored job or stamp was incorrect.';
  END IF;

  IF has_function_privilege('anon', 'public.save_job_form(uuid,text,text,boolean)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.save_job_form(uuid,text,text,boolean)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.save_job_form(uuid,text,text,boolean)', 'EXECUTE')
    OR has_function_privilege('anon', 'public.change_job_status(uuid,text,text)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.change_job_status(uuid,text,text)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.change_job_status(uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Unexpected Job function privileges.';
  END IF;
END;
$$;

ROLLBACK;
