BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_proc
    WHERE proname = 'add_product_price'
      AND pg_function_is_visible(oid)
  ) THEN
    RAISE EXCEPTION 'add_product_price RPC is missing.';
  END IF;
END;
$$;

ROLLBACK;
