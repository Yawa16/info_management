DO $verify$
DECLARE
    mismatch_count INTEGER;
    fanout_case_count INTEGER;
    no_payment_received NUMERIC;
    no_payment_balance NUMERIC;
BEGIN
    IF to_regclass('public.v_saleline') IS NULL
       OR to_regclass('public.v_sale_balance') IS NULL THEN
        RAISE EXCEPTION 'S4-DBA-02 requires v_saleline and v_sale_balance.';
    END IF;

    IF (
        SELECT COUNT(*)
        FROM pg_class AS relation
        JOIN pg_namespace AS schema
          ON schema.oid = relation.relnamespace
        WHERE schema.nspname = 'public'
          AND relation.relname IN ('sales', 'salesdetail', 'payment', 'pricehist', 'product')
          AND relation.relrowsecurity
    ) <> 5 THEN
        RAISE EXCEPTION 'RLS must remain enabled on sales, salesdetail, payment, pricehist, and product.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_class AS relation
        JOIN pg_namespace AS schema
          ON schema.oid = relation.relnamespace
        WHERE schema.nspname = 'public'
          AND relation.relname = 'v_sale_balance'
          AND COALESCE(relation.reloptions, ARRAY[]::TEXT[])
              @> ARRAY['security_invoker=true']::TEXT[]
    ) THEN
        RAISE EXCEPTION 'v_sale_balance must use security_invoker.';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.v_saleline) THEN
        RAISE EXCEPTION 'No eligible sales lines are available for verification.';
    END IF;

    WITH payment_rows AS (
        SELECT
            COALESCE(
                row_data ->> 'trans_no',
                row_data ->> 'transno',
                row_data ->> 'transNo'
            ) AS trans_no,
            COALESCE(
                row_data ->> 'amount',
                row_data ->> 'payment_amount',
                row_data ->> 'paymentAmount'
            )::NUMERIC AS amount,
            CASE
                WHEN row_data ? 'status' THEN row_data ->> 'status' = 'Active'
                WHEN row_data ? 'is_deleted'
                    THEN NOT COALESCE((row_data ->> 'is_deleted')::BOOLEAN, FALSE)
                ELSE FALSE
            END AS active
        FROM (
            SELECT to_jsonb(payment) AS row_data
            FROM public.payment AS payment
        ) AS payment_rows
    ),
    payment_totals AS (
        SELECT trans_no, SUM(amount) AS payments_received
        FROM payment_rows
        WHERE active
          AND trans_no IS NOT NULL
        GROUP BY trans_no
    ),
    line_totals AS (
        SELECT
            line.trans_no,
            COUNT(*) AS line_count,
            COUNT(line.line_total) AS priced_line_count,
            SUM(line.line_total) AS sale_total
        FROM public.v_saleline AS line
        GROUP BY line.trans_no
    ),
    expected AS (
        SELECT
            line_totals.trans_no,
            CASE
                WHEN line_totals.line_count = line_totals.priced_line_count
                    THEN line_totals.sale_total
                ELSE NULL
            END AS sale_total,
            COALESCE(payment_totals.payments_received, 0::NUMERIC) AS payments_received,
            CASE
                WHEN line_totals.line_count = line_totals.priced_line_count
                    THEN line_totals.sale_total
                         - COALESCE(payment_totals.payments_received, 0::NUMERIC)
                ELSE NULL
            END AS outstanding_balance
        FROM line_totals
        LEFT JOIN payment_totals USING (trans_no)
    )
    SELECT COUNT(*)::INTEGER
    INTO mismatch_count
    FROM expected
    FULL OUTER JOIN public.v_sale_balance AS actual
      ON actual.trans_no = expected.trans_no
    WHERE expected.trans_no IS NULL
       OR actual.trans_no IS NULL
       OR actual.sale_total IS DISTINCT FROM expected.sale_total
       OR actual.payments_received IS DISTINCT FROM expected.payments_received
       OR actual.outstanding_balance IS DISTINCT FROM expected.outstanding_balance;

    IF mismatch_count <> 0 THEN
        RAISE EXCEPTION 'v_sale_balance differs from independently aggregated active lines and payments.';
    END IF;

    WITH payment_rows AS (
        SELECT
            COALESCE(
                row_data ->> 'trans_no',
                row_data ->> 'transno',
                row_data ->> 'transNo'
            ) AS trans_no,
            CASE
                WHEN row_data ? 'status' THEN row_data ->> 'status' = 'Active'
                WHEN row_data ? 'is_deleted'
                    THEN NOT COALESCE((row_data ->> 'is_deleted')::BOOLEAN, FALSE)
                ELSE FALSE
            END AS active
        FROM (
            SELECT to_jsonb(payment) AS row_data
            FROM public.payment AS payment
        ) AS payment_rows
    ),
    line_counts AS (
        SELECT trans_no, COUNT(*) AS line_count
        FROM public.v_saleline
        GROUP BY trans_no
    ),
    payment_counts AS (
        SELECT trans_no, COUNT(*) AS payment_count
        FROM payment_rows
        WHERE active
          AND trans_no IS NOT NULL
        GROUP BY trans_no
    )
    SELECT COUNT(*)::INTEGER
    INTO fanout_case_count
    FROM line_counts
    JOIN payment_counts USING (trans_no)
    WHERE line_counts.line_count > 1
      AND payment_counts.payment_count > 1;

    SELECT
        COALESCE(payment_totals.payments_received, 0::NUMERIC),
        sale_total - COALESCE(payment_totals.payments_received, 0::NUMERIC)
    INTO no_payment_received, no_payment_balance
    FROM (VALUES (234.50::NUMERIC)) AS sale_totals(sale_total)
    LEFT JOIN (
        SELECT NULL::NUMERIC AS payments_received
        WHERE FALSE
    ) AS payment_totals ON TRUE;

    IF no_payment_received IS DISTINCT FROM 0::NUMERIC
       OR no_payment_balance IS DISTINCT FROM 234.50::NUMERIC THEN
        RAISE EXCEPTION 'A sale without payments must have zero received and its full total outstanding.';
    END IF;

    RAISE NOTICE
        'S4-DBA-02 checks passed; % sales exercise multiple active lines and payments.',
        fanout_case_count;
END;
$verify$;
