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
  product_column text;
  effective_column text;
  price_column text;
  duplicate_exists boolean;
  insert_sql text;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid product price action actor.';
  END IF;
  IF p_prod_code IS NULL OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN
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
      AND right_row.code = 'PRODUCT_PRICE_ADD'
      AND right_row.status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product price add permission required.';
  END IF;

  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END
  INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END
  INTO effective_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'unit_price'
  ) THEN 'unit_price' ELSE 'unitprice' END
  INTO price_column;

  IF NOT EXISTS (
    SELECT 1 FROM public.product
    WHERE prod_code = p_prod_code AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;

  EXECUTE format(
    'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2)',
    product_column,
    effective_column
  )
  INTO duplicate_exists
  USING p_prod_code, p_eff_date;
  IF duplicate_exists THEN
    RAISE EXCEPTION 'A price already exists for this product and effective date.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  insert_sql := format(
    'INSERT INTO public.pricehist (%I, %I, %I, stamp',
    product_column,
    effective_column,
    price_column
  );
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    insert_sql := insert_sql || ', status';
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
  ) THEN
    insert_sql := insert_sql || ', is_deleted';
  END IF;
  insert_sql := insert_sql || ') VALUES ($1, $2, $3, $4';
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    insert_sql := insert_sql || ', ''Active''';
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
  ) THEN
    insert_sql := insert_sql || ', false';
  END IF;
  insert_sql := insert_sql || ')';
  EXECUTE insert_sql USING p_prod_code, p_eff_date, p_unit_price, '';
END;
$$;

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
  active_predicate text;
  price_exists boolean;
  duplicate_exists boolean;
  updated_rows integer;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid product price action actor.';
  END IF;
  IF p_prod_code IS NULL OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN
    RAISE EXCEPTION 'Invalid product code.';
  END IF;
  IF p_original_eff_date IS NULL OR p_eff_date IS NULL
    OR p_original_eff_date > CURRENT_DATE OR p_eff_date > CURRENT_DATE THEN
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
      AND right_row.code = 'PRODUCT_PRICE_EDIT'
      AND right_row.status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product price edit permission required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.product
    WHERE prod_code = p_prod_code AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;

  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END
  INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END
  INTO effective_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'unit_price'
  ) THEN 'unit_price' ELSE 'unitprice' END
  INTO price_column;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    active_predicate := 'status = ''Active''';
    IF EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
    ) THEN
      active_predicate := active_predicate || ' AND NOT is_deleted';
    END IF;
  ELSIF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
  ) THEN
    active_predicate := 'NOT is_deleted';
  ELSE
    active_predicate := 'TRUE';
  END IF;

  EXECUTE format(
    'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2 AND %s)',
    product_column,
    effective_column,
    active_predicate
  )
  INTO price_exists
  USING p_prod_code, p_original_eff_date;
  IF NOT price_exists THEN
    RAISE EXCEPTION 'Product price not found or inactive.';
  END IF;

  IF p_original_eff_date IS DISTINCT FROM p_eff_date THEN
    EXECUTE format(
      'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2)',
      product_column,
      effective_column
    )
    INTO duplicate_exists
    USING p_prod_code, p_eff_date;
    IF duplicate_exists THEN
      RAISE EXCEPTION 'A price already exists for this effective date.';
    END IF;
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  EXECUTE format(
    'UPDATE public.pricehist SET %I = $1, %I = $2 WHERE %I = $3 AND %I = $4 AND %s',
    effective_column,
    price_column,
    product_column,
    effective_column,
    active_predicate
  )
  USING p_eff_date, p_unit_price, p_prod_code, p_original_eff_date;
  GET DIAGNOSTICS updated_rows = ROW_COUNT;
  IF updated_rows = 0 THEN
    RAISE EXCEPTION 'Product price not found or inactive.';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.delete_product_price(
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
  active_predicate text;
  price_exists boolean;
  updated_rows integer;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid product price action actor.';
  END IF;
  IF p_prod_code IS NULL OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN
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
      AND right_row.code = 'PRODUCT_PRICE_DELETE'
      AND right_row.status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product price delete permission required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.product
    WHERE prod_code = p_prod_code AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;

  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END
  INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END
  INTO effective_column;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    active_predicate := 'status = ''Active''';
    IF EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
    ) THEN
      active_predicate := active_predicate || ' AND NOT is_deleted';
    END IF;
  ELSIF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
  ) THEN
    active_predicate := 'NOT is_deleted';
  ELSE
    RAISE EXCEPTION 'Product price history does not support soft delete.';
  END IF;

  EXECUTE format(
    'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2 AND %s)',
    product_column,
    effective_column,
    active_predicate
  )
  INTO price_exists
  USING p_prod_code, p_eff_date;
  IF NOT price_exists THEN
    RAISE EXCEPTION 'Product price not found or inactive.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    IF EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
    ) THEN
      EXECUTE format(
        'UPDATE public.pricehist SET status = ''Inactive'', is_deleted = true WHERE %I = $1 AND %I = $2 AND status = ''Active'' AND NOT is_deleted',
        product_column,
        effective_column
      )
      USING p_prod_code, p_eff_date;
    ELSE
      EXECUTE format(
        'UPDATE public.pricehist SET status = ''Inactive'' WHERE %I = $1 AND %I = $2 AND status = ''Active''',
        product_column,
        effective_column
      )
      USING p_prod_code, p_eff_date;
    END IF;
  ELSE
    EXECUTE format(
      'UPDATE public.pricehist SET is_deleted = true WHERE %I = $1 AND %I = $2 AND NOT is_deleted',
      product_column,
      effective_column
    )
    USING p_prod_code, p_eff_date;
  END IF;
  GET DIAGNOSTICS updated_rows = ROW_COUNT;
  IF updated_rows = 0 THEN
    RAISE EXCEPTION 'Product price not found or inactive.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.add_product_price(uuid, text, date, numeric)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.add_product_price(uuid, text, date, numeric)
  TO service_role;
REVOKE ALL ON FUNCTION public.edit_product_price(uuid, text, date, date, numeric)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.edit_product_price(uuid, text, date, date, numeric)
  TO service_role;
REVOKE ALL ON FUNCTION public.delete_product_price(uuid, text, date)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.delete_product_price(uuid, text, date)
  TO service_role;

REVOKE ALL ON TABLE public.pricehist FROM PUBLIC, anon, authenticated;

NOTIFY pgrst, 'reload schema';
