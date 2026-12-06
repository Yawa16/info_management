-- Title: S2-DBA-05 idempotent Customer, Product, and Price History demo data.
-- Run only through npm run db:seed-demo after configuring the development guard.
DO $guard$
BEGIN
    IF current_setting('app.allow_demo_seed', TRUE) IS DISTINCT FROM 'true' THEN
        RAISE EXCEPTION
            'S2-DBA-05 demo seed must be run through the guarded development seed command.';
    END IF;
END;
$guard$;

ALTER TABLE public.customer DISABLE TRIGGER USER;
ALTER TABLE public.product DISABLE TRIGGER USER;
ALTER TABLE public.pricehist DISABLE TRIGGER USER;

CREATE TABLE IF NOT EXISTS public.s2_dba05_demo_seed_registry (
    entity TEXT NOT NULL CHECK (entity IN ('customer', 'product', 'pricehist')),
    record_key TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (entity, record_key)
);

ALTER TABLE public.s2_dba05_demo_seed_registry ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.s2_dba05_demo_seed_registry FROM PUBLIC;
CREATE TABLE IF NOT EXISTS public.s2_dba05_demo_state (
    state_key TEXT PRIMARY KEY,
    state_value NUMERIC(20, 6) NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
ALTER TABLE public.s2_dba05_demo_state ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.s2_dba05_demo_state FROM PUBLIC;

DO $registry_permissions$
DECLARE
    application_role TEXT;
BEGIN
    FOREACH application_role IN ARRAY ARRAY['anon', 'authenticated', 'service_role', 'hope_app'] LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = application_role) THEN
            EXECUTE format(
                'REVOKE ALL ON TABLE public.s2_dba05_demo_seed_registry FROM %I',
                application_role
            );
        END IF;
    END LOOP;
END;
$registry_permissions$;

DO $seed$
DECLARE
    price_code_column TEXT;
    price_date_column TEXT;
    price_amount_column TEXT;
    product_number INTEGER;
    product_code TEXT;
    base_price NUMERIC(10, 2);
    current_price NUMERIC(10, 2);
    future_price NUMERIC(10, 2);
    price_effective_date DATE;
    baseline_active_sales_total NUMERIC(20, 6);
    customer_fixture RECORD;
    product_fixture RECORD;
BEGIN
    SELECT column_name INTO price_code_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'pricehist'
       AND column_name IN ('prod_code', 'prodcode')
     ORDER BY CASE column_name WHEN 'prod_code' THEN 1 ELSE 2 END
     LIMIT 1;

    SELECT column_name INTO price_date_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'pricehist'
       AND column_name IN ('eff_date', 'effdate')
     ORDER BY CASE column_name WHEN 'eff_date' THEN 1 ELSE 2 END
     LIMIT 1;

    SELECT column_name INTO price_amount_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'pricehist'
       AND column_name IN ('unit_price', 'unitprice')
     ORDER BY CASE column_name WHEN 'unit_price' THEN 1 ELSE 2 END
     LIMIT 1;

    IF price_code_column IS NULL
       OR price_date_column IS NULL
       OR price_amount_column IS NULL
       OR NOT EXISTS (
           SELECT 1
             FROM information_schema.columns
            WHERE table_schema = 'public'
              AND table_name = 'pricehist'
              AND column_name = 'status'
       ) THEN
        RAISE EXCEPTION
            'S2-DBA-05 demo seed requires canonical or legacy PRICEHIST columns and status.';
    END IF;

    IF EXISTS (
        SELECT 1
          FROM public.customer AS customer
         WHERE customer.cust_no BETWEEN 'C-006' AND 'C-025'
           AND NOT EXISTS (
               SELECT 1
                 FROM public.s2_dba05_demo_seed_registry AS registry
                WHERE registry.entity = 'customer'
                  AND registry.record_key = customer.cust_no
           )
    ) OR EXISTS (
        SELECT 1
          FROM public.product AS product
         WHERE product.prod_code BETWEEN 'P-008' AND 'P-027'
           AND NOT EXISTS (
               SELECT 1
                 FROM public.s2_dba05_demo_seed_registry AS registry
                WHERE registry.entity = 'product'
                  AND registry.record_key = product.prod_code
           )
    ) THEN
        RAISE EXCEPTION
            'S2-DBA-05 reserved demo code is already used by an unregistered row; refusing to overwrite it.';
    END IF;

    EXECUTE format($baseline$
        SELECT COALESCE(SUM(sale_detail.quantity * current_price.unit_price), 0)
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
              SELECT pricehist.%3$I AS unit_price
                FROM public.pricehist AS pricehist
               WHERE pricehist.%1$I = COALESCE(
                         to_jsonb(sale_detail) ->> 'prod_code',
                         to_jsonb(sale_detail) ->> 'prodcode',
                         to_jsonb(sale_detail) ->> 'prodCode'
                     )
                 AND pricehist.%2$I <= COALESCE(
                         (to_jsonb(sale) ->> 'sales_date')::DATE,
                         (to_jsonb(sale) ->> 'salesdate')::DATE,
                         (to_jsonb(sale) ->> 'salesDate')::DATE
                     )
                 AND pricehist.status = 'Active'
               ORDER BY pricehist.%2$I DESC
               LIMIT 1
          ) AS current_price ON TRUE
         WHERE COALESCE(
                   to_jsonb(sale) ->> 'status',
                   CASE
                       WHEN COALESCE((to_jsonb(sale) ->> 'is_deleted')::BOOLEAN, FALSE)
                           THEN 'Inactive'
                       ELSE 'Active'
                   END
               ) = 'Active'
    $baseline$, price_code_column, price_date_column, price_amount_column)
    INTO baseline_active_sales_total;

    INSERT INTO public.s2_dba05_demo_state (state_key, state_value)
    VALUES ('active_sales_total_before_seed', baseline_active_sales_total)
    ON CONFLICT (state_key) DO UPDATE
    SET state_value = EXCLUDED.state_value,
        updated_at = CURRENT_TIMESTAMP;

    FOR customer_fixture IN
        SELECT *
          FROM (VALUES
              ('C-006', 'Mabuhay Trading Co.', 'Quezon City, Metro Manila', 'Net 15'),
              ('C-007', 'Cebu Island Supply', 'Mandaue City, Cebu', 'Net 30'),
              ('C-008', 'Davao Agro Wholesale', 'Davao City, Davao del Sur', 'COD'),
              ('C-009', 'Bayanihan Office Solutions', 'Ermita, Manila', 'Prepaid'),
              ('C-010', 'Luzon Building Materials', 'San Fernando, Pampanga', 'Net 45'),
              ('C-011', 'Southbay Food Distributors', 'Bacoor, Cavite', 'Net 15'),
              ('C-012', 'Iloilo Medical Supplies', 'Iloilo City, Iloilo', 'COD'),
              ('C-013', 'Bicol Harvest Cooperative', 'Legazpi City, Albay', 'Net 30'),
              ('C-014', 'Northern Star Hardware', 'Baguio City, Benguet', 'Net 45'),
              ('C-015', 'Mindoro Fresh Produce', 'Calapan City, Oriental Mindoro', 'Prepaid'),
              ('C-016', 'Palawan Marine Traders', 'Puerto Princesa City, Palawan', 'Net 15'),
              ('C-017', 'Cagayan Valley Textiles', 'Tuguegarao City, Cagayan', 'Net 30'),
              ('C-018', 'Batangas Industrial Parts', 'Batangas City, Batangas', 'COD'),
              ('C-019', 'Bohol Heritage Packaging', 'Tagbilaran City, Bohol', 'Net 45'),
              ('C-020', 'Zamboanga Peninsula Goods', 'Zamboanga City, Zamboanga del Sur', 'Prepaid'),
              ('C-021', 'Tarlac Farm Equipment', 'Tarlac City, Tarlac', 'Net 15'),
              ('C-022', 'General Santos Seafood Supply', 'General Santos City, South Cotabato', 'Net 30'),
              ('C-023', 'La Union Print and Paper', 'San Fernando City, La Union', 'Net 45'),
              ('C-024', 'Laguna Home Essentials', 'Santa Rosa City, Laguna', 'COD'),
              ('C-025', 'Tagaytay Ridge Merchants', 'Tagaytay City, Cavite', 'Prepaid')
          ) AS fixture(cust_no, cust_name, address, pay_terms)
    LOOP
        INSERT INTO public.customer (cust_no, cust_name, address, pay_terms, status, is_deleted, stamp)
        VALUES (
            customer_fixture.cust_no,
            customer_fixture.cust_name,
            customer_fixture.address,
            customer_fixture.pay_terms,
            CASE
                WHEN customer_fixture.cust_no IN ('C-024', 'C-025') THEN 'Inactive'
                ELSE 'Active'
            END,
            customer_fixture.cust_no IN ('C-024', 'C-025'),
            'CREATED system 2026-10-01 9:00 AM'
        )
        ON CONFLICT (cust_no) DO UPDATE
        SET cust_name = EXCLUDED.cust_name,
            address = EXCLUDED.address,
            pay_terms = EXCLUDED.pay_terms,
            status = CASE
                WHEN EXCLUDED.cust_no IN ('C-024', 'C-025') THEN 'Inactive'
                ELSE 'Active'
            END,
            is_deleted = EXCLUDED.cust_no IN ('C-024', 'C-025'),
            stamp = CASE
                WHEN EXCLUDED.cust_no IN ('C-024', 'C-025')
                    THEN 'DELETED user2 2026-10-13 1:01 PM'
                ELSE 'CREATED system 2026-10-01 9:00 AM'
            END;

        INSERT INTO public.s2_dba05_demo_seed_registry (entity, record_key)
        VALUES ('customer', customer_fixture.cust_no)
        ON CONFLICT DO NOTHING;
    END LOOP;

    FOR product_fixture IN
        SELECT *
          FROM (VALUES
              ('P-008', 'Premium copy paper, A4', 'pcs'),
              ('P-009', 'Coconut cooking oil', 'liter'),
              ('P-010', 'Rice bran flour', 'kg'),
              ('P-011', 'Stainless hose clamp', 'pcs'),
              ('P-012', 'Corrugated shipping carton', 'box'),
              ('P-013', 'Organic potting soil', 'kg'),
              ('P-014', 'Electrical copper wire', 'meter'),
              ('P-015', 'Safety gloves, nitrile', 'pair'),
              ('P-016', 'Reusable water bottle', 'pcs'),
              ('P-017', 'Packing tape, clear', 'box'),
              ('P-018', 'Assorted fastener kit', 'pcs'),
              ('P-019', 'Canned pineapple chunks', 'can'),
              ('P-020', 'Cotton face towels', 'pair'),
              ('P-021', 'Thermal label sheets', 'pcs'),
              ('P-022', 'Industrial sealant', 'pcs'),
              ('P-023', 'Dried mango snack packs', 'can'),
              ('P-024', 'Refined sugar, retail pack', 'kg'),
              ('P-025', 'Premium sardines, family tin', 'can'),
              ('P-026', 'Ceramic floor tiles', 'box'),
              ('P-027', 'Handwoven market basket', 'pcs')
          ) AS fixture(prod_code, description, unit)
    LOOP
        INSERT INTO public.product (prod_code, description, unit, status, is_deleted, stamp)
        VALUES (
            product_fixture.prod_code,
            product_fixture.description,
            product_fixture.unit,
            CASE
                WHEN product_fixture.prod_code IN ('P-025', 'P-026') THEN 'Inactive'
                ELSE 'Active'
            END,
            product_fixture.prod_code IN ('P-025', 'P-026'),
            'CREATED system 2026-10-01 9:00 AM'
        )
        ON CONFLICT (prod_code) DO UPDATE
        SET description = EXCLUDED.description,
            unit = EXCLUDED.unit,
            status = CASE
                WHEN EXCLUDED.prod_code IN ('P-025', 'P-026') THEN 'Inactive'
                ELSE 'Active'
            END,
            is_deleted = EXCLUDED.prod_code IN ('P-025', 'P-026'),
            stamp = CASE
                WHEN EXCLUDED.prod_code IN ('P-025', 'P-026')
                    THEN 'DELETED user2 2026-10-13 1:01 PM'
                ELSE 'CREATED system 2026-10-01 9:00 AM'
            END;

        INSERT INTO public.s2_dba05_demo_seed_registry (entity, record_key)
        VALUES ('product', product_fixture.prod_code)
        ON CONFLICT DO NOTHING;
    END LOOP;

    FOR product_number IN 8..26 LOOP
        product_code := 'P-' || lpad(product_number::TEXT, 3, '0');
        base_price := round((product_number * 3.85 + 1.25)::NUMERIC, 2);
        current_price := round((base_price * 1.08)::NUMERIC, 2);

        EXECUTE format(
            'INSERT INTO public.pricehist (%I, %I, %I, status, stamp)
             VALUES ($1, $2, $3, $4, $5)
             ON CONFLICT DO NOTHING',
            price_code_column,
            price_date_column,
            price_amount_column
        )
        USING product_code, DATE '2025-01-01', base_price, 'Active',
              'CREATED system 2026-10-01 9:00 AM';
        EXECUTE format(
            'UPDATE public.pricehist
                SET %I = $1, status = %L, stamp = %L
              WHERE %I = $2 AND %I = $3',
            price_amount_column, 'Active', 'CREATED system 2026-10-01 9:00 AM',
            price_code_column, price_date_column
        )
        USING base_price, product_code, DATE '2025-01-01';

        EXECUTE format(
            'INSERT INTO public.pricehist (%I, %I, %I, status, stamp)
             VALUES ($1, $2, $3, $4, $5)
             ON CONFLICT DO NOTHING',
            price_code_column,
            price_date_column,
            price_amount_column
        )
        USING product_code, DATE '2026-06-01', current_price, 'Active',
              'CREATED system 2026-10-01 9:00 AM';
        EXECUTE format(
            'UPDATE public.pricehist
                SET %I = $1, status = %L, stamp = %L
              WHERE %I = $2 AND %I = $3',
            price_amount_column, 'Active', 'CREATED system 2026-10-01 9:00 AM',
            price_code_column, price_date_column
        )
        USING current_price, product_code, DATE '2026-06-01';

        INSERT INTO public.s2_dba05_demo_seed_registry (entity, record_key)
        VALUES
            ('pricehist', product_code || '|2025-01-01'),
            ('pricehist', product_code || '|2026-06-01')
        ON CONFLICT DO NOTHING;
    END LOOP;

    product_code := 'P-024';
    base_price := round((24 * 3.85 + 1.25)::NUMERIC, 2);
    current_price := round((base_price * 1.08)::NUMERIC, 2);
    future_price := round((current_price * 1.10)::NUMERIC, 2);
    price_effective_date := DATE '2027-01-01';

    EXECUTE format(
        'INSERT INTO public.pricehist (%I, %I, %I, status, stamp)
         VALUES ($1, $2, $3, $4, $5)
         ON CONFLICT DO NOTHING',
        price_code_column,
        price_date_column,
        price_amount_column
    )
    USING product_code, price_effective_date, future_price, 'Active',
          'CREATED system 2026-10-01 9:00 AM';
    EXECUTE format(
        'UPDATE public.pricehist
            SET %I = $1, status = %L, stamp = %L
          WHERE %I = $2 AND %I = $3',
        price_amount_column, 'Active', 'CREATED system 2026-10-01 9:00 AM',
        price_code_column, price_date_column
    )
    USING future_price, product_code, price_effective_date;

    INSERT INTO public.s2_dba05_demo_seed_registry (entity, record_key)
    VALUES ('pricehist', product_code || '|' || to_char(price_effective_date, 'YYYY-MM-DD'))
    ON CONFLICT DO NOTHING;

    EXECUTE format(
        'UPDATE public.pricehist
            SET status = %L, stamp = %L, is_deleted = TRUE
          WHERE %I = %L
            AND %I = %L
            AND status <> %L',
        'Inactive', 'DELETED user2 2026-10-13 1:01 PM',
        price_code_column, 'P-023',
        price_date_column, DATE '2026-06-01',
        'Inactive'
    );

    UPDATE public.customer
       SET stamp = CASE
               WHEN cust_no = 'C-010' THEN 'EDITED maria.santos 2026-10-13 1:01 PM'
               ELSE 'EDITED juan.reyes 2026-10-13 1:01 PM'
           END
     WHERE cust_no IN ('C-010', 'C-018');

    UPDATE public.product
       SET stamp = CASE
               WHEN prod_code = 'P-018' THEN 'EDITED maria.santos 2026-10-13 1:01 PM'
               ELSE 'EDITED juan.reyes 2026-10-13 1:01 PM'
           END
     WHERE prod_code IN ('P-018', 'P-024');

    UPDATE public.customer
       SET status = 'Inactive'
     WHERE cust_no IN ('C-024', 'C-025')
       AND status <> 'Inactive';
    UPDATE public.customer
       SET stamp = 'DELETED user2 2026-10-13 1:01 PM',
           is_deleted = TRUE
     WHERE cust_no IN ('C-024', 'C-025');
    UPDATE public.customer
       SET is_deleted = FALSE
     WHERE cust_no BETWEEN 'C-006' AND 'C-023';

    UPDATE public.product
       SET status = 'Inactive'
     WHERE prod_code IN ('P-025', 'P-026')
       AND status <> 'Inactive';
    UPDATE public.product
       SET stamp = 'DELETED user2 2026-10-13 1:01 PM',
           is_deleted = TRUE
     WHERE prod_code IN ('P-025', 'P-026');
    UPDATE public.product
       SET is_deleted = FALSE
     WHERE prod_code BETWEEN 'P-008' AND 'P-024';
    UPDATE public.product
       SET is_deleted = FALSE
     WHERE prod_code = 'P-027';

    EXECUTE format(
        'UPDATE public.pricehist
            SET is_deleted = FALSE
          WHERE %I BETWEEN %L AND %L',
        price_code_column, 'P-008', 'P-027'
    );
    EXECUTE format(
        'UPDATE public.pricehist
            SET is_deleted = TRUE
          WHERE %I = %L
            AND %I = %L',
        price_code_column, 'P-023',
        price_date_column, DATE '2026-06-01'
    );

    ALTER TABLE public.customer ENABLE TRIGGER USER;
    ALTER TABLE public.product ENABLE TRIGGER USER;
    ALTER TABLE public.pricehist ENABLE TRIGGER USER;

    IF EXISTS (
        SELECT 1
          FROM public.sales AS sales
         WHERE COALESCE(
                   to_jsonb(sales) ->> 'cust_no',
                   to_jsonb(sales) ->> 'custno',
                   to_jsonb(sales) ->> 'custNo'
               ) BETWEEN 'C-006' AND 'C-025'
    ) OR EXISTS (
        SELECT 1
          FROM public.salesdetail AS salesdetail
         WHERE COALESCE(
                   to_jsonb(salesdetail) ->> 'prod_code',
                   to_jsonb(salesdetail) ->> 'prodcode',
                   to_jsonb(salesdetail) ->> 'prodCode'
               ) BETWEEN 'P-008' AND 'P-027'
    ) THEN
        RAISE EXCEPTION
            'S2-DBA-05 invariant failed: demo rows must not have Sales or Sales Detail references.';
    END IF;
END;
$seed$;
