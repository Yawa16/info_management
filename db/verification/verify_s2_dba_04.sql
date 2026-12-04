\set ON_ERROR_STOP on
-- Title: S2-DBA-04 rollback-only delete/restore and audit verification.

BEGIN;

CREATE TEMP TABLE s2dba04_results (
    test_name TEXT PRIMARY KEY,
    passed BOOLEAN NOT NULL,
    details TEXT NOT NULL
) ON COMMIT PRESERVE ROWS;

CREATE FUNCTION pg_temp.s2dba04_report(
    p_test_name TEXT,
    p_passed BOOLEAN,
    p_details TEXT DEFAULT ''
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO pg_temp.s2dba04_results (test_name, passed, details)
    VALUES (p_test_name, COALESCE(p_passed, FALSE), COALESCE(p_details, ''));

    IF COALESCE(p_passed, FALSE) THEN
        RAISE NOTICE 'PASS: %', p_test_name;
    ELSE
        RAISE NOTICE 'FAIL: % - %', p_test_name, COALESCE(p_details, '');
    END IF;
END;
$$;

CREATE FUNCTION pg_temp.s2dba04_expect_error(
    p_test_name TEXT,
    p_statement TEXT,
    p_expected_state TEXT,
    p_message_token TEXT DEFAULT NULL,
    p_require_count BOOLEAN DEFAULT FALSE
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    actual_state TEXT := '00000';
    actual_message TEXT := 'statement unexpectedly succeeded';
BEGIN
    BEGIN
        EXECUTE p_statement;
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS
            actual_state = RETURNED_SQLSTATE,
            actual_message = MESSAGE_TEXT;
    END;

    PERFORM pg_temp.s2dba04_report(
        p_test_name,
        actual_state = p_expected_state
            AND (
                p_message_token IS NULL
                OR position(p_message_token IN actual_message) > 0
            )
            AND (
                NOT p_require_count
                OR actual_message ~ '[0-9]+ active (sale|sales-detail line)'
            ),
        format('expected %s; got %s: %s', p_expected_state, actual_state, actual_message)
    );
END;
$$;

CREATE TEMP VIEW s2dba04_sales_normalized AS
SELECT COALESCE(
           to_jsonb(sales) ->> 'trans_no',
           to_jsonb(sales) ->> 'transno',
           to_jsonb(sales) ->> 'transNo'
       ) AS trans_no,
       COALESCE(
           to_jsonb(sales) ->> 'sales_date',
           to_jsonb(sales) ->> 'salesdate',
           to_jsonb(sales) ->> 'salesDate'
       )::DATE AS sales_date,
       COALESCE(
           to_jsonb(sales) ->> 'status',
           CASE
               WHEN COALESCE((to_jsonb(sales) ->> 'is_deleted')::BOOLEAN, FALSE)
                   THEN 'Inactive'
               ELSE 'Active'
           END
       ) AS status
FROM public.sales AS sales;

CREATE TEMP VIEW s2dba04_salesdetail_normalized AS
SELECT COALESCE(
           to_jsonb(salesdetail) ->> 'trans_no',
           to_jsonb(salesdetail) ->> 'transno',
           to_jsonb(salesdetail) ->> 'transNo'
       ) AS trans_no,
       COALESCE(
           to_jsonb(salesdetail) ->> 'prod_code',
           to_jsonb(salesdetail) ->> 'prodcode',
           to_jsonb(salesdetail) ->> 'prodCode'
       ) AS prod_code,
       salesdetail.quantity,
       COALESCE(
           to_jsonb(salesdetail) ->> 'status',
           CASE
               WHEN COALESCE((to_jsonb(salesdetail) ->> 'is_deleted')::BOOLEAN, FALSE)
                   THEN 'Inactive'
               ELSE 'Active'
           END
       ) AS status
FROM public.salesdetail AS salesdetail;

DO $verify$
DECLARE
    actor_email TEXT;
    actor_auth_user_id UUID;
    customer_key_column TEXT;
    product_key_column TEXT;
    sales_trans_column TEXT;
    sales_date_column TEXT;
    sales_cust_column TEXT;
    sales_status_column TEXT;
    salesdetail_trans_column TEXT;
    salesdetail_product_column TEXT;
    salesdetail_status_column TEXT;
    pricehist_product_column TEXT;
    pricehist_date_column TEXT;
    pricehist_amount_column TEXT;
    payment_or_column TEXT;
    payment_date_column TEXT;
    payment_trans_column TEXT;
    payment_status_column TEXT;
    customer_status TEXT;
    product_status TEXT;
    row_stamp TEXT;
    fixture_product TEXT;
    fixture_payment TEXT := 'R' || upper(substr(md5(random()::TEXT || clock_timestamp()::TEXT), 1, 7));
    test_error TEXT;
    test_state TEXT;
    fixture_line_status TEXT;
    active_line_count BIGINT;
    active_price_count BIGINT;
    inactive_price_count BIGINT;
    linked_sales_before BIGINT;
    linked_sales_after BIGINT;
    matching_totals INTEGER;
    active_sales_total NUMERIC(12, 2);
    initial_active_sales_total NUMERIC(12, 2);
    fixture_customer RECORD;
    fixture_product_row RECORD;
    fixture_sale RECORD;
    fixture_detail RECORD;
    status_column TEXT;
    inactive_value TEXT;
    active_value TEXT;
    fixture_rows_ready BOOLEAN;
BEGIN
    SELECT app_user.email, app_user.auth_user_id
      INTO actor_email, actor_auth_user_id
      FROM public.app_user AS app_user
      JOIN public.role AS role ON role.id = app_user.role_id
     WHERE role.name = 'Superadmin'
       AND role.status = 'Active'
       AND app_user.status = 'Active'
       AND app_user.approval_status = 'approved'
       AND app_user.is_blocked = FALSE
     ORDER BY app_user.id
     LIMIT 1;

    IF actor_email IS NULL OR actor_auth_user_id IS NULL THEN
        PERFORM pg_temp.s2dba04_report(
            'precondition: active approved Superadmin test actor exists',
            FALSE,
            'Create or approve a Superadmin identity before running this verification.'
        );
        RAISE EXCEPTION 'S2-DBA-04 verification requires an active approved Superadmin.';
    END IF;
    PERFORM pg_temp.s2dba04_report(
        'precondition: active approved Superadmin test actor exists',
        TRUE
    );
    PERFORM set_config('app.current_user', actor_email, TRUE);
    PERFORM set_config('app.current_user', actor_auth_user_id::TEXT, TRUE);
    PERFORM pg_temp.s2dba04_report(
        'trusted auth UUID resolves to app role, rights, and audit email',
        public.current_app_access_role() = 'Superadmin'
        AND public.current_app_has_right('CUSTOMER_ADD')
        AND public.audit_user() = actor_email,
        format(
            'role=%s; audit actor=%s',
            public.current_app_access_role(), public.audit_user()
        )
    );
    PERFORM set_config('app.current_user', actor_email, TRUE);

    SELECT column_name INTO customer_key_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'customer'
       AND column_name IN ('cust_no', 'custno', 'custNo')
     ORDER BY CASE column_name WHEN 'cust_no' THEN 1 WHEN 'custno' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO sales_date_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'sales'
       AND column_name IN ('sales_date', 'salesdate', 'salesDate')
     ORDER BY CASE column_name WHEN 'sales_date' THEN 1 WHEN 'salesdate' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO product_key_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'product'
       AND column_name IN ('prod_code', 'prodcode', 'prodCode')
     ORDER BY CASE column_name WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO sales_trans_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'sales'
       AND column_name IN ('trans_no', 'transno', 'transNo')
     ORDER BY CASE column_name WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO sales_cust_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'sales'
       AND column_name IN ('cust_no', 'custno', 'custNo')
     ORDER BY CASE column_name WHEN 'cust_no' THEN 1 WHEN 'custno' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO sales_status_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'sales'
       AND column_name IN ('status', 'is_deleted')
     ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
     LIMIT 1;

    SELECT column_name INTO salesdetail_trans_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'salesdetail'
       AND column_name IN ('trans_no', 'transno', 'transNo')
     ORDER BY CASE column_name WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO salesdetail_product_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'salesdetail'
       AND column_name IN ('prod_code', 'prodcode', 'prodCode')
     ORDER BY CASE column_name WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO salesdetail_status_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'salesdetail'
       AND column_name IN ('status', 'is_deleted')
     ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
     LIMIT 1;

    SELECT column_name INTO pricehist_product_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'pricehist'
       AND column_name IN ('prod_code', 'prodcode', 'prodCode')
     ORDER BY CASE column_name WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO pricehist_date_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'pricehist'
       AND column_name IN ('eff_date', 'effdate', 'effDate')
     ORDER BY CASE column_name WHEN 'eff_date' THEN 1 WHEN 'effdate' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO pricehist_amount_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'pricehist'
       AND column_name IN ('unit_price', 'unitprice', 'unitPrice')
     ORDER BY CASE column_name WHEN 'unit_price' THEN 1 WHEN 'unitprice' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO payment_or_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'payment'
       AND column_name IN ('or_no', 'orno', 'orNo')
     ORDER BY CASE column_name WHEN 'or_no' THEN 1 WHEN 'orno' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO payment_date_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'payment'
       AND column_name IN ('pay_date', 'paydate', 'payDate')
     ORDER BY CASE column_name WHEN 'pay_date' THEN 1 WHEN 'paydate' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO payment_trans_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'payment'
       AND column_name IN ('trans_no', 'transno', 'transNo')
     ORDER BY CASE column_name WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name INTO payment_status_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'payment'
       AND column_name IN ('status', 'is_deleted')
     ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
     LIMIT 1;

    IF customer_key_column IS NULL
       OR product_key_column IS NULL
       OR sales_trans_column IS NULL
       OR sales_date_column IS NULL
       OR sales_cust_column IS NULL
       OR sales_status_column IS NULL
       OR salesdetail_trans_column IS NULL
       OR salesdetail_product_column IS NULL
       OR salesdetail_status_column IS NULL
       OR pricehist_product_column IS NULL
       OR pricehist_date_column IS NULL
       OR pricehist_amount_column IS NULL
       OR payment_or_column IS NULL
       OR payment_date_column IS NULL
       OR payment_trans_column IS NULL
       OR payment_status_column IS NULL THEN
        RAISE EXCEPTION
            'S2-DBA-04 verification requires canonical or documented legacy key/status columns.';
    END IF;

    LOOP
        fixture_product := 'P-' || lpad((floor(random() * 10000)::INTEGER)::TEXT, 4, '0');
        EXIT WHEN NOT EXISTS (
            SELECT 1
              FROM public.product AS product
             WHERE to_jsonb(product) ->> product_key_column = fixture_product
        );
    END LOOP;

    FOR fixture_customer IN
        SELECT *
          FROM (VALUES
              ('C-001', 'Acme Corporation', '123 Main St, Metro City', 'Net 30'),
              ('C-002', 'Globex Industries', '456 Oak Ave, Harbor Town', 'Net 45'),
              ('C-003', 'Initech LLC', '789 Pine Rd, Silicon Valley', 'COD'),
              ('C-005', 'Stark Enterprises', '200 Park Avenue, New York', 'Net 15')
          ) AS fixture(cust_no, cust_name, address, pay_terms)
    LOOP
        EXECUTE format(
            'INSERT INTO public.customer (%I, cust_name, address, pay_terms, status, stamp)
             VALUES ($1, $2, $3, $4, %L, $5)
             ON CONFLICT DO NOTHING',
            customer_key_column, 'Active'
        )
        USING fixture_customer.cust_no, fixture_customer.cust_name,
              fixture_customer.address, fixture_customer.pay_terms, 'verification';
    END LOOP;

    FOR fixture_product_row IN
        SELECT *
          FROM (VALUES
              ('P-001', 'Industrial Widget A', 'pcs'),
              ('P-002', 'Steel Bracket Heavy', 'pcs'),
              ('P-003', 'Lubricant Oil 5L', 'can'),
              ('P-005', 'Copper Wire 2.5mm', 'meter')
          ) AS fixture(prod_code, description, unit)
    LOOP
        EXECUTE format(
            'INSERT INTO public.product (%I, description, unit, status, stamp)
             VALUES ($1, $2, $3, %L, $4)
             ON CONFLICT DO NOTHING',
            product_key_column, 'Active'
        )
        USING fixture_product_row.prod_code, fixture_product_row.description,
              fixture_product_row.unit, 'verification';
    END LOOP;

    FOR fixture_product_row IN
        SELECT *
          FROM (VALUES
              ('P-001', DATE '2026-01-01', 13.75::NUMERIC),
              ('P-002', DATE '2026-01-01', 48.50::NUMERIC),
              ('P-003', DATE '2026-02-01', 28.00::NUMERIC),
              ('P-005', DATE '2026-01-01', 2.35::NUMERIC)
          ) AS fixture(prod_code, eff_date, unit_price)
    LOOP
        EXECUTE format(
            'INSERT INTO public.pricehist (%I, %I, %I, status, stamp)
             VALUES ($1, $2, $3, %L, $4)
             ON CONFLICT DO NOTHING',
            pricehist_product_column, pricehist_date_column, pricehist_amount_column, 'Active'
        )
        USING fixture_product_row.prod_code, fixture_product_row.eff_date,
              fixture_product_row.unit_price, 'verification';
    END LOOP;

    FOR fixture_sale IN
        SELECT *
          FROM (VALUES
              ('T-001', DATE '2026-10-01', 'C-001', 'Active'),
              ('T-002', DATE '2026-10-05', 'C-002', 'Active'),
              ('T-003', DATE '2026-10-08', 'C-003', 'Active'),
              ('T-004', DATE '2026-09-20', 'C-005', 'Inactive')
          ) AS fixture(trans_no, sales_date, cust_no, status)
    LOOP
        IF sales_status_column = 'status' THEN
            EXECUTE format(
                'INSERT INTO public.sales (%I, %I, %I, status, stamp)
                 VALUES ($1, $2, $3, $4, $5)
                 ON CONFLICT DO NOTHING',
                sales_trans_column, sales_date_column, sales_cust_column
            )
            USING fixture_sale.trans_no, fixture_sale.sales_date,
                  fixture_sale.cust_no, fixture_sale.status, 'verification';
        ELSE
            EXECUTE format(
                'INSERT INTO public.sales (%I, %I, %I, is_deleted, stamp)
                 VALUES ($1, $2, $3, $4, $5)
                 ON CONFLICT DO NOTHING',
                sales_trans_column, sales_date_column, sales_cust_column
            )
            USING fixture_sale.trans_no, fixture_sale.sales_date,
                  fixture_sale.cust_no, fixture_sale.status = 'Inactive', 'verification';
        END IF;
    END LOOP;

    FOR fixture_detail IN
        SELECT *
          FROM (VALUES
              ('T-001', 'P-001', 10::NUMERIC, 'Active'),
              ('T-001', 'P-002', 2::NUMERIC, 'Active'),
              ('T-002', 'P-003', 5::NUMERIC, 'Active'),
              ('T-003', 'P-001', 2::NUMERIC, 'Active'),
              ('T-003', 'P-002', 6::NUMERIC, 'Active'),
              ('T-003', 'P-003', 6::NUMERIC, 'Active'),
              ('T-003', 'P-005', 10::NUMERIC, 'Active'),
              ('T-004', 'P-005', 1::NUMERIC, 'Inactive')
          ) AS fixture(trans_no, prod_code, quantity, status)
    LOOP
        IF salesdetail_status_column = 'status' THEN
            EXECUTE format(
                'INSERT INTO public.salesdetail (%I, %I, quantity, status, stamp)
                 VALUES ($1, $2, $3, $4, $5)
                 ON CONFLICT DO NOTHING',
                salesdetail_trans_column, salesdetail_product_column
            )
            USING fixture_detail.trans_no, fixture_detail.prod_code,
                  fixture_detail.quantity, fixture_detail.status, 'verification';
        ELSE
            EXECUTE format(
                'INSERT INTO public.salesdetail (%I, %I, quantity, is_deleted, stamp)
                 VALUES ($1, $2, $3, $4, $5)
                 ON CONFLICT DO NOTHING',
                salesdetail_trans_column, salesdetail_product_column
            )
            USING fixture_detail.trans_no, fixture_detail.prod_code,
                  fixture_detail.quantity, fixture_detail.status = 'Inactive', 'verification';
        END IF;
    END LOOP;

    SELECT
        (SELECT COUNT(*) = 3
           FROM s2dba04_sales_normalized AS sales
          WHERE sales.trans_no IN ('T-001', 'T-002', 'T-003')
            AND sales.status = 'Active')
        AND (SELECT COUNT(*) = 1
               FROM s2dba04_sales_normalized AS sales
              WHERE sales.trans_no = 'T-004'
                AND sales.status = 'Inactive')
        AND (SELECT COUNT(*) = 8
               FROM s2dba04_salesdetail_normalized AS salesdetail
              WHERE salesdetail.trans_no IN ('T-001', 'T-002', 'T-003', 'T-004'))
        AND NOT EXISTS (
            SELECT 1
              FROM (VALUES
                  ('T-001', 'P-001', 10::NUMERIC, 'Active'),
                  ('T-001', 'P-002', 2::NUMERIC, 'Active'),
                  ('T-002', 'P-003', 5::NUMERIC, 'Active'),
                  ('T-003', 'P-001', 2::NUMERIC, 'Active'),
                  ('T-003', 'P-002', 6::NUMERIC, 'Active'),
                  ('T-003', 'P-003', 6::NUMERIC, 'Active'),
                  ('T-003', 'P-005', 10::NUMERIC, 'Active'),
                  ('T-004', 'P-005', 1::NUMERIC, 'Inactive')
              ) AS expected(trans_no, prod_code, quantity, status)
              LEFT JOIN s2dba04_salesdetail_normalized AS actual
                USING (trans_no, prod_code)
             WHERE actual.trans_no IS NULL
                OR actual.quantity <> expected.quantity
                OR actual.status <> expected.status
        )
      INTO fixture_rows_ready;
    PERFORM pg_temp.s2dba04_report(
        'rollback-only guide fixtures are available',
        fixture_rows_ready,
        'Expected Active T-001/T-002/T-003, Inactive T-004, and eight sample detail rows.'
    );
    IF NOT fixture_rows_ready THEN
        RAISE EXCEPTION 'S2-DBA-04 guide fixtures conflict with existing database rows.';
    END IF;

    SELECT COALESCE(SUM(salesdetail.quantity * current_price.unit_price), 0)::NUMERIC(12, 2)
      INTO initial_active_sales_total
      FROM s2dba04_sales_normalized AS sales
      JOIN s2dba04_salesdetail_normalized AS salesdetail
        ON salesdetail.trans_no = sales.trans_no
       AND salesdetail.status = 'Active'
      JOIN LATERAL (
          SELECT pricehist.unit_price
            FROM public.v_pricehist_admin AS pricehist
           WHERE pricehist.prod_code = salesdetail.prod_code
             AND pricehist.eff_date <= sales.sales_date
             AND pricehist.status = 'Active'
           ORDER BY pricehist.eff_date DESC
           LIMIT 1
      ) AS current_price ON TRUE
     WHERE sales.status = 'Active';

    PERFORM pg_temp.s2dba04_report(
        'UI helper counts active Customer and Product children',
        public.count_customer_children('C-001') = 1
        AND (
            SELECT counts.active_salesdetail_lines = 2 AND counts.active_price_rows = 1
              FROM public.count_product_children('P-001') AS counts
        ),
        'Expected C-001: 1 active sale; P-001: 2 active lines and 1 active price.'
    );

    BEGIN
        EXECUTE format(
            'SELECT public.s2_dba04_effective_status(to_jsonb(customer))
               FROM public.customer
              WHERE %I = $1',
            customer_key_column
        )
        INTO customer_status
        USING 'C-004';

        IF customer_status = 'Inactive' THEN
            EXECUTE format(
                'UPDATE public.customer SET status = %L WHERE %I = %L',
                'Active', customer_key_column, 'C-004'
            );
        END IF;

        EXECUTE format(
            'UPDATE public.customer SET status = %L WHERE %I = %L',
            'Inactive', customer_key_column, 'C-004'
        );
        EXECUTE format(
            'SELECT public.s2_dba04_effective_status(to_jsonb(customer)),
                    to_jsonb(customer) ->> ''stamp''
               FROM public.customer
              WHERE %I = $1',
            customer_key_column
        )
        INTO customer_status, row_stamp
        USING 'C-004';

        PERFORM pg_temp.s2dba04_report(
            'T1 C-004 delete succeeds with DELETED stamp and audit actor',
            customer_status = 'Inactive'
            AND row_stamp LIKE 'DELETED ' || actor_email || ' %'
            AND EXISTS (
                SELECT 1
                  FROM public.audit_log AS audit
                 WHERE audit.table_name = 'customer'
                   AND audit.record_key::JSONB ->> customer_key_column = 'C-004'
                   AND audit.action = 'DELETED'
                   AND audit.app_user = actor_email
            ),
            COALESCE(
                format('status=%s; stamp=%s', customer_status, row_stamp),
                'C-004 was not found or the expected audit event was absent.'
            )
        );
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS test_state = RETURNED_SQLSTATE, test_error = MESSAGE_TEXT;
        PERFORM pg_temp.s2dba04_report(
            'T1 C-004 delete succeeds with DELETED stamp and audit actor',
            FALSE,
            format('%s: %s', test_state, test_error)
        );
    END;

    PERFORM pg_temp.s2dba04_expect_error(
        'T2 C-001 delete is blocked with active-sales count',
        format(
            'UPDATE public.customer SET status = %L WHERE %I = %L',
            'Inactive', customer_key_column, 'C-001'
        ),
        'P0401',
        'S2DBA04_CUSTOMER_HAS_ACTIVE_SALES',
        TRUE
    );

    PERFORM pg_temp.s2dba04_expect_error(
        'T3 P-001 delete is blocked by active sales-detail lines',
        format(
            'UPDATE public.product SET status = %L WHERE %I = %L',
            'Inactive', product_key_column, 'P-001'
        ),
        'P0402',
        'S2DBA04_PRODUCT_HAS_ACTIVE_LINES',
        TRUE
    );
    PERFORM pg_temp.s2dba04_expect_error(
        'T3 Product delete RPC is blocked by active sales-detail lines',
        format(
            'SELECT public.soft_delete_product(%L::UUID, %L)',
            actor_auth_user_id, 'P-001'
        ),
        'P0402',
        'S2DBA04_PRODUCT_HAS_ACTIVE_LINES',
        TRUE
    );

    BEGIN
        EXECUTE format(
            'INSERT INTO public.product (%I, description, unit, status, stamp)
             VALUES ($1, $2, $3, $4, $5)',
            product_key_column
        )
        USING fixture_product, 'S2-DBA-04 price-only fixture', 'pcs', 'Active', 'verification';

        EXECUTE format(
            'INSERT INTO public.pricehist (%I, %I, %I, status, stamp)
             VALUES ($1, $2, $3, $4, $5)',
            pricehist_product_column, pricehist_date_column, pricehist_amount_column
        )
        USING fixture_product, CURRENT_DATE - 1, 1.25, 'Active', 'verification';

        EXECUTE format(
            'INSERT INTO public.pricehist (%I, %I, %I, status, stamp)
             VALUES ($1, $2, $3, $4, $5)',
            pricehist_product_column, pricehist_date_column, pricehist_amount_column
        )
        USING fixture_product, CURRENT_DATE - 2, 0.75, 'Active', 'verification';

        EXECUTE format(
            'UPDATE public.pricehist SET status = %L WHERE %I = $1 AND %I = $2',
            'Inactive', pricehist_product_column, pricehist_date_column
        )
        USING fixture_product, CURRENT_DATE - 2;

        PERFORM public.soft_delete_product(actor_auth_user_id, fixture_product);

        EXECUTE format(
            'SELECT public.s2_dba04_effective_status(to_jsonb(product))
               FROM public.product
              WHERE %I = $1',
            product_key_column
        )
        INTO product_status
        USING fixture_product;

        SELECT counts.active_salesdetail_lines, counts.active_price_rows
          INTO active_line_count, active_price_count
          FROM public.count_product_children(fixture_product) AS counts;
        SELECT COUNT(*)
          INTO inactive_price_count
          FROM public.pricehist AS pricehist
         WHERE COALESCE(
                   to_jsonb(pricehist) ->> 'prod_code',
                   to_jsonb(pricehist) ->> 'prodcode',
                   to_jsonb(pricehist) ->> 'prodCode'
               ) = fixture_product
           AND public.s2_dba04_effective_status(to_jsonb(pricehist)) = 'Inactive';

        PERFORM pg_temp.s2dba04_report(
            'T4 Product with only prices may be deleted; price rows remain unchanged',
            product_status = 'Inactive'
            AND active_line_count = 0
            AND active_price_count = 1
            AND inactive_price_count = 1
            AND EXISTS (
                SELECT 1
                  FROM public.pricehist AS pricehist
                 WHERE COALESCE(
                           to_jsonb(pricehist) ->> 'prod_code',
                           to_jsonb(pricehist) ->> 'prodcode',
                           to_jsonb(pricehist) ->> 'prodCode'
                       ) = fixture_product
                   AND public.s2_dba04_effective_status(to_jsonb(pricehist)) = 'Active'
                   AND (to_jsonb(pricehist) ->> pricehist_amount_column)::NUMERIC = 1.25
            ),
            format(
                'status=%s; active lines=%s; active prices=%s; inactive prices=%s',
                product_status, active_line_count, active_price_count, inactive_price_count
            )
        );
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS test_state = RETURNED_SQLSTATE, test_error = MESSAGE_TEXT;
        PERFORM pg_temp.s2dba04_report(
            'T4 Product with only prices may be deleted; price rows remain unchanged',
            FALSE,
            format('%s: %s', test_state, test_error)
        );
    END;

    SELECT COUNT(*)
      INTO linked_sales_before
      FROM public.sales AS sales
     WHERE COALESCE(
               to_jsonb(sales) ->> 'cust_no',
               to_jsonb(sales) ->> 'custno',
               to_jsonb(sales) ->> 'custNo'
           ) = 'C-004';

    BEGIN
        EXECUTE format(
            'UPDATE public.customer SET status = %L WHERE %I = %L',
            'Active', customer_key_column, 'C-004'
        );
        EXECUTE format(
            'SELECT public.s2_dba04_effective_status(to_jsonb(customer)),
                    to_jsonb(customer) ->> ''stamp''
               FROM public.customer
              WHERE %I = $1',
            customer_key_column
        )
        INTO customer_status, row_stamp
        USING 'C-004';
        SELECT COUNT(*)
          INTO linked_sales_after
          FROM public.sales AS sales
         WHERE COALESCE(
                   to_jsonb(sales) ->> 'cust_no',
                   to_jsonb(sales) ->> 'custno',
                   to_jsonb(sales) ->> 'custNo'
               ) = 'C-004';

        PERFORM pg_temp.s2dba04_report(
            'T5 Customer restore is audited and keeps existing sales links',
            customer_status = 'Active'
            AND row_stamp LIKE 'RESTORED ' || actor_email || ' %'
            AND linked_sales_before = linked_sales_after
            AND EXISTS (
                SELECT 1
                  FROM public.audit_log AS audit
                 WHERE audit.table_name = 'customer'
                   AND audit.record_key::JSONB ->> customer_key_column = 'C-004'
                   AND audit.action = 'RESTORED'
                   AND audit.app_user = actor_email
            ),
            format(
                'status=%s; links before=%s; links after=%s',
                customer_status, linked_sales_before, linked_sales_after
            )
        );
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS test_state = RETURNED_SQLSTATE, test_error = MESSAGE_TEXT;
        PERFORM pg_temp.s2dba04_report(
            'T5 Customer restore is audited and keeps existing sales links',
            FALSE,
            format('%s: %s', test_state, test_error)
        );
    END;

    EXECUTE format(
        'UPDATE public.customer SET status = %L WHERE %I = %L',
        'Inactive', customer_key_column, 'C-005'
    );
    status_column := sales_status_column;
    inactive_value := CASE
        WHEN status_column = 'status' THEN quote_literal('Inactive')
        ELSE 'TRUE'
    END;
    active_value := CASE
        WHEN status_column = 'status' THEN quote_literal('Active')
        ELSE 'FALSE'
    END;
    PERFORM pg_temp.s2dba04_expect_error(
        'R5 restore of T-004 is blocked while its Customer is inactive',
        format(
            'UPDATE public.sales SET %I = %s WHERE %I = %L',
            status_column, active_value, sales_trans_column, 'T-004'
        ),
        'P0403',
        'S2DBA04_INACTIVE_PARENT'
    );
    EXECUTE format(
        'UPDATE public.customer SET status = %L WHERE %I = %L',
        'Active', customer_key_column, 'C-005'
    );

    status_column := salesdetail_status_column;
    active_value := CASE
        WHEN status_column = 'status' THEN quote_literal('Active')
        ELSE 'FALSE'
    END;
    inactive_value := CASE
        WHEN status_column = 'status' THEN quote_literal('Inactive')
        ELSE 'TRUE'
    END;
    EXECUTE format(
        'UPDATE public.salesdetail SET %I = %s WHERE %I = %L AND %I = %L',
        status_column, inactive_value,
        salesdetail_trans_column, 'T-004',
        salesdetail_product_column, 'P-005'
    );
    PERFORM pg_temp.s2dba04_expect_error(
        'R5 restore of T-004 detail is blocked while its Sale is inactive',
        format(
            'UPDATE public.salesdetail SET %I = %s WHERE %I = %L AND %I = %L',
            status_column, active_value,
            salesdetail_trans_column, 'T-004',
            salesdetail_product_column, 'P-005'
        ),
        'P0403',
        'S2DBA04_INACTIVE_PARENT'
    );

    status_column := sales_status_column;
    active_value := CASE
        WHEN status_column = 'status' THEN quote_literal('Active')
        ELSE 'FALSE'
    END;
    EXECUTE format(
        'UPDATE public.sales SET %I = %s WHERE %I = %L',
        status_column, active_value, sales_trans_column, 'T-004'
    );
    SELECT public.s2_dba04_effective_status(to_jsonb(salesdetail))
      INTO fixture_line_status
      FROM public.salesdetail AS salesdetail
     WHERE COALESCE(
               to_jsonb(salesdetail) ->> 'trans_no',
               to_jsonb(salesdetail) ->> 'transno',
               to_jsonb(salesdetail) ->> 'transNo'
           ) = 'T-004'
       AND COALESCE(
               to_jsonb(salesdetail) ->> 'prod_code',
               to_jsonb(salesdetail) ->> 'prodcode',
               to_jsonb(salesdetail) ->> 'prodCode'
           ) = 'P-005';
    PERFORM pg_temp.s2dba04_report(
        'R5 restoring the Sale does not restore its inactive lines',
        fixture_line_status = 'Inactive',
        format('Expected T-004/P-005 to remain Inactive; got %s.', fixture_line_status)
    );

    IF salesdetail_status_column = 'status' THEN
        EXECUTE format(
            'INSERT INTO public.salesdetail (%I, %I, quantity, status, stamp)
             VALUES ($1, $2, $3, %L, $4)',
            salesdetail_trans_column, salesdetail_product_column, 'Inactive'
        )
        USING 'T-004', fixture_product, 1, 'verification';
    ELSE
        EXECUTE format(
            'INSERT INTO public.salesdetail (%I, %I, quantity, is_deleted, stamp)
             VALUES ($1, $2, $3, TRUE, $4)',
            salesdetail_trans_column, salesdetail_product_column
        )
        USING 'T-004', fixture_product, 1, 'verification';
    END IF;

    active_value := CASE
        WHEN salesdetail_status_column = 'status' THEN quote_literal('Active')
        ELSE 'FALSE'
    END;
    PERFORM pg_temp.s2dba04_expect_error(
        'R5 restore of a detail is blocked while its Product is inactive',
        format(
            'UPDATE public.salesdetail SET %I = %s WHERE %I = %L AND %I = %L',
            salesdetail_status_column, active_value,
            salesdetail_trans_column, 'T-004',
            salesdetail_product_column, fixture_product
        ),
        'P0403',
        'S2DBA04_INACTIVE_PARENT'
    );

    inactive_value := CASE
        WHEN sales_status_column = 'status' THEN quote_literal('Inactive')
        ELSE 'TRUE'
    END;
    EXECUTE format(
        'UPDATE public.sales SET %I = %s WHERE %I = %L',
        sales_status_column, inactive_value, sales_trans_column, 'T-004'
    );

    PERFORM public.restore_product(actor_auth_user_id, fixture_product);
    SELECT counts.active_price_rows
      INTO active_price_count
      FROM public.count_product_children(fixture_product) AS counts;
    SELECT COUNT(*)
      INTO inactive_price_count
      FROM public.pricehist AS pricehist
     WHERE COALESCE(
               to_jsonb(pricehist) ->> 'prod_code',
               to_jsonb(pricehist) ->> 'prodcode',
               to_jsonb(pricehist) ->> 'prodCode'
           ) = fixture_product
       AND public.s2_dba04_effective_status(to_jsonb(pricehist)) = 'Inactive';
    PERFORM pg_temp.s2dba04_report(
        'R4 restoring Product preserves existing price statuses',
        active_price_count = 1 AND inactive_price_count = 1,
        format(
            'active prices after Product restore=%s; inactive prices=%s; expected 1 each',
            active_price_count, inactive_price_count
        )
    );
    PERFORM public.soft_delete_product(actor_auth_user_id, fixture_product);
    PERFORM pg_temp.s2dba04_expect_error(
        'R5 restore of price history is blocked while its Product is inactive',
        format(
            'UPDATE public.pricehist SET status = %L
              WHERE %I = %L AND %I = %L',
            'Active', pricehist_product_column, fixture_product,
            pricehist_date_column, CURRENT_DATE - 2
        ),
        'P0403',
        'S2DBA04_INACTIVE_PARENT'
    );

    status_column := payment_status_column;
    inactive_value := CASE
        WHEN status_column = 'status' THEN quote_literal('Inactive')
        ELSE 'TRUE'
    END;
    active_value := CASE
        WHEN status_column = 'status' THEN quote_literal('Active')
        ELSE 'FALSE'
    END;
    IF payment_status_column = 'status' THEN
        EXECUTE format(
            'INSERT INTO public.payment (%I, %I, amount, %I, status, stamp)
             VALUES ($1, $2, $3, $4, %L, $5)',
            payment_or_column, payment_date_column, payment_trans_column, 'Active'
        )
        USING fixture_payment, CURRENT_DATE, 1.00, 'T-004', 'verification';
    ELSE
        EXECUTE format(
            'INSERT INTO public.payment (%I, %I, amount, %I, is_deleted, stamp)
             VALUES ($1, $2, $3, $4, FALSE, $5)',
            payment_or_column, payment_date_column, payment_trans_column
        )
        USING fixture_payment, CURRENT_DATE, 1.00, 'T-004', 'verification';
    END IF;
    EXECUTE format(
        'UPDATE public.payment SET %I = %s WHERE %I = %L',
        payment_status_column, inactive_value, payment_or_column, fixture_payment
    );
    PERFORM pg_temp.s2dba04_expect_error(
        'R5 restore of payment is blocked while its Sale is inactive',
        format(
            'UPDATE public.payment SET %I = %s WHERE %I = %L',
            payment_status_column, active_value, payment_or_column, fixture_payment
        ),
        'P0403',
        'S2DBA04_INACTIVE_PARENT'
    );

    PERFORM pg_temp.s2dba04_expect_error(
        'T6a physical DELETE of Customer is blocked',
        format('DELETE FROM public.customer WHERE %I = %L', customer_key_column, 'C-001'),
        '42501',
        'S2DBA04_PHYSICAL_DELETE_FORBIDDEN'
    );
    PERFORM pg_temp.s2dba04_expect_error(
        'T6b physical DELETE of Product is blocked',
        format('DELETE FROM public.product WHERE %I = %L', product_key_column, 'P-001'),
        '42501',
        'S2DBA04_PHYSICAL_DELETE_FORBIDDEN'
    );
    PERFORM pg_temp.s2dba04_expect_error(
        'T6c physical DELETE of PRICEHIST is blocked',
        format(
            'DELETE FROM public.pricehist WHERE %I = %L AND %I = %L',
            pricehist_product_column, 'P-001', pricehist_date_column, DATE '2026-01-01'
        ),
        '42501',
        'S2DBA04_PHYSICAL_DELETE_FORBIDDEN'
    );
    PERFORM pg_temp.s2dba04_expect_error(
        'T6d physical DELETE of SALES is blocked',
        format('DELETE FROM public.sales WHERE %I = %L', sales_trans_column, 'T-001'),
        '42501',
        'S2DBA04_PHYSICAL_DELETE_FORBIDDEN'
    );
    PERFORM pg_temp.s2dba04_expect_error(
        'T6e physical DELETE of SALESDETAIL is blocked',
        format(
            'DELETE FROM public.salesdetail WHERE %I = %L AND %I = %L',
            salesdetail_trans_column, 'T-001', salesdetail_product_column, 'P-001'
        ),
        '42501',
        'S2DBA04_PHYSICAL_DELETE_FORBIDDEN'
    );
    PERFORM pg_temp.s2dba04_expect_error(
        'T6f physical DELETE of PAYMENT is blocked',
        format('DELETE FROM public.payment WHERE %I = %L', payment_or_column, fixture_payment),
        '42501',
        'S2DBA04_PHYSICAL_DELETE_FORBIDDEN'
    );
    PERFORM pg_temp.s2dba04_expect_error(
        'R6 TRUNCATE of related payment history is blocked',
        'TRUNCATE TABLE public.payment',
        'P0001',
        'Hard delete/truncate not allowed on payment.'
    );

    WITH expected (trans_no, amount) AS (
        VALUES
            ('T-001', 234.50::NUMERIC(12, 2)),
            ('T-002', 140.00::NUMERIC(12, 2)),
            ('T-003', 510.00::NUMERIC(12, 2))
    ),
    actual AS (
        SELECT sales.trans_no,
               SUM(salesdetail.quantity * current_price.unit_price)::NUMERIC(12, 2) AS amount
          FROM s2dba04_sales_normalized AS sales
          JOIN s2dba04_salesdetail_normalized AS salesdetail
            ON salesdetail.trans_no = sales.trans_no
           AND salesdetail.status = 'Active'
          JOIN LATERAL (
              SELECT pricehist.unit_price
                FROM public.v_pricehist_admin AS pricehist
               WHERE pricehist.prod_code = salesdetail.prod_code
                 AND pricehist.eff_date <= sales.sales_date
                 AND pricehist.status = 'Active'
               ORDER BY pricehist.eff_date DESC
               LIMIT 1
          ) AS current_price ON TRUE
         WHERE sales.status = 'Active'
         GROUP BY sales.trans_no
    ),
    total AS (
        SELECT COALESCE(SUM(amount), 0)::NUMERIC(12, 2) AS amount
          FROM actual
    )
    SELECT COUNT(*) FILTER (WHERE actual.amount = expected.amount),
           (SELECT total.amount FROM total)
      INTO matching_totals, active_sales_total
      FROM expected
      LEFT JOIN actual USING (trans_no);

    PERFORM pg_temp.s2dba04_report(
        'T7 guide totals and database Active-sales total remain unchanged',
        matching_totals = 3 AND active_sales_total = initial_active_sales_total,
        format(
            'matched guide totals=%s/3 (sum=884.50); Active-sales total before=%s, after=%s',
            matching_totals, initial_active_sales_total, active_sales_total
        )
    );
END;
$verify$;

SELECT test_name,
       CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS result,
       details
  FROM pg_temp.s2dba04_results
 ORDER BY test_name;

SELECT bool_and(passed) AS all_passed
  FROM pg_temp.s2dba04_results
\gset

ROLLBACK;

\if :all_passed
\echo 'PASS: S2-DBA-04 verification completed; all changes were rolled back.'
\else
\quit 1
\endif
