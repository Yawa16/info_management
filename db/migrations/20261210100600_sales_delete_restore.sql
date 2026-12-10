DO $$
BEGIN
  IF to_regclass('public.sales') IS NULL
    OR to_regclass('public.salesdetail') IS NULL
    OR to_regclass('public.profiles') IS NULL
    OR to_regclass('public.user_rights') IS NULL
    OR to_regclass('public.rights') IS NULL
    OR to_regprocedure('public.audit_set_stamp()') IS NULL
    OR to_regprocedure('public.s4_dev02_effective_status(jsonb)') IS NULL THEN
    RAISE EXCEPTION
      'Sales, SalesDetail, profile, rights, audit-stamp, and S4-DEV-02 prerequisites are required.';
  END IF;
END;
$$;

ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.salesdetail ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
  target_table text;
  transaction_column text;
  status_column text;
  deleted_column text;
  stamp_column text;
BEGIN
  FOREACH target_table IN ARRAY ARRAY['sales', 'salesdetail'] LOOP
    SELECT column_name INTO transaction_column
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = target_table
      AND column_name IN ('trans_no', 'transno', 'transNo')
    ORDER BY CASE column_name
      WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3
    END
    LIMIT 1;
    SELECT column_name INTO status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = target_table AND column_name = 'status';
    SELECT column_name INTO deleted_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = target_table AND column_name = 'is_deleted';
    SELECT column_name INTO stamp_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = target_table AND column_name = 'stamp';

    IF transaction_column IS NULL OR stamp_column IS NULL
      OR (status_column IS NULL AND deleted_column IS NULL) THEN
      RAISE EXCEPTION 'The % schema is incomplete for soft delete and restore.', target_table;
    END IF;

    IF NOT EXISTS (
      SELECT 1
      FROM pg_trigger AS trigger_row
      WHERE trigger_row.tgrelid = format('public.%I', target_table)::regclass
        AND NOT trigger_row.tgisinternal
        AND trigger_row.tgfoid = 'public.audit_set_stamp()'::regprocedure
        AND (trigger_row.tgtype & 16) = 16
    ) THEN
      EXECUTE format(
        'CREATE TRIGGER s4_dev07_%s_stamp_update
         BEFORE UPDATE ON public.%I
         FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp()',
        target_table,
        target_table
      );
    END IF;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION public.s4_dev07_require_status_actor(
  p_actor_id uuid,
  p_operation text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
BEGIN
  IF p_operation NOT IN ('delete', 'restore') THEN
    RAISE EXCEPTION 'Invalid Sale status operation.';
  END IF;

  SELECT role
    INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');

  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid Sale status actor.';
  END IF;

  IF p_operation = 'restore' THEN
    IF actor_role NOT IN ('admin', 'superadmin') THEN
      RAISE EXCEPTION 'Only managers can restore Sales records.';
    END IF;
  ELSIF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND user_right.status = 'Active'
      AND right_row.status = 'Active'
      AND right_row.code = 'SALES_SALE_DELETE'
  ) THEN
    RAISE EXCEPTION 'Sale delete permission required.';
  END IF;

  RETURN actor_role;
END;
$$;

CREATE OR REPLACE FUNCTION public.change_sale_status(
  p_actor_id uuid,
  p_trans_no text,
  p_operation text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  transaction_column text;
  status_column text;
  deleted_column text;
  current_status text;
  target_status text;
  target_deleted boolean;
BEGIN
  PERFORM public.s4_dev07_require_status_actor(p_actor_id, p_operation);

  IF p_trans_no IS NULL OR p_trans_no !~ '^T-[0-9]{1,8}$' THEN
    RAISE EXCEPTION 'Invalid Sale key.';
  END IF;

  SELECT column_name INTO transaction_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'sales'
    AND column_name IN ('trans_no', 'transno', 'transNo')
  ORDER BY CASE column_name
    WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3
  END
  LIMIT 1;
  SELECT column_name INTO status_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'sales' AND column_name = 'status';
  SELECT column_name INTO deleted_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'sales' AND column_name = 'is_deleted';

  IF transaction_column IS NULL OR (status_column IS NULL AND deleted_column IS NULL) THEN
    RAISE EXCEPTION 'The Sales header schema is incomplete.';
  END IF;

  EXECUTE format(
    'SELECT public.s4_dev02_effective_status(to_jsonb(sale))
       FROM public.sales AS sale
      WHERE sale.%I = $1
      FOR UPDATE',
    transaction_column
  )
  INTO current_status
  USING p_trans_no;

  IF p_operation = 'delete' AND current_status IS DISTINCT FROM 'Active' THEN
    RAISE EXCEPTION 'Active Sale not found.';
  ELSIF p_operation = 'restore' AND current_status IS DISTINCT FROM 'Inactive' THEN
    RAISE EXCEPTION 'Inactive Sale not found.';
  END IF;

  target_status := CASE WHEN p_operation = 'delete' THEN 'Inactive' ELSE 'Active' END;
  target_deleted := p_operation = 'delete';
  PERFORM set_config('app.current_user', p_actor_id::text, true);

  IF status_column IS NOT NULL AND deleted_column IS NOT NULL THEN
    EXECUTE format(
      'UPDATE public.sales SET %I = $1, %I = $2 WHERE %I = $3',
      status_column, deleted_column, transaction_column
    )
    USING target_status, target_deleted, p_trans_no;
  ELSIF status_column IS NOT NULL THEN
    EXECUTE format(
      'UPDATE public.sales SET %I = $1 WHERE %I = $2',
      status_column, transaction_column
    )
    USING target_status, p_trans_no;
  ELSE
    EXECUTE format(
      'UPDATE public.sales SET %I = $1 WHERE %I = $2',
      deleted_column, transaction_column
    )
    USING target_deleted, p_trans_no;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.restore_sale_detail(
  p_actor_id uuid,
  p_trans_no text,
  p_prod_code text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  transaction_column text;
  product_column text;
  status_column text;
  deleted_column text;
  sale_status text;
  line_status text;
BEGIN
  PERFORM public.s4_dev07_require_status_actor(p_actor_id, 'restore');

  IF p_trans_no IS NULL OR p_trans_no !~ '^T-[0-9]{1,8}$'
    OR p_prod_code IS NULL OR btrim(p_prod_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$' THEN
    RAISE EXCEPTION 'Invalid Sale Detail key.';
  END IF;

  SELECT column_name INTO transaction_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail'
    AND column_name IN ('trans_no', 'transno', 'transNo')
  ORDER BY CASE column_name
    WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3
  END
  LIMIT 1;
  SELECT column_name INTO product_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail'
    AND column_name IN ('prod_code', 'prodcode', 'prodCode')
  ORDER BY CASE column_name
    WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3
  END
  LIMIT 1;
  SELECT column_name INTO status_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'status';
  SELECT column_name INTO deleted_column
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'is_deleted';

  IF transaction_column IS NULL OR product_column IS NULL
    OR (status_column IS NULL AND deleted_column IS NULL) THEN
    RAISE EXCEPTION 'The Sale Detail schema is incomplete.';
  END IF;

  SELECT public.s4_dev02_effective_status(to_jsonb(sale))
    INTO sale_status
  FROM public.sales AS sale
  WHERE COALESCE(
    to_jsonb(sale) ->> 'trans_no',
    to_jsonb(sale) ->> 'transno',
    to_jsonb(sale) ->> 'transNo'
  ) = p_trans_no
  FOR UPDATE;

  IF sale_status IS DISTINCT FROM 'Active' THEN
    RAISE EXCEPTION 'Sale not found or inactive.';
  END IF;

  EXECUTE format(
    'SELECT public.s4_dev02_effective_status(to_jsonb(detail))
       FROM public.salesdetail AS detail
      WHERE detail.%I = $1 AND detail.%I = $2
      FOR UPDATE',
    transaction_column, product_column
  )
  INTO line_status
  USING p_trans_no, btrim(p_prod_code);

  IF line_status IS DISTINCT FROM 'Inactive' THEN
    RAISE EXCEPTION 'Inactive Sale Detail line not found.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF status_column IS NOT NULL AND deleted_column IS NOT NULL THEN
    EXECUTE format(
      'UPDATE public.salesdetail SET %I = ''Active'', %I = FALSE
        WHERE %I = $1 AND %I = $2',
      status_column, deleted_column, transaction_column, product_column
    )
    USING p_trans_no, btrim(p_prod_code);
  ELSIF status_column IS NOT NULL THEN
    EXECUTE format(
      'UPDATE public.salesdetail SET %I = ''Active''
        WHERE %I = $1 AND %I = $2',
      status_column, transaction_column, product_column
    )
    USING p_trans_no, btrim(p_prod_code);
  ELSE
    EXECUTE format(
      'UPDATE public.salesdetail SET %I = FALSE
        WHERE %I = $1 AND %I = $2',
      deleted_column, transaction_column, product_column
    )
    USING p_trans_no, btrim(p_prod_code);
  END IF;
END;
$$;

COMMENT ON FUNCTION public.change_sale_status(uuid, text, text) IS
  'Soft-deletes or restores one sale header; sale detail and payment rows are never changed.';
COMMENT ON FUNCTION public.restore_sale_detail(uuid, text, text) IS
  'Restores one sale detail line only for a manager and an active parent sale.';

REVOKE ALL ON FUNCTION public.s4_dev07_require_status_actor(uuid, text)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.change_sale_status(uuid, text, text)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.restore_sale_detail(uuid, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.change_sale_status(uuid, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.restore_sale_detail(uuid, text, text) TO service_role;

NOTIFY pgrst, 'reload schema';
