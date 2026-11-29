BEGIN;

DO $$
DECLARE
  price_count_before bigint;
  price_count_after bigint;
  product_code text;
BEGIN
  SELECT prod_code INTO product_code
  FROM public.product
  WHERE status = 'Active'
  LIMIT 1;
  IF product_code IS NULL THEN
    RAISE EXCEPTION 'Test requires an active product.';
  END IF;

  SELECT count(*) INTO price_count_before
  FROM public.pricehist
  WHERE prodcode = product_code;

  UPDATE public.product
  SET status = 'Inactive'
  WHERE prod_code = product_code;

  SELECT count(*) INTO price_count_after
  FROM public.pricehist
  WHERE prodcode = product_code;

  IF price_count_after IS DISTINCT FROM price_count_before THEN
    RAISE EXCEPTION 'Soft deleting the product changed price history.';
  END IF;
END;
$$;

ROLLBACK;
