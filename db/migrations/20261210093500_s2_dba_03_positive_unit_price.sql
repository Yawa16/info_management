-- Forward-only correction for migration 010, which was already applied.
DO $migration$
DECLARE
    price_amount_column TEXT;
BEGIN
    SELECT column_name INTO price_amount_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist'
      AND column_name IN ('unit_price', 'unitprice', 'unitPrice')
    ORDER BY CASE column_name
        WHEN 'unit_price' THEN 1 WHEN 'unitprice' THEN 2 ELSE 3 END
    LIMIT 1;

    IF price_amount_column IS NULL THEN
        RAISE EXCEPTION 'S2-DBA-03 requires a pricehist unit-price column.';
    END IF;

    ALTER TABLE public.pricehist
        DROP CONSTRAINT IF EXISTS chk_pricehist_unitprice_nonneg;
    EXECUTE format(
        'ALTER TABLE public.pricehist
         ADD CONSTRAINT chk_pricehist_unitprice_positive
         CHECK (%I > 0) NOT VALID',
        price_amount_column
    );
    ALTER TABLE public.pricehist
        VALIDATE CONSTRAINT chk_pricehist_unitprice_positive;
END;
$migration$;

NOTIFY pgrst, 'reload schema';
