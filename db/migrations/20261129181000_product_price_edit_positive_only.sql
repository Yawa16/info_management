-- Keep edited product prices strictly positive in the trusted database RPC.
CREATE OR REPLACE FUNCTION public.edit_product_price(
  p_actor_id uuid,
  p_prod_code text,
  p_original_eff_date date,
  p_eff_date date,
  p_unit_price numeric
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
  price_column text;
  price_exists boolean;
  duplicate_exists boolean;
  update_sql text;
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
  IF p_original_eff_date IS NULL OR p_eff_date IS NULL OR p_eff_date > CURRENT_DATE THEN
    RAISE EXCEPTION 'Price effective date cannot be in the future.';
  END IF;
  IF p_unit_price IS NULL OR p_unit_price <= 0 OR p_unit_price > 99999999.99 THEN
    RAISE EXCEPTION 'Invalid unit price.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights ur
    JOIN public.rights r ON r.id = ur.right_id
    WHERE ur.user_id = p_actor_id
      AND r.code = 'PRODUCT_PRICE_EDIT'
  ) THEN
    RAISE EXCEPTION 'Product price edit permission required.';
  END IF;

  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END INTO effective_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'unit_price'
  ) THEN 'unit_price' ELSE 'unitprice' END INTO price_column;

  IF NOT EXISTS (
    SELECT 1 FROM public.product
    WHERE prod_code = p_prod_code AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    EXECUTE format(
      'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2 AND status = ''Active'')',
      product_column, effective_column
    ) INTO price_exists USING p_prod_code, p_original_eff_date;
  ELSE
    EXECUTE format(
      'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2 AND NOT is_deleted)',
      product_column, effective_column
    ) INTO price_exists USING p_prod_code, p_original_eff_date;
  END IF;
  IF NOT price_exists THEN
    RAISE EXCEPTION 'Product price not found or inactive.';
  END IF;

  IF p_original_eff_date IS DISTINCT FROM p_eff_date THEN
    EXECUTE format(
      'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2)',
      product_column, effective_column
    ) INTO duplicate_exists USING p_prod_code, p_eff_date;
    IF duplicate_exists THEN
      RAISE EXCEPTION 'A price already exists for this effective date.';
    END IF;
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  update_sql := format(
    'UPDATE public.pricehist SET %I = $1, %I = $2 WHERE %I = $3 AND %I = $4',
    effective_column, price_column, product_column, effective_column
  );
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    update_sql := update_sql || ' AND status = ''Active''';
  ELSE
    update_sql := update_sql || ' AND NOT is_deleted';
  END IF;
  EXECUTE update_sql USING p_eff_date, p_unit_price, p_prod_code, p_original_eff_date;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product price not found.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.edit_product_price(uuid, text, date, date, numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.edit_product_price(uuid, text, date, date, numeric) TO service_role;
NOTIFY pgrst, 'reload schema';
