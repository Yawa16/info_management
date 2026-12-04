-- Sprint 2 DBA-02: effective-dated product prices and sales line prices.
-- The migration runner applies this file in a transaction.
DO $$
DECLARE
    product_code_column TEXT;
    pricehist_code_column TEXT;
    pricehist_date_column TEXT;
    pricehist_amount_column TEXT;
    pricehist_active_column TEXT;
    sales_trans_column TEXT;
    sales_cust_column TEXT;
    sales_date_column TEXT;
    sales_active_column TEXT;
    salesdetail_trans_column TEXT;
    salesdetail_product_column TEXT;
    salesdetail_active_column TEXT;
    pricehist_active_predicate TEXT;
    sales_active_predicate TEXT;
    salesdetail_active_predicate TEXT;
BEGIN
    SELECT column_name INTO product_code_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'product'
      AND column_name IN ('prod_code', 'prodcode', 'prodCode')
    ORDER BY CASE column_name
        WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO pricehist_code_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist'
      AND column_name IN ('prod_code', 'prodcode', 'prodCode')
    ORDER BY CASE column_name
        WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO pricehist_date_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist'
      AND column_name IN ('eff_date', 'effdate', 'effDate')
    ORDER BY CASE column_name
        WHEN 'eff_date' THEN 1 WHEN 'effdate' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO pricehist_amount_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist'
      AND column_name IN ('unit_price', 'unitprice', 'unitPrice')
    ORDER BY CASE column_name
        WHEN 'unit_price' THEN 1 WHEN 'unitprice' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO pricehist_active_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO sales_trans_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'sales'
      AND column_name IN ('trans_no', 'transno', 'transNo')
    ORDER BY CASE column_name
        WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO sales_cust_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'sales'
      AND column_name IN ('cust_no', 'custno', 'custNo')
    ORDER BY CASE column_name
        WHEN 'cust_no' THEN 1 WHEN 'custno' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO sales_date_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'sales'
      AND column_name IN ('sales_date', 'salesdate', 'salesDate')
    ORDER BY CASE column_name
        WHEN 'sales_date' THEN 1 WHEN 'salesdate' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO sales_active_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'sales'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO salesdetail_trans_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'salesdetail'
      AND column_name IN ('trans_no', 'transno', 'transNo')
    ORDER BY CASE column_name
        WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO salesdetail_product_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'salesdetail'
      AND column_name IN ('prod_code', 'prodcode', 'prodCode')
    ORDER BY CASE column_name
        WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO salesdetail_active_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'salesdetail'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    IF product_code_column IS NULL
       OR pricehist_code_column IS NULL
       OR pricehist_date_column IS NULL
       OR pricehist_amount_column IS NULL
       OR pricehist_active_column IS NULL
       OR sales_trans_column IS NULL
       OR sales_cust_column IS NULL
       OR sales_date_column IS NULL
       OR sales_active_column IS NULL
       OR salesdetail_trans_column IS NULL
       OR salesdetail_product_column IS NULL
       OR salesdetail_active_column IS NULL THEN
        RAISE EXCEPTION
            'Cannot create price-as-of queries: required canonical or legacy columns are missing.';
    END IF;

    pricehist_active_predicate := CASE pricehist_active_column
        WHEN 'status' THEN 'pricehist.status = ''Active'''
        ELSE 'NOT pricehist.is_deleted'
    END;
    sales_active_predicate := CASE sales_active_column
        WHEN 'status' THEN 'sales.status = ''Active'''
        ELSE 'NOT sales.is_deleted'
    END;
    salesdetail_active_predicate := CASE salesdetail_active_column
        WHEN 'status' THEN 'salesdetail.status = ''Active'''
        ELSE 'NOT salesdetail.is_deleted'
    END;

    EXECUTE format($function_ddl$
        CREATE OR REPLACE FUNCTION public.get_price_as_of(
            p_prod_code TEXT,
            p_as_of DATE
        )
        RETURNS NUMERIC
        LANGUAGE SQL
        STABLE
        AS $function_body$
            SELECT pricehist.%1$I
            FROM public.pricehist AS pricehist
            WHERE pricehist.%2$I = p_prod_code
              AND pricehist.%3$I <= p_as_of
              AND %4$s
            ORDER BY pricehist.%3$I DESC
            LIMIT 1
        $function_body$;
    $function_ddl$,
        pricehist_amount_column,
        pricehist_code_column,
        pricehist_date_column,
        pricehist_active_predicate
    );

    EXECUTE format($function_ddl$
        CREATE OR REPLACE FUNCTION public.get_prices_as_of(p_as_of DATE)
        RETURNS TABLE (
            prod_code TEXT,
            description TEXT,
            unit TEXT,
            price NUMERIC
        )
        LANGUAGE SQL
        STABLE
        AS $function_body$
            SELECT product.%1$I::TEXT,
                   product.description::TEXT,
                   product.unit::TEXT,
                   public.get_price_as_of(product.%1$I::TEXT, p_as_of)
            FROM public.product AS product
            ORDER BY product.%1$I
        $function_body$;
    $function_ddl$, product_code_column);

    EXECUTE format($view_ddl$
        CREATE VIEW public.v_product_current_price
        WITH (security_invoker = TRUE, security_barrier = TRUE)
        AS
        SELECT product.%1$I AS prod_code,
               product.description,
               product.unit,
               public.get_price_as_of(product.%1$I::TEXT, CURRENT_DATE) AS current_price
        FROM public.product AS product
    $view_ddl$, product_code_column);

    EXECUTE format($view_ddl$
        CREATE VIEW public.v_saleline
        WITH (security_invoker = TRUE, security_barrier = TRUE)
        AS
        SELECT salesdetail.%1$I AS trans_no,
               salesdetail.%2$I AS prod_code,
               salesdetail.quantity,
               price.unit_price,
               salesdetail.quantity * price.unit_price AS line_total,
               sales.%3$I AS cust_no,
               sales.%4$I AS sales_date
        FROM public.salesdetail AS salesdetail
        JOIN public.sales AS sales
          ON sales.%5$I = salesdetail.%1$I
        JOIN LATERAL (
            SELECT public.get_price_as_of(
                salesdetail.%2$I::TEXT,
                sales.%4$I
            ) AS unit_price
        ) AS price ON TRUE
        WHERE %6$s
          AND %7$s
    $view_ddl$,
        salesdetail_trans_column,
        salesdetail_product_column,
        sales_cust_column,
        sales_date_column,
        sales_trans_column,
        salesdetail_active_predicate,
        sales_active_predicate
    );
END;
$$;

COMMENT ON FUNCTION public.get_price_as_of(TEXT, DATE) IS
    'Returns the latest Active price effective on or before the requested date; Inactive rows are soft-deleted history and must not affect prices.';
COMMENT ON FUNCTION public.get_prices_as_of(DATE) IS
    'Returns every product and its effective Active price on the requested date, including products with no qualifying price.';
COMMENT ON VIEW public.v_product_current_price IS
    'Product list projection with current price derived as of CURRENT_DATE; includes all product statuses.';
COMMENT ON VIEW public.v_saleline IS
    'Active sale lines on Active sales, priced from Active PRICEHIST rows effective on each sales date.';
