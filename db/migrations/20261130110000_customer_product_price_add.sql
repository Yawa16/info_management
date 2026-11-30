CREATE TABLE public.customer_product_pricehist (
  cust_no varchar(10) NOT NULL
    REFERENCES public.customer (cust_no) ON DELETE RESTRICT,
  prod_code varchar(10) NOT NULL
    REFERENCES public.product (prod_code) ON DELETE RESTRICT,
  eff_date date NOT NULL,
  unit_price numeric(10, 2) NOT NULL CHECK (unit_price >= 0),
  status varchar(8) NOT NULL DEFAULT 'Active'
    CHECK (status IN ('Active', 'Inactive')),
  stamp varchar(80) NOT NULL
    DEFAULT ('CREATED system ' || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD FMHH12:MI AM')),
  CONSTRAINT customer_product_pricehist_pkey
    PRIMARY KEY (cust_no, prod_code, eff_date)
);

CREATE INDEX customer_product_pricehist_product_idx
  ON public.customer_product_pricehist (prod_code, eff_date DESC);

ALTER TABLE public.customer_product_pricehist ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.customer_product_pricehist FROM PUBLIC, anon, authenticated;

CREATE TRIGGER zz_audit_stamp_customer_product_pricehist
  BEFORE INSERT OR UPDATE ON public.customer_product_pricehist
  FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();

CREATE TRIGGER zz_audit_log_customer_product_pricehist
  AFTER INSERT OR UPDATE OR DELETE ON public.customer_product_pricehist
  FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('cust_no', 'prod_code', 'eff_date');

INSERT INTO public.rights (
  code,
  module_id,
  action,
  label,
  sort_order,
  stamp
)
SELECT 'CUSTOMER_PRICE_ADD',
       module.id,
       'ADD',
       'Add Price',
       4,
       'CREATED system 2026-11-30 11:00 AM'
FROM public.module AS module
WHERE module.code = 'CUSTOMER'
ON CONFLICT (code) DO UPDATE
SET module_id = EXCLUDED.module_id,
    action = EXCLUDED.action,
    label = EXCLUDED.label,
    sort_order = EXCLUDED.sort_order,
    status = 'Active';

CREATE FUNCTION public.add_customer_product_price(
  p_actor_id uuid,
  p_cust_no text,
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
  IF p_unit_price IS NULL OR p_unit_price < 0 OR p_unit_price > 99999999.99 THEN
    RAISE EXCEPTION 'Invalid unit price.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND right_row.code = 'CUSTOMER_PRICE_ADD'
      AND right_row.status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Customer price add permission required.';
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

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  INSERT INTO public.customer_product_pricehist (
    cust_no,
    prod_code,
    eff_date,
    unit_price,
    status
  )
  VALUES (p_cust_no, p_prod_code, p_eff_date, p_unit_price, 'Active');
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'A customer product price already exists for this effective date.';
END;
$$;

REVOKE ALL ON FUNCTION public.add_customer_product_price(uuid, text, text, date, numeric)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.add_customer_product_price(uuid, text, text, date, numeric)
  TO service_role;

COMMENT ON TABLE public.customer_product_pricehist IS
  'Effective-dated customer-specific Product prices, keyed by Customer, Product, and effective date.';

NOTIFY pgrst, 'reload schema';
