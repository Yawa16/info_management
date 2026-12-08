-- Only the trusted server may soft-delete effective-dated Product prices.
CREATE FUNCTION public.delete_product_price(
  p_actor_id uuid,
  p_prod_code text,
  p_eff_date date
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  product_column text;
  effective_column text;
  price_exists boolean;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL THEN
    RAISE EXCEPTION 'Invalid product price action actor.';
  END IF;
  IF p_prod_code IS NULL OR p_prod_code !~ '^P-[0-9]{1,8}$' THEN
    RAISE EXCEPTION 'Invalid product code.';
  END IF;
  IF p_eff_date IS NULL THEN
    RAISE EXCEPTION 'Invalid effective date.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights ur
    JOIN public.rights r ON r.id = ur.right_id
    WHERE ur.user_id = p_actor_id
      AND r.code = 'PRODUCT_PRICE_DELETE'
  ) THEN
    RAISE EXCEPTION 'Product price delete permission required.';
  END IF;

  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END INTO effective_column;

  EXECUTE format(
    'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2)',
    product_column, effective_column
  ) INTO price_exists USING p_prod_code, p_eff_date;
  IF NOT price_exists THEN
    RAISE EXCEPTION 'Product price not found.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    EXECUTE format(
      'UPDATE public.pricehist SET status = ''Inactive'' WHERE %I = $1 AND %I = $2',
      product_column, effective_column
    ) USING p_prod_code, p_eff_date;
  ELSE
    EXECUTE format(
      'UPDATE public.pricehist SET is_deleted = true WHERE %I = $1 AND %I = $2',
      product_column, effective_column
    ) USING p_prod_code, p_eff_date;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.delete_product_price(uuid, text, date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.delete_product_price(uuid, text, date) TO service_role;
NOTIFY pgrst, 'reload schema';
