-- Migration 010 is already applied. Replace its nonnegative price check
-- without rewriting the applied migration or its recorded checksum.
DO $migration$
DECLARE
    price_amount_column TEXT;
    has_nonpositive_price BOOLEAN;
BEGIN
    SELECT column_name INTO price_amount_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist'
      AND column_name IN ('unit_price', 'unitprice', 'unitPrice')
    ORDER BY CASE column_name
        WHEN 'unit_price' THEN 1 WHEN 'unitprice' THEN 2 ELSE 3 END
    LIMIT 1;

    IF price_amount_column IS NULL THEN
        RAISE EXCEPTION
            'S2-DBA-03 positive-price correction requires a unit-price column on public.pricehist.';
    END IF;

    EXECUTE format(
        'SELECT EXISTS (
            SELECT 1 FROM public.pricehist WHERE %I <= 0
        )',
        price_amount_column
    ) INTO has_nonpositive_price;

    IF has_nonpositive_price THEN
        RAISE EXCEPTION
            'S2-DBA-03 positive-price correction cannot apply: pricehist contains zero or negative prices.';
    END IF;

    EXECUTE format(
        'ALTER TABLE public.pricehist
         ADD CONSTRAINT chk_pricehist_unitprice_positive
         CHECK (%I > 0) NOT VALID',
        price_amount_column
    );

    ALTER TABLE public.pricehist
        VALIDATE CONSTRAINT chk_pricehist_unitprice_positive;

    ALTER TABLE public.pricehist
        DROP CONSTRAINT IF EXISTS chk_pricehist_unitprice_nonneg;
END;
$migration$;

COMMENT ON CONSTRAINT chk_pricehist_unitprice_positive ON public.pricehist IS
    'Unit prices must be strictly greater than zero.';

NOTIFY pgrst, 'reload schema';
