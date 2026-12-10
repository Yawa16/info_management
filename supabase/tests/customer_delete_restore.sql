-- Run only against an approved test database after applying the customer status migrations.
-- Customer, rights, and audit changes are rolled back.
BEGIN;

DO $$
DECLARE
  manager uuid;
  manager_app_user_id bigint;
  manager_email text;
  regular_user uuid;
  regular_app_user_id bigint;
  regular_email text;
  delete_right bigint;
  edit_right bigint;
  customer_number text;
  product_code text;
  transaction_prefix text;
  current_stamp text;
  rejected boolean;
BEGIN
  SELECT profile.id, app_user.id, app_user.email
  INTO manager, manager_app_user_id, manager_email
  FROM public.profiles AS profile
  JOIN public.app_user AS app_user ON app_user.auth_user_id = profile.id
  WHERE profile.role = 'admin' AND NOT profile.is_blocked
    AND profile.approval_status IN ('active', 'approved')
    AND app_user.status = 'Active' AND NOT app_user.is_blocked
    AND app_user.approval_status = 'approved'
  LIMIT 1;
  SELECT profile.id, app_user.id, app_user.email
  INTO regular_user, regular_app_user_id, regular_email
  FROM public.profiles AS profile
  JOIN public.app_user AS app_user ON app_user.auth_user_id = profile.id
  WHERE profile.role = 'user' AND NOT profile.is_blocked
    AND profile.approval_status IN ('active', 'approved')
    AND app_user.status = 'Active' AND NOT app_user.is_blocked
    AND app_user.approval_status = 'approved'
  LIMIT 1;
  SELECT id INTO delete_right FROM public.rights WHERE code = 'CUSTOMER_DELETE';
  SELECT id INTO edit_right FROM public.rights WHERE code = 'CUSTOMER_EDIT';
  IF manager IS NULL OR manager_app_user_id IS NULL OR manager_email IS NULL
    OR regular_user IS NULL OR regular_app_user_id IS NULL OR regular_email IS NULL
    OR delete_right IS NULL OR edit_right IS NULL THEN
    RAISE EXCEPTION 'Test requires an active Admin, regular user, and Customer Delete and Edit rights.';
  END IF;

  SELECT c.cust_no INTO customer_number
  FROM public.customer AS c
  WHERE c.status = 'Active'
    AND NOT c.is_deleted
    AND NOT EXISTS (
      SELECT 1 FROM public.sales AS s
      WHERE s.custno = c.cust_no AND NOT s.is_deleted
    )
  ORDER BY c.cust_no
  LIMIT 1
  FOR UPDATE OF c;
  IF customer_number IS NULL THEN
    RAISE EXCEPTION 'Test requires an Active customer with no active sales.';
  END IF;
  SELECT prod_code INTO product_code
  FROM public.product
  WHERE NOT is_deleted
  ORDER BY prod_code
  LIMIT 1;
  IF product_code IS NULL THEN
    RAISE EXCEPTION 'Test requires an active product for sales details.';
  END IF;
  transaction_prefix := 'T' || right(txid_current()::text, 8);
  INSERT INTO public.sales (transno, salesdate, custno, empno, is_deleted, stamp)
  SELECT transaction_prefix || n::text, CURRENT_DATE, customer_number, NULL, false, 'CREATED system test'
  FROM generate_series(1, 3) AS n;
  INSERT INTO public.salesdetail (transno, prodcode, quantity, is_deleted, stamp)
  SELECT transaction_prefix || n::text, product_code, 1, false, 'CREATED system test'
  FROM generate_series(1, 3) AS n;
  INSERT INTO public.payment (orno, paydate, amount, transno, is_deleted, stamp)
  SELECT transaction_prefix || n::text, CURRENT_DATE, 1, transaction_prefix || n::text, false, 'CREATED system test'
  FROM generate_series(1, 3) AS n;

  DELETE FROM public.user_rights WHERE user_id = regular_user AND right_id = delete_right;
  UPDATE public.user_permission
  SET status = 'Inactive', stamp = 'REVOKED system test'
  WHERE user_id = regular_app_user_id
    AND right_id = delete_right
    AND status = 'Active';
  rejected := false;
  BEGIN
    PERFORM public.change_customer_status(regular_user, customer_number, 'delete');
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Customer delete permission required.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Delete without the right was accepted.'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.customer WHERE cust_no = customer_number AND status = 'Active') THEN
    RAISE EXCEPTION 'Refused delete changed the customer.';
  END IF;
  IF (SELECT count(*) FROM public.sales WHERE custno = customer_number AND transno LIKE transaction_prefix || '%' AND NOT is_deleted) <> 3 THEN
    RAISE EXCEPTION 'Refused delete changed the linked sales.';
  END IF;
  IF (SELECT count(*) FROM public.salesdetail WHERE transno LIKE transaction_prefix || '%' AND NOT is_deleted) <> 3
    OR (SELECT count(*) FROM public.payment WHERE transno LIKE transaction_prefix || '%' AND NOT is_deleted) <> 3 THEN
    RAISE EXCEPTION 'Refused delete changed linked sales details or payments.';
  END IF;

  INSERT INTO public.user_rights (user_id, right_id, granted_by)
  VALUES (regular_user, delete_right, manager);
  INSERT INTO public.user_permission (user_id, right_id, granted_by, status, stamp)
  VALUES (regular_app_user_id, delete_right, manager_app_user_id, 'Active', 'GRANTED system test')
  ON CONFLICT (user_id, right_id) DO UPDATE
  SET granted_by = EXCLUDED.granted_by,
      granted_at = CURRENT_TIMESTAMP,
      status = 'Active',
      stamp = 'GRANTED system test';
  INSERT INTO public.user_permission (user_id, right_id, granted_by, status, stamp)
  VALUES (manager_app_user_id, edit_right, manager_app_user_id, 'Active', 'GRANTED system test')
  ON CONFLICT (user_id, right_id) DO UPDATE
  SET granted_by = EXCLUDED.granted_by,
      granted_at = CURRENT_TIMESTAMP,
      status = 'Active',
      stamp = 'GRANTED system test';
  PERFORM public.change_customer_status(regular_user, customer_number, 'delete');
  SELECT stamp INTO current_stamp FROM public.customer
  WHERE cust_no = customer_number AND status = 'Inactive' AND is_deleted;
  IF current_stamp IS NULL OR current_stamp NOT LIKE ('DELETED ' || regular_email || ' %') THEN
    RAISE EXCEPTION 'Soft-deleted customer or stamp was incorrect.';
  END IF;
  IF (SELECT count(*) FROM public.sales WHERE custno = customer_number AND transno LIKE transaction_prefix || '%' AND is_deleted) <> 3 THEN
    RAISE EXCEPTION 'Deleting the customer did not deactivate all linked active sales.';
  END IF;
  IF (SELECT count(*) FROM public.salesdetail WHERE transno LIKE transaction_prefix || '%' AND is_deleted) <> 3 THEN
    RAISE EXCEPTION 'Deleting the customer did not deactivate linked sales details.';
  END IF;
  IF (SELECT count(*) FROM public.payment WHERE transno LIKE transaction_prefix || '%' AND is_deleted) <> 3 THEN
    RAISE EXCEPTION 'Deleting the customer did not deactivate linked payments.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.change_customer_status(regular_user, customer_number, 'restore');
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Only managers can restore customers.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Regular user restore was accepted.'; END IF;
  PERFORM public.change_customer_status(manager, customer_number, 'restore');
  SELECT stamp INTO current_stamp FROM public.customer
  WHERE cust_no = customer_number AND status = 'Active' AND NOT is_deleted;
  IF current_stamp IS NULL OR current_stamp NOT LIKE ('RESTORED ' || manager_email || ' %') THEN
    RAISE EXCEPTION 'Restored customer or stamp was incorrect.';
  END IF;

  rejected := false;
  BEGIN
    PERFORM public.change_customer_status(manager, customer_number, 'restore');
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Customer not found or status already changed.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Repeated restore was accepted.'; END IF;

  IF has_function_privilege('anon', 'public.change_customer_status(uuid,text,text)', 'EXECUTE')
    OR has_function_privilege('authenticated', 'public.change_customer_status(uuid,text,text)', 'EXECUTE')
    OR NOT has_function_privilege('service_role', 'public.change_customer_status(uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Unexpected customer status function privileges.';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.customer'::regclass) THEN
    RAISE EXCEPTION 'Customer RLS is disabled.';
  END IF;
END;
$$;

ROLLBACK;
