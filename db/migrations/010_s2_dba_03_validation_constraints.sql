-- S2-DBA-03: Lookup-backed validation for customer terms, product units,
-- names, and price history. The migration runner wraps this file in a transaction.

CREATE TABLE public.pay_terms (
    code TEXT PRIMARY KEY,
    description TEXT NOT NULL,
    sort_order SMALLINT NOT NULL,
    status TEXT NOT NULL DEFAULT 'Active',
    stamp VARCHAR(80) NOT NULL DEFAULT
        ('CREATED migration S2-DBA-03 ' || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD HH24:MI:SS')),
    CONSTRAINT chk_pay_terms_status CHECK (status IN ('Active', 'Inactive'))
);

CREATE TABLE public.unit_of_measure (
    code TEXT PRIMARY KEY,
    description TEXT NOT NULL,
    sort_order SMALLINT NOT NULL,
    status TEXT NOT NULL DEFAULT 'Active',
    stamp VARCHAR(80) NOT NULL DEFAULT
        ('CREATED migration S2-DBA-03 ' || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD HH24:MI:SS')),
    CONSTRAINT chk_unit_of_measure_status CHECK (status IN ('Active', 'Inactive'))
);

INSERT INTO public.pay_terms (code, description, sort_order) VALUES
    ('Net 15', 'Payment due in 15 days', 1),
    ('Net 30', 'Payment due in 30 days', 2),
    ('Net 45', 'Payment due in 45 days', 3),
    ('COD', 'Cash on delivery', 4),
    ('Prepaid', 'Paid before delivery', 5);

INSERT INTO public.unit_of_measure (code, description, sort_order) VALUES
    ('pcs', 'Pieces', 1),
    ('can', 'Can', 2),
    ('pair', 'Pair', 3),
    ('meter', 'Meter', 4),
    ('box', 'Box', 5),
    ('kg', 'Kilogram', 6),
    ('liter', 'Liter', 7);

DO $migration$
DECLARE
    customer_pay_terms_column TEXT;
    customer_name_column TEXT;
    product_unit_column TEXT;
    product_description_column TEXT;
    price_date_column TEXT;
    price_amount_column TEXT;
BEGIN
    SELECT column_name INTO customer_pay_terms_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'customer'
      AND column_name IN ('pay_terms', 'payterms', 'payTerms')
    ORDER BY CASE column_name
        WHEN 'pay_terms' THEN 1 WHEN 'payterms' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO customer_name_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'customer'
      AND column_name IN ('cust_name', 'custname', 'custName')
    ORDER BY CASE column_name
        WHEN 'cust_name' THEN 1 WHEN 'custname' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO product_unit_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'product'
      AND column_name = 'unit'
    LIMIT 1;

    SELECT column_name INTO product_description_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'product'
      AND column_name = 'description'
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

    IF customer_pay_terms_column IS NULL
       OR customer_name_column IS NULL
       OR product_unit_column IS NULL
       OR product_description_column IS NULL
       OR price_date_column IS NULL
       OR price_amount_column IS NULL THEN
        RAISE EXCEPTION
            'S2-DBA-03 requires customer, product, and pricehist columns from the canonical or legacy schema.';
    END IF;

    EXECUTE format(
        'UPDATE public.customer
         SET %1$I = CASE %1$I
             WHEN ''30D'' THEN ''Net 30''
             WHEN ''45D'' THEN ''Net 45''
             ELSE %1$I
         END
         WHERE %1$I IN (''30D'', ''45D'')',
        customer_pay_terms_column
    );

    EXECUTE format(
        'UPDATE public.product
         SET %1$I = ''pcs''
         WHERE %1$I IN (''pc'', ''ea'')',
        product_unit_column
    );

    EXECUTE format(
        'UPDATE public.product
         SET %1$I = regexp_replace(%1$I::TEXT, %2$L, '''', ''g'')
         WHERE %1$I IS NOT NULL
           AND %1$I::TEXT ~ %2$L',
        product_description_column,
        '^[[:space:]]+|[[:space:]]+$'
    );

    EXECUTE format(
        'ALTER TABLE public.customer ALTER COLUMN %I SET NOT NULL',
        customer_name_column
    );
    EXECUTE format(
        'ALTER TABLE public.customer
         ADD CONSTRAINT chk_customer_custname_trimmed
         CHECK (%I ~ %L) NOT VALID',
        customer_name_column,
        '^[^[:space:]](.*[^[:space:]])?$'
    );
    ALTER TABLE public.customer
        VALIDATE CONSTRAINT chk_customer_custname_trimmed;

    EXECUTE format(
        'ALTER TABLE public.product ALTER COLUMN %I SET NOT NULL',
        product_description_column
    );
    EXECUTE format(
        'ALTER TABLE public.product
         ADD CONSTRAINT chk_product_description_trimmed
         CHECK (%I ~ %L) NOT VALID',
        product_description_column,
        '^[^[:space:]](.*[^[:space:]])?$'
    );
    ALTER TABLE public.product
        VALIDATE CONSTRAINT chk_product_description_trimmed;

    EXECUTE format(
        'ALTER TABLE public.pricehist ALTER COLUMN %I SET NOT NULL',
        price_date_column
    );
    EXECUTE format(
        'ALTER TABLE public.pricehist ALTER COLUMN %I SET NOT NULL',
        price_amount_column
    );
    EXECUTE format(
        'ALTER TABLE public.pricehist
         ADD CONSTRAINT chk_pricehist_unitprice_nonneg
         CHECK (%I >= 0) NOT VALID',
        price_amount_column
    );
    ALTER TABLE public.pricehist
        VALIDATE CONSTRAINT chk_pricehist_unitprice_nonneg;

    EXECUTE format(
        'ALTER TABLE public.customer
         ADD CONSTRAINT fk_customer_payterms
         FOREIGN KEY (%I) REFERENCES public.pay_terms (code)
         ON UPDATE CASCADE ON DELETE RESTRICT NOT VALID',
        customer_pay_terms_column
    );
    ALTER TABLE public.customer
        VALIDATE CONSTRAINT fk_customer_payterms;

    EXECUTE format(
        'ALTER TABLE public.product
         ADD CONSTRAINT fk_product_unit
         FOREIGN KEY (%I) REFERENCES public.unit_of_measure (code)
         ON UPDATE CASCADE ON DELETE RESTRICT NOT VALID',
        product_unit_column
    );
    ALTER TABLE public.product
        VALIDATE CONSTRAINT fk_product_unit;
END;
$migration$;

ALTER TABLE public.pay_terms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.unit_of_measure ENABLE ROW LEVEL SECURITY;

DO $lookup_access$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE 'GRANT SELECT ON public.pay_terms, public.unit_of_measure TO authenticated';
        EXECUTE 'CREATE POLICY pay_terms_read_active
            ON public.pay_terms FOR SELECT TO authenticated
            USING (status = ''Active'')';
        EXECUTE 'CREATE POLICY unit_of_measure_read_active
            ON public.unit_of_measure FOR SELECT TO authenticated
            USING (status = ''Active'')';
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        EXECUTE 'GRANT SELECT ON public.pay_terms, public.unit_of_measure TO service_role';
    END IF;
END;
$lookup_access$;

-- These checks are replaced by the lookup foreign keys and the non-negative
-- price check. Other checks (status and non-blank text) are preserved.
ALTER TABLE public.customer DROP CONSTRAINT IF EXISTS pay_ck;
ALTER TABLE public.customer DROP CONSTRAINT IF EXISTS customer_pay_terms_check;
ALTER TABLE public.customer DROP CONSTRAINT IF EXISTS customer_payterms_check;
ALTER TABLE public.product DROP CONSTRAINT IF EXISTS product_unit_check;
ALTER TABLE public.product DROP CONSTRAINT IF EXISTS unit_ck;
ALTER TABLE public.pricehist DROP CONSTRAINT IF EXISTS unitp_ck;
ALTER TABLE public.pricehist DROP CONSTRAINT IF EXISTS pricehist_unit_price_check;
ALTER TABLE public.pricehist DROP CONSTRAINT IF EXISTS pricehist_unitprice_check;

COMMENT ON TABLE public.pay_terms IS
    'Payment-term options. Inactive rows remain valid for existing customer records but are omitted from active dropdowns.';
COMMENT ON TABLE public.unit_of_measure IS
    'Unit options. Inactive rows remain valid for existing product records but are omitted from active dropdowns.';
COMMENT ON CONSTRAINT fk_customer_payterms ON public.customer IS
    'Ensures customer payment terms reference a maintained lookup value.';
COMMENT ON CONSTRAINT fk_product_unit ON public.product IS
    'Ensures product units reference a maintained lookup value.';
COMMENT ON CONSTRAINT chk_customer_custname_trimmed ON public.customer IS
    'Customer names are required and cannot have leading or trailing whitespace.';
COMMENT ON CONSTRAINT chk_product_description_trimmed ON public.product IS
    'Product descriptions are required and cannot have leading or trailing whitespace.';
COMMENT ON CONSTRAINT chk_pricehist_unitprice_nonneg ON public.pricehist IS
    'Unit prices are required and cannot be negative; replaced by the positive-price follow-up migration.';
