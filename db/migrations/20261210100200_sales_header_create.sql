ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.salesdetail ENABLE ROW LEVEL SECURITY;

CREATE SEQUENCE IF NOT EXISTS public.sales_trans_no_seq
  AS bigint
  MINVALUE 1
  MAXVALUE 99999999
  START WITH 1
  NO CYCLE;

DO $$
DECLARE
  transaction_column text;
  max_transaction_number bigint;
BEGIN
  IF to_regclass('public.sales') IS NULL
    OR to_regclass('public.customer') IS NULL
    OR to_regclass('public.employee') IS NULL
    OR to_regclass('public.salesdetail') IS NULL
    OR to_regprocedure('public.get_price_as_of(text,date)') IS NULL THEN
    RAISE EXCEPTION
      'Sales, Customer, Employee, SalesDetail, and effective-price schema prerequisites are required.';
  END IF;

  SELECT column_name
    INTO transaction_column
  FROM information_schema.columns
  WHERE table_schema = 'public'
    AND table_name = 'sales'
    AND column_name IN ('trans_no', 'transno', 'transNo')
  ORDER BY CASE column_name
    WHEN 'trans_no' THEN 1
    WHEN 'transno' THEN 2
    ELSE 3
  END
  LIMIT 1;

  IF transaction_column IS NULL THEN
    RAISE EXCEPTION 'A Sales transaction-number column is required.';
  END IF;

  EXECUTE format(
    'SELECT max(substring(%I FROM 3)::bigint)
       FROM public.sales
      WHERE %I ~ %L',
    transaction_column,
    transaction_column,
    '^T-[0-9]{1,8}$'
  ) INTO max_transaction_number;

  PERFORM setval(
    'public.sales_trans_no_seq',
    COALESCE(max_transaction_number, 1),
    max_transaction_number IS NOT NULL
  );
END;
$$;

CREATE OR REPLACE VIEW public.sales_management
WITH (security_invoker = true)
AS
SELECT
  COALESCE(
    to_jsonb(sale) ->> 'trans_no',
    to_jsonb(sale) ->> 'transno',
    to_jsonb(sale) ->> 'transNo'
  ) AS trans_no,
  COALESCE(
    to_jsonb(sale) ->> 'sales_date',
    to_jsonb(sale) ->> 'salesdate',
    to_jsonb(sale) ->> 'salesDate'
  ) AS sales_date,
  COALESCE(
    to_jsonb(sale) ->> 'cust_no',
    to_jsonb(sale) ->> 'custno',
    to_jsonb(sale) ->> 'custNo'
  ) AS cust_no,
  COALESCE(to_jsonb(customer) ->> 'cust_name', to_jsonb(customer) ->> 'custname')
    AS customer_name,
  COALESCE(
    to_jsonb(sale) ->> 'emp_no',
    to_jsonb(sale) ->> 'empno',
    to_jsonb(sale) ->> 'empNo'
  ) AS emp_no,
  concat_ws(
    ' ',
    nullif(COALESCE(to_jsonb(employee) ->> 'first_name', to_jsonb(employee) ->> 'firstname'), ''),
    nullif(COALESCE(to_jsonb(employee) ->> 'last_name', to_jsonb(employee) ->> 'lastname'), '')
  ) AS employee_name,
  CASE
    WHEN to_jsonb(sale) ? 'status' THEN to_jsonb(sale) ->> 'status'
    WHEN COALESCE((to_jsonb(sale) ->> 'is_deleted')::boolean, false) THEN 'Inactive'
    ELSE 'Active'
  END AS status,
  to_jsonb(sale) ->> 'stamp' AS stamp,
  CASE
    WHEN totals.trans_no IS NULL THEN 0::numeric
    ELSE totals.sale_total
  END AS sale_total
FROM public.sales AS sale
LEFT JOIN public.customer AS customer
  ON COALESCE(
    to_jsonb(customer) ->> 'cust_no',
    to_jsonb(customer) ->> 'custno',
    to_jsonb(customer) ->> 'custNo'
  ) = COALESCE(
    to_jsonb(sale) ->> 'cust_no',
    to_jsonb(sale) ->> 'custno',
    to_jsonb(sale) ->> 'custNo'
  )
LEFT JOIN public.employee AS employee
  ON COALESCE(
    to_jsonb(employee) ->> 'emp_no',
    to_jsonb(employee) ->> 'empno',
    to_jsonb(employee) ->> 'empNo'
  ) = COALESCE(
    to_jsonb(sale) ->> 'emp_no',
    to_jsonb(sale) ->> 'empno',
    to_jsonb(sale) ->> 'empNo'
  )
LEFT JOIN (
  SELECT
    COALESCE(
      to_jsonb(sale) ->> 'trans_no',
      to_jsonb(sale) ->> 'transno',
      to_jsonb(sale) ->> 'transNo'
    ) AS trans_no,
    CASE
      WHEN count(*) = count(price.unit_price) THEN sum(
        COALESCE(
          to_jsonb(detail) ->> 'quantity',
          to_jsonb(detail) ->> 'qty'
        )::numeric * price.unit_price
      )
      ELSE NULL
    END AS sale_total
  FROM public.sales AS sale
  JOIN public.salesdetail AS detail
    ON COALESCE(
      to_jsonb(sale) ->> 'trans_no',
      to_jsonb(sale) ->> 'transno',
      to_jsonb(sale) ->> 'transNo'
    ) = COALESCE(
      to_jsonb(detail) ->> 'trans_no',
      to_jsonb(detail) ->> 'transno',
      to_jsonb(detail) ->> 'transNo'
    )
  JOIN LATERAL (
    SELECT public.get_price_as_of(
      COALESCE(
        to_jsonb(detail) ->> 'prod_code',
        to_jsonb(detail) ->> 'prodcode',
        to_jsonb(detail) ->> 'prodCode'
      ),
      COALESCE(
        to_jsonb(sale) ->> 'sales_date',
        to_jsonb(sale) ->> 'salesdate',
        to_jsonb(sale) ->> 'salesDate'
      )::date
    ) AS unit_price
  ) AS price ON TRUE
  WHERE
    (to_jsonb(detail) ? 'status' AND to_jsonb(detail) ->> 'status' = 'Active')
    OR (
      NOT (to_jsonb(detail) ? 'status')
      AND NOT COALESCE((to_jsonb(detail) ->> 'is_deleted')::boolean, true)
    )
  GROUP BY COALESCE(
    to_jsonb(sale) ->> 'trans_no',
    to_jsonb(sale) ->> 'transno',
    to_jsonb(sale) ->> 'transNo'
  )
) AS totals
  ON totals.trans_no = COALESCE(
    to_jsonb(sale) ->> 'trans_no',
    to_jsonb(sale) ->> 'transno',
    to_jsonb(sale) ->> 'transNo'
  );

ALTER VIEW public.sales_management OWNER TO postgres;
REVOKE ALL ON TABLE public.sales_management FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.sales_management TO service_role;

CREATE OR REPLACE FUNCTION public.create_sale_header(
  p_actor_id uuid,
  p_sales_date date,
  p_cust_no text,
  p_emp_no text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  transaction_column text;
  date_column text;
  customer_column text;
  employee_column text;
  status_column text;
  deleted_column text;
  stamp_column text;
  next_number bigint;
  transaction_number text;
  sale_stamp text;
  active_customer boolean;
  active_employee boolean;
BEGIN
  SELECT role
    INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');

  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid Sales actor.';
  END IF;

  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND user_right.status = 'Active'
      AND right_row.status = 'Active'
      AND right_row.code = 'SALES_SALE_ADD'
  ) THEN
    RAISE EXCEPTION 'Sale add permission required.';
  END IF;

  IF p_sales_date IS NULL OR NOT isfinite(p_sales_date)
    OR p_cust_no IS NULL OR btrim(p_cust_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'
    OR p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$' THEN
    RAISE EXCEPTION 'Invalid Sale fields.';
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.customer AS customer
    WHERE COALESCE(
      to_jsonb(customer) ->> 'cust_no',
      to_jsonb(customer) ->> 'custno',
      to_jsonb(customer) ->> 'custNo'
    ) = btrim(p_cust_no)
      AND (
        (to_jsonb(customer) ? 'status' AND to_jsonb(customer) ->> 'status' = 'Active')
        OR (
          NOT (to_jsonb(customer) ? 'status')
          AND NOT COALESCE((to_jsonb(customer) ->> 'is_deleted')::boolean, true)
        )
      )
  ) INTO active_customer;
  IF NOT active_customer THEN
    RAISE EXCEPTION 'Customer not found or inactive.';
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.employee AS employee
    WHERE COALESCE(
      to_jsonb(employee) ->> 'emp_no',
      to_jsonb(employee) ->> 'empno',
      to_jsonb(employee) ->> 'empNo'
    ) = btrim(p_emp_no)
      AND (
        (to_jsonb(employee) ? 'status' AND to_jsonb(employee) ->> 'status' = 'Active')
        OR (
          NOT (to_jsonb(employee) ? 'status')
          AND NOT COALESCE((to_jsonb(employee) ->> 'is_deleted')::boolean, true)
        )
      )
  ) INTO active_employee;
  IF NOT active_employee THEN
    RAISE EXCEPTION 'Employee not found or inactive.';
  END IF;

  SELECT column_name
    INTO transaction_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'sales'
    AND column_name IN ('trans_no', 'transno', 'transNo')
  ORDER BY CASE column_name
    WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3
  END
  LIMIT 1;

  SELECT column_name
    INTO date_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'sales'
    AND column_name IN ('sales_date', 'salesdate', 'salesDate')
  ORDER BY CASE column_name
    WHEN 'sales_date' THEN 1 WHEN 'salesdate' THEN 2 ELSE 3
  END
  LIMIT 1;

  SELECT column_name
    INTO customer_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'sales'
    AND column_name IN ('cust_no', 'custno', 'custNo')
  ORDER BY CASE column_name
    WHEN 'cust_no' THEN 1 WHEN 'custno' THEN 2 ELSE 3
  END
  LIMIT 1;

  SELECT column_name
    INTO employee_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'sales'
    AND column_name IN ('emp_no', 'empno', 'empNo')
  ORDER BY CASE column_name
    WHEN 'emp_no' THEN 1 WHEN 'empno' THEN 2 ELSE 3
  END
  LIMIT 1;

  SELECT column_name
    INTO status_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'sales' AND column_name = 'status';

  SELECT column_name
    INTO deleted_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'sales' AND column_name = 'is_deleted';

  SELECT column_name
    INTO stamp_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'sales' AND column_name = 'stamp';

  IF transaction_column IS NULL OR date_column IS NULL
    OR customer_column IS NULL OR employee_column IS NULL
    OR stamp_column IS NULL OR (status_column IS NULL AND deleted_column IS NULL) THEN
    RAISE EXCEPTION 'The Sales header schema is incomplete.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);

  LOOP
    next_number := nextval('public.sales_trans_no_seq');
    IF next_number > 99999999 THEN
      RAISE EXCEPTION 'Transaction number capacity exhausted.';
    END IF;
    transaction_number := 'T-' || lpad(next_number::text, 8, '0');
    sale_stamp := format(
      'CREATED %s %s',
      p_actor_id,
      to_char(CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila', 'YYYY-MM-DD FMHH12:MI AM')
    );

    BEGIN
      IF status_column IS NOT NULL THEN
        EXECUTE format(
          'INSERT INTO public.sales (%I, %I, %I, %I, %I, %I)
           VALUES ($1, $2, $3, $4, $5, $6)',
          transaction_column,
          date_column,
          customer_column,
          employee_column,
          status_column,
          stamp_column
        )
        USING transaction_number, p_sales_date, btrim(p_cust_no), btrim(p_emp_no), 'Active', sale_stamp;
      ELSE
        EXECUTE format(
          'INSERT INTO public.sales (%I, %I, %I, %I, %I, %I)
           VALUES ($1, $2, $3, $4, $5, $6)',
          transaction_column,
          date_column,
          customer_column,
          employee_column,
          deleted_column,
          stamp_column
        )
        USING transaction_number, p_sales_date, btrim(p_cust_no), btrim(p_emp_no), false, sale_stamp;
      END IF;
      RETURN transaction_number;
    EXCEPTION
      WHEN unique_violation THEN
        IF next_number = 99999999 THEN
          RAISE EXCEPTION 'Transaction number capacity exhausted.';
        END IF;
    END;
  END LOOP;
END;
$$;

COMMENT ON VIEW public.sales_management IS
  'Role-filtered by the server; derives totals from active detail lines priced on the sale date.';
COMMENT ON FUNCTION public.create_sale_header(uuid, date, text, text) IS
  'Creates an Active sale with a sequence-generated transaction number after validating the actor and active references.';

REVOKE ALL ON SEQUENCE public.sales_trans_no_seq FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.create_sale_header(uuid, date, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_sale_header(uuid, date, text, text)
  TO service_role;

NOTIFY pgrst, 'reload schema';
