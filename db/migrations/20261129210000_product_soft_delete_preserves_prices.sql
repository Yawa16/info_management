-- Make the Product soft-delete invariant explicit: soft deletion never mutates pricehist.
CREATE OR REPLACE FUNCTION public.product_check_active_children()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
DECLARE
  active_children bigint;
BEGIN
  IF NEW.is_deleted AND NOT OLD.is_deleted THEN
    SELECT count(*) INTO active_children
    FROM public.salesdetail
    WHERE prodcode = OLD.prod_code
      AND NOT is_deleted;
    IF active_children > 0 THEN
      RAISE EXCEPTION 'Cannot delete product row: % active related record(s) still exist.', active_children;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

-- Verify pricehist is not included in the deletion blocker.
DO $$
BEGIN
  IF pg_get_functiondef('public.product_check_active_children()'::regprocedure)
     ILIKE '%FROM public.pricehist%' THEN
    RAISE EXCEPTION 'Product soft-delete guard unexpectedly mutates or blocks price history.';
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
