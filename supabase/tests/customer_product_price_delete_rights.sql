BEGIN;

DO $$
DECLARE
  regular_user uuid;
  customer_number text;
  product_code text;
  price_right bigint;
  price_date date;
  days_back integer;
  price_status text;
  price_stamp text;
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
        AND right_row.code = 'CUSTOMER_PRICE_DELETE'
    )
  LIMIT 1;
  SELECT right_row.id INTO price_right
  FROM public.rights AS right_row
  WHERE right_row.code = 'CUSTOMER_PRICE_DELETE'
    AND right_row.status = 'Active';
  SELECT cust_no INTO customer_number
  FROM public.customer WHERE status = 'Active' LIMIT 1;
  SELECT prod_code INTO product_code
  FROM public.product WHERE status = 'Active' LIMIT 1;

  IF regular_user IS NULL OR price_right IS NULL
    OR customer_number IS NULL OR product_code IS NULL THEN
    RAISE EXCEPTION 'Test requires an active user, Customer, Product, and CUSTOMER_PRICE_DELETE.';
  END IF;
  FOR days_back IN 0..3650 LOOP
    price_date := current_date - days_back;
    EXIT WHEN NOT EXISTS (
      SELECT 1
      FROM public.customer_product_pricehist AS price_row
      WHERE price_row.cust_no = customer_number
        AND price_row.prod_code = product_code
        AND price_row.eff_date = price_date
    );
  END LOOP;
  IF EXISTS (
    SELECT 1
    FROM public.customer_product_pricehist AS price_row
    WHERE price_row.cust_no = customer_number
      AND price_row.prod_code = product_code
      AND price_row.eff_date = price_date
  ) THEN
    RAISE EXCEPTION 'Test could not find an unused customer product price date.';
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
      'public.delete_customer_product_price(uuid,text,text,date)',
      'EXECUTE'
    )
    OR has_function_privilege(
      'authenticated',
      'public.delete_customer_product_price(uuid,text,text,date)',
      'EXECUTE'
    )
    OR NOT has_function_privilege(
      'service_role',
      'public.delete_customer_product_price(uuid,text,text,date)',
      'EXECUTE'
    ) THEN
    RAISE EXCEPTION 'Customer price records and delete RPC must not be directly accessible to client roles.';
  END IF;

  PERFORM set_config('app.current_user', regular_user::text, true);
  INSERT INTO public.customer_product_pricehist (
    cust_no, prod_code, eff_date, unit_price, status
  )
  VALUES (customer_number, product_code, price_date, 10, 'Active');

  BEGIN
    PERFORM public.delete_customer_product_price(
      regular_user, customer_number, product_code, price_date
    );
    RAISE EXCEPTION 'Customer price delete unexpectedly succeeded without the right.';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Customer price delete permission required.' THEN RAISE; END IF;
  END;

  INSERT INTO public.user_rights (user_id, right_id)
  VALUES (regular_user, price_right);
  PERFORM public.delete_customer_product_price(
    regular_user, customer_number, product_code, price_date
  );

  SELECT price_row.status, price_row.stamp
  INTO price_status, price_stamp
  FROM public.customer_product_pricehist AS price_row
  WHERE price_row.cust_no = customer_number
    AND price_row.prod_code = product_code
    AND price_row.eff_date = price_date;
  IF price_status <> 'Inactive'
    OR price_stamp NOT LIKE 'DELETED ' || regular_user::text || ' %' THEN
    RAISE EXCEPTION 'Customer price was not soft-deleted with the authenticated actor stamp.';
  END IF;
END;
$$;

ROLLBACK;
