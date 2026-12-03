-- S2-DBA-02: Rollback-only verification against the canonical sample schema.
-- Uses isolated fixture IDs so seeded guide data is never modified.

DO $verify$
BEGIN
    BEGIN
        IF EXISTS (
            SELECT 1 FROM public.product
            WHERE prod_code LIKE 'VFY-P%'
        ) OR EXISTS (
            SELECT 1 FROM public.sales
            WHERE trans_no LIKE 'VFY-T%'
        ) THEN
            RAISE EXCEPTION 'S2-DBA-02 verification fixture IDs already exist.';
        END IF;

        INSERT INTO public.product (prod_code, description, unit, status, stamp)
        VALUES
            ('VFY-P001', 'S2-DBA-02 P-001 fixture', 'pcs', 'Active', 'S2-DBA-02 verification'),
            ('VFY-P002', 'S2-DBA-02 P-002 fixture', 'pcs', 'Active', 'S2-DBA-02 verification'),
            ('VFY-P003', 'S2-DBA-02 P-003 fixture', 'can', 'Active', 'S2-DBA-02 verification'),
            ('VFY-P004', 'S2-DBA-02 P-004 fixture', 'pair', 'Active', 'S2-DBA-02 verification'),
            ('VFY-P005', 'S2-DBA-02 P-005 fixture', 'meter', 'Active', 'S2-DBA-02 verification');

        INSERT INTO public.pricehist (prod_code, eff_date, unit_price, status, stamp)
        VALUES
            ('VFY-P001', CURRENT_DATE - 150, 12.00, 'Active', 'S2-DBA-02 verification'),
            ('VFY-P001', CURRENT_DATE - 100, 13.75, 'Active', 'S2-DBA-02 verification'),
            ('VFY-P001', CURRENT_DATE - 50, 1.00, 'Inactive', 'S2-DBA-02 verification'),
            ('VFY-P001', CURRENT_DATE + 30, 99.99, 'Active', 'S2-DBA-02 verification'),
            ('VFY-P001', CURRENT_DATE + 60, 111.11, 'Active', 'S2-DBA-02 verification'),
            ('VFY-P002', CURRENT_DATE - 100, 48.50, 'Active', 'S2-DBA-02 verification'),
            ('VFY-P003', CURRENT_DATE - 100, 28.00, 'Active', 'S2-DBA-02 verification'),
            ('VFY-P005', CURRENT_DATE - 100, 2.35, 'Active', 'S2-DBA-02 verification');

        INSERT INTO public.sales (trans_no, sales_date, cust_no, emp_no, status, stamp)
        VALUES
            ('VFY-T001', CURRENT_DATE, 'C-001', 'E-002', 'Active', 'S2-DBA-02 verification'),
            ('VFY-T002', CURRENT_DATE, 'C-002', 'E-001', 'Active', 'S2-DBA-02 verification'),
            ('VFY-T003', CURRENT_DATE, 'C-003', 'E-002', 'Active', 'S2-DBA-02 verification'),
            ('VFY-T004', CURRENT_DATE, 'C-001', 'E-002', 'Inactive', 'S2-DBA-02 verification'),
            ('VFY-T005', CURRENT_DATE, 'C-001', 'E-002', 'Active', 'S2-DBA-02 verification');

        INSERT INTO public.salesdetail (trans_no, prod_code, quantity, status, stamp)
        VALUES
            ('VFY-T001', 'VFY-P001', 10, 'Active', 'S2-DBA-02 verification'),
            ('VFY-T001', 'VFY-P002', 2, 'Active', 'S2-DBA-02 verification'),
            ('VFY-T002', 'VFY-P003', 5, 'Active', 'S2-DBA-02 verification'),
            ('VFY-T003', 'VFY-P001', 28, 'Active', 'S2-DBA-02 verification'),
            ('VFY-T003', 'VFY-P002', 2, 'Active', 'S2-DBA-02 verification'),
            ('VFY-T003', 'VFY-P003', 1, 'Active', 'S2-DBA-02 verification'),
            ('VFY-T004', 'VFY-P001', 1, 'Active', 'S2-DBA-02 verification'),
            ('VFY-T005', 'VFY-P001', 1, 'Inactive', 'S2-DBA-02 verification');

        IF public.get_price_as_of('VFY-P001', CURRENT_DATE) IS DISTINCT FROM 13.75::NUMERIC
           OR public.get_price_as_of('VFY-P002', CURRENT_DATE) IS DISTINCT FROM 48.50::NUMERIC
           OR public.get_price_as_of('VFY-P003', CURRENT_DATE) IS DISTINCT FROM 28.00::NUMERIC
           OR public.get_price_as_of('VFY-P005', CURRENT_DATE) IS DISTINCT FROM 2.35::NUMERIC
           OR public.get_price_as_of('VFY-P004', CURRENT_DATE) IS NOT NULL THEN
            RAISE EXCEPTION 'Current product-price assertions failed.';
        END IF;

        IF public.get_price_as_of('VFY-P001', CURRENT_DATE - 151) IS NOT NULL
           OR public.get_price_as_of('VFY-P001', CURRENT_DATE - 100) IS DISTINCT FROM 13.75::NUMERIC
           OR public.get_price_as_of('VFY-P001', CURRENT_DATE - 25) IS DISTINCT FROM 13.75::NUMERIC
           OR public.get_price_as_of('VFY-P001', CURRENT_DATE + 30) IS DISTINCT FROM 99.99::NUMERIC
           OR public.get_price_as_of('VFY-P001', CURRENT_DATE + 59) IS DISTINCT FROM 99.99::NUMERIC
           OR public.get_price_as_of('VFY-P001', CURRENT_DATE + 60) IS DISTINCT FROM 111.11::NUMERIC THEN
            RAISE EXCEPTION 'Effective-date edge-case assertions failed.';
        END IF;

        IF (
            SELECT current_price FROM public.v_product_current_price
            WHERE prod_code = 'VFY-P001'
        ) IS DISTINCT FROM 13.75::NUMERIC
           OR (
            SELECT price FROM public.get_prices_as_of(CURRENT_DATE)
            WHERE prod_code = 'VFY-P005'
        ) IS DISTINCT FROM 2.35::NUMERIC
           OR (
            SELECT price FROM public.get_prices_as_of(CURRENT_DATE)
            WHERE prod_code = 'VFY-P004'
        ) IS NOT NULL
           OR (
            SELECT COUNT(*) FROM public.get_prices_as_of(CURRENT_DATE)
        ) <> (
            SELECT COUNT(*) FROM public.product
        ) THEN
            RAISE EXCEPTION 'Current-price view or report assertions failed.';
        END IF;

        IF (
            SELECT SUM(line_total) FROM public.v_saleline WHERE trans_no = 'VFY-T001'
        ) IS DISTINCT FROM 234.50::NUMERIC
           OR (
            SELECT SUM(line_total) FROM public.v_saleline WHERE trans_no = 'VFY-T002'
        ) IS DISTINCT FROM 140.00::NUMERIC
           OR (
            SELECT SUM(line_total) FROM public.v_saleline WHERE trans_no = 'VFY-T003'
        ) IS DISTINCT FROM 510.00::NUMERIC
           OR (
            SELECT SUM(line_total) FROM public.v_saleline
            WHERE trans_no IN ('VFY-T001', 'VFY-T002', 'VFY-T003')
        ) IS DISTINCT FROM 884.50::NUMERIC
           OR EXISTS (
            SELECT 1 FROM public.v_saleline WHERE trans_no IN ('VFY-T004', 'VFY-T005')
        ) THEN
            RAISE EXCEPTION 'Sales-line assertions failed.';
        END IF;

        RAISE EXCEPTION USING MESSAGE = 'S2_DBA_02_ROLLBACK_FIXTURES';
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLERRM <> 'S2_DBA_02_ROLLBACK_FIXTURES' THEN
                RAISE;
            END IF;
    END;
END;
$verify$;

SELECT jsonb_pretty(jsonb_build_object(
    'price_and_sales_assertions', 'PASS',
    'expected_guide_current_prices', jsonb_build_object(
        'P-001', 13.75,
        'P-002', 48.50,
        'P-003', 28.00,
        'P-004', NULL,
        'P-005', 2.35
    ),
    'expected_guide_sales_totals', jsonb_build_object(
        'T-001', 234.50,
        'T-002', 140.00,
        'T-003', 510.00,
        'active_fixture_sum', 884.50
    ),
    'remaining_fixture_products', (
        SELECT COUNT(*) FROM public.product WHERE prod_code LIKE 'VFY-P%'
    ),
    'remaining_fixture_prices', (
        SELECT COUNT(*) FROM public.pricehist WHERE prod_code LIKE 'VFY-P%'
    ),
    'remaining_fixture_sales', (
        SELECT COUNT(*) FROM public.sales WHERE trans_no LIKE 'VFY-T%'
    ),
    'rollback', CASE
        WHEN NOT EXISTS (
            SELECT 1 FROM public.product WHERE prod_code LIKE 'VFY-P%'
        )
        AND NOT EXISTS (
            SELECT 1 FROM public.pricehist WHERE prod_code LIKE 'VFY-P%'
        )
        AND NOT EXISTS (
            SELECT 1 FROM public.sales WHERE trans_no LIKE 'VFY-T%'
        )
        THEN 'PASS'
        ELSE 'FAIL'
    END
));
