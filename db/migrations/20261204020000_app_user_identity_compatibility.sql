-- Title: Resolve trusted app.current_user email and Supabase auth UUID values.
CREATE OR REPLACE FUNCTION public.current_app_access_role()
RETURNS TEXT
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT role.name
      FROM public.app_user AS app_user
      JOIN public.role AS role
        ON role.id = app_user.role_id
       AND role.status = 'Active'
     WHERE (
               app_user.email = lower(btrim(current_setting('app.current_user', TRUE)))
               OR app_user.auth_user_id::TEXT =
                  lower(btrim(current_setting('app.current_user', TRUE)))
           )
       AND app_user.status = 'Active'
       AND app_user.approval_status = 'approved'
       AND app_user.is_blocked = FALSE
     LIMIT 1;
$$;

COMMENT ON FUNCTION public.current_app_access_role() IS
    'Resolves the trusted transaction-local app.current_user identity by email or Supabase auth UUID.';

CREATE OR REPLACE FUNCTION public.current_app_has_right(required_right_code TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    actor_email TEXT;
    actor_role TEXT;
    actor_identity TEXT := lower(btrim(current_setting('app.current_user', TRUE)));
BEGIN
    IF required_right_code IS NULL OR required_right_code NOT IN (
        'CUSTOMER_ADD', 'CUSTOMER_EDIT', 'CUSTOMER_DELETE',
        'PRODUCT_ADD', 'PRODUCT_EDIT', 'PRODUCT_DELETE',
        'PRODUCT_PRICE_ADD', 'PRODUCT_PRICE_EDIT', 'PRODUCT_PRICE_DELETE'
    ) THEN
        RETURN FALSE;
    END IF;

    SELECT app_user.email, role.name
      INTO actor_email, actor_role
      FROM public.app_user AS app_user
      JOIN public.role AS role
        ON role.id = app_user.role_id
       AND role.status = 'Active'
     WHERE (
               app_user.email = actor_identity
               OR app_user.auth_user_id::TEXT = actor_identity
           )
       AND app_user.status = 'Active'
       AND app_user.approval_status = 'approved'
       AND app_user.is_blocked = FALSE
     LIMIT 1;

    IF actor_role = 'Superadmin' THEN
        RETURN TRUE;
    END IF;

    IF actor_role IS NULL OR actor_role NOT IN ('Admin', 'User') THEN
        RETURN FALSE;
    END IF;

    RETURN EXISTS (
        SELECT 1
          FROM public.v_user_effective_rights AS effective_right
         WHERE effective_right.email = actor_email
           AND effective_right.right_code = required_right_code
           AND effective_right.granted = TRUE
    );
END;
$$;

COMMENT ON FUNCTION public.current_app_has_right(TEXT) IS
    'Checks an allowed customer/product permission for the active trusted app user resolved by email or Supabase auth UUID.';

CREATE OR REPLACE FUNCTION public.audit_user()
RETURNS TEXT
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT COALESCE(
        (
            SELECT app_user.email
              FROM public.app_user AS app_user
             WHERE app_user.email =
                   lower(btrim(current_setting('app.current_user', TRUE)))
                OR app_user.auth_user_id::TEXT =
                   lower(btrim(current_setting('app.current_user', TRUE)))
             LIMIT 1
        ),
        NULLIF(btrim(current_setting('app.current_user', TRUE)), ''),
        'system'
    );
$$;

COMMENT ON FUNCTION public.audit_user() IS
    'Returns the resolved email for trusted transaction-local app.current_user email or auth UUID, or system when unset.';
