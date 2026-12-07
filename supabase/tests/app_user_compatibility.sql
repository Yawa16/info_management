-- Run after the compatibility migration in a disposable/approved database.
-- The transaction rolls back account edits, permission changes, and audit rows.
BEGIN;

DO $$
DECLARE
  manager_auth_id uuid;
  regular_auth_id uuid;
  regular_internal_id bigint;
  regular_role_id bigint;
  right_to_test bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1
      FROM pg_class
     WHERE oid = 'public.profiles'::regclass
       AND relkind IN ('r', 'p')
  ) OR NOT EXISTS (
    SELECT 1
      FROM pg_class
     WHERE oid = 'public.user_rights'::regclass
       AND relkind IN ('r', 'p')
  ) THEN
    RAISE EXCEPTION 'Compatibility must preserve physical profiles and user_rights tables.';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.profiles AS profile
      FULL JOIN public.app_user AS app_user
        ON app_user.auth_user_id = profile.id
     WHERE profile.id IS NULL OR app_user.id IS NULL
  ) THEN
    RAISE EXCEPTION 'Every profile must map to exactly one app_user.';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.user_permission AS permission
      JOIN public.app_user AS target ON target.id = permission.user_id
      JOIN public.app_user AS grantor ON grantor.id = permission.granted_by
      LEFT JOIN public.user_rights AS legacy
        ON legacy.user_id = target.auth_user_id
       AND legacy.right_id = permission.right_id
     WHERE permission.status = 'Active'
       AND (
         legacy.user_id IS NULL
         OR legacy.granted_by IS DISTINCT FROM grantor.auth_user_id
         OR legacy.granted_at IS DISTINCT FROM permission.granted_at
       )
  ) OR EXISTS (
    SELECT 1
      FROM public.user_rights AS legacy
      LEFT JOIN public.app_user AS target
        ON target.auth_user_id = legacy.user_id
      LEFT JOIN public.app_user AS grantor
        ON grantor.auth_user_id = legacy.granted_by
      LEFT JOIN public.user_permission AS permission
        ON permission.user_id = target.id
       AND permission.right_id = legacy.right_id
       AND permission.status = 'Active'
     WHERE target.id IS NULL
        OR grantor.id IS NULL
        OR permission.user_id IS NULL
        OR permission.granted_by <> grantor.id
        OR permission.granted_at IS DISTINCT FROM legacy.granted_at
  ) THEN
    RAISE EXCEPTION 'Active user_permission and user_rights grants are not synchronized.';
  END IF;

  SELECT app_user.auth_user_id
    INTO manager_auth_id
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
        'Test requires an active User or Superadmin account for the rollback-only User checks.';
    END IF;

    UPDATE public.app_user
       SET role_id = regular_role_id
     WHERE id = regular_internal_id;
  END IF;
  SELECT id
    INTO right_to_test
    FROM public.rights
   WHERE status = 'Active'
   ORDER BY id
   LIMIT 1;

  IF manager_auth_id IS NULL OR regular_auth_id IS NULL OR right_to_test IS NULL THEN
    RAISE EXCEPTION
      'Test requires an active Admin, a rollback-only User test account, and a catalogue right.';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', manager_auth_id::text, true);
  PERFORM set_config('request.jwt.claim.role', 'service_role', true);
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub', manager_auth_id, 'role', 'service_role')::text,
    true
  );
  PERFORM set_config('app.current_user', manager_auth_id::text, true);

  UPDATE public.profiles
     SET first_name = 'Compatibility Test'
   WHERE id = regular_auth_id;
  IF NOT EXISTS (
    SELECT 1
      FROM public.app_user
     WHERE auth_user_id = regular_auth_id
       AND first_name = 'Compatibility Test'
  ) THEN
    RAISE EXCEPTION 'A profile update did not synchronize to app_user.';
  END IF;

  UPDATE public.app_user
     SET first_name = 'Compatibility Sync'
   WHERE id = regular_internal_id;
  IF NOT EXISTS (
    SELECT 1
      FROM public.profiles
     WHERE id = regular_auth_id
       AND first_name = 'Compatibility Sync'
  ) THEN
    RAISE EXCEPTION 'An app_user update did not synchronize to profiles.';
  END IF;

  PERFORM public.save_user_rights(
    manager_auth_id,
    regular_auth_id,
    ARRAY[right_to_test]::bigint[]
  );
  IF NOT EXISTS (
    SELECT 1
      FROM public.user_permission
     WHERE user_id = regular_internal_id
       AND right_id = right_to_test
       AND status = 'Active'
  ) OR NOT EXISTS (
    SELECT 1
      FROM public.user_rights
     WHERE user_id = regular_auth_id
       AND right_id = right_to_test
  ) THEN
    RAISE EXCEPTION 'Granting a right did not synchronize both permission tables.';
  END IF;

  PERFORM public.save_user_rights(
    manager_auth_id,
    regular_auth_id,
    ARRAY[]::bigint[]
  );
  IF EXISTS (
    SELECT 1
      FROM public.user_rights
     WHERE user_id = regular_auth_id
       AND right_id = right_to_test
  ) OR NOT EXISTS (
    SELECT 1
      FROM public.user_permission
     WHERE user_id = regular_internal_id
       AND right_id = right_to_test
       AND status = 'Inactive'
  ) THEN
    RAISE EXCEPTION 'Revoking a right did not synchronize both permission tables.';
  END IF;
END;
$$;

ROLLBACK;
