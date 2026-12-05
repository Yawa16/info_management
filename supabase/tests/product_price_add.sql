BEGIN;

DO $$
DECLARE
  actor_id uuid;
  product_code text;
  rejected boolean := false;
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_proc
    WHERE proname = 'add_product_price'
      AND pg_function_is_visible(oid)
  ) THEN
    RAISE EXCEPTION 'add_product_price RPC is missing.';
  END IF;

  SELECT id INTO actor_id
  FROM public.profiles
  WHERE role IN ('admin', 'superadmin')
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved')
  LIMIT 1;
  SELECT prod_code INTO product_code
  FROM public.product
  WHERE status = 'Active'
  LIMIT 1;
  IF actor_id IS NULL OR product_code IS NULL THEN
    RAISE EXCEPTION 'Test requires an active Admin/Superadmin and product.';
  END IF;

  BEGIN
    PERFORM public.add_product_price(actor_id, product_code, CURRENT_DATE, 0);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invalid unit price.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN
    RAISE EXCEPTION 'add_product_price accepted a zero price.';
  END IF;
END;
$$;

ROLLBACK;
