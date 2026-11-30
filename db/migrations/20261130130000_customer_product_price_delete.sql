INSERT INTO public.rights (
  code,
  module_id,
  action,
  label,
  sort_order,
  stamp
)
SELECT 'CUSTOMER_PRICE_DELETE',
       module.id,
       'DELETE',
       'Delete Price',
       6,
       'CREATED system 2026-11-30 1:00 PM'
FROM public.module AS module
WHERE module.code = 'CUSTOMER'
ON CONFLICT (code) DO UPDATE
SET module_id = EXCLUDED.module_id,
    action = EXCLUDED.action,
    label = EXCLUDED.label,
    sort_order = EXCLUDED.sort_order,
    status = 'Active';

CREATE FUNCTION public.delete_customer_product_price(
  p_actor_id uuid,
  p_cust_no text,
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
  price_status text;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');

  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid customer product price action actor.';
  END IF;
  IF p_cust_no IS NULL OR length(p_cust_no) > 10
    OR p_cust_no !~ '^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$' THEN
    RAISE EXCEPTION 'Invalid customer number.';
  END IF;
  IF p_prod_code IS NULL
    OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN
    RAISE EXCEPTION 'Invalid product code.';
  END IF;
  IF p_eff_date IS NULL OR p_eff_date > CURRENT_DATE THEN
    RAISE EXCEPTION 'Price effective date cannot be in the future.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND right_row.code = 'CUSTOMER_PRICE_DELETE'
      AND right_row.status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Customer price delete permission required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.customer
    WHERE cust_no = p_cust_no AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Customer not found or inactive.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.product
    WHERE prod_code = p_prod_code AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;

  SELECT status INTO price_status
  FROM public.customer_product_pricehist
  WHERE cust_no = p_cust_no
    AND prod_code = p_prod_code
    AND eff_date = p_eff_date
  FOR UPDATE;
  IF price_status IS DISTINCT FROM 'Active' THEN
    RAISE EXCEPTION 'Customer product price not found or inactive.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  UPDATE public.customer_product_pricehist
  SET status = 'Inactive'
  WHERE cust_no = p_cust_no
    AND prod_code = p_prod_code
    AND eff_date = p_eff_date
    AND status = 'Active';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Customer product price not found or inactive.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.delete_customer_product_price(uuid, text, text, date)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.delete_customer_product_price(uuid, text, text, date)
  TO service_role;

NOTIFY pgrst, 'reload schema';
