BEGIN;

DO $$
DECLARE
  manager uuid;
  product_code text;
  price_count_before bigint;
  price_count_after bigint;
BEGIN
  SELECT id INTO manager FROM public.profiles
  WHERE role = 'admin' AND NOT is_blocked
    AND approval_status IN ('active', 'approved') LIMIT 1;
  IF manager IS NULL THEN
    RAISE EXCEPTION 'Test requires an active Admin.';
  END IF;

  product_code := public.save_product_form(manager, 'Restore price preservation test', 'pair');
  INSERT INTO public.pricehist (prodcode, effdate, unitprice)
  VALUES (product_code, current_date, 42.75);

  SELECT count(*) INTO price_count_before
  FROM public.pricehist
  WHERE prodcode = product_code;

  PERFORM public.soft_delete_product(manager, product_code);
  PERFORM public.restore_product(manager, product_code);

  SELECT count(*) INTO price_count_after
  FROM public.pricehist
  WHERE prodcode = product_code;

  IF price_count_after IS DISTINCT FROM price_count_before THEN
    RAISE EXCEPTION 'Restore changed price-history row count.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.pricehist
    WHERE prodcode = product_code
      AND effdate = current_date
      AND unitprice = 42.75
      AND NOT is_deleted
  ) THEN
    RAISE EXCEPTION 'Restore changed or removed the price history.';
  END IF;
END;
$$;

ROLLBACK;
