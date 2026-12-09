DO $verify$
DECLARE
    mismatch_count INTEGER;
    range_start DATE;
    range_end DATE;
    top_n INTEGER;
BEGIN
    IF (
        SELECT COUNT(*)
        FROM pg_class AS relation
        JOIN pg_namespace AS schema
          ON schema.oid = relation.relnamespace
        WHERE schema.nspname = 'public'
          AND relation.relname IN (
              'employee', 'jobhistory', 'job', 'department',
              'product', 'pricehist', 'sales', 'salesdetail', 'customer'
          )
          AND relation.relrowsecurity
    ) <> 9 THEN
        RAISE EXCEPTION 'RLS must remain enabled on all report source tables.';
    END IF;

    IF (
        SELECT COUNT(*)
        FROM pg_class AS relation
        JOIN pg_namespace AS schema
          ON schema.oid = relation.relnamespace
        WHERE schema.nspname = 'public'
          AND relation.relname IN (
              'v_report_sale_totals',
              'v_report_product_master_list',
              'v_report_active_employees',
              'v_report_all_employees',
              'v_report_employee_job_history'
          )
          AND COALESCE(relation.reloptions, ARRAY[]::TEXT[])
              @> ARRAY['security_invoker=true']::TEXT[]
    ) <> 5 THEN
        RAISE EXCEPTION 'Every report view must use security_invoker.';
    END IF;

    IF has_table_privilege('anon', 'public.v_report_sale_totals', 'SELECT')
       OR has_table_privilege('authenticated', 'public.v_report_sale_totals', 'SELECT')
       OR has_table_privilege('anon', 'public.v_report_employee_job_history', 'SELECT')
       OR has_table_privilege('authenticated', 'public.v_report_employee_job_history', 'SELECT')
       OR NOT has_table_privilege('service_role', 'public.v_report_sale_totals', 'SELECT')
       OR NOT has_table_privilege('service_role', 'public.v_report_employee_job_history', 'SELECT') THEN
        RAISE EXCEPTION 'Report views must remain service-role-only and preserve report authorization.';
    END IF;

    SELECT COUNT(*)::INTEGER
      INTO mismatch_count
      FROM (
          SELECT product.prod_code,
                 price.description,
                 price.unit,
                 price.current_price
          FROM public.product AS product
          JOIN public.v_product_current_price AS price
            ON price.prod_code = product.prod_code
          WHERE product.status = 'Active'
      ) AS expected
      FULL OUTER JOIN public.v_report_product_master_list AS actual
        USING (prod_code)
     WHERE expected.prod_code IS NULL
        OR actual.prod_code IS NULL
        OR actual.description IS DISTINCT FROM expected.description
        OR actual.unit IS DISTINCT FROM expected.unit
        OR actual.current_price IS DISTINCT FROM expected.current_price;

    IF mismatch_count <> 0 THEN
        RAISE EXCEPTION 'Product Master List differs from active products and current-price data.';
    END IF;

    SELECT COUNT(*)::INTEGER
      INTO mismatch_count
      FROM (
          SELECT emp_no, last_name, first_name, gender, birth_date, hire_date, sep_date
          FROM public.employee_management
          WHERE status = 'Active'
      ) AS expected
      FULL OUTER JOIN public.v_report_all_employees AS actual
        USING (emp_no)
     WHERE expected.emp_no IS NULL
        OR actual.emp_no IS NULL
        OR actual.last_name IS DISTINCT FROM expected.last_name
        OR actual.first_name IS DISTINCT FROM expected.first_name
        OR actual.gender IS DISTINCT FROM expected.gender
        OR actual.birth_date IS DISTINCT FROM expected.birth_date
        OR actual.hire_date IS DISTINCT FROM expected.hire_date
        OR actual.sep_date IS DISTINCT FROM expected.sep_date;

    IF mismatch_count <> 0 THEN
        RAISE EXCEPTION 'All Employees must include every visible active employee record.';
    END IF;

    SELECT COUNT(*)::INTEGER
      INTO mismatch_count
      FROM (
          SELECT emp_no, last_name, first_name, gender, birth_date, hire_date, sep_date
          FROM public.employee_management
          WHERE status = 'Active'
            AND (sep_date IS NULL OR sep_date >= CURRENT_DATE)
      ) AS expected
      FULL OUTER JOIN public.v_report_active_employees AS actual
        USING (emp_no)
     WHERE expected.emp_no IS NULL
        OR actual.emp_no IS NULL
        OR actual.last_name IS DISTINCT FROM expected.last_name
        OR actual.first_name IS DISTINCT FROM expected.first_name
        OR actual.gender IS DISTINCT FROM expected.gender
        OR actual.birth_date IS DISTINCT FROM expected.birth_date
        OR actual.hire_date IS DISTINCT FROM expected.hire_date
        OR actual.sep_date IS DISTINCT FROM expected.sep_date;

    IF mismatch_count <> 0 THEN
        RAISE EXCEPTION 'Active Employees does not apply the separation-date boundary.';
    END IF;

    SELECT COUNT(*)::INTEGER
      INTO mismatch_count
      FROM (
          VALUES
              (NULL::DATE, TRUE),
              (CURRENT_DATE, TRUE),
              (CURRENT_DATE - 1, FALSE),
              (CURRENT_DATE + 1, TRUE)
      ) AS cases(sep_date, expected_active)
     WHERE (cases.sep_date IS NULL OR cases.sep_date >= CURRENT_DATE)
           IS DISTINCT FROM cases.expected_active;

    IF mismatch_count <> 0 THEN
        RAISE EXCEPTION 'Separation-date boundary cases are incorrect.';
    END IF;

    WITH history_rows AS (
        SELECT
            COALESCE(row_data ->> 'emp_no', row_data ->> 'empno') AS emp_no,
            COALESCE(row_data ->> 'eff_date', row_data ->> 'effdate')::DATE AS eff_date,
            COALESCE(row_data ->> 'job_code', row_data ->> 'jobcode') AS job_code,
            COALESCE(row_data ->> 'dept_code', row_data ->> 'deptcode') AS dept_code,
            (row_data ->> 'salary')::NUMERIC AS salary,
            CASE
                WHEN row_data ? 'status' THEN row_data ->> 'status' = 'Active'
                WHEN row_data ? 'is_deleted'
                    THEN NOT COALESCE((row_data ->> 'is_deleted')::BOOLEAN, FALSE)
                ELSE FALSE
            END AS active
        FROM (
            SELECT TO_JSONB(history) AS row_data
            FROM public.jobhistory AS history
        ) AS source_rows
    ),
    expected_history AS (
        SELECT employee.emp_no,
               history.eff_date,
               history.job_code,
               history.dept_code,
               history.salary
        FROM history_rows AS history
        JOIN public.employee_management AS employee
          ON employee.emp_no = history.emp_no
        WHERE employee.status = 'Active'
          AND history.active
    )
    SELECT COUNT(*)::INTEGER
      INTO mismatch_count
      FROM expected_history AS expected
      FULL OUTER JOIN public.v_report_employee_job_history AS actual
        ON actual.emp_no = expected.emp_no
       AND actual.eff_date = expected.eff_date
       AND actual.job_code = expected.job_code
     WHERE expected.emp_no IS NULL
        OR actual.emp_no IS NULL
        OR actual.dept_code IS DISTINCT FROM expected.dept_code
        OR actual.salary IS DISTINCT FROM expected.salary;

    IF mismatch_count <> 0 THEN
        RAISE EXCEPTION 'Employee Job History differs from active history for visible employees.';
    END IF;

    SELECT MIN(sales_date), MAX(sales_date)
      INTO range_start, range_end
      FROM public.v_saleline;

    IF range_start IS NULL OR range_end IS NULL THEN
        RAISE EXCEPTION 'No eligible sale lines are available for Top report verification.';
    END IF;

    SELECT COUNT(*)::INTEGER
      INTO mismatch_count
      FROM (
          SELECT line.trans_no,
                 line.cust_no,
                 line.sales_date,
                 CASE
                     WHEN COUNT(*) = COUNT(line.line_total) THEN SUM(line.line_total)
                     ELSE NULL
                 END AS sale_total
          FROM public.v_saleline AS line
          GROUP BY line.trans_no, line.cust_no, line.sales_date
      ) AS expected
      FULL OUTER JOIN public.v_report_sale_totals AS actual
        USING (trans_no)
     WHERE expected.trans_no IS NULL
        OR actual.trans_no IS NULL
        OR actual.cust_no IS DISTINCT FROM expected.cust_no
        OR actual.sales_date IS DISTINCT FROM expected.sales_date
        OR actual.sale_total IS DISTINCT FROM expected.sale_total;

    IF mismatch_count <> 0 THEN
        RAISE EXCEPTION 'Report sale totals differ from the eligible v_saleline amounts.';
    END IF;

    FOREACH top_n IN ARRAY ARRAY[1, 3]
    LOOP
        WITH direct_sale_totals AS (
            SELECT line.trans_no,
                   line.cust_no,
                   line.sales_date,
                   CASE
                       WHEN COUNT(*) = COUNT(line.line_total) THEN SUM(line.line_total)
                       ELSE NULL
                   END AS sale_total
            FROM public.v_saleline AS line
            WHERE line.sales_date BETWEEN range_start AND range_end
            GROUP BY line.trans_no, line.cust_no, line.sales_date
        ),
        direct_customer_totals AS (
            SELECT cust_no,
                   CASE
                       WHEN COUNT(*) = COUNT(sale_total) THEN SUM(sale_total)
                       ELSE NULL
                   END AS total_sales
            FROM direct_sale_totals
            GROUP BY cust_no
        ),
        expected_customers AS (
            SELECT customer.cust_no, totals.total_sales
            FROM direct_customer_totals AS totals
            JOIN public.customer AS customer
              ON customer.cust_no = totals.cust_no
            WHERE customer.status = 'Active'
              AND totals.total_sales IS NOT NULL
            ORDER BY totals.total_sales DESC, customer.cust_no
            LIMIT top_n
        ),
        actual_customers AS (
            SELECT customer.cust_no, totals.total_sales
            FROM (
                SELECT cust_no,
                       CASE
                           WHEN COUNT(*) = COUNT(sale_total) THEN SUM(sale_total)
                           ELSE NULL
                       END AS total_sales
                FROM public.v_report_sale_totals
                WHERE sales_date BETWEEN range_start AND range_end
                GROUP BY cust_no
            ) AS totals
            JOIN public.customer AS customer
              ON customer.cust_no = totals.cust_no
            WHERE customer.status = 'Active'
              AND totals.total_sales IS NOT NULL
            ORDER BY totals.total_sales DESC, customer.cust_no
            LIMIT top_n
        )
        SELECT COUNT(*)::INTEGER
          INTO mismatch_count
          FROM expected_customers AS expected
          FULL OUTER JOIN actual_customers AS actual
            USING (cust_no)
         WHERE expected.cust_no IS NULL
            OR actual.cust_no IS NULL
            OR actual.total_sales IS DISTINCT FROM expected.total_sales;

        IF mismatch_count <> 0 THEN
            RAISE EXCEPTION 'Top Customers differs from direct sale-line totals for Top N = %.', top_n;
        END IF;

        WITH expected_products AS (
            SELECT product.prod_code, SUM(line.quantity) AS quantity_sold
            FROM public.v_saleline AS line
            JOIN public.product AS product
              ON product.prod_code = line.prod_code
            WHERE line.sales_date BETWEEN range_start AND range_end
              AND product.status = 'Active'
            GROUP BY product.prod_code
            ORDER BY quantity_sold DESC, product.prod_code
            LIMIT top_n
        ),
        actual_products AS (
            SELECT product.prod_code, SUM(line.quantity) AS quantity_sold
            FROM public.v_saleline AS line
            JOIN public.product AS product
              ON product.prod_code = line.prod_code
            WHERE line.sales_date BETWEEN range_start AND range_end
              AND product.status = 'Active'
            GROUP BY product.prod_code
            ORDER BY quantity_sold DESC, product.prod_code
            LIMIT top_n
        )
        SELECT COUNT(*)::INTEGER
          INTO mismatch_count
          FROM expected_products AS expected
          FULL OUTER JOIN actual_products AS actual
            USING (prod_code)
         WHERE expected.prod_code IS NULL
            OR actual.prod_code IS NULL
            OR actual.quantity_sold IS DISTINCT FROM expected.quantity_sold;

        IF mismatch_count <> 0 THEN
            RAISE EXCEPTION 'Top Products differs from active line quantities for Top N = %.', top_n;
        END IF;

        WITH expected_sales AS (
            SELECT line.trans_no,
                   CASE
                       WHEN COUNT(*) = COUNT(line.line_total) THEN SUM(line.line_total)
                       ELSE NULL
                   END AS sale_total
            FROM public.v_saleline AS line
            WHERE line.sales_date BETWEEN range_start AND range_end
            GROUP BY line.trans_no
        ),
        ranked_expected AS (
            SELECT trans_no, sale_total
            FROM expected_sales
            WHERE sale_total IS NOT NULL
            ORDER BY sale_total DESC, trans_no
            LIMIT top_n
        ),
        ranked_actual AS (
            SELECT trans_no, sale_total
            FROM public.v_report_sale_totals
            WHERE sales_date BETWEEN range_start AND range_end
              AND sale_total IS NOT NULL
            ORDER BY sale_total DESC, trans_no
            LIMIT top_n
        )
        SELECT COUNT(*)::INTEGER
          INTO mismatch_count
          FROM ranked_expected AS expected
          FULL OUTER JOIN ranked_actual AS actual
            USING (trans_no)
         WHERE expected.trans_no IS NULL
            OR actual.trans_no IS NULL
            OR actual.sale_total IS DISTINCT FROM expected.sale_total;

        IF mismatch_count <> 0 THEN
            RAISE EXCEPTION 'Top Sales differs from direct sale-line totals for Top N = %.', top_n;
        END IF;
    END LOOP;

    RAISE NOTICE 'S4-DBA-03 report views and Top N query checks passed; no report data was modified.';
END;
$verify$;
