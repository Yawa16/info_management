-- Keep product prices strictly positive in the trusted database RPC.
CREATE OR REPLACE FUNCTION public.add_product_price(
  p_actor_id uuid,
  p_prod_code text,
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
  IF p_eff_date IS NULL OR p_eff_date > CURRENT_DATE THEN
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
      AND r.code = 'PRODUCT_PRICE_ADD'
  ) THEN
    RAISE EXCEPTION 'Product price add permission required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.product
    WHERE prod_code = p_prod_code
      AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.pricehist
    WHERE prodcode = p_prod_code
      AND eff_date = p_eff_date
  ) THEN
    RAISE EXCEPTION 'A price already exists for this product and effective date.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  INSERT INTO public.pricehist (
    prodcode,
    eff_date,
    unit_price,
    status,
    stamp
  )
  VALUES (
    p_prod_code,
    p_eff_date,
    p_unit_price,
    'Active',
    ''
  );
END;
$$;

REVOKE ALL ON FUNCTION public.add_product_price(uuid, text, date, numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.add_product_price(uuid, text, date, numeric) TO service_role;
NOTIFY pgrst, 'reload schema';
