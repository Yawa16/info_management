BEGIN;

DO $$
DECLARE
  actor_id uuid;
  product_code text;
  price_snapshot_before jsonb;
  price_snapshot_after jsonb;
  product_column text;
  effective_column text;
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

  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END INTO effective_column;

  SELECT prod_code INTO product_code
  FROM public.product p
  WHERE p.status = 'Active'
    AND NOT EXISTS (
      SELECT 1 FROM public.salesdetail sd
      WHERE sd.prodcode = p.prod_code AND NOT sd.is_deleted
    )
  LIMIT 1;
  IF product_code IS NULL THEN
    RAISE EXCEPTION 'Test requires an active product without active sales details.';
  END IF;

  EXECUTE format(
    'SELECT coalesce(jsonb_agg(to_jsonb(ph) ORDER BY ph.%I), ''[]''::jsonb) FROM public.pricehist ph WHERE ph.%I = $1',
    effective_column, product_column
  ) INTO price_snapshot_before USING product_code;

  PERFORM set_config('app.current_user', actor_id::text, true);
  PERFORM public.soft_delete_product(actor_id, product_code);

  EXECUTE format(
    'SELECT coalesce(jsonb_agg(to_jsonb(ph) ORDER BY ph.%I), ''[]''::jsonb) FROM public.pricehist ph WHERE ph.%I = $1',
    effective_column, product_column
  ) INTO price_snapshot_after USING product_code;

  IF price_snapshot_after IS DISTINCT FROM price_snapshot_before THEN
    RAISE EXCEPTION 'Soft deleting the product changed price history.';
  END IF;
END;
$$;

ROLLBACK;
