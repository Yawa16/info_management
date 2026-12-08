-- S2-DBA-03: Read-only preflight with the approved legacy mappings projected.
-- Run before migration 010. blocking_issue_count must be zero.
-- The migration maps 30D/45D to Net 30/Net 45, ea/pc to pcs, and trims
-- product descriptions. Existing customer/product IDs are retained, so their
-- incompatible format checks are intentionally omitted.

WITH customer_rows AS (
    SELECT to_jsonb(c) AS row_data FROM public.customer AS c
),
product_rows AS (
    SELECT to_jsonb(p) AS row_data FROM public.product AS p
),
price_rows AS (
    SELECT to_jsonb(h) AS row_data FROM public.pricehist AS h
),
blocking_issues(problem, row_key, bad_value) AS (
    SELECT
        'payTerms not in allowed set',
        COALESCE(row_data->>'cust_no', row_data->>'custno', row_data->>'custNo'),
        COALESCE(row_data->>'pay_terms', row_data->>'payterms', row_data->>'payTerms')
    FROM customer_rows
    WHERE COALESCE(row_data->>'pay_terms', row_data->>'payterms', row_data->>'payTerms') IS NOT NULL
      AND CASE COALESCE(row_data->>'pay_terms', row_data->>'payterms', row_data->>'payTerms')
            WHEN '30D' THEN 'Net 30'
            WHEN '45D' THEN 'Net 45'
            ELSE COALESCE(row_data->>'pay_terms', row_data->>'payterms', row_data->>'payTerms')
          END NOT IN ('Net 15', 'Net 30', 'Net 45', 'COD', 'Prepaid')
    UNION ALL
    SELECT
        'unit not in allowed set',
        COALESCE(row_data->>'prod_code', row_data->>'prodcode', row_data->>'prodCode'),
        row_data->>'unit'
    FROM product_rows
    WHERE row_data->>'unit' IS NOT NULL
      AND CASE row_data->>'unit'
            WHEN 'ea' THEN 'pcs'
            WHEN 'pc' THEN 'pcs'
            ELSE row_data->>'unit'
          END NOT IN ('pcs', 'can', 'pair', 'meter', 'box', 'kg', 'liter')
    UNION ALL
    SELECT
        'custName null/blank/untrimmed',
        COALESCE(row_data->>'cust_no', row_data->>'custno', row_data->>'custNo'),
        COALESCE(row_data->>'cust_name', row_data->>'custname', row_data->>'custName')
    FROM customer_rows
    WHERE COALESCE(row_data->>'cust_name', row_data->>'custname', row_data->>'custName') IS NULL
       OR COALESCE(row_data->>'cust_name', row_data->>'custname', row_data->>'custName')
            !~ '^[^[:space:]](.*[^[:space:]])?$'
    UNION ALL
    SELECT
        'description null/blank after approved trim',
        COALESCE(row_data->>'prod_code', row_data->>'prodcode', row_data->>'prodCode'),
        row_data->>'description'
    FROM product_rows
    WHERE row_data->>'description' IS NULL
       OR regexp_replace(
              row_data->>'description',
              '^[[:space:]]+|[[:space:]]+$',
              '',
              'g'
          ) !~ '^[^[:space:]](.*[^[:space:]])?$'
    UNION ALL
    SELECT
        'unitPrice null or not positive',
        COALESCE(row_data->>'prod_code', row_data->>'prodcode', row_data->>'prodCode')
            || ' @ '
            || COALESCE(row_data->>'eff_date', row_data->>'effdate', row_data->>'effDate'),
        COALESCE(row_data->>'unit_price', row_data->>'unitprice', row_data->>'unitPrice')
    FROM price_rows
    WHERE COALESCE(row_data->>'unit_price', row_data->>'unitprice', row_data->>'unitPrice') IS NULL
       OR COALESCE(row_data->>'unit_price', row_data->>'unitprice', row_data->>'unitPrice')::NUMERIC <= 0
    UNION ALL
    SELECT
        'effDate null',
        COALESCE(row_data->>'prod_code', row_data->>'prodcode', row_data->>'prodCode'),
        NULL::TEXT
    FROM price_rows
    WHERE COALESCE(row_data->>'eff_date', row_data->>'effdate', row_data->>'effDate') IS NULL
)
SELECT jsonb_pretty(jsonb_build_object(
    'blocking_issue_count', (SELECT COUNT(*) FROM blocking_issues),
    'blocking_issue_examples', (
        SELECT jsonb_agg(jsonb_build_object(
            'problem', problem,
            'row_key', row_key,
            'bad_value', bad_value
        ))
        FROM (
            SELECT problem, row_key, bad_value
            FROM blocking_issues
            ORDER BY problem, row_key
            LIMIT 10
        ) AS examples
    ),
    'approved_normalizations', jsonb_build_object(
        'payment_term_30D_to_Net_30', (
            SELECT COUNT(*) FROM customer_rows
            WHERE COALESCE(row_data->>'pay_terms', row_data->>'payterms', row_data->>'payTerms') = '30D'
        ),
        'payment_term_45D_to_Net_45', (
            SELECT COUNT(*) FROM customer_rows
            WHERE COALESCE(row_data->>'pay_terms', row_data->>'payterms', row_data->>'payTerms') = '45D'
        ),
        'unit_ea_to_pcs', (
            SELECT COUNT(*) FROM product_rows WHERE row_data->>'unit' = 'ea'
        ),
        'unit_pc_to_pcs', (
            SELECT COUNT(*) FROM product_rows WHERE row_data->>'unit' = 'pc'
        ),
        'product_descriptions_to_trim', (
            SELECT COUNT(*) FROM product_rows
            WHERE row_data->>'description' IS NOT NULL
              AND row_data->>'description'
                    ~ '^[[:space:]]+|[[:space:]]+$'
        )
    ),
    'legacy_code_formats_retained_without_constraints', jsonb_build_object(
        'customer_rows', (
            SELECT COUNT(*) FROM customer_rows
            WHERE COALESCE(row_data->>'cust_no', row_data->>'custno', row_data->>'custNo')
                !~ '^C-[0-9]{3,}$'
        ),
        'product_rows', (
            SELECT COUNT(*) FROM product_rows
            WHERE COALESCE(row_data->>'prod_code', row_data->>'prodcode', row_data->>'prodCode')
                !~ '^P-[0-9]{3,}$'
        )
    )
));
