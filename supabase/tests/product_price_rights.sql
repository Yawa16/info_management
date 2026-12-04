BEGIN;

DO $$
DECLARE
  regular_user uuid;
  admin_user uuid;
  product_code text;
  add_right bigint;
  edit_right bigint;
  delete_right bigint;
  product_column text;
  effective_column text;
BEGIN
  SELECT id INTO regular_user FROM public.profiles
  WHERE role = 'user' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  SELECT id INTO admin_user FROM public.profiles
  WHERE role = 'admin' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  SELECT id INTO add_right FROM public.rights WHERE code = 'PRODUCT_PRICE_ADD';
  SELECT id INTO edit_right FROM public.rights WHERE code = 'PRODUCT_PRICE_EDIT';
  SELECT id INTO delete_right FROM public.rights WHERE code = 'PRODUCT_PRICE_DELETE';
  IF regular_user IS NULL OR admin_user IS NULL
    OR add_right IS NULL OR edit_right IS NULL OR delete_right IS NULL THEN
    RAISE EXCEPTION 'Test requires active users and all Product Price rights.';
  END IF;

  DELETE FROM public.user_rights
  WHERE user_id = regular_user
    AND right_id IN (add_right, edit_right, delete_right);

  product_code := public.save_product_form(admin_user, 'Price rights test', 'pair');

  BEGIN
    PERFORM public.add_product_price(regular_user, product_code, current_date, 10);
    RAISE EXCEPTION 'Product price add unexpectedly succeeded without the right.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price add permission required.' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.edit_product_price(regular_user, product_code, current_date, current_date, 11);
    RAISE EXCEPTION 'Product price edit unexpectedly succeeded without the right.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price edit permission required.' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.delete_product_price(regular_user, product_code, current_date);
    RAISE EXCEPTION 'Product price delete unexpectedly succeeded without the right.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price delete permission required.' THEN RAISE; END IF;
  END;
  IF NOT (
    SELECT relrowsecurity FROM pg_class WHERE oid = 'public.pricehist'::regclass
  ) THEN
    RAISE EXCEPTION 'Product price history must keep RLS enabled.';
  END IF;
  IF has_table_privilege('anon', 'public.pricehist', 'SELECT')
    OR has_table_privilege('authenticated', 'public.pricehist', 'SELECT')
    OR has_table_privilege('anon', 'public.pricehist', 'INSERT')
    OR has_table_privilege('authenticated', 'public.pricehist', 'INSERT')
    OR has_table_privilege('anon', 'public.pricehist', 'UPDATE')
    OR has_table_privilege('authenticated', 'public.pricehist', 'UPDATE')
    OR has_table_privilege('anon', 'public.pricehist', 'DELETE')
    OR has_table_privilege('authenticated', 'public.pricehist', 'DELETE')
    OR has_function_privilege('anon', 'public.add_product_price(uuid,text,date,numeric)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.add_product_price(uuid,text,date,numeric)', 'EXECUTE')
    OR has_function_privilege('anon', 'public.edit_product_price(uuid,text,date,date,numeric)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.edit_product_price(uuid,text,date,date,numeric)', 'EXECUTE')
    OR has_function_privilege('anon', 'public.delete_product_price(uuid,text,date)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.delete_product_price(uuid,text,date)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Price RPCs must not be callable directly by client roles.';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.add_product_price(uuid,text,date,numeric)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.edit_product_price(uuid,text,date,date,numeric)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.delete_product_price(uuid,text,date)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Only the trusted server role should execute Product price RPCs.';
  END IF;

  INSERT INTO public.user_rights (user_id, right_id)
  VALUES
    (regular_user, add_right),
    (regular_user, edit_right),
    (regular_user, delete_right);
  UPDATE public.rights
  SET status = 'Inactive'
  WHERE id IN (add_right, edit_right, delete_right);

  BEGIN
    PERFORM public.add_product_price(regular_user, product_code, current_date, 10);
    RAISE EXCEPTION 'Product price add unexpectedly succeeded with an inactive right.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price add permission required.' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.edit_product_price(regular_user, product_code, current_date, current_date, 11);
    RAISE EXCEPTION 'Product price edit unexpectedly succeeded with an inactive right.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price edit permission required.' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.delete_product_price(regular_user, product_code, current_date);
    RAISE EXCEPTION 'Product price delete unexpectedly succeeded with an inactive right.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price delete permission required.' THEN RAISE; END IF;
  END;
  UPDATE public.rights
  SET status = 'Active'
  WHERE id IN (add_right, edit_right, delete_right);

  PERFORM public.add_product_price(admin_user, product_code, current_date, 10);
  PERFORM set_config('app.current_user', admin_user::text, true);
  UPDATE public.product
  SET status = 'Inactive'
  WHERE prod_code = product_code;
  BEGIN
    PERFORM public.edit_product_price(
      regular_user, product_code, current_date, current_date, 11
    );
    RAISE EXCEPTION 'Product price edit unexpectedly succeeded on an inactive Product.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product not found or inactive.' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.delete_product_price(
      regular_user, product_code, current_date
    );
    RAISE EXCEPTION 'Product price delete unexpectedly succeeded on an inactive Product.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product not found or inactive.' THEN RAISE; END IF;
  END;
  UPDATE public.product
  SET status = 'Active'
  WHERE prod_code = product_code;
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
    EXECUTE format(
      'UPDATE public.pricehist SET status = ''Inactive'' WHERE %I = $1 AND %I = $2',
      product_column,
      effective_column
    )
    USING product_code, current_date;
  ELSE
    EXECUTE format(
      'UPDATE public.pricehist SET is_deleted = true WHERE %I = $1 AND %I = $2',
      product_column,
      effective_column
    )
    USING product_code, current_date;
  END IF;
  BEGIN
    PERFORM public.edit_product_price(regular_user, product_code, current_date, current_date, 11);
    RAISE EXCEPTION 'Product price edit unexpectedly succeeded on an inactive price.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price not found or inactive.' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.delete_product_price(regular_user, product_code, current_date);
    RAISE EXCEPTION 'Product price delete unexpectedly succeeded on an inactive price.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Product price not found or inactive.' THEN RAISE; END IF;
  END;
END;
$$;

ROLLBACK;
