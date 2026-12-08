-- Run inside a transaction against the Production-shaped schema; all writes roll back.
BEGIN;

DO $$
DECLARE
  manager_auth_id uuid;
  manager_internal_id bigint;
  regular_auth_id uuid;
  regular_internal_id bigint;
  regular_role_id bigint;
  add_right bigint;
  edit_right bigint;
  delete_right bigint;
  department_code text;
  current_stamp text;
  rejected boolean;
BEGIN
  SELECT app_user.auth_user_id, app_user.id
    INTO manager_auth_id, manager_internal_id
    FROM public.app_user AS app_user
    JOIN public.role AS role ON role.id = app_user.role_id
   WHERE role.name = 'Admin'
     AND role.status = 'Active'
     AND app_user.status = 'Active'
     AND app_user.approval_status = 'approved'
     AND app_user.is_blocked = false
   LIMIT 1;
  SELECT app_user.auth_user_id, app_user.id
    INTO regular_auth_id, regular_internal_id
    FROM public.app_user AS app_user
    JOIN public.role AS role ON role.id = app_user.role_id
   WHERE role.name = 'User'
     AND role.status = 'Active'
     AND app_user.status = 'Active'
     AND app_user.approval_status = 'approved'
     AND app_user.is_blocked = false
   LIMIT 1;
  IF regular_auth_id IS NULL THEN
    SELECT id INTO regular_role_id
      FROM public.role
     WHERE name = 'User'
       AND status = 'Active';
    IF regular_role_id IS NULL THEN
      RAISE EXCEPTION 'Test requires an active User role.';
    END IF;

    SELECT app_user.auth_user_id, app_user.id
      INTO regular_auth_id, regular_internal_id
      FROM public.app_user AS app_user
      JOIN public.role AS role ON role.id = app_user.role_id
     WHERE role.name = 'Superadmin'
       AND role.status = 'Active'
       AND app_user.status = 'Active'
       AND app_user.approval_status = 'approved'
       AND app_user.is_blocked = false
     LIMIT 1;
    IF regular_auth_id IS NULL THEN
      RAISE EXCEPTION
        'Test requires an active User or Superadmin account for the rollback-only User authorization checks.';
    END IF;

    UPDATE public.app_user
       SET role_id = regular_role_id
     WHERE id = regular_internal_id;
  END IF;
  SELECT id INTO add_right FROM public.rights WHERE code = 'HR_DEPARTMENT_ADD';
  SELECT id INTO edit_right FROM public.rights WHERE code = 'HR_DEPARTMENT_EDIT';
  SELECT id INTO delete_right FROM public.rights WHERE code = 'HR_DEPARTMENT_DELETE';

  IF manager_auth_id IS NULL OR regular_auth_id IS NULL
    OR add_right IS NULL OR edit_right IS NULL OR delete_right IS NULL THEN
    RAISE EXCEPTION
      'Test requires an active Admin, a rollback-only User test account, and all Department rights.';
  END IF;

  SELECT lpad(number::text, 3, '0')
    INTO department_code
    FROM generate_series(0, 999) AS number
   WHERE NOT EXISTS (
     SELECT 1
       FROM public.department
      WHERE deptcode = lpad(number::text, 3, '0')
   )
   ORDER BY number
   LIMIT 1;
  IF department_code IS NULL THEN
    RAISE EXCEPTION 'Test requires one unused three-character department code.';
  END IF;

  UPDATE public.user_permission
     SET status = 'Inactive'
   WHERE user_id = regular_internal_id
     AND right_id IN (add_right, edit_right, delete_right)
     AND status = 'Active';

  rejected := false;
  BEGIN
    PERFORM public.save_department_form(
      regular_auth_id, department_code, 'Unauthorized', false
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Department permission required: HR_DEPARTMENT_ADD.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN
    RAISE EXCEPTION 'Department creation without Add right was accepted.';
  END IF;

  INSERT INTO public.user_permission (user_id, right_id, granted_by, status)
  VALUES (regular_internal_id, add_right, manager_internal_id, 'Active')
  ON CONFLICT (user_id, right_id)
  DO UPDATE SET status = 'Active', granted_by = EXCLUDED.granted_by;

  PERFORM public.save_department_form(
    regular_auth_id, department_code, 'Test Dept', false
  );
  SELECT stamp INTO current_stamp
    FROM public.department
   WHERE deptcode = department_code
     AND is_deleted = false;
  IF current_stamp IS NULL
    OR current_stamp NOT LIKE ('CREATED ' || public.audit_user() || ' %') THEN
    RAISE EXCEPTION 'Department creation or audit stamp was incorrect.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.save_department_form(
      regular_auth_id, department_code, 'Unauthorized edit', true
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Department permission required: HR_DEPARTMENT_EDIT.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN
    RAISE EXCEPTION 'Department edit without Edit right was accepted.';
  END IF;

  INSERT INTO public.user_permission (user_id, right_id, granted_by, status)
  VALUES (regular_internal_id, edit_right, manager_internal_id, 'Active')
  ON CONFLICT (user_id, right_id)
  DO UPDATE SET status = 'Active', granted_by = EXCLUDED.granted_by;
  PERFORM public.save_department_form(
    regular_auth_id, department_code, 'Edited Dept', true
  );
  IF NOT EXISTS (
    SELECT 1
      FROM public.department
     WHERE deptcode = department_code
       AND deptname = 'Edited Dept'
       AND is_deleted = false
  ) THEN
    RAISE EXCEPTION 'Department edit failed.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.change_department_status(
      regular_auth_id, department_code, 'delete'
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Department delete permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN
    RAISE EXCEPTION 'Department delete without Delete right was accepted.';
  END IF;

  INSERT INTO public.user_permission (user_id, right_id, granted_by, status)
  VALUES (regular_internal_id, delete_right, manager_internal_id, 'Active')
  ON CONFLICT (user_id, right_id)
  DO UPDATE SET status = 'Active', granted_by = EXCLUDED.granted_by;
  PERFORM public.change_department_status(
    regular_auth_id, department_code, 'delete'
  );
  SELECT stamp INTO current_stamp
    FROM public.department
   WHERE deptcode = department_code
     AND is_deleted = true;
  IF current_stamp IS NULL
    OR current_stamp NOT LIKE ('DELETED ' || public.audit_user() || ' %') THEN
    RAISE EXCEPTION 'Department soft deletion or audit stamp was incorrect.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.change_department_status(
      regular_auth_id, department_code, 'restore'
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Only managers can restore departments.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN
    RAISE EXCEPTION 'Department restore by User was accepted.';
  END IF;

  PERFORM public.change_department_status(
    manager_auth_id, department_code, 'restore'
  );
  SELECT stamp INTO current_stamp
    FROM public.department
   WHERE deptcode = department_code
     AND is_deleted = false;
  IF current_stamp IS NULL
    OR current_stamp NOT LIKE ('RESTORED ' || public.audit_user() || ' %') THEN
    RAISE EXCEPTION 'Department restore or audit stamp was incorrect.';
  END IF;

  IF has_function_privilege(
       'anon',
       'public.save_department_form(uuid,text,text,boolean)',
       'EXECUTE'
     )
    OR has_function_privilege(
       'authenticated',
       'public.save_department_form(uuid,text,text,boolean)',
       'EXECUTE'
     )
    OR NOT has_function_privilege(
       'service_role',
       'public.save_department_form(uuid,text,text,boolean)',
       'EXECUTE'
     )
    OR has_function_privilege(
       'anon',
       'public.change_department_status(uuid,text,text)',
       'EXECUTE'
     )
    OR has_function_privilege(
       'authenticated',
       'public.change_department_status(uuid,text,text)',
       'EXECUTE'
     )
    OR NOT has_function_privilege(
       'service_role',
       'public.change_department_status(uuid,text,text)',
       'EXECUTE'
     ) THEN
    RAISE EXCEPTION 'Unexpected department function privileges.';
  END IF;
END;
$$;

ROLLBACK;
