-- Title: Forward-only Product soft-delete and restore replacement.
-- This migration reasserts Product status RPC behavior. It does not replace,
-- rewrite, or record a new checksum for 20261123100000_product_soft_delete.sql.

CREATE OR REPLACE FUNCTION public.soft_delete_product(
    p_actor_id UUID,
    p_prod_code TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    actor_role TEXT;
BEGIN
    SELECT profile.role
      INTO actor_role
      FROM public.profiles AS profile
     WHERE profile.id = p_actor_id
       AND NOT profile.is_blocked
       AND profile.approval_status IN ('active', 'approved');

    IF actor_role IS NULL
       OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
        RAISE EXCEPTION 'Invalid product action actor.';
    END IF;

    IF p_prod_code IS NULL OR p_prod_code !~ '^P-[0-9]{1,8}$' THEN
        RAISE EXCEPTION 'Invalid product code.';
    END IF;

    IF actor_role = 'user'
       AND NOT EXISTS (
           SELECT 1
             FROM public.user_rights AS user_right
             JOIN public.rights AS permission
               ON permission.id = user_right.right_id
            WHERE user_right.user_id = p_actor_id
              AND permission.code = 'PRODUCT_DELETE'
       ) THEN
        RAISE EXCEPTION 'Product delete permission required.';
    END IF;

    PERFORM set_config('app.current_user', p_actor_id::TEXT, TRUE);

    UPDATE public.product
       SET status = 'Inactive'
     WHERE prod_code = p_prod_code
       AND status = 'Active';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product not found or already inactive.';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.restore_product(
    p_actor_id UUID,
    p_prod_code TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    actor_role TEXT;
BEGIN
    SELECT profile.role
      INTO actor_role
      FROM public.profiles AS profile
     WHERE profile.id = p_actor_id
       AND NOT profile.is_blocked
       AND profile.approval_status IN ('active', 'approved');

    IF actor_role IS NULL
       OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
        RAISE EXCEPTION 'Invalid product action actor.';
    END IF;

    IF actor_role NOT IN ('admin', 'superadmin') THEN
        RAISE EXCEPTION 'Only managers can restore products.';
    END IF;

    IF p_prod_code IS NULL OR p_prod_code !~ '^P-[0-9]{1,8}$' THEN
        RAISE EXCEPTION 'Invalid product code.';
    END IF;

    PERFORM set_config('app.current_user', p_actor_id::TEXT, TRUE);

    UPDATE public.product
       SET status = 'Active'
     WHERE prod_code = p_prod_code
       AND status = 'Inactive';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product not found or already active.';
    END IF;
END;
$$;

COMMENT ON FUNCTION public.soft_delete_product(UUID, TEXT) IS
    'Forward-only replacement: manager-role/Product-right guarded soft delete for the live Product RPC.';
COMMENT ON FUNCTION public.restore_product(UUID, TEXT) IS
    'Forward-only replacement: manager-only Product restore; price history remains unchanged.';

REVOKE ALL ON FUNCTION public.soft_delete_product(UUID, TEXT)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.restore_product(UUID, TEXT)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.soft_delete_product(UUID, TEXT)
    TO service_role;
GRANT EXECUTE ON FUNCTION public.restore_product(UUID, TEXT)
    TO service_role;

NOTIFY pgrst, 'reload schema';
