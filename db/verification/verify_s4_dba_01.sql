-- S4-DBA-01: Read-only checks for eligible sales lines and historical prices.
BEGIN TRANSACTION READ ONLY;

DO $verify$
BEGIN
    IF (
        SELECT COUNT(*)
        FROM pg_class AS relation
        JOIN pg_namespace AS schema ON schema.oid = relation.relnamespace
        WHERE schema.nspname = 'public'
          AND relation.relname IN ('sales', 'salesdetail', 'pricehist')
          AND relation.relrowsecurity
    ) <> 3 THEN
        RAISE EXCEPTION 'RLS must remain enabled on SALES, SALESDETAIL, and PRICEHIST.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_class AS relation
        JOIN pg_namespace AS schema ON schema.oid = relation.relnamespace
        WHERE schema.nspname = 'public'
          AND relation.relname = 'v_saleline'
          AND COALESCE(relation.reloptions, ARRAY[]::TEXT[])
              @> ARRAY['security_invoker=true']::TEXT[]
    ) THEN
        RAISE EXCEPTION 'v_saleline must retain security_invoker.';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.v_saleline) THEN
        RAISE EXCEPTION 'No eligible sales lines are available for verification.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.v_saleline
        WHERE line_total IS DISTINCT FROM quantity * unit_price
    ) THEN
        RAISE EXCEPTION 'A sales line amount differs from quantity times unit price.';
    END IF;

    IF EXISTS (
        WITH sales_rows AS (
            SELECT
                COALESCE(
                    row_data ->> 'trans_no',
                    row_data ->> 'transno',
                    row_data ->> 'transNo'
                ) AS trans_no,
                CASE
                    WHEN row_data ? 'status' THEN row_data ->> 'status'
                    WHEN row_data ? 'is_deleted'
                        AND COALESCE((row_data ->> 'is_deleted')::BOOLEAN, FALSE)
                        THEN 'Inactive'
                    WHEN row_data ? 'is_deleted' THEN 'Active'
                    ELSE NULL
                END AS row_status
            FROM (
                SELECT to_jsonb(sale) AS row_data
                FROM public.sales AS sale
            ) AS sale_rows
        ),
        detail_rows AS (
            SELECT
                COALESCE(
                    row_data ->> 'trans_no',
                    row_data ->> 'transno',
                    row_data ->> 'transNo'
                ) AS trans_no,
                COALESCE(
                    row_data ->> 'prod_code',
                    row_data ->> 'prodcode',
                    row_data ->> 'prodCode'
                ) AS prod_code,
                CASE
                    WHEN row_data ? 'status' THEN row_data ->> 'status'
                    WHEN row_data ? 'is_deleted'
                        AND COALESCE((row_data ->> 'is_deleted')::BOOLEAN, FALSE)
                        THEN 'Inactive'
                    WHEN row_data ? 'is_deleted' THEN 'Active'
                    ELSE NULL
                END AS row_status
            FROM (
                SELECT to_jsonb(detail) AS row_data
                FROM public.salesdetail AS detail
            ) AS detail_rows
        )
        SELECT 1
        FROM public.v_saleline AS line
        JOIN sales_rows AS sale ON sale.trans_no = line.trans_no
        JOIN detail_rows AS detail
          ON detail.trans_no = line.trans_no
         AND detail.prod_code = line.prod_code
        WHERE sale.row_status IS DISTINCT FROM 'Active'
           OR detail.row_status IS DISTINCT FROM 'Active'
    ) THEN
        RAISE EXCEPTION 'v_saleline exposed an inactive sale or detail row.';
    END IF;

    IF EXISTS (
        WITH history_rows AS (
            SELECT
                COALESCE(
                    row_data ->> 'prod_code',
                    row_data ->> 'prodcode',
                    row_data ->> 'prodCode'
                ) AS prod_code,
                COALESCE(
                    row_data ->> 'eff_date',
                    row_data ->> 'effdate',
                    row_data ->> 'effDate'
                )::DATE AS eff_date,
                COALESCE(
                    row_data ->> 'unit_price',
                    row_data ->> 'unitprice',
                    row_data ->> 'unitPrice'
                )::NUMERIC AS unit_price,
                CASE
                    WHEN row_data ? 'status' THEN row_data ->> 'status'
                    WHEN row_data ? 'is_deleted'
                        AND COALESCE((row_data ->> 'is_deleted')::BOOLEAN, FALSE)
                        THEN 'Inactive'
                    WHEN row_data ? 'is_deleted' THEN 'Active'
                    ELSE NULL
                END AS row_status
            FROM (
                SELECT to_jsonb(price) AS row_data
                FROM public.pricehist AS price
            ) AS price_rows
        )
        SELECT 1
        FROM public.v_saleline AS line
        LEFT JOIN LATERAL (
            SELECT history.unit_price
            FROM history_rows AS history
            WHERE history.prod_code = line.prod_code
              AND history.eff_date <= line.sales_date
              AND history.row_status = 'Active'
            ORDER BY history.eff_date DESC
            LIMIT 1
        ) AS effective_price ON TRUE
        WHERE line.unit_price IS DISTINCT FROM effective_price.unit_price
           OR line.unit_price IS DISTINCT FROM
                public.get_price_as_of(line.prod_code, line.sales_date)
    ) THEN
        RAISE EXCEPTION 'A sales line does not use its latest Active sale-date price.';
    END IF;

    IF EXISTS (
        WITH history_rows AS (
            SELECT
                COALESCE(
                    row_data ->> 'prod_code',
                    row_data ->> 'prodcode',
                    row_data ->> 'prodCode'
                ) AS prod_code,
                COALESCE(
                    row_data ->> 'eff_date',
                    row_data ->> 'effdate',
                    row_data ->> 'effDate'
                )::DATE AS eff_date,
                COALESCE(
                    row_data ->> 'unit_price',
                    row_data ->> 'unitprice',
                    row_data ->> 'unitPrice'
                )::NUMERIC AS unit_price,
                CASE
                    WHEN row_data ? 'status' THEN row_data ->> 'status'
                    WHEN row_data ? 'is_deleted'
                        AND COALESCE((row_data ->> 'is_deleted')::BOOLEAN, FALSE)
                        THEN 'Inactive'
                    WHEN row_data ? 'is_deleted' THEN 'Active'
                    ELSE NULL
                END AS row_status
            FROM (
                SELECT to_jsonb(price) AS row_data
                FROM public.pricehist AS price
            ) AS price_rows
        )
        SELECT 1
        FROM public.v_saleline AS line
        JOIN history_rows AS later_price
          ON later_price.prod_code = line.prod_code
         AND later_price.eff_date > line.sales_date
         AND later_price.row_status = 'Active'
         AND later_price.unit_price IS DISTINCT FROM line.unit_price
        WHERE line.unit_price IS NOT DISTINCT FROM
              public.get_price_as_of(line.prod_code, line.sales_date)
    ) THEN
        RAISE NOTICE 'Historical-price behavior verified against a later, different Active price.';
    ELSE
        RAISE NOTICE 'No later, different Active price exists; sale-date pricing was still checked for every line.';
    END IF;

    RAISE NOTICE 'S4-DBA-01 sales query checks passed; no rows were modified.';
END;
$verify$;

COMMIT;
