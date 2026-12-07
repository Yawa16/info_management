BEGIN;

DO $$
DECLARE
  regular_user uuid;
  admin_user uuid;
  product_code text;
  add_right bigint;
  edit_right bigint;
  delete_right bigint;
  call_rejected boolean;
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

  call_rejected := false;
  BEGIN
    PERFORM public.add_product_price(regular_user, product_code, current_date, 10);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM = 'Product price add permission required.' THEN
      call_rejected := true;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT call_rejected THEN
    RAISE EXCEPTION 'Unauthorized product price Add unexpectedly succeeded.';
  END IF;

  call_rejected := false;
  BEGIN
    PERFORM public.edit_product_price(regular_user, product_code, current_date, current_date, 11);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM = 'Product price edit permission required.' THEN
      call_rejected := true;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT call_rejected THEN
    RAISE EXCEPTION 'Unauthorized product price Edit unexpectedly succeeded.';
  END IF;

  call_rejected := false;
  BEGIN
    PERFORM public.delete_product_price(regular_user, product_code, current_date);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM = 'Product price delete permission required.' THEN
      call_rejected := true;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT call_rejected THEN
    RAISE EXCEPTION 'Unauthorized product price Delete unexpectedly succeeded.';
  END IF;

  IF has_function_privilege('anon', 'public.add_product_price(uuid,text,date,numeric)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.add_product_price(uuid,text,date,numeric)', 'EXECUTE')
    OR has_function_privilege('anon', 'public.edit_product_price(uuid,text,date,date,numeric)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.edit_product_price(uuid,text,date,date,numeric)', 'EXECUTE')
    OR has_function_privilege('anon', 'public.delete_product_price(uuid,text,date)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.delete_product_price(uuid,text,date)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Price RPCs must not be callable directly by client roles.';
  END IF;
END;
$$;

ROLLBACK;
