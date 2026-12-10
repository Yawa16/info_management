BEGIN;

DO $$
DECLARE
  actor_id uuid;
  product_code text;
  effective_date date;
  product_column text;
  effective_column text;
  active_price_filter text;
  price_has_status boolean;
  product_rejected boolean;
  price_rejected boolean;
BEGIN
  SELECT id INTO actor_id
  FROM public.profiles
  WHERE role IN ('admin', 'superadmin')
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved')
  LIMIT 1;
  IF actor_id IS NULL THEN
    RAISE EXCEPTION 'Test requires an active Admin or Superadmin.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) INTO price_has_status;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END INTO effective_column;
  active_price_filter := CASE WHEN price_has_status THEN 'ph.status = ''Active''' ELSE 'NOT ph.is_deleted' END;

  EXECUTE format(
    'SELECT p.prod_code, ph.%I FROM public.product p JOIN public.pricehist ph ON ph.%I = p.prod_code WHERE p.status = ''Active'' AND NOT EXISTS (SELECT 1 FROM public.salesdetail sd WHERE sd.prodcode = p.prod_code AND NOT sd.is_deleted) AND %s LIMIT 1',
    effective_column, product_column, active_price_filter
  ) INTO product_code, effective_date;
  IF product_code IS NULL THEN
    RAISE EXCEPTION 'Test requires an active product with an active price row.';
  END IF;

  product_rejected := false;
  BEGIN
    PERFORM public.edit_product_price(actor_id, product_code, effective_date, effective_date, 0);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invalid unit price.' THEN RAISE; END IF;
    product_rejected := true;
  END;
  IF NOT product_rejected THEN
    RAISE EXCEPTION 'Edit RPC accepted a zero price.';
  END IF;

  PERFORM set_config('app.current_user', actor_id::text, true);
  UPDATE public.product SET status = 'Inactive' WHERE prod_code = product_code;
  product_rejected := false;
  BEGIN
    PERFORM public.edit_product_price(actor_id, product_code, effective_date, effective_date, 123.45);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product not found or inactive.' THEN RAISE; END IF;
    product_rejected := true;
  END;
  IF NOT product_rejected THEN
    RAISE EXCEPTION 'Edit RPC accepted an inactive product.';
  END IF;
  UPDATE public.product SET status = 'Active' WHERE prod_code = product_code;

  IF price_has_status THEN
    EXECUTE format(
      'UPDATE public.pricehist SET status = ''Inactive'' WHERE %I = $1 AND %I = $2',
      product_column, effective_column
    ) USING product_code, effective_date;
  ELSE
    EXECUTE format(
      'UPDATE public.pricehist SET is_deleted = true WHERE %I = $1 AND %I = $2',
      product_column, effective_column
    ) USING product_code, effective_date;
  END IF;
  price_rejected := false;
  BEGIN
    PERFORM public.edit_product_price(actor_id, product_code, effective_date, effective_date, 123.45);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price not found or inactive.' THEN RAISE; END IF;
    price_rejected := true;
  END;
  IF NOT price_rejected THEN
    RAISE EXCEPTION 'Edit RPC accepted an inactive price row.';
  END IF;
END;
$$;

ROLLBACK;
