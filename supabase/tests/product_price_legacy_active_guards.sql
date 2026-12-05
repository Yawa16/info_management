BEGIN;

DO $$
DECLARE
  actor_id uuid;
  admin_id uuid;
  product_code text;
  effective_date date;
  product_column text;
  effective_column text;
  has_price_status boolean;
  add_right_id bigint;
  edit_right_id bigint;
  delete_right_id bigint;
  rejected boolean;
BEGIN
  SELECT id INTO actor_id
  FROM public.profiles
  WHERE role = 'user'
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved')
  LIMIT 1;
  SELECT id INTO admin_id
  FROM public.profiles
  WHERE role IN ('admin', 'superadmin')
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved')
  LIMIT 1;
  SELECT id INTO add_right_id FROM public.rights WHERE code = 'PRODUCT_PRICE_ADD';
  SELECT id INTO edit_right_id FROM public.rights WHERE code = 'PRODUCT_PRICE_EDIT';
  SELECT id INTO delete_right_id FROM public.rights WHERE code = 'PRODUCT_PRICE_DELETE';
  IF actor_id IS NULL OR admin_id IS NULL OR add_right_id IS NULL
    OR edit_right_id IS NULL OR delete_right_id IS NULL THEN
    RAISE EXCEPTION 'Test requires active User/Admin profiles and Product Price rights.';
  END IF;

  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='pricehist' AND column_name='prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='pricehist' AND column_name='eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END INTO effective_column;
  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='pricehist' AND column_name='status'
  ) INTO has_price_status;

  EXECUTE format(
    'SELECT p.prod_code, ph.%I FROM public.product p JOIN public.pricehist ph ON ph.%I = p.prod_code WHERE p.status = ''Active'' AND NOT EXISTS (SELECT 1 FROM public.salesdetail sd WHERE sd.prodcode = p.prod_code AND NOT sd.is_deleted) AND %s LIMIT 1',
    effective_column,
    product_column,
    CASE WHEN has_price_status THEN 'ph.status = ''Active''' ELSE 'NOT ph.is_deleted' END
  ) INTO product_code, effective_date;
  IF product_code IS NULL THEN
    RAISE EXCEPTION 'Test requires an active product with an active price row.';
  END IF;

  UPDATE public.rights
  SET status = 'Active'
  WHERE id IN (add_right_id, edit_right_id, delete_right_id);
  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES
    (actor_id, add_right_id, admin_id),
    (actor_id, edit_right_id, admin_id),
    (actor_id, delete_right_id, admin_id)
  ON CONFLICT (user_id, right_id) DO NOTHING;
  PERFORM set_config('app.current_user', actor_id::text, true);

  rejected := false;
  BEGIN
    PERFORM public.add_product_price(actor_id, product_code, CURRENT_DATE, 0);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invalid unit price.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Add RPC accepted a zero price.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.edit_product_price(actor_id, product_code, effective_date, effective_date, 0);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invalid unit price.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Edit RPC accepted a zero price.'; END IF;

  UPDATE public.product SET status = 'Inactive' WHERE prod_code = product_code;
  rejected := false;
  BEGIN
    PERFORM public.add_product_price(actor_id, product_code, CURRENT_DATE, 123.45);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product not found or inactive.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Add RPC accepted an inactive product.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.edit_product_price(actor_id, product_code, effective_date, effective_date, 123.45);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product not found or inactive.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Edit RPC accepted an inactive product.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.delete_product_price(actor_id, product_code, effective_date);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product not found or inactive.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Delete RPC accepted a price on an inactive product.'; END IF;
  UPDATE public.product SET status = 'Active' WHERE prod_code = product_code;

  IF has_price_status THEN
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
  rejected := false;
  BEGIN
    PERFORM public.edit_product_price(actor_id, product_code, effective_date, effective_date, 123.45);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price not found or inactive.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Edit RPC accepted an inactive price row.'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.delete_product_price(actor_id, product_code, effective_date);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price not found or inactive.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Delete RPC accepted an inactive price row.'; END IF;

  IF has_price_status THEN
    EXECUTE format(
      'UPDATE public.pricehist SET status = ''Active'' WHERE %I = $1 AND %I = $2',
      product_column, effective_column
    ) USING product_code, effective_date;
  ELSE
    EXECUTE format(
      'UPDATE public.pricehist SET is_deleted = false WHERE %I = $1 AND %I = $2',
      product_column, effective_column
    ) USING product_code, effective_date;
  END IF;

  UPDATE public.rights SET status = 'Inactive' WHERE id = add_right_id;
  rejected := false;
  BEGIN
    PERFORM public.add_product_price(actor_id, product_code, CURRENT_DATE, 123.45);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price add permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Add RPC accepted an inactive right.'; END IF;

  UPDATE public.rights SET status = 'Inactive' WHERE id = edit_right_id;
  rejected := false;
  BEGIN
    PERFORM public.edit_product_price(actor_id, product_code, effective_date, effective_date, 123.45);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price edit permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Edit RPC accepted an inactive right.'; END IF;

  UPDATE public.rights SET status = 'Inactive' WHERE id = delete_right_id;
  rejected := false;
  BEGIN
    PERFORM public.delete_product_price(actor_id, product_code, effective_date);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price delete permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Delete RPC accepted an inactive right.'; END IF;
END;
$$;

ROLLBACK;
