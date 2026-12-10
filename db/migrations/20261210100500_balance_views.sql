DO $$
BEGIN
  IF to_regclass('public.customer') IS NULL
    OR to_regclass('public.sales') IS NULL
    OR to_regclass('public.salesdetail') IS NULL
    OR to_regclass('public.payment') IS NULL
    OR to_regclass('public.sales_management') IS NULL
    OR to_regclass('public.sale_payment_totals') IS NULL THEN
    RAISE EXCEPTION
      'Customer, Sales Management, and Active Sale Payment totals are required for balance views.';
  END IF;
END;
$$;

ALTER TABLE public.customer ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.salesdetail ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE VIEW public.transaction_balance_management
WITH (security_invoker = true)
AS
SELECT
  sale.trans_no,
  sale.sales_date,
  sale.cust_no,
  sale.customer_name,
  sale.sale_total,
  COALESCE(payment.paid_amount, 0::numeric) AS paid_amount,
  sale.sale_total - COALESCE(payment.paid_amount, 0::numeric) AS balance,
  sale.status,
  sale.stamp
FROM public.sales_management AS sale
LEFT JOIN public.sale_payment_totals AS payment
  ON payment.trans_no = sale.trans_no;

ALTER VIEW public.transaction_balance_management OWNER TO postgres;
REVOKE ALL ON TABLE public.transaction_balance_management FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.transaction_balance_management TO service_role;

CREATE OR REPLACE VIEW public.customer_balance_management
WITH (security_invoker = true)
AS
WITH transaction_totals AS (
  SELECT
    transaction_row.cust_no,
    count(*) FILTER (WHERE transaction_row.status = 'Active') AS active_transaction_count,
    count(*) FILTER (WHERE transaction_row.status = 'Inactive') AS inactive_transaction_count,
    CASE
      WHEN count(*) FILTER (WHERE transaction_row.status = 'Active')
        = count(transaction_row.sale_total) FILTER (WHERE transaction_row.status = 'Active')
      THEN COALESCE(sum(transaction_row.sale_total) FILTER (WHERE transaction_row.status = 'Active'), 0::numeric)
      ELSE NULL
    END AS active_total,
    COALESCE(sum(transaction_row.paid_amount) FILTER (WHERE transaction_row.status = 'Active'), 0::numeric)
      AS active_paid_amount,
    CASE
      WHEN count(*) FILTER (WHERE transaction_row.status = 'Active')
        = count(transaction_row.balance) FILTER (WHERE transaction_row.status = 'Active')
      THEN COALESCE(sum(transaction_row.balance) FILTER (WHERE transaction_row.status = 'Active'), 0::numeric)
      ELSE NULL
    END AS active_balance,
    CASE
      WHEN count(*) FILTER (WHERE transaction_row.status = 'Inactive')
        = count(transaction_row.sale_total) FILTER (WHERE transaction_row.status = 'Inactive')
      THEN COALESCE(sum(transaction_row.sale_total) FILTER (WHERE transaction_row.status = 'Inactive'), 0::numeric)
      ELSE NULL
    END AS inactive_total,
    COALESCE(sum(transaction_row.paid_amount) FILTER (WHERE transaction_row.status = 'Inactive'), 0::numeric)
      AS inactive_paid_amount,
    CASE
      WHEN count(*) FILTER (WHERE transaction_row.status = 'Inactive')
        = count(transaction_row.balance) FILTER (WHERE transaction_row.status = 'Inactive')
      THEN COALESCE(sum(transaction_row.balance) FILTER (WHERE transaction_row.status = 'Inactive'), 0::numeric)
      ELSE NULL
    END AS inactive_balance
  FROM public.transaction_balance_management AS transaction_row
  GROUP BY transaction_row.cust_no
)
SELECT
  customer.cust_no,
  customer.cust_name,
  COALESCE(totals.active_transaction_count, 0) AS active_transaction_count,
  CASE WHEN COALESCE(totals.active_transaction_count, 0) = 0 THEN 0::numeric
       ELSE totals.active_total END AS active_total,
  COALESCE(totals.active_paid_amount, 0::numeric) AS active_paid_amount,
  CASE WHEN COALESCE(totals.active_transaction_count, 0) = 0 THEN 0::numeric
       ELSE totals.active_balance END AS active_balance,
  COALESCE(totals.inactive_transaction_count, 0) AS inactive_transaction_count,
  CASE WHEN COALESCE(totals.inactive_transaction_count, 0) = 0 THEN 0::numeric
       ELSE totals.inactive_total END AS inactive_total,
  COALESCE(totals.inactive_paid_amount, 0::numeric) AS inactive_paid_amount,
  CASE WHEN COALESCE(totals.inactive_transaction_count, 0) = 0 THEN 0::numeric
       ELSE totals.inactive_balance END AS inactive_balance,
  customer.status,
  customer.stamp
FROM public.customer AS customer
LEFT JOIN transaction_totals AS totals
  ON totals.cust_no = customer.cust_no;

ALTER VIEW public.customer_balance_management OWNER TO postgres;
REVOKE ALL ON TABLE public.customer_balance_management FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.customer_balance_management TO service_role;

COMMENT ON VIEW public.transaction_balance_management IS
  'One row per transaction; combines pre-aggregated active-detail totals with pre-aggregated active-payment totals.';
COMMENT ON VIEW public.customer_balance_management IS
  'Customer balances aggregate transaction rows after detail and payment aggregation, preventing join multiplication.';

NOTIFY pgrst, 'reload schema';
