DO $$
BEGIN
  IF to_regclass('public.app_user') IS NULL
    OR to_regclass('public.role') IS NULL
    OR to_regclass('public.user_permission') IS NULL
    OR to_regclass('public.rights') IS NULL
    OR to_regclass('public.module') IS NULL
    OR to_regclass('public.audit_log') IS NULL
    OR to_regprocedure('public.audit_set_stamp()') IS NULL
    OR to_regprocedure('public.audit_record_change()') IS NULL THEN
    RAISE EXCEPTION 'The Production app_user, permission, and audit schema is required.';
  END IF;
  IF EXISTS (
    SELECT 1
      FROM pg_class
     WHERE oid = to_regclass('public.profiles')
       AND relkind IN ('r', 'p')
  ) OR EXISTS (
    SELECT 1
      FROM pg_class
     WHERE oid = to_regclass('public.user_rights')
       AND relkind IN ('r', 'p')
  ) THEN
    RAISE EXCEPTION 'Compatibility views cannot replace existing profiles or user_rights tables.';
  END IF;
END;
$$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
      FROM pg_trigger AS trigger_row
     WHERE trigger_row.tgrelid = 'public.user_permission'::regclass
       AND NOT trigger_row.tgisinternal
       AND trigger_row.tgfoid = 'public.audit_set_stamp()'::regprocedure
  ) THEN
    CREATE TRIGGER zz_audit_stamp_user_permission
      BEFORE INSERT OR UPDATE ON public.user_permission
      FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM pg_trigger AS trigger_row
     WHERE trigger_row.tgrelid = 'public.user_permission'::regclass
       AND NOT trigger_row.tgisinternal
       AND trigger_row.tgfoid = 'public.audit_record_change()'::regprocedure
  ) THEN
    CREATE TRIGGER zz_audit_log_user_permission
      AFTER INSERT OR UPDATE OR DELETE ON public.user_permission
      FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('user_id', 'right_id');
  END IF;
END;
$$;

CREATE OR REPLACE VIEW public.profiles
WITH (security_barrier = true)
AS
SELECT app_user.auth_user_id AS id,
       app_user.first_name,
       app_user.last_name,
       app_user.email,
       lower(role.name) AS role,
       CASE
         WHEN app_user.approval_status = 'pending'
           AND app_user.status = 'Inactive' THEN 'rejected'
         ELSE app_user.approval_status
       END AS approval_status,
       auth_user.created_at,
       (
         app_user.is_blocked
         OR (
           app_user.status = 'Inactive'
           AND app_user.approval_status = 'approved'
         )
       ) AS is_blocked,
       app_user.must_set_password AS must_change_password
  FROM public.app_user AS app_user
  JOIN public.role AS role ON role.id = app_user.role_id
  JOIN auth.users AS auth_user ON auth_user.id = app_user.auth_user_id
 WHERE auth.role() = 'service_role'
    OR (
      role.status = 'Active'
      AND (
        auth.uid() = app_user.auth_user_id
        OR EXISTS (
      SELECT 1
        FROM public.app_user AS actor
        JOIN public.role AS actor_role ON actor_role.id = actor.role_id
       WHERE actor.auth_user_id = auth.uid()
         AND actor.status = 'Active'
         AND actor.approval_status = 'approved'
         AND actor.is_blocked = false
         AND actor_role.status = 'Active'
         AND actor.auth_user_id <> app_user.auth_user_id
         AND (
           actor_role.name = 'Superadmin'
           OR (
             actor_role.name = 'Admin'
             AND role.name IN ('Admin', 'User')
           )
         )
        )
      )
    );

CREATE OR REPLACE VIEW public.user_rights
WITH (security_barrier = true)
AS
SELECT target.auth_user_id AS user_id,
       permission.right_id,
       grantor.auth_user_id AS granted_by,
       permission.granted_at
  FROM public.user_permission AS permission
  JOIN public.app_user AS target ON target.id = permission.user_id
  JOIN public.app_user AS grantor ON grantor.id = permission.granted_by
 WHERE permission.status = 'Active';

REVOKE ALL ON public.profiles FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.profiles TO authenticated, service_role;
GRANT INSERT, UPDATE ON public.profiles TO service_role;
GRANT UPDATE ON public.profiles TO authenticated;
REVOKE ALL ON public.user_rights FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.user_rights TO service_role;

CREATE OR REPLACE FUNCTION public.profiles_compat_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  caller_role text := auth.role();
  actor_id uuid := auth.uid();
  actor_role text;
  target_role text;
  actor_status text;
  actor_approval text;
  actor_blocked boolean;
  target public.app_user%ROWTYPE;
  next_role_id bigint;
  next_approval_status text;
  next_status text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF caller_role IS DISTINCT FROM 'service_role' THEN
      RAISE EXCEPTION 'Only the trusted server may create user profiles.'
        USING ERRCODE = '42501';
    END IF;
    IF NEW.id IS NULL
      OR NEW.first_name IS NULL
      OR length(btrim(NEW.first_name)) NOT BETWEEN 1 AND 80
      OR NEW.last_name IS NULL
      OR length(btrim(NEW.last_name)) NOT BETWEEN 1 AND 80
      OR NEW.email IS NULL
      OR length(btrim(NEW.email)) NOT BETWEEN 3 AND 254
      OR NEW.role IS NULL
      OR NEW.role NOT IN ('user', 'admin', 'superadmin')
      OR NEW.approval_status IS NULL
      OR NEW.approval_status NOT IN ('pending', 'active', 'approved') THEN
      RAISE EXCEPTION 'Invalid user profile fields.';
    END IF;

    SELECT role.id
      INTO next_role_id
      FROM public.role AS role
     WHERE lower(role.name) = NEW.role
       AND role.status = 'Active';
    IF next_role_id IS NULL THEN
      RAISE EXCEPTION 'Requested user role is unavailable.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = NEW.id) THEN
      RAISE EXCEPTION 'The authenticated account does not exist.';
    END IF;

    INSERT INTO public.app_user (
      auth_user_id,
      first_name,
      last_name,
      email,
      role_id,
      is_blocked,
      approval_status,
      must_set_password,
      status
    )
    VALUES (
      NEW.id,
      btrim(NEW.first_name),
      btrim(NEW.last_name),
      lower(btrim(NEW.email)),
      next_role_id,
      COALESCE(NEW.is_blocked, false),
      CASE WHEN NEW.approval_status = 'pending' THEN 'pending' ELSE 'approved' END,
      COALESCE(NEW.must_change_password, true),
      'Active'
    );
    RETURN NEW;
  END IF;

  SELECT *
    INTO target
    FROM public.app_user
   WHERE auth_user_id = OLD.id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User profile not found.';
  END IF;
  SELECT lower(role.name)
    INTO target_role
    FROM public.role AS role
   WHERE role.id = target.role_id;

  IF NEW.id IS DISTINCT FROM OLD.id
    OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'User identity and creation time cannot be changed.'
      USING ERRCODE = '42501';
  END IF;

  IF caller_role IS DISTINCT FROM 'service_role' THEN
    IF actor_id IS NULL THEN
      RAISE EXCEPTION 'A signed-in account is required to update a profile.'
        USING ERRCODE = '42501';
    END IF;
    SELECT lower(role.name), app_user.status, app_user.approval_status, app_user.is_blocked
      INTO actor_role, actor_status, actor_approval, actor_blocked
      FROM public.app_user AS app_user
      JOIN public.role AS role ON role.id = app_user.role_id
     WHERE app_user.auth_user_id = actor_id
       AND role.status = 'Active';
    IF NOT FOUND
      OR actor_status <> 'Active'
      OR actor_approval <> 'approved'
      OR actor_blocked THEN
      RAISE EXCEPTION 'An active, approved account is required to update profiles.'
        USING ERRCODE = '42501';
    END IF;

    IF OLD.id = actor_id THEN
      IF NEW.role IS DISTINCT FROM OLD.role
        OR NEW.approval_status IS DISTINCT FROM OLD.approval_status
        OR NEW.is_blocked IS DISTINCT FROM OLD.is_blocked THEN
        RAISE EXCEPTION 'You cannot change your own role, approval, or blocked status.'
          USING ERRCODE = '42501';
      END IF;
    ELSE
      IF actor_role NOT IN ('admin', 'superadmin')
        OR (
          actor_role = 'admin'
          AND target_role <> 'user'
        ) THEN
        RAISE EXCEPTION 'You are not allowed to manage this account.'
          USING ERRCODE = '42501';
      END IF;

      IF NEW.role IS DISTINCT FROM OLD.role
        AND (
          actor_role <> 'superadmin'
          OR target_role NOT IN ('admin', 'user')
          OR NEW.role NOT IN ('admin', 'user')
        ) THEN
        RAISE EXCEPTION 'Only a Superadmin may change an Admin or User role.'
          USING ERRCODE = '42501';
      END IF;

      IF NEW.approval_status IS DISTINCT FROM OLD.approval_status
        AND (
          actor_role <> 'superadmin'
          OR target_role <> 'user'
          OR OLD.approval_status <> 'pending'
          OR NEW.approval_status NOT IN ('active', 'approved', 'rejected')
        ) THEN
        RAISE EXCEPTION 'Only a Superadmin may approve or reject a pending User.'
          USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;

  IF NEW.first_name IS NULL
    OR length(btrim(NEW.first_name)) NOT BETWEEN 1 AND 80
    OR NEW.last_name IS NULL
    OR length(btrim(NEW.last_name)) NOT BETWEEN 1 AND 80
    OR NEW.email IS NULL
    OR length(btrim(NEW.email)) NOT BETWEEN 3 AND 254 THEN
    RAISE EXCEPTION 'Invalid user profile fields.';
  END IF;

  next_role_id := target.role_id;
  IF NEW.role IS DISTINCT FROM OLD.role THEN
    SELECT role.id
      INTO next_role_id
      FROM public.role AS role
     WHERE lower(role.name) = NEW.role
       AND role.status = 'Active';
    IF next_role_id IS NULL THEN
      RAISE EXCEPTION 'Requested user role is unavailable.';
    END IF;
  END IF;

  next_approval_status := target.approval_status;
  next_status := target.status;
  IF NEW.approval_status IS DISTINCT FROM OLD.approval_status THEN
    CASE NEW.approval_status
      WHEN 'active' THEN
        next_approval_status := 'approved';
        next_status := 'Active';
      WHEN 'approved' THEN
        next_approval_status := 'approved';
        next_status := 'Active';
      WHEN 'pending' THEN
        next_approval_status := 'pending';
        next_status := 'Active';
      WHEN 'rejected' THEN
        next_approval_status := 'pending';
        next_status := 'Inactive';
      ELSE
        RAISE EXCEPTION 'Invalid approval status.';
    END CASE;
  END IF;

  IF NEW.is_blocked IS DISTINCT FROM OLD.is_blocked THEN
    IF NOT (caller_role = 'service_role')
      AND (OLD.id = actor_id OR actor_role NOT IN ('admin', 'superadmin')) THEN
      RAISE EXCEPTION 'You are not allowed to change this account status.'
        USING ERRCODE = '42501';
    END IF;
    IF NEW.is_blocked = false AND next_status = 'Inactive'
      AND next_approval_status = 'approved' THEN
      next_status := 'Active';
    END IF;
  END IF;

  IF target_role = 'superadmin'
    AND target.approval_status = 'approved'
    AND target.status = 'Active'
    AND target.is_blocked = false
    AND (
      next_role_id <> target.role_id
      OR next_approval_status <> 'approved'
      OR next_status <> 'Active'
      OR COALESCE(NEW.is_blocked, false)
    ) THEN
    PERFORM pg_advisory_xact_lock(641235901);
    IF (
      SELECT count(*)
        FROM public.app_user AS active_user
        JOIN public.role AS active_role ON active_role.id = active_user.role_id
       WHERE active_role.name = 'Superadmin'
         AND active_user.approval_status = 'approved'
         AND active_user.status = 'Active'
         AND active_user.is_blocked = false
    ) <= 1 THEN
      RAISE EXCEPTION 'This action is blocked because at least one active Superadmin must remain.'
        USING ERRCODE = '23514';
    END IF;
  END IF;

  IF actor_id IS NOT NULL THEN
    PERFORM set_config('app.current_user', actor_id::text, true);
  END IF;
  UPDATE public.app_user
     SET first_name = btrim(NEW.first_name),
         last_name = btrim(NEW.last_name),
         email = lower(btrim(NEW.email)),
         role_id = next_role_id,
         approval_status = next_approval_status,
         status = next_status,
         is_blocked = CASE
           WHEN NEW.is_blocked IS DISTINCT FROM OLD.is_blocked
             THEN NEW.is_blocked
           ELSE target.is_blocked
         END,
         must_set_password = NEW.must_change_password
   WHERE id = target.id;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS profiles_compat_write ON public.profiles;
CREATE TRIGGER profiles_compat_write
  INSTEAD OF INSERT OR UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.profiles_compat_write();

CREATE OR REPLACE FUNCTION public.save_user_rights(
  p_actor_id uuid,
  p_target_id uuid,
  p_right_ids bigint[]
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_user record;
  target_user record;
  selected_rights bigint[];
  granted_count integer;
  revoked_count integer;
BEGIN
  SELECT app_user.id, lower(role.name) AS role_name,
         app_user.status, app_user.approval_status, app_user.is_blocked,
         role.status AS role_status
    INTO actor_user
    FROM public.app_user AS app_user
    JOIN public.role AS role ON role.id = app_user.role_id
   WHERE app_user.auth_user_id = p_actor_id;
  IF NOT FOUND
    OR actor_user.role_name NOT IN ('admin', 'superadmin')
    OR actor_user.status <> 'Active'
    OR actor_user.approval_status <> 'approved'
    OR actor_user.is_blocked
    OR actor_user.role_status <> 'Active' THEN
    RAISE EXCEPTION 'Only an active Admin or Superadmin can change rights.'
      USING ERRCODE = '42501';
  END IF;
  IF p_actor_id = p_target_id THEN
    RAISE EXCEPTION 'You cannot change your own rights.'
      USING ERRCODE = '42501';
  END IF;

  SELECT app_user.id, lower(role.name) AS role_name,
         app_user.status, app_user.approval_status, app_user.is_blocked,
         role.status AS role_status
    INTO target_user
    FROM public.app_user AS app_user
    JOIN public.role AS role ON role.id = app_user.role_id
   WHERE app_user.auth_user_id = p_target_id
   FOR UPDATE OF app_user;
  IF NOT FOUND
    OR target_user.role_name <> 'user'
    OR target_user.status <> 'Active'
    OR target_user.approval_status <> 'approved'
    OR target_user.is_blocked
    OR target_user.role_status <> 'Active' THEN
    RAISE EXCEPTION 'Rights can only be set for active regular Users.'
      USING ERRCODE = '42501';
  END IF;

  SELECT COALESCE(array_agg(DISTINCT selected.right_id), ARRAY[]::bigint[])
    INTO selected_rights
    FROM unnest(COALESCE(p_right_ids, ARRAY[]::bigint[]))
      AS selected(right_id);
  IF EXISTS (
    SELECT 1
      FROM unnest(selected_rights) AS selected(right_id)
     WHERE NOT EXISTS (
       SELECT 1
         FROM public.rights AS right_row
        WHERE right_row.id = selected.right_id
          AND right_row.status = 'Active'
     )
  ) THEN
    RAISE EXCEPTION 'One or more selected rights are not in the catalogue.'
      USING ERRCODE = '23514';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  UPDATE public.user_permission AS permission
     SET status = 'Inactive'
   WHERE permission.user_id = target_user.id
     AND permission.status = 'Active'
     AND NOT (permission.right_id = ANY(selected_rights));
  GET DIAGNOSTICS revoked_count = ROW_COUNT;

  INSERT INTO public.user_permission AS existing_permission (
    user_id,
    right_id,
    granted_by,
    granted_at,
    status
  )
  SELECT target_user.id,
         selected.right_id,
         actor_user.id,
         CURRENT_TIMESTAMP,
         'Active'
    FROM unnest(selected_rights) AS selected(right_id)
  ON CONFLICT (user_id, right_id)
  DO UPDATE SET status = 'Active',
                granted_by = EXCLUDED.granted_by,
                granted_at = CURRENT_TIMESTAMP
        WHERE existing_permission.status <> 'Active';
  GET DIAGNOSTICS granted_count = ROW_COUNT;

  RETURN jsonb_build_object('granted', granted_count, 'revoked', revoked_count);
END;
$$;

REVOKE ALL ON FUNCTION public.profiles_compat_write() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.save_user_rights(uuid, uuid, bigint[])
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_user_rights(uuid, uuid, bigint[])
  TO service_role;

NOTIFY pgrst, 'reload schema';
