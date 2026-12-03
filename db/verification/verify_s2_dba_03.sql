-- S2-DBA-03: Rollback-only validation checks for lookup and column constraints.
-- Customer and product code-format checks are intentionally omitted for the
-- existing legacy identifiers; no identifier or foreign-key data is rewritten.

BEGIN;

CREATE TEMP TABLE t_results (
    test TEXT,
    expected_sqlstate TEXT,
    actual_sqlstate TEXT,
    db_message TEXT,
    result TEXT
) ON COMMIT PRESERVE ROWS;

CREATE FUNCTION pg_temp.run_test(p_test TEXT, p_stmt TEXT, p_expect TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $function$
DECLARE
    v_state TEXT;
    v_message TEXT;
BEGIN
    BEGIN
        EXECUTE p_stmt;
        v_state := '00000';
        v_message := 'accepted';
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
        v_state := SQLSTATE;
    END;

    INSERT INTO pg_temp.t_results
        (test, expected_sqlstate, actual_sqlstate, db_message, result)
    VALUES
        (p_test, p_expect, v_state, v_message,
         CASE WHEN v_state = p_expect THEN 'PASS' ELSE 'FAIL' END);
END
$function$;

DO $verify$
DECLARE
    customer_key_column TEXT;
    customer_name_column TEXT;
    customer_terms_column TEXT;
    product_key_column TEXT;
    product_description_column TEXT;
    product_unit_column TEXT;
    price_product_column TEXT;
    price_date_column TEXT;
    price_amount_column TEXT;
BEGIN
    SELECT column_name INTO customer_key_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'customer'
      AND column_name IN ('cust_no', 'custno', 'custNo')
    ORDER BY CASE column_name
        WHEN 'cust_no' THEN 1 WHEN 'custno' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO customer_name_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'customer'
      AND column_name IN ('cust_name', 'custname', 'custName')
    ORDER BY CASE column_name
        WHEN 'cust_name' THEN 1 WHEN 'custname' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO customer_terms_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'customer'
      AND column_name IN ('pay_terms', 'payterms', 'payTerms')
    ORDER BY CASE column_name
        WHEN 'pay_terms' THEN 1 WHEN 'payterms' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO product_key_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'product'
      AND column_name IN ('prod_code', 'prodcode', 'prodCode')
    ORDER BY CASE column_name
        WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO product_description_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'product'
      AND column_name = 'description'
    LIMIT 1;

    SELECT column_name INTO product_unit_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'product'
      AND column_name = 'unit'
    LIMIT 1;

    SELECT column_name INTO price_product_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist'
      AND column_name IN ('prod_code', 'prodcode', 'prodCode')
    ORDER BY CASE column_name
        WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO price_date_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist'
      AND column_name IN ('eff_date', 'effdate', 'effDate')
    ORDER BY CASE column_name
        WHEN 'eff_date' THEN 1 WHEN 'effdate' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO price_amount_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist'
      AND column_name IN ('unit_price', 'unitprice', 'unitPrice')
    ORDER BY CASE column_name
        WHEN 'unit_price' THEN 1 WHEN 'unitprice' THEN 2 ELSE 3 END
    LIMIT 1;

    IF customer_key_column IS NULL
       OR customer_name_column IS NULL
       OR customer_terms_column IS NULL
       OR product_key_column IS NULL
       OR product_description_column IS NULL
       OR product_unit_column IS NULL
       OR price_product_column IS NULL
       OR price_date_column IS NULL
       OR price_amount_column IS NULL THEN
        RAISE EXCEPTION
            'S2-DBA-03 verification requires canonical or legacy table columns.';
    END IF;

    IF (
        SELECT array_agg(code ORDER BY code)
        FROM public.pay_terms
        WHERE status = 'Active'
    ) IS DISTINCT FROM ARRAY['COD', 'Net 15', 'Net 30', 'Net 45', 'Prepaid']::TEXT[]
       OR (
        SELECT array_agg(code ORDER BY code)
        FROM public.unit_of_measure
        WHERE status = 'Active'
    ) IS DISTINCT FROM ARRAY['box', 'can', 'kg', 'liter', 'meter', 'pair', 'pcs']::TEXT[] THEN
        RAISE EXCEPTION 'Lookup tables do not contain the expected active values.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_class
        WHERE oid = 'public.pay_terms'::regclass AND relrowsecurity
    ) OR NOT EXISTS (
        SELECT 1 FROM pg_class
        WHERE oid = 'public.unit_of_measure'::regclass AND relrowsecurity
    ) THEN
        RAISE EXCEPTION 'RLS must be enabled on both lookup tables.';
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated')
       AND (
           NOT EXISTS (
               SELECT 1 FROM pg_policy
               WHERE polrelid = 'public.pay_terms'::regclass
                 AND polname = 'pay_terms_read_active'
                 AND polcmd = 'r'
           )
           OR NOT EXISTS (
               SELECT 1 FROM pg_policy
               WHERE polrelid = 'public.unit_of_measure'::regclass
                 AND polname = 'unit_of_measure_read_active'
                 AND polcmd = 'r'
           )
       ) THEN
        RAISE EXCEPTION 'Authenticated active-value lookup policies are missing.';
    END IF;

    PERFORM pg_temp.run_test(
        'payTerms Net 99 rejected',
        format(
            'UPDATE public.customer SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.customer)',
            customer_terms_column, 'Net 99', customer_key_column
        ),
        '23503'
    );
    PERFORM pg_temp.run_test(
        'payTerms wrong case rejected',
        format(
            'UPDATE public.customer SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.customer)',
            customer_terms_column, 'net 30', customer_key_column
        ),
        '23503'
    );
    PERFORM pg_temp.run_test(
        'unknown unit rejected',
        format(
            'UPDATE public.product SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.product)',
            product_unit_column, 'bananas', product_key_column
        ),
        '23503'
    );
    PERFORM pg_temp.run_test(
        'customer name empty rejected',
        format(
            'UPDATE public.customer SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.customer)',
            customer_name_column, '', customer_key_column
        ),
        '23514'
    );
    PERFORM pg_temp.run_test(
        'customer name whitespace rejected',
        format(
            'UPDATE public.customer SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.customer)',
            customer_name_column, '   ', customer_key_column
        ),
        '23514'
    );
    PERFORM pg_temp.run_test(
        'customer name untrimmed rejected',
        format(
            'UPDATE public.customer SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.customer)',
            customer_name_column, ' Acme ', customer_key_column
        ),
        '23514'
    );
    PERFORM pg_temp.run_test(
        'customer name NULL rejected',
        format(
            'UPDATE public.customer SET %1$I = NULL WHERE %2$I = (SELECT min(%2$I) FROM public.customer)',
            customer_name_column, customer_key_column
        ),
        '23502'
    );
    PERFORM pg_temp.run_test(
        'product description empty rejected',
        format(
            'UPDATE public.product SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.product)',
            product_description_column, '', product_key_column
        ),
        '23514'
    );
    PERFORM pg_temp.run_test(
        'product description NULL rejected',
        format(
            'UPDATE public.product SET %1$I = NULL WHERE %2$I = (SELECT min(%2$I) FROM public.product)',
            product_description_column, product_key_column
        ),
        '23502'
    );
    PERFORM pg_temp.run_test(
        'negative unitPrice rejected',
        format(
            'UPDATE public.pricehist SET %1$I = -0.01
             WHERE (%2$I, %3$I) = (
                 SELECT %2$I, %3$I FROM public.pricehist LIMIT 1
             )',
            price_amount_column, price_product_column, price_date_column
        ),
        '23514'
    );
    PERFORM pg_temp.run_test(
        'unitPrice NULL rejected',
        format(
            'UPDATE public.pricehist SET %1$I = NULL
             WHERE (%2$I, %3$I) = (
                 SELECT %2$I, %3$I FROM public.pricehist LIMIT 1
             )',
            price_amount_column, price_product_column, price_date_column
        ),
        '23502'
    );
    PERFORM pg_temp.run_test(
        'effDate NULL rejected',
        format(
            'UPDATE public.pricehist SET %1$I = NULL
             WHERE (%2$I, %3$I) = (
                 SELECT %2$I, %3$I FROM public.pricehist LIMIT 1
             )',
            price_date_column, price_product_column, price_date_column
        ),
        '23502'
    );
    PERFORM pg_temp.run_test(
        'payTerms COD accepted',
        format(
            'UPDATE public.customer SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.customer)',
            customer_terms_column, 'COD', customer_key_column
        ),
        '00000'
    );
    PERFORM pg_temp.run_test(
        'payTerms Prepaid accepted',
        format(
            'UPDATE public.customer SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.customer)',
            customer_terms_column, 'Prepaid', customer_key_column
        ),
        '00000'
    );
    PERFORM pg_temp.run_test(
        'unit kg accepted',
        format(
            'UPDATE public.product SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.product)',
            product_unit_column, 'kg', product_key_column
        ),
        '00000'
    );
    PERFORM pg_temp.run_test(
        'unit liter accepted',
        format(
            'UPDATE public.product SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.product)',
            product_unit_column, 'liter', product_key_column
        ),
        '00000'
    );
    PERFORM pg_temp.run_test(
        'trimmed customer name accepted',
        format(
            'UPDATE public.customer SET %1$I = %2$L WHERE %3$I = (SELECT min(%3$I) FROM public.customer)',
            customer_name_column, 'Acme Trading Co.', customer_key_column
        ),
        '00000'
    );
    PERFORM pg_temp.run_test(
        'zero unitPrice accepted',
        format(
            'UPDATE public.pricehist SET %1$I = 0
             WHERE (%2$I, %3$I) = (
                 SELECT %2$I, %3$I FROM public.pricehist LIMIT 1
             )',
            price_amount_column, price_product_column, price_date_column
        ),
        '00000'
    );
END;
$verify$;

SELECT test, expected_sqlstate, actual_sqlstate, db_message, result
FROM pg_temp.t_results
ORDER BY test;

ROLLBACK;
