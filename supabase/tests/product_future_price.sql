BEGIN;

DO $$
DECLARE
  actor_id uuid;
  product_code text;
  first_future_date date;
  second_future_date date;
  product_column text;
  effective_column text;
  dates_available boolean;
  day_offset integer;
  current_price_before numeric;
  current_price_after numeric;
BEGIN
  SELECT id INTO actor_id
  FROM public.profiles
  WHERE role IN ('admin', 'superadmin')
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved')
  LIMIT 1;
  SELECT prod_code INTO product_code
  FROM public.product
  WHERE status = 'Active' AND prod_code ~ '^P-[0-9]{1,8}$'
  LIMIT 1;
  IF actor_id IS NULL OR product_code IS NULL THEN
    RAISE EXCEPTION 'Test requires an active Admin/Superadmin and product.';
  END IF;

  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END INTO effective_column;

  FOR day_offset IN 1..3650 LOOP
    first_future_date := CURRENT_DATE + day_offset;
    second_future_date := first_future_date + 1;
    EXECUTE format(
      'SELECT NOT EXISTS (
         SELECT 1 FROM public.pricehist
         WHERE %I = $1 AND %I IN ($2, $3)
       )',
      product_column,
      effective_column
    )
    INTO dates_available
    USING product_code, first_future_date, second_future_date;
    EXIT WHEN dates_available;
  END LOOP;
  IF NOT dates_available THEN
    RAISE EXCEPTION 'Test could not find two unused future price dates.';
  END IF;

  current_price_before := public.get_current_product_price(product_code, CURRENT_DATE);
  PERFORM public.add_product_price(
    actor_id, product_code, first_future_date, 99999999.98
  );
  current_price_after := public.get_current_product_price(product_code, CURRENT_DATE);
  IF current_price_after IS DISTINCT FROM current_price_before THEN
    RAISE EXCEPTION 'A scheduled future price changed the current price.';
  END IF;

  PERFORM public.edit_product_price(
    actor_id, product_code, first_future_date, second_future_date, 99999999.97
  );
  current_price_after := public.get_current_product_price(product_code, CURRENT_DATE);
  IF current_price_after IS DISTINCT FROM current_price_before THEN
    RAISE EXCEPTION 'Editing a scheduled future price changed the current price.';
  END IF;

  PERFORM public.delete_product_price(actor_id, product_code, second_future_date);
  current_price_after := public.get_current_product_price(product_code, CURRENT_DATE);
  IF current_price_after IS DISTINCT FROM current_price_before THEN
    RAISE EXCEPTION 'Deleting a scheduled future price changed the current price.';
  END IF;
END;
$$;

ROLLBACK;
