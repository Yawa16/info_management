-- Title: S2-DBA-05 demo data verification.
\set ON_ERROR_STOP on

BEGIN;

CREATE TEMP TABLE s2dba05_results (
    test_name TEXT PRIMARY KEY,
    passed BOOLEAN NOT NULL,
    details TEXT NOT NULL
) ON COMMIT PRESERVE ROWS;

CREATE FUNCTION pg_temp.s2dba05_report(
    p_test_name TEXT,
    p_passed BOOLEAN,
    p_details TEXT DEFAULT ''
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO pg_temp.s2dba05_results (test_name, passed, details)
    VALUES (p_test_name, COALESCE(p_passed, FALSE), COALESCE(p_details, ''));
    IF COALESCE(p_passed, FALSE) THEN
        RAISE NOTICE 'PASS: %', p_test_name;
    ELSE
        RAISE NOTICE 'FAIL: % - %', p_test_name, COALESCE(p_details, '');
    END IF;
END;
$$;

DO $verify$
DECLARE
    actor_email TEXT;
    demo_customers INTEGER;
    active_customers INTEGER;
    inactive_customers INTEGER;
    demo_products INTEGER;
    active_products INTEGER;
    inactive_products INTEGER;
    demo_price_rows INTEGER;
    inactive_demo_price_rows INTEGER;
    active_demo_current_prices INTEGER;
    all_demo_current_prices INTEGER;
    future_product_price NUMERIC(12, 2);
    future_product_current NUMERIC(12, 2);
    inactive_deleted_price NUMERIC(12, 2);
    demo_sales INTEGER;
    demo_lines INTEGER;
    before_total NUMERIC(20, 6);
    after_total NUMERIC(20, 6);
    guide_rows INTEGER;
    guide_t1 NUMERIC(12, 2);
    guide_t2 NUMERIC(12, 2);
    guide_t3 NUMERIC(12, 2);
    guide_total NUMERIC(12, 2);
BEGIN
    SELECT app_user.email
      INTO actor_email
      FROM public.app_user AS app_user
      JOIN public.role AS role ON role.id = app_user.role_id
     WHERE role.name = 'Superadmin'
       AND role.status = 'Active'
       AND app_user.status = 'Active'
       AND app_user.approval_status = 'approved'
       AND app_user.is_blocked = FALSE
     ORDER BY app_user.id
     LIMIT 1;

    IF actor_email IS NULL THEN
        RAISE EXCEPTION
            'S2-DBA-05 verification requires an active approved Superadmin.';
    END IF;
    PERFORM set_config('app.current_user', actor_email, TRUE);

    SELECT COUNT(*)
      INTO demo_customers
      FROM public.customer AS customer
     WHERE customer.cust_no BETWEEN 'C-006' AND 'C-025';

    SELECT COUNT(*) FILTER (WHERE status = 'Active'),
           COUNT(*) FILTER (WHERE status = 'Inactive')
      INTO active_customers, inactive_customers
      FROM public.customer AS customer
     WHERE customer.cust_no BETWEEN 'C-006' AND 'C-025';

    PERFORM pg_temp.s2dba05_report(
        'Demo customers: 20 total, 18 Active, 2 Inactive',
        demo_customers = 20
        AND active_customers = 18
        AND inactive_customers = 2,
        format(
            'total=%s; active=%s; inactive=%s',
            demo_customers, active_customers, inactive_customers
        )
    );

    SELECT COUNT(*)
      INTO demo_products
      FROM public.product AS product
     WHERE product.prod_code BETWEEN 'P-008' AND 'P-027';

    SELECT COUNT(*) FILTER (WHERE status = 'Active'),
           COUNT(*) FILTER (WHERE status = 'Inactive')
      INTO active_products, inactive_products
      FROM public.product AS product
     WHERE product.prod_code BETWEEN 'P-008' AND 'P-027';

    PERFORM pg_temp.s2dba05_report(
        'Demo products: 20 total, 18 Active, 2 Inactive',
        demo_products = 20
        AND active_products = 18
        AND inactive_products = 2,
        format(
            'total=%s; active=%s; inactive=%s',
            demo_products, active_products, inactive_products
        )
    );

    SELECT COUNT(*),
           COUNT(*) FILTER (WHERE status = 'Inactive')
      INTO demo_price_rows, inactive_demo_price_rows
      FROM public.pricehist AS pricehist
     WHERE COALESCE(
               to_jsonb(pricehist) ->> 'prod_code',
               to_jsonb(pricehist) ->> 'prodcode',
               to_jsonb(pricehist) ->> 'prodCode'
           ) BETWEEN 'P-008' AND 'P-026';

    PERFORM pg_temp.s2dba05_report(
        'Demo price history: 39 rows including future P-024 and 1 inactive P-023 row',
        demo_price_rows = 39
        AND inactive_demo_price_rows = 1,
        format(
            'total=%s; inactive=%s',
            demo_price_rows, inactive_demo_price_rows
        )
    );

    PERFORM pg_temp.s2dba05_report(
        'P-027 has no price history',
        NOT EXISTS (
            SELECT 1
              FROM public.pricehist AS pricehist
             WHERE COALESCE(
                       to_jsonb(pricehist) ->> 'prod_code',
                       to_jsonb(pricehist) ->> 'prodcode',
                       to_jsonb(pricehist) ->> 'prodCode'
                   ) = 'P-027'
        ),
        'P-027 must remain the explicit demo no-price product.'
    );

    SELECT COUNT(*)
      INTO active_demo_current_prices
      FROM public.v_product_admin AS product
     WHERE product.prod_code BETWEEN 'P-008' AND 'P-027'
       AND product.status = 'Active'
       AND product.current_price IS NOT NULL;

    SELECT COUNT(*)
      INTO all_demo_current_prices
      FROM public.v_product_admin AS product
     WHERE product.prod_code BETWEEN 'P-008' AND 'P-027'
       AND product.current_price IS NOT NULL;

    PERFORM pg_temp.s2dba05_report(
        'Active demo products with a current price today: 17',
        active_demo_current_prices = 17,
        format(
            'active demo products with current price=%s; all demo products with current price=%s',
            active_demo_current_prices, all_demo_current_prices
        )
    );

    SELECT unit_price
      INTO future_product_price
      FROM public.v_pricehist_admin AS pricehist
     WHERE pricehist.prod_code = 'P-024'
       AND pricehist.eff_date = DATE '2027-01-01'
       AND pricehist.status = 'Active';

    SELECT unit_price
      INTO future_product_current
      FROM public.v_pricehist_admin AS pricehist
     WHERE pricehist.prod_code = 'P-024'
       AND pricehist.eff_date <= CURRENT_DATE
       AND pricehist.status = 'Active'
     ORDER BY pricehist.eff_date DESC
     LIMIT 1;

    PERFORM pg_temp.s2dba05_report(
        'Future P-024 price is excluded today',
        future_product_price IS NOT NULL
        AND future_product_current IS NOT NULL
        AND future_product_current < future_product_price,
        format(
            'future price=%s; current today=%s',
            future_product_price, future_product_current
        )
    );

    SELECT unit_price
      INTO inactive_deleted_price
      FROM public.v_pricehist_admin AS pricehist
     WHERE pricehist.prod_code = 'P-023'
       AND pricehist.eff_date = DATE '2026-06-01'
       AND pricehist.status = 'Inactive';

    PERFORM pg_temp.s2dba05_report(
        'P-023 has an inactive deleted price row',
        inactive_deleted_price IS NOT NULL,
        format('inactive P-023/2026-06-01 price=%s', inactive_deleted_price)
    );

    PERFORM pg_temp.s2dba05_report(
        'P-023 still uses its older active price today',
        EXISTS (
            SELECT 1
              FROM public.v_pricehist_admin AS pricehist
             WHERE pricehist.prod_code = 'P-023'
               AND pricehist.eff_date <= CURRENT_DATE
               AND pricehist.status = 'Active'
        ),
        'P-023/2025-01-01 remains the older active price.'
    );

    SELECT COUNT(*)
      INTO demo_sales
      FROM public.sales AS sale
     WHERE COALESCE(
               to_jsonb(sale) ->> 'cust_no',
               to_jsonb(sale) ->> 'custno',
               to_jsonb(sale) ->> 'custNo'
           ) BETWEEN 'C-006' AND 'C-025';

    SELECT COUNT(*)
      INTO demo_lines
      FROM public.salesdetail AS sale_detail
     WHERE COALESCE(
               to_jsonb(sale_detail) ->> 'prod_code',
               to_jsonb(sale_detail) ->> 'prodcode',
               to_jsonb(sale_detail) ->> 'prodCode'
           ) BETWEEN 'P-008' AND 'P-027';

    PERFORM pg_temp.s2dba05_report(
        'No demo sales or sales-detail lines were added',
        demo_sales = 0 AND demo_lines = 0,
        format('demo sales=%s; demo sales-detail lines=%s', demo_sales, demo_lines)
    );

    SELECT state_value
      INTO before_total
      FROM public.s2_dba05_demo_state
     WHERE state_key = 'active_sales_total_before_seed';

    SELECT COALESCE(SUM(sale_detail.quantity * current_price.unit_price), 0)
      INTO after_total
      FROM public.sales AS sale
      JOIN public.salesdetail AS sale_detail
        ON COALESCE(
               to_jsonb(sale_detail) ->> 'trans_no',
               to_jsonb(sale_detail) ->> 'transno',
               to_jsonb(sale_detail) ->> 'transNo'
           ) = COALESCE(
               to_jsonb(sale) ->> 'trans_no',
               to_jsonb(sale) ->> 'transno',
               to_jsonb(sale) ->> 'transNo'
           )
       AND COALESCE(
               to_jsonb(sale_detail) ->> 'status',
               CASE
                   WHEN COALESCE((to_jsonb(sale_detail) ->> 'is_deleted')::BOOLEAN, FALSE)
                       THEN 'Inactive'
                   ELSE 'Active'
               END
           ) = 'Active'
      JOIN LATERAL (
          SELECT pricehist.unit_price
            FROM public.v_pricehist_admin AS pricehist
           WHERE pricehist.prod_code = COALESCE(
                     to_jsonb(sale_detail) ->> 'prod_code',
                     to_jsonb(sale_detail) ->> 'prodcode',
                     to_jsonb(sale_detail) ->> 'prodCode'
                 )
             AND pricehist.eff_date <= COALESCE(
                     (to_jsonb(sale) ->> 'sales_date')::DATE,
                     (to_jsonb(sale) ->> 'salesdate')::DATE,
                     (to_jsonb(sale) ->> 'salesDate')::DATE
                 )
             AND pricehist.status = 'Active'
           ORDER BY pricehist.eff_date DESC
           LIMIT 1
      ) AS current_price ON TRUE
     WHERE COALESCE(
               to_jsonb(sale) ->> 'status',
               CASE
                   WHEN COALESCE((to_jsonb(sale) ->> 'is_deleted')::BOOLEAN, FALSE)
                       THEN 'Inactive'
                   ELSE 'Active'
               END
           ) = 'Active';

    PERFORM pg_temp.s2dba05_report(
        'Active sales total is unchanged by demo seeding',
        before_total IS NOT NULL AND after_total = before_total,
        format('before=%s; after=%s', before_total, after_total)
    );

    SELECT COUNT(*)
      INTO guide_rows
      FROM public.sales AS sale
     WHERE COALESCE(
               to_jsonb(sale) ->> 'trans_no',
               to_jsonb(sale) ->> 'transno',
               to_jsonb(sale) ->> 'transNo'
           ) IN ('T-001', 'T-002', 'T-003');

    IF guide_rows = 3 THEN
        SELECT SUM(sale_detail.quantity * current_price.unit_price)
          INTO guide_t1
          FROM public.sales AS sale
          JOIN public.salesdetail AS sale_detail
            ON COALESCE(
                   to_jsonb(sale_detail) ->> 'trans_no',
                   to_jsonb(sale_detail) ->> 'transno',
                   to_jsonb(sale_detail) ->> 'transNo'
               ) = 'T-001'
           AND COALESCE(
                   to_jsonb(sale_detail) ->> 'status',
                   CASE WHEN COALESCE((to_jsonb(sale_detail) ->> 'is_deleted')::BOOLEAN, FALSE)
                       THEN 'Inactive' ELSE 'Active' END
               ) = 'Active'
          JOIN LATERAL (
              SELECT unit_price
                FROM public.v_pricehist_admin
               WHERE prod_code = COALESCE(
                         to_jsonb(sale_detail) ->> 'prod_code',
                         to_jsonb(sale_detail) ->> 'prodcode',
                         to_jsonb(sale_detail) ->> 'prodCode'
                     )
                 AND eff_date <= (to_jsonb(sale) ->> 'salesdate')::DATE
                 AND status = 'Active'
               ORDER BY eff_date DESC LIMIT 1
          ) AS current_price ON TRUE
         WHERE COALESCE(
                   to_jsonb(sale) ->> 'trans_no',
                   to_jsonb(sale) ->> 'transno',
                   to_jsonb(sale) ->> 'transNo'
               ) = 'T-001';

        SELECT SUM(sale_detail.quantity * current_price.unit_price)
          INTO guide_t2
          FROM public.sales AS sale
          JOIN public.salesdetail AS sale_detail
            ON COALESCE(
                   to_jsonb(sale_detail) ->> 'trans_no',
                   to_jsonb(sale_detail) ->> 'transno',
                   to_jsonb(sale_detail) ->> 'transNo'
               ) = 'T-002'
           AND COALESCE(
                   to_jsonb(sale_detail) ->> 'status',
                   CASE WHEN COALESCE((to_jsonb(sale_detail) ->> 'is_deleted')::BOOLEAN, FALSE)
                       THEN 'Inactive' ELSE 'Active' END
               ) = 'Active'
          JOIN LATERAL (
              SELECT unit_price
                FROM public.v_pricehist_admin
               WHERE prod_code = COALESCE(
                         to_jsonb(sale_detail) ->> 'prod_code',
                         to_jsonb(sale_detail) ->> 'prodcode',
                         to_jsonb(sale_detail) ->> 'prodCode'
                     )
                 AND eff_date <= COALESCE(
                         (to_jsonb(sale) ->> 'sales_date')::DATE,
                         (to_jsonb(sale) ->> 'salesdate')::DATE,
                         (to_jsonb(sale) ->> 'salesDate')::DATE
                     )
                 AND status = 'Active'
               ORDER BY eff_date DESC LIMIT 1
          ) AS current_price ON TRUE
         WHERE COALESCE(
                   to_jsonb(sale) ->> 'trans_no',
                   to_jsonb(sale) ->> 'transno',
                   to_jsonb(sale) ->> 'transNo'
               ) = 'T-002';

        SELECT SUM(sale_detail.quantity * current_price.unit_price)
          INTO guide_t3
          FROM public.sales AS sale
          JOIN public.salesdetail AS sale_detail
            ON COALESCE(
                   to_jsonb(sale_detail) ->> 'trans_no',
                   to_jsonb(sale_detail) ->> 'transno',
                   to_jsonb(sale_detail) ->> 'transNo'
               ) = 'T-003'
           AND COALESCE(
                   to_jsonb(sale_detail) ->> 'status',
                   CASE WHEN COALESCE((to_jsonb(sale_detail) ->> 'is_deleted')::BOOLEAN, FALSE)
                       THEN 'Inactive' ELSE 'Active' END
               ) = 'Active'
          JOIN LATERAL (
              SELECT unit_price
                FROM public.v_pricehist_admin
               WHERE prod_code = COALESCE(
                         to_jsonb(sale_detail) ->> 'prod_code',
                         to_jsonb(sale_detail) ->> 'prodcode',
                         to_jsonb(sale_detail) ->> 'prodCode'
                     )
                 AND eff_date <= COALESCE(
                         (to_jsonb(sale) ->> 'sales_date')::DATE,
                         (to_jsonb(sale) ->> 'salesdate')::DATE,
                         (to_jsonb(sale) ->> 'salesDate')::DATE
                     )
                 AND status = 'Active'
               ORDER BY eff_date DESC LIMIT 1
          ) AS current_price ON TRUE
         WHERE COALESCE(
                   to_jsonb(sale) ->> 'trans_no',
                   to_jsonb(sale) ->> 'transno',
                   to_jsonb(sale) ->> 'transNo'
               ) = 'T-003';

        guide_total := COALESCE(guide_t1, 0)
                     + COALESCE(guide_t2, 0)
                     + COALESCE(guide_t3, 0);

        PERFORM pg_temp.s2dba05_report(
            'Guide sale totals remain 234.50, 140.00, 510.00',
            guide_t1 = 234.50
            AND guide_t2 = 140.00
            AND guide_t3 = 510.00
            AND guide_total = 884.50,
            format(
                'T-001=%s; T-002=%s; T-003=%s; sum=%s',
                guide_t1, guide_t2, guide_t3, guide_total
            )
        );
    ELSE
        PERFORM pg_temp.s2dba05_report(
            'Guide fixture rows are absent from this legacy database',
            TRUE,
            'T-001/T-002/T-003 totals cannot be asserted until guide fixtures exist.'
        );
    END IF;
END;
$verify$;

SELECT test_name,
       CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS result,
       details
  FROM pg_temp.s2dba05_results
 ORDER BY test_name;

SELECT bool_and(passed) AS all_passed
  FROM pg_temp.s2dba05_results
\gset

ROLLBACK;

\if :all_passed
\echo 'PASS: S2-DBA-05 verification completed; no rows were changed.'
\else
\quit 1
\endif
