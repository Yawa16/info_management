DO $migration$
DECLARE
    payment_trans_column TEXT;
    payment_amount_column TEXT;
    payment_active_column TEXT;
    payment_active_predicate TEXT;
BEGIN
    SELECT column_name INTO payment_trans_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'payment'
      AND column_name IN ('trans_no', 'transno', 'transNo')
    ORDER BY CASE column_name
        WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO payment_amount_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'payment'
      AND column_name IN ('amount', 'payment_amount', 'paymentAmount')
    ORDER BY CASE column_name
        WHEN 'amount' THEN 1 WHEN 'payment_amount' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO payment_active_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'payment'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    IF payment_trans_column IS NULL
       OR payment_amount_column IS NULL
       OR payment_active_column IS NULL THEN
        RAISE EXCEPTION
            'Cannot create v_sale_balance: required payment columns are missing.';
    END IF;

    payment_active_predicate := CASE payment_active_column
        WHEN 'status' THEN 'payment.status = ''Active'''
        ELSE 'NOT payment.is_deleted'
    END;

    EXECUTE format($view_ddl$
        CREATE OR REPLACE VIEW public.v_sale_balance
        WITH (security_invoker = TRUE, security_barrier = TRUE)
        AS
        WITH line_totals AS (
            SELECT line.trans_no,
                   COUNT(*) AS line_count,
                   COUNT(line.line_total) AS priced_line_count,
                   SUM(line.line_total) AS sale_total
            FROM public.v_saleline AS line
            GROUP BY line.trans_no
        ),
        payment_totals AS (
            SELECT payment.%1$I AS trans_no,
                   SUM(payment.%2$I) AS payments_received
            FROM public.payment AS payment
            WHERE %3$s
              AND payment.%1$I IS NOT NULL
            GROUP BY payment.%1$I
        )
        SELECT line_totals.trans_no,
               CASE
                   WHEN line_totals.priced_line_count = line_totals.line_count
                       THEN line_totals.sale_total
                   ELSE NULL
               END AS sale_total,
               COALESCE(payment_totals.payments_received, 0::NUMERIC) AS payments_received,
               CASE
                   WHEN line_totals.priced_line_count = line_totals.line_count
                       THEN line_totals.sale_total
                            - COALESCE(payment_totals.payments_received, 0::NUMERIC)
                   ELSE NULL
               END AS outstanding_balance
        FROM line_totals
        LEFT JOIN payment_totals
          ON payment_totals.trans_no = line_totals.trans_no
    $view_ddl$,
        payment_trans_column,
        payment_amount_column,
        payment_active_predicate
    );
END;
$migration$;

COMMENT ON VIEW public.v_sale_balance IS
    'Totals eligible sale lines and Active payments independently, preserving sales without payments and the caller''s RLS policies.';
