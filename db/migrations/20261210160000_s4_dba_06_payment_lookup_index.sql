DO $payment_lookup_index$
DECLARE
    sale_number_column TEXT;
BEGIN
    IF to_regclass('public.payment') IS NULL THEN
        RAISE EXCEPTION 'The public.payment table is required.';
    END IF;

    SELECT column_name
      INTO sale_number_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'payment'
       AND column_name IN ('trans_no', 'transno', 'transNo')
     ORDER BY CASE column_name
         WHEN 'trans_no' THEN 1
         WHEN 'transno' THEN 2
         ELSE 3
     END
     LIMIT 1;

    IF sale_number_column IS NULL THEN
        RAISE EXCEPTION 'The public.payment sale-number column is missing.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_index AS index_row
        JOIN pg_class AS table_row ON table_row.oid = index_row.indrelid
        JOIN pg_attribute AS indexed_column
          ON indexed_column.attrelid = table_row.oid
         AND indexed_column.attnum = index_row.indkey[0]
        WHERE table_row.oid = 'public.payment'::REGCLASS
          AND index_row.indisvalid
          AND index_row.indisready
          AND index_row.indpred IS NULL
          AND indexed_column.attname = sale_number_column
    ) THEN
        EXECUTE format(
            'CREATE INDEX s4_dba06_payment_sale_lookup_idx ON public.payment (%I)',
            sale_number_column
        );
    END IF;
END;
$payment_lookup_index$;
