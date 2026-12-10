ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.salesdetail ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pricehist ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF to_regclass('public.sales') IS NULL
    OR to_regclass('public.salesdetail') IS NULL
    OR to_regclass('public.product') IS NULL
    OR to_regclass('public.pricehist') IS NULL
    OR to_regclass('public.profiles') IS NULL
    OR to_regclass('public.user_rights') IS NULL
    OR to_regclass('public.rights') IS NULL
    OR to_regprocedure('public.get_price_as_of(text,date)') IS NULL THEN
    RAISE EXCEPTION
      'Sales, SalesDetail, Product, PRICEHIST, profile, rights, and effective-price prerequisites are required.';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.s4_dev02_effective_status(p_row jsonb)
RETURNS text
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
SET search_path = pg_catalog
AS $$
  SELECT COALESCE(
    p_row ->> 'status',
    CASE
      WHEN COALESCE((p_row ->> 'is_deleted')::boolean, false) THEN 'Inactive'
      ELSE 'Active'
    END
  );
$$;

CREATE OR REPLACE VIEW public.sales_detail_management
WITH (security_invoker = true)
AS
SELECT
  COALESCE(
    to_jsonb(detail) ->> 'trans_no',
    to_jsonb(detail) ->> 'transno',
    to_jsonb(detail) ->> 'transNo'
  ) AS trans_no,
  COALESCE(
    to_jsonb(detail) ->> 'prod_code',
    to_jsonb(detail) ->> 'prodcode',
    to_jsonb(detail) ->> 'prodCode'
  ) AS prod_code,
  COALESCE(to_jsonb(product) ->> 'description', to_jsonb(product) ->> 'prod_desc')
    AS product_description,
  COALESCE(to_jsonb(detail) ->> 'quantity', to_jsonb(detail) ->> 'qty')::numeric
    AS quantity,
  price.unit_price,
  COALESCE(to_jsonb(detail) ->> 'quantity', to_jsonb(detail) ->> 'qty')::numeric
    * price.unit_price AS line_total,
  public.s4_dev02_effective_status(to_jsonb(detail)) AS status,
  to_jsonb(detail) ->> 'stamp' AS stamp
FROM public.salesdetail AS detail
JOIN public.sales AS sale
  ON COALESCE(
    to_jsonb(sale) ->> 'trans_no',
    to_jsonb(sale) ->> 'transno',
    to_jsonb(sale) ->> 'transNo'
  ) = COALESCE(
    to_jsonb(detail) ->> 'trans_no',
    to_jsonb(detail) ->> 'transno',
    to_jsonb(detail) ->> 'transNo'
  )
LEFT JOIN public.product AS product
  ON COALESCE(
    to_jsonb(product) ->> 'prod_code',
    to_jsonb(product) ->> 'prodcode',
    to_jsonb(product) ->> 'prodCode'
  ) = COALESCE(
    to_jsonb(detail) ->> 'prod_code',
    to_jsonb(detail) ->> 'prodcode',
    to_jsonb(detail) ->> 'prodCode'
  )
JOIN LATERAL (
  SELECT public.get_price_as_of(
    COALESCE(
      to_jsonb(detail) ->> 'prod_code',
      to_jsonb(detail) ->> 'prodcode',
      to_jsonb(detail) ->> 'prodCode'
    ),
    COALESCE(
      to_jsonb(sale) ->> 'sales_date',
      to_jsonb(sale) ->> 'salesdate',
      to_jsonb(sale) ->> 'salesDate'
    )::date
  ) AS unit_price
) AS price ON TRUE;

ALTER VIEW public.sales_detail_management OWNER TO postgres;
REVOKE ALL ON TABLE public.sales_detail_management FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.sales_detail_management TO service_role;

INSERT INTO public.rights (
  code,
  module_id,
  action,
  label,
  sort_order,
  stamp
)
SELECT catalogue.code,
       module.id,
       catalogue.action,
       catalogue.label,
       catalogue.sort_order,
       'CREATED system 2026-12-10 6:00 AM'
FROM (
  VALUES
    ('SALES_SALE_DETAIL_VIEW', 'VIEW', 'View Sale Detail', 4),
    ('SALES_SALE_DETAIL_ADD', 'ADD', 'Add Sale Detail', 5),
    ('SALES_SALE_DETAIL_EDIT', 'EDIT', 'Edit Sale Detail', 6),
    ('SALES_SALE_DETAIL_DELETE', 'DELETE', 'Delete Sale Detail', 7)
) AS catalogue (code, action, label, sort_order)
JOIN public.module AS module ON module.code = 'SALES'
ON CONFLICT (code) DO UPDATE
SET module_id = EXCLUDED.module_id,
    action = EXCLUDED.action,
    label = EXCLUDED.label,
    sort_order = EXCLUDED.sort_order,
    status = 'Active';

CREATE OR REPLACE FUNCTION public.s4_dev02_require_sale_detail_right(
  p_actor_id uuid,
  p_right_code text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
BEGIN
  IF p_right_code NOT IN (
    'SALES_SALE_DETAIL_VIEW',
    'SALES_SALE_DETAIL_ADD',
    'SALES_SALE_DETAIL_EDIT',
    'SALES_SALE_DETAIL_DELETE'
  ) THEN
    RAISE EXCEPTION 'Invalid Sale Detail permission.';
  END IF;

  SELECT role
    INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');

  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid Sale Detail actor.';
  END IF;

  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND user_right.status = 'Active'
      AND right_row.status = 'Active'
      AND right_row.code = p_right_code
  ) THEN
    RAISE EXCEPTION 'Sale Detail permission required.';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_sale_detail(
  p_actor_id uuid,
  p_trans_no text,
  p_prod_code text,
  p_quantity numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  trans_column text;
  product_column text;
  quantity_column text;
  status_column text;
  deleted_column text;
  stamp_column text;
  sale_status text;
  sale_date date;
  product_status text;
  unit_price numeric;
  existing_status text;
  action_stamp text;
BEGIN
  PERFORM public.s4_dev02_require_sale_detail_right(p_actor_id, 'SALES_SALE_DETAIL_ADD');

  IF p_trans_no IS NULL OR p_trans_no !~ '^T-[0-9]{1,8}$'
    OR p_prod_code IS NULL OR btrim(p_prod_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'
    OR p_quantity IS NULL OR p_quantity <= 0
    OR p_quantity > 99999999.99 OR p_quantity <> round(p_quantity, 2) THEN
    RAISE EXCEPTION 'Invalid Sale Detail fields.';
  END IF;

  SELECT column_name INTO trans_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail'
    AND column_name IN ('trans_no', 'transno', 'transNo')
  ORDER BY CASE column_name WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
  LIMIT 1;
  SELECT column_name INTO product_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail'
    AND column_name IN ('prod_code', 'prodcode', 'prodCode')
  ORDER BY CASE column_name WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
  LIMIT 1;
  SELECT column_name INTO quantity_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail'
    AND column_name IN ('quantity', 'qty')
  ORDER BY CASE column_name WHEN 'quantity' THEN 1 ELSE 2 END
  LIMIT 1;
  SELECT column_name INTO status_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'status';
  SELECT column_name INTO deleted_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'is_deleted';
  SELECT column_name INTO stamp_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'stamp';

  IF trans_column IS NULL OR product_column IS NULL OR quantity_column IS NULL
    OR stamp_column IS NULL OR (status_column IS NULL AND deleted_column IS NULL) THEN
    RAISE EXCEPTION 'The Sale Detail schema is incomplete.';
  END IF;

  SELECT public.s4_dev02_effective_status(to_jsonb(sale)),
         COALESCE(
           to_jsonb(sale) ->> 'sales_date',
           to_jsonb(sale) ->> 'salesdate',
           to_jsonb(sale) ->> 'salesDate'
         )::date
    INTO sale_status, sale_date
  FROM public.sales AS sale
  WHERE COALESCE(
    to_jsonb(sale) ->> 'trans_no',
    to_jsonb(sale) ->> 'transno',
    to_jsonb(sale) ->> 'transNo'
  ) = p_trans_no
  FOR UPDATE;

  IF sale_status IS DISTINCT FROM 'Active' OR sale_date IS NULL THEN
    RAISE EXCEPTION 'Sale not found or inactive.';
  END IF;

  SELECT public.s4_dev02_effective_status(to_jsonb(product))
    INTO product_status
  FROM public.product AS product
  WHERE COALESCE(
    to_jsonb(product) ->> 'prod_code',
    to_jsonb(product) ->> 'prodcode',
    to_jsonb(product) ->> 'prodCode'
  ) = btrim(p_prod_code)
  FOR KEY SHARE;

  IF product_status IS DISTINCT FROM 'Active' THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;

  unit_price := public.get_price_as_of(btrim(p_prod_code), sale_date);
  IF unit_price IS NULL THEN
    RAISE EXCEPTION 'No active product price exists on the sale date.';
  END IF;

  EXECUTE format(
    'SELECT public.s4_dev02_effective_status(to_jsonb(detail))
       FROM public.salesdetail AS detail
      WHERE detail.%I = $1 AND detail.%I = $2
      FOR UPDATE',
    trans_column,
    product_column
  )
  INTO existing_status
  USING p_trans_no, btrim(p_prod_code);

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  action_stamp := 'CREATED system';

  IF existing_status = 'Active' THEN
    RAISE EXCEPTION 'A Sale Detail line for this product already exists.';
  ELSIF existing_status = 'Inactive' THEN
    IF status_column IS NOT NULL THEN
      EXECUTE format(
        'UPDATE public.salesdetail
            SET %I = $1, %I = ''Active'', %I = $2
          WHERE %I = $3 AND %I = $4',
        quantity_column,
        status_column,
        stamp_column,
        trans_column,
        product_column
      )
      USING p_quantity, action_stamp, p_trans_no, btrim(p_prod_code);
    ELSE
      EXECUTE format(
        'UPDATE public.salesdetail
            SET %I = $1, %I = FALSE, %I = $2
          WHERE %I = $3 AND %I = $4',
        quantity_column,
        deleted_column,
        stamp_column,
        trans_column,
        product_column
      )
      USING p_quantity, action_stamp, p_trans_no, btrim(p_prod_code);
    END IF;
  ELSE
    IF status_column IS NOT NULL THEN
      EXECUTE format(
        'INSERT INTO public.salesdetail (%I, %I, %I, %I, %I)
         VALUES ($1, $2, $3, ''Active'', $4)',
        trans_column,
        product_column,
        quantity_column,
        status_column,
        stamp_column
      )
      USING p_trans_no, btrim(p_prod_code), p_quantity, action_stamp;
    ELSE
      EXECUTE format(
        'INSERT INTO public.salesdetail (%I, %I, %I, %I, %I)
         VALUES ($1, $2, $3, FALSE, $4)',
        trans_column,
        product_column,
        quantity_column,
        deleted_column,
        stamp_column
      )
      USING p_trans_no, btrim(p_prod_code), p_quantity, action_stamp;
    END IF;
  END IF;
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'A Sale Detail line for this product already exists.';
END;
$$;

CREATE OR REPLACE FUNCTION public.edit_sale_detail(
  p_actor_id uuid,
  p_trans_no text,
  p_original_prod_code text,
  p_prod_code text,
  p_quantity numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  trans_column text;
  product_column text;
  quantity_column text;
  status_column text;
  deleted_column text;
  stamp_column text;
  sale_status text;
  sale_date date;
  product_status text;
  line_status text;
  unit_price numeric;
BEGIN
  PERFORM public.s4_dev02_require_sale_detail_right(p_actor_id, 'SALES_SALE_DETAIL_EDIT');

  IF p_trans_no IS NULL OR p_trans_no !~ '^T-[0-9]{1,8}$'
    OR p_original_prod_code IS NULL
    OR btrim(p_original_prod_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'
    OR p_prod_code IS NULL
    OR btrim(p_prod_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'
    OR p_quantity IS NULL OR p_quantity <= 0
    OR p_quantity > 99999999.99 OR p_quantity <> round(p_quantity, 2) THEN
    RAISE EXCEPTION 'Invalid Sale Detail fields.';
  END IF;

  SELECT column_name INTO trans_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail'
    AND column_name IN ('trans_no', 'transno', 'transNo')
  ORDER BY CASE column_name WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
  LIMIT 1;
  SELECT column_name INTO product_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail'
    AND column_name IN ('prod_code', 'prodcode', 'prodCode')
  ORDER BY CASE column_name WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
  LIMIT 1;
  SELECT column_name INTO quantity_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail'
    AND column_name IN ('quantity', 'qty')
  ORDER BY CASE column_name WHEN 'quantity' THEN 1 ELSE 2 END
  LIMIT 1;
  SELECT column_name INTO status_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'status';
  SELECT column_name INTO deleted_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'is_deleted';
  SELECT column_name INTO stamp_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'stamp';

  IF trans_column IS NULL OR product_column IS NULL OR quantity_column IS NULL
    OR stamp_column IS NULL OR (status_column IS NULL AND deleted_column IS NULL) THEN
    RAISE EXCEPTION 'The Sale Detail schema is incomplete.';
  END IF;

  SELECT public.s4_dev02_effective_status(to_jsonb(sale)),
         COALESCE(
           to_jsonb(sale) ->> 'sales_date',
           to_jsonb(sale) ->> 'salesdate',
           to_jsonb(sale) ->> 'salesDate'
         )::date
    INTO sale_status, sale_date
  FROM public.sales AS sale
  WHERE COALESCE(
    to_jsonb(sale) ->> 'trans_no',
    to_jsonb(sale) ->> 'transno',
    to_jsonb(sale) ->> 'transNo'
  ) = p_trans_no
  FOR UPDATE;

  IF sale_status IS DISTINCT FROM 'Active' OR sale_date IS NULL THEN
    RAISE EXCEPTION 'Sale not found or inactive.';
  END IF;

  EXECUTE format(
    'SELECT public.s4_dev02_effective_status(to_jsonb(detail))
       FROM public.salesdetail AS detail
      WHERE detail.%I = $1 AND detail.%I = $2
      FOR UPDATE',
    trans_column,
    product_column
  )
  INTO line_status
  USING p_trans_no, btrim(p_original_prod_code);

  IF line_status IS DISTINCT FROM 'Active' THEN
    RAISE EXCEPTION 'Active Sale Detail line not found.';
  END IF;

  SELECT public.s4_dev02_effective_status(to_jsonb(product))
    INTO product_status
  FROM public.product AS product
  WHERE COALESCE(
    to_jsonb(product) ->> 'prod_code',
    to_jsonb(product) ->> 'prodcode',
    to_jsonb(product) ->> 'prodCode'
  ) = btrim(p_prod_code)
  FOR KEY SHARE;

  IF product_status IS DISTINCT FROM 'Active' THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;

  unit_price := public.get_price_as_of(btrim(p_prod_code), sale_date);
  IF unit_price IS NULL THEN
    RAISE EXCEPTION 'No active product price exists on the sale date.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF status_column IS NOT NULL THEN
    EXECUTE format(
      'UPDATE public.salesdetail
          SET %I = $1, %I = $2
        WHERE %I = $3 AND %I = $4',
      product_column,
      quantity_column,
      trans_column,
      product_column
    )
    USING btrim(p_prod_code), p_quantity, p_trans_no, btrim(p_original_prod_code);
  ELSE
    EXECUTE format(
      'UPDATE public.salesdetail
          SET %I = $1, %I = $2
        WHERE %I = $3 AND %I = $4',
      product_column,
      quantity_column,
      trans_column,
      product_column
    )
    USING btrim(p_prod_code), p_quantity, p_trans_no, btrim(p_original_prod_code);
  END IF;
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'A Sale Detail line for the selected product already exists.';
END;
$$;

CREATE OR REPLACE FUNCTION public.delete_sale_detail(
  p_actor_id uuid,
  p_trans_no text,
  p_prod_code text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  trans_column text;
  product_column text;
  status_column text;
  deleted_column text;
  line_status text;
  sale_status text;
  action_stamp text;
BEGIN
  PERFORM public.s4_dev02_require_sale_detail_right(p_actor_id, 'SALES_SALE_DETAIL_DELETE');

  IF p_trans_no IS NULL OR p_trans_no !~ '^T-[0-9]{1,8}$'
    OR p_prod_code IS NULL OR btrim(p_prod_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$' THEN
    RAISE EXCEPTION 'Invalid Sale Detail key.';
  END IF;

  SELECT column_name INTO trans_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail'
    AND column_name IN ('trans_no', 'transno', 'transNo')
  ORDER BY CASE column_name WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
  LIMIT 1;
  SELECT column_name INTO product_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail'
    AND column_name IN ('prod_code', 'prodcode', 'prodCode')
  ORDER BY CASE column_name WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
  LIMIT 1;
  SELECT column_name INTO status_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'status';
  SELECT column_name INTO deleted_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'is_deleted';

  IF trans_column IS NULL OR product_column IS NULL
    OR (status_column IS NULL AND deleted_column IS NULL) THEN
    RAISE EXCEPTION 'The Sale Detail schema is incomplete.';
  END IF;

  SELECT public.s4_dev02_effective_status(to_jsonb(sale))
    INTO sale_status
  FROM public.sales AS sale
  WHERE COALESCE(
    to_jsonb(sale) ->> 'trans_no',
    to_jsonb(sale) ->> 'transno',
    to_jsonb(sale) ->> 'transNo'
  ) = p_trans_no
  FOR UPDATE;

  IF sale_status IS DISTINCT FROM 'Active' THEN
    RAISE EXCEPTION 'Sale not found or inactive.';
  END IF;

  EXECUTE format(
    'SELECT public.s4_dev02_effective_status(to_jsonb(detail))
       FROM public.salesdetail AS detail
      WHERE detail.%I = $1 AND detail.%I = $2
      FOR UPDATE',
    trans_column,
    product_column
  )
  INTO line_status
  USING p_trans_no, btrim(p_prod_code);

  IF line_status IS DISTINCT FROM 'Active' THEN
    RAISE EXCEPTION 'Active Sale Detail line not found.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  action_stamp := 'DELETED system';
  IF status_column IS NOT NULL THEN
    EXECUTE format(
      'UPDATE public.salesdetail
          SET %I = ''Inactive''
        WHERE %I = $1 AND %I = $2',
      status_column,
      trans_column,
      product_column
    )
    USING p_trans_no, btrim(p_prod_code);
  ELSE
    EXECUTE format(
      'UPDATE public.salesdetail
          SET %I = TRUE
        WHERE %I = $1 AND %I = $2',
      deleted_column,
      trans_column,
      product_column
    )
    USING p_trans_no, btrim(p_prod_code);
  END IF;
END;
$$;

COMMENT ON VIEW public.sales_detail_management IS
  'Sale detail projection with unit prices derived from the latest active PRICEHIST entry on or before each sale date.';
COMMENT ON FUNCTION public.s4_dev02_require_sale_detail_right(uuid, text) IS
  'Checks the active actor and exact Sale Detail right; Admins and Superadmins retain the application-wide access rule.';
COMMENT ON FUNCTION public.add_sale_detail(uuid, text, text, numeric) IS
  'Adds or reactivates a sale detail line after enforcing Add Sale Detail, active product, and effective price checks.';
COMMENT ON FUNCTION public.edit_sale_detail(uuid, text, text, text, numeric) IS
  'Edits an active sale detail line after enforcing Edit Sale Detail and active product/effective price checks.';
COMMENT ON FUNCTION public.delete_sale_detail(uuid, text, text) IS
  'Soft-deletes an active sale detail line after enforcing Delete Sale Detail.';

REVOKE ALL ON FUNCTION public.s4_dev02_effective_status(jsonb)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.s4_dev02_require_sale_detail_right(uuid, text)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.add_sale_detail(uuid, text, text, numeric)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.edit_sale_detail(uuid, text, text, text, numeric)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.delete_sale_detail(uuid, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.s4_dev02_effective_status(jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.add_sale_detail(uuid, text, text, numeric) TO service_role;
GRANT EXECUTE ON FUNCTION public.edit_sale_detail(uuid, text, text, text, numeric) TO service_role;
GRANT EXECUTE ON FUNCTION public.delete_sale_detail(uuid, text, text) TO service_role;

NOTIFY pgrst, 'reload schema';
