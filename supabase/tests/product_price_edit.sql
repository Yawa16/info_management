BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_proc
    WHERE proname = 'edit_product_price'
      AND pg_function_is_visible(oid)
  ) THEN
    RAISE EXCEPTION 'edit_product_price RPC is missing.';
  END IF;
END;
$$;

ROLLBACK;
