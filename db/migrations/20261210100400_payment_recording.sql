DO $$
BEGIN
  IF to_regclass('public.payment') IS NULL
    OR to_regclass('public.sales') IS NULL
    OR to_regclass('public.profiles') IS NULL
    OR to_regclass('public.user_rights') IS NULL
    OR to_regclass('public.rights') IS NULL
    OR to_regprocedure('public.audit_set_stamp()') IS NULL THEN
    RAISE EXCEPTION
      'Payment, Sales, application-rights, and audit-stamp prerequisites are required.';
  END IF;
END;
$$;

ALTER TABLE public.payment ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.s4_dev03_effective_status(p_row jsonb)
RETURNS text
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
SET search_path = pg_catalog
AS $$
  SELECT COALESCE(
    p_row ->> 'status',
    CASE
      WHEN COALESCE((p_row ->> 'is_deleted')::boolean, false) THEN 'Inactive'
      ELSE 'Active'
    END
  );
$$;

CREATE OR REPLACE VIEW public.payment_management
WITH (security_invoker = true)
AS
SELECT
  COALESCE(to_jsonb(payment) ->> 'or_no', to_jsonb(payment) ->> 'orno', to_jsonb(payment) ->> 'orNo')
    AS or_no,
  COALESCE(
    to_jsonb(payment) ->> 'trans_no',
    to_jsonb(payment) ->> 'transno',
    to_jsonb(payment) ->> 'transNo'
  ) AS trans_no,
  COALESCE(
    to_jsonb(payment) ->> 'pay_date',
    to_jsonb(payment) ->> 'paydate',
    to_jsonb(payment) ->> 'payDate'
  ) AS pay_date,
  COALESCE(
    to_jsonb(payment) ->> 'amount',
    to_jsonb(payment) ->> 'payment_amount',
    to_jsonb(payment) ->> 'paymentAmount'
  )::numeric AS amount,
  public.s4_dev03_effective_status(to_jsonb(payment)) AS status,
  to_jsonb(payment) ->> 'stamp' AS stamp
FROM public.payment AS payment;

ALTER VIEW public.payment_management OWNER TO postgres;
REVOKE ALL ON TABLE public.payment_management FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.payment_management TO service_role;
GRANT SELECT ON TABLE public.payment TO service_role;

CREATE OR REPLACE VIEW public.sale_payment_totals
WITH (security_invoker = true)
AS
SELECT
  COALESCE(
    to_jsonb(payment) ->> 'trans_no',
    to_jsonb(payment) ->> 'transno',
    to_jsonb(payment) ->> 'transNo'
  ) AS trans_no,
  sum(
    COALESCE(
      to_jsonb(payment) ->> 'amount',
      to_jsonb(payment) ->> 'payment_amount',
      to_jsonb(payment) ->> 'paymentAmount'
    )::numeric
  ) AS paid_amount
FROM public.payment AS payment
WHERE public.s4_dev03_effective_status(to_jsonb(payment)) = 'Active'
GROUP BY COALESCE(
  to_jsonb(payment) ->> 'trans_no',
  to_jsonb(payment) ->> 'transno',
  to_jsonb(payment) ->> 'transNo'
);

ALTER VIEW public.sale_payment_totals OWNER TO postgres;
REVOKE ALL ON TABLE public.sale_payment_totals FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.sale_payment_totals TO service_role;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_trigger AS trigger_row
    WHERE trigger_row.tgrelid = 'public.payment'::regclass
      AND NOT trigger_row.tgisinternal
      AND trigger_row.tgfoid = 'public.audit_set_stamp()'::regprocedure
  ) THEN
    EXECUTE
      'CREATE TRIGGER s4_dev03_payment_stamp
       BEFORE INSERT OR UPDATE ON public.payment
       FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp()';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_sale_payment(
  p_actor_id uuid,
  p_trans_no text,
  p_or_no text,
  p_pay_date date,
  p_amount numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  transaction_column text;
  receipt_column text;
  date_column text;
  amount_column text;
  status_column text;
  deleted_column text;
  stamp_column text;
  sale_status text;
BEGIN
  SELECT role
    INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');

  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid payment actor.';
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
    RAISE EXCEPTION 'Sale add permission required to record a payment.';
  END IF;

  IF p_trans_no IS NULL OR p_trans_no !~ '^T-[0-9]{1,8}$'
    OR p_or_no IS NULL OR btrim(p_or_no) !~ '^[A-Za-z0-9][A-Za-z0-9/_-]{0,9}$'
    OR p_pay_date IS NULL OR NOT isfinite(p_pay_date)
    OR p_amount IS NULL OR p_amount <= 0
    OR p_amount > 99999999.99 OR p_amount <> round(p_amount, 2) THEN
    RAISE EXCEPTION 'Invalid payment fields.';
  END IF;

  SELECT public.s4_dev03_effective_status(to_jsonb(sale))
    INTO sale_status
  FROM public.sales AS sale
  WHERE COALESCE(
    to_jsonb(sale) ->> 'trans_no',
    to_jsonb(sale) ->> 'transno',
    to_jsonb(sale) ->> 'transNo'
  ) = p_trans_no
  FOR KEY SHARE;

  IF sale_status IS DISTINCT FROM 'Active' THEN
    RAISE EXCEPTION 'Sale not found or inactive.';
  END IF;

  SELECT column_name INTO transaction_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'payment'
    AND column_name IN ('trans_no', 'transno', 'transNo')
  ORDER BY CASE column_name WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
  LIMIT 1;
  SELECT column_name INTO receipt_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'payment'
    AND column_name IN ('or_no', 'orno', 'orNo')
  ORDER BY CASE column_name WHEN 'or_no' THEN 1 WHEN 'orno' THEN 2 ELSE 3 END
  LIMIT 1;
  SELECT column_name INTO date_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'payment'
    AND column_name IN ('pay_date', 'paydate', 'payDate')
  ORDER BY CASE column_name WHEN 'pay_date' THEN 1 WHEN 'paydate' THEN 2 ELSE 3 END
  LIMIT 1;
  SELECT column_name INTO amount_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'payment'
    AND column_name IN ('amount', 'payment_amount', 'paymentAmount')
  ORDER BY CASE column_name WHEN 'amount' THEN 1 WHEN 'payment_amount' THEN 2 ELSE 3 END
  LIMIT 1;
  SELECT column_name INTO status_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'payment' AND column_name = 'status';
  SELECT column_name INTO deleted_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'payment' AND column_name = 'is_deleted';
  SELECT column_name INTO stamp_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'payment' AND column_name = 'stamp';

  IF transaction_column IS NULL OR receipt_column IS NULL OR date_column IS NULL
    OR amount_column IS NULL OR stamp_column IS NULL
    OR (status_column IS NULL AND deleted_column IS NULL) THEN
    RAISE EXCEPTION 'The Payment schema is incomplete.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);

  IF status_column IS NOT NULL THEN
    EXECUTE format(
      'INSERT INTO public.payment (%I, %I, %I, %I, %I, %I)
       VALUES ($1, $2, $3, $4, ''Active'', $5)',
      receipt_column,
      date_column,
      amount_column,
      transaction_column,
      status_column,
      stamp_column
    )
    USING btrim(p_or_no), p_pay_date, p_amount, p_trans_no, 'CREATED system';
  ELSE
    EXECUTE format(
      'INSERT INTO public.payment (%I, %I, %I, %I, %I, %I)
       VALUES ($1, $2, $3, $4, FALSE, $5)',
      receipt_column,
      date_column,
      amount_column,
      transaction_column,
      deleted_column,
      stamp_column
    )
    USING btrim(p_or_no), p_pay_date, p_amount, p_trans_no, 'CREATED system';
  END IF;
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'This official receipt number already exists.';
END;
$$;

COMMENT ON VIEW public.payment_management IS
  'Trusted-server payment projection; the application applies Sales authorization and role-specific metadata visibility.';
COMMENT ON VIEW public.sale_payment_totals IS
  'Paid amount derived solely from Active payment records, grouped by transaction.';
COMMENT ON FUNCTION public.record_sale_payment(uuid, text, text, date, numeric) IS
  'Records one Active payment after checking an active actor, SALES_SALE_ADD, an Active sale, official receipt uniqueness, date, and positive amount.';

REVOKE ALL ON FUNCTION public.s4_dev03_effective_status(jsonb)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.record_sale_payment(uuid, text, text, date, numeric)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.s4_dev03_effective_status(jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.record_sale_payment(uuid, text, text, date, numeric)
  TO service_role;

NOTIFY pgrst, 'reload schema';
