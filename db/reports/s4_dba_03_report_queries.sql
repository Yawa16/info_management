-- Run as the authorized report caller. Supply psql variables:
--   -v start_date=YYYY-MM-DD -v end_date=YYYY-MM-DD -v top_n=10
-- Date bounds are inclusive. top_n must be a positive integer.

-- Product Master List: only currently active products, priced as of today.
SELECT prod_code, description, unit, current_price
FROM public.v_report_product_master_list
ORDER BY prod_code;

-- Active Employees: a separated employee remains active through sep_date.
SELECT emp_no, last_name, first_name, gender, birth_date, hire_date, sep_date
FROM public.v_report_active_employees
ORDER BY last_name, first_name, emp_no;

-- All Employees: includes separated employees but excludes soft-deleted records.
SELECT emp_no, last_name, first_name, gender, birth_date, hire_date, sep_date
FROM public.v_report_all_employees
ORDER BY last_name, first_name, emp_no;

-- Employee Job History: bind emp_no to the selected employee number.
SELECT emp_no, eff_date, job_code, job_desc, dept_code, dept_name, salary
FROM public.v_report_employee_job_history
WHERE emp_no = :'emp_no'
ORDER BY eff_date, job_code, dept_code;

-- Top Customers: rank by total fully priced active sales in the inclusive range.
WITH scoped_sales AS (
    SELECT trans_no, cust_no, sale_total
    FROM public.v_report_sale_totals
    WHERE sales_date BETWEEN :'start_date'::DATE AND :'end_date'::DATE
),
customer_totals AS (
    SELECT cust_no,
           CASE
               WHEN COUNT(*) = COUNT(sale_total) THEN SUM(sale_total)
               ELSE NULL
           END AS total_sales
    FROM scoped_sales
    GROUP BY cust_no
)
SELECT customer.cust_no, customer.cust_name, totals.total_sales
FROM customer_totals AS totals
JOIN public.customer AS customer
  ON customer.cust_no = totals.cust_no
WHERE customer.status = 'Active'
  AND totals.total_sales IS NOT NULL
ORDER BY totals.total_sales DESC, customer.cust_no
LIMIT :'top_n'::INTEGER;

-- Top Products: rank active products by quantity sold in the inclusive range.
SELECT product.prod_code,
       product.description,
       SUM(line.quantity) AS quantity_sold
FROM public.v_saleline AS line
JOIN public.product AS product
  ON product.prod_code = line.prod_code
WHERE line.sales_date BETWEEN :'start_date'::DATE AND :'end_date'::DATE
  AND product.status = 'Active'
GROUP BY product.prod_code, product.description
ORDER BY quantity_sold DESC, product.prod_code
LIMIT :'top_n'::INTEGER;

-- Top Sales: rank fully priced active sales by their derived sale total.
SELECT sale.trans_no,
       sale.sales_date,
       sale.cust_no,
       customer.cust_name,
       sale.sale_total
FROM public.v_report_sale_totals AS sale
JOIN public.customer AS customer
  ON customer.cust_no = sale.cust_no
WHERE sale.sales_date BETWEEN :'start_date'::DATE AND :'end_date'::DATE
  AND sale.sale_total IS NOT NULL
  AND customer.status = 'Active'
ORDER BY sale.sale_total DESC, sale.trans_no
LIMIT :'top_n'::INTEGER;
