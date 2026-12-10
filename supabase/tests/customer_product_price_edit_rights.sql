BEGIN;

DO $$
DECLARE
  regular_user uuid;
  customer_number text;
  product_code text;
  price_right bigint;
  original_date date;
  edited_date date;
  days_back integer;
  price_stamp text;
  price_amount numeric;
BEGIN
  SELECT profile.id
  INTO regular_user
  FROM public.profiles AS profile
  WHERE profile.role = 'user'
    AND NOT profile.is_blocked
    AND profile.approval_status IN ('active', 'approved')
    AND NOT EXISTS (
      SELECT 1
      FROM public.user_rights AS user_right
      JOIN public.rights AS right_row ON right_row.id = user_right.right_id
      WHERE user_right.user_id = profile.id
        AND right_row.code = 'CUSTOMER_PRICE_EDIT'
    )
  LIMIT 1;
  SELECT right_row.id INTO price_right
  FROM public.rights AS right_row
  WHERE right_row.code = 'CUSTOMER_PRICE_EDIT'
    AND right_row.status = 'Active';
  SELECT cust_no INTO customer_number
  FROM public.customer WHERE status = 'Active' LIMIT 1;
  SELECT prod_code INTO product_code
  FROM public.product WHERE status = 'Active' LIMIT 1;

  IF regular_user IS NULL OR price_right IS NULL
    OR customer_number IS NULL OR product_code IS NULL THEN
    RAISE EXCEPTION 'Test requires an active user, Customer, Product, and CUSTOMER_PRICE_EDIT.';
  END IF;
  FOR days_back IN 1..3650 LOOP
    original_date := current_date - days_back;
    edited_date := original_date - 1;
    EXIT WHEN NOT EXISTS (
      SELECT 1 FROM public.customer_product_pricehist AS price_row
      WHERE price_row.cust_no = customer_number
        AND price_row.prod_code = product_code
        AND price_row.eff_date IN (original_date, edited_date)
    );
  END LOOP;
  IF EXISTS (
    SELECT 1 FROM public.customer_product_pricehist AS price_row
    WHERE price_row.cust_no = customer_number
      AND price_row.prod_code = product_code
      AND price_row.eff_date IN (original_date, edited_date)
  ) THEN
    RAISE EXCEPTION 'Test could not find unused customer product price dates.';
  END IF;
  IF NOT (
    SELECT relrowsecurity FROM pg_class
    WHERE oid = 'public.customer_product_pricehist'::regclass
  ) THEN
    RAISE EXCEPTION 'Customer Product price history must keep RLS enabled.';
  END IF;
  IF has_table_privilege('anon', 'public.customer_product_pricehist', 'SELECT')
    OR has_table_privilege('authenticated', 'public.customer_product_pricehist', 'SELECT')
    OR has_table_privilege('authenticated', 'public.customer_product_pricehist', 'UPDATE')
    OR has_function_privilege(
      'anon',
      'public.edit_customer_product_price(uuid,text,text,date,date,numeric)',
      'EXECUTE'
    )
    OR has_function_privilege(
      'authenticated',
      'public.edit_customer_product_price(uuid,text,text,date,date,numeric)',
      'EXECUTE'
    )
    OR NOT has_function_privilege(
      'service_role',
      'public.edit_customer_product_price(uuid,text,text,date,date,numeric)',
      'EXECUTE'
    ) THEN
    RAISE EXCEPTION 'Customer price records and edit RPC must not be directly accessible to client roles.';
  END IF;

  PERFORM set_config('app.current_user', regular_user::text, true);
  INSERT INTO public.customer_product_pricehist (
    cust_no, prod_code, eff_date, unit_price, status
  )
  VALUES (customer_number, product_code, original_date, 10, 'Active');

  BEGIN
    PERFORM public.edit_customer_product_price(
      regular_user, customer_number, product_code, original_date, edited_date, 12.50
    );
    RAISE EXCEPTION 'Customer price edit unexpectedly succeeded without the right.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Customer price edit permission required.' THEN RAISE; END IF;
  END;

  INSERT INTO public.user_rights (user_id, right_id)
  VALUES (regular_user, price_right);

  BEGIN
    PERFORM public.edit_customer_product_price(
      regular_user, customer_number, product_code, original_date, edited_date, 0
    );
    RAISE EXCEPTION 'Customer price edit unexpectedly accepted a zero price.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invalid unit price.' THEN RAISE; END IF;
  END;

  BEGIN
    INSERT INTO public.customer_product_pricehist (
      cust_no, prod_code, eff_date, unit_price, status
    )
    VALUES (customer_number, product_code, edited_date, 0, 'Active');
    RAISE EXCEPTION 'Customer price table unexpectedly accepted a zero price.';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  PERFORM public.edit_customer_product_price(
    regular_user, customer_number, product_code, original_date, edited_date, 12.50
  );

  SELECT price_row.stamp, price_row.unit_price
  INTO price_stamp, price_amount
  FROM public.customer_product_pricehist AS price_row
  WHERE price_row.cust_no = customer_number
    AND price_row.prod_code = product_code
    AND price_row.eff_date = edited_date
    AND price_row.status = 'Active';
  IF price_stamp NOT LIKE 'EDITED ' || regular_user::text || ' %'
    OR price_amount <> 12.50 THEN
    RAISE EXCEPTION 'Customer price edit did not preserve the new value and actor audit stamp.';
  END IF;

  BEGIN
    PERFORM public.edit_customer_product_price(
      regular_user, customer_number, product_code, edited_date, current_date + 1, 15
    );
    RAISE EXCEPTION 'Customer price edit unexpectedly accepted a future effective date.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Price effective date cannot be in the future.' THEN RAISE; END IF;
  END;
END;
$$;

ROLLBACK;
