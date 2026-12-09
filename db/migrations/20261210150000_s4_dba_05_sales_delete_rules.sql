DO $preflight$
DECLARE
    sales_trans_column TEXT;
    salesdetail_trans_column TEXT;
    payment_trans_column TEXT;
    sales_status_column TEXT;
    salesdetail_status_column TEXT;
    payment_status_column TEXT;
    detail_fk_count INTEGER;
    payment_fk_count INTEGER;
BEGIN
    IF to_regclass('public.sales') IS NULL
       OR to_regclass('public.salesdetail') IS NULL
       OR to_regclass('public.payment') IS NULL
       OR to_regclass('public.profiles') IS NULL
       OR to_regclass('public.user_rights') IS NULL
       OR to_regclass('public.rights') IS NULL THEN
        RAISE EXCEPTION
            'S4-DBA-05 requires Sales, SalesDetail, Payment, profile, and rights tables.';
    END IF;

    SELECT column_name INTO sales_trans_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'sales'
      AND column_name IN ('trans_no', 'transno', 'transNo')
    ORDER BY CASE column_name
        WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO salesdetail_trans_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'salesdetail'
      AND column_name IN ('trans_no', 'transno', 'transNo')
    ORDER BY CASE column_name
        WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO payment_trans_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'payment'
      AND column_name IN ('trans_no', 'transno', 'transNo')
    ORDER BY CASE column_name
        WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
    LIMIT 1;

    SELECT column_name INTO sales_status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'sales'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO salesdetail_status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'salesdetail'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    SELECT column_name INTO payment_status_column
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'payment'
      AND column_name IN ('status', 'is_deleted')
    ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
    LIMIT 1;

    IF sales_trans_column IS NULL
       OR salesdetail_trans_column IS NULL
       OR payment_trans_column IS NULL
       OR sales_status_column IS NULL
       OR salesdetail_status_column IS NULL
       OR payment_status_column IS NULL THEN
        RAISE EXCEPTION
            'S4-DBA-05 requires recognized transaction-key and Active/Inactive columns.';
    END IF;

    SELECT COUNT(*)::INTEGER
      INTO detail_fk_count
      FROM pg_constraint AS foreign_key
      JOIN pg_attribute AS child_key
        ON child_key.attrelid = foreign_key.conrelid
       AND child_key.attname = salesdetail_trans_column
       AND child_key.attnum = foreign_key.conkey[1]
      JOIN pg_attribute AS parent_key
        ON parent_key.attrelid = foreign_key.confrelid
       AND parent_key.attname = sales_trans_column
       AND parent_key.attnum = foreign_key.confkey[1]
     WHERE foreign_key.contype = 'f'
       AND foreign_key.conrelid = 'public.salesdetail'::REGCLASS
       AND foreign_key.confrelid = 'public.sales'::REGCLASS
       AND cardinality(foreign_key.conkey) = 1
       AND cardinality(foreign_key.confkey) = 1
       AND foreign_key.confdeltype IN ('a', 'r')
       AND foreign_key.convalidated
       AND NOT foreign_key.condeferrable;

    SELECT COUNT(*)::INTEGER
      INTO payment_fk_count
      FROM pg_constraint AS foreign_key
      JOIN pg_attribute AS child_key
        ON child_key.attrelid = foreign_key.conrelid
       AND child_key.attname = payment_trans_column
       AND child_key.attnum = foreign_key.conkey[1]
      JOIN pg_attribute AS parent_key
        ON parent_key.attrelid = foreign_key.confrelid
       AND parent_key.attname = sales_trans_column
       AND parent_key.attnum = foreign_key.confkey[1]
     WHERE foreign_key.contype = 'f'
       AND foreign_key.conrelid = 'public.payment'::REGCLASS
       AND foreign_key.confrelid = 'public.sales'::REGCLASS
       AND cardinality(foreign_key.conkey) = 1
       AND cardinality(foreign_key.confkey) = 1
       AND foreign_key.confdeltype IN ('a', 'r')
       AND foreign_key.convalidated
       AND NOT foreign_key.condeferrable;

    IF detail_fk_count <> 1 OR payment_fk_count <> 1 THEN
        RAISE EXCEPTION
            'S4-DBA-05 requires validated, non-cascading Sales foreign keys for SalesDetail and Payment.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM information_schema.columns AS status_column
        JOIN information_schema.columns AS deleted_column
          ON deleted_column.table_schema = status_column.table_schema
         AND deleted_column.table_name = status_column.table_name
         AND deleted_column.column_name = 'is_deleted'
        WHERE status_column.table_schema = 'public'
          AND status_column.table_name IN ('sales', 'salesdetail', 'payment')
          AND status_column.column_name = 'status'
    ) THEN
        RAISE EXCEPTION
            'S4-DBA-05 does not support conflicting dual status and is_deleted columns on Sales tables.';
    END IF;
END;
$preflight$;

ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.salesdetail ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.s4_dba05_effective_status(p_row JSONB)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
PARALLEL SAFE
SET search_path = pg_catalog
AS $function$
    SELECT UPPER(COALESCE(
        NULLIF(p_row ->> 'status', ''),
        CASE
            WHEN COALESCE((p_row ->> 'is_deleted')::BOOLEAN, FALSE)
                THEN 'INACTIVE'
            ELSE 'ACTIVE'
        END
    ));
$function$;

CREATE OR REPLACE FUNCTION public.s4_dba05_guard_lifecycle()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $function$
DECLARE
    old_row JSONB := to_jsonb(OLD);
    new_row JSONB := to_jsonb(NEW);
    old_status TEXT;
    new_status TEXT;
    parent_key TEXT;
    parent_status TEXT;
    active_child_count BIGINT;
BEGIN
    old_status := public.s4_dba05_effective_status(old_row);
    new_status := public.s4_dba05_effective_status(new_row);

    IF TG_TABLE_NAME = 'sales'
       AND old_status = 'ACTIVE'
       AND new_status = 'INACTIVE' THEN
        parent_key := COALESCE(
            old_row ->> 'trans_no',
            old_row ->> 'transno',
            old_row ->> 'transNo'
        );

        SELECT COUNT(*)
          INTO active_child_count
          FROM (
              SELECT 1
                FROM public.salesdetail AS detail
               WHERE COALESCE(
                         to_jsonb(detail) ->> 'trans_no',
                         to_jsonb(detail) ->> 'transno',
                         to_jsonb(detail) ->> 'transNo'
                     ) = parent_key
                 AND public.s4_dba05_effective_status(to_jsonb(detail)) = 'ACTIVE'
              UNION ALL
              SELECT 1
                FROM public.payment AS payment
               WHERE COALESCE(
                         to_jsonb(payment) ->> 'trans_no',
                         to_jsonb(payment) ->> 'transno',
                         to_jsonb(payment) ->> 'transNo'
                     ) = parent_key
                 AND public.s4_dba05_effective_status(to_jsonb(payment)) = 'ACTIVE'
          ) AS active_children;

        IF active_child_count > 0 THEN
            RAISE EXCEPTION USING
                ERRCODE = 'P0001',
                MESSAGE = format(
                    'Cannot delete sales row: %s active related record(s) still exist.',
                    active_child_count
                );
        END IF;
    ELSIF old_status = 'INACTIVE' AND new_status = 'ACTIVE' THEN
        IF TG_TABLE_NAME = 'sales' THEN
            parent_key := COALESCE(
                new_row ->> 'cust_no',
                new_row ->> 'custno',
                new_row ->> 'custNo'
            );
            IF parent_key IS NOT NULL THEN
                SELECT public.s4_dba05_effective_status(to_jsonb(customer))
                  INTO parent_status
                  FROM public.customer AS customer
                 WHERE COALESCE(
                           to_jsonb(customer) ->> 'cust_no',
                           to_jsonb(customer) ->> 'custno',
                           to_jsonb(customer) ->> 'custNo'
                       ) = parent_key;

                IF parent_status IS DISTINCT FROM 'ACTIVE' THEN
                    RAISE EXCEPTION USING
                        ERRCODE = 'P0403',
                        MESSAGE = format(
                            'Cannot restore sales row while customer %s is inactive or missing.',
                            parent_key
                        );
                END IF;
            END IF;
        ELSIF TG_TABLE_NAME = 'salesdetail' THEN
            parent_key := COALESCE(
                new_row ->> 'trans_no',
                new_row ->> 'transno',
                new_row ->> 'transNo'
            );
            SELECT public.s4_dba05_effective_status(to_jsonb(sales))
              INTO parent_status
              FROM public.sales AS sales
             WHERE COALESCE(
                       to_jsonb(sales) ->> 'trans_no',
                       to_jsonb(sales) ->> 'transno',
                       to_jsonb(sales) ->> 'transNo'
                   ) = parent_key;

            IF parent_status IS DISTINCT FROM 'ACTIVE' THEN
                RAISE EXCEPTION USING
                    ERRCODE = 'P0403',
                    MESSAGE = format(
                        'Cannot restore sales-detail row while sale %s is inactive or missing.',
                        parent_key
                    );
            END IF;

            parent_key := COALESCE(
                new_row ->> 'prod_code',
                new_row ->> 'prodcode',
                new_row ->> 'prodCode'
            );
            SELECT public.s4_dba05_effective_status(to_jsonb(product))
              INTO parent_status
              FROM public.product AS product
             WHERE COALESCE(
                       to_jsonb(product) ->> 'prod_code',
                       to_jsonb(product) ->> 'prodcode',
                       to_jsonb(product) ->> 'prodCode'
                   ) = parent_key;

            IF parent_status IS DISTINCT FROM 'ACTIVE' THEN
                RAISE EXCEPTION USING
                    ERRCODE = 'P0403',
                    MESSAGE = format(
                        'Cannot restore sales-detail row while product %s is inactive or missing.',
                        parent_key
                    );
            END IF;
        ELSIF TG_TABLE_NAME = 'payment' THEN
            parent_key := COALESCE(
                new_row ->> 'trans_no',
                new_row ->> 'transno',
                new_row ->> 'transNo'
            );
            IF parent_key IS NOT NULL THEN
                SELECT public.s4_dba05_effective_status(to_jsonb(sales))
                  INTO parent_status
                  FROM public.sales AS sales
                 WHERE COALESCE(
                           to_jsonb(sales) ->> 'trans_no',
                           to_jsonb(sales) ->> 'transno',
                           to_jsonb(sales) ->> 'transNo'
                       ) = parent_key;

                IF parent_status IS DISTINCT FROM 'ACTIVE' THEN
                    RAISE EXCEPTION USING
                        ERRCODE = 'P0403',
                        MESSAGE = format(
                            'Cannot restore payment row while sale %s is inactive or missing.',
                            parent_key
                        );
                END IF;
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS s4_dba05_lifecycle_guard ON public.sales;
CREATE TRIGGER s4_dba05_lifecycle_guard
    BEFORE UPDATE ON public.sales
    FOR EACH ROW EXECUTE FUNCTION public.s4_dba05_guard_lifecycle();

DROP TRIGGER IF EXISTS s4_dba05_lifecycle_guard ON public.salesdetail;
CREATE TRIGGER s4_dba05_lifecycle_guard
    BEFORE UPDATE ON public.salesdetail
    FOR EACH ROW EXECUTE FUNCTION public.s4_dba05_guard_lifecycle();

DROP TRIGGER IF EXISTS s4_dba05_lifecycle_guard ON public.payment;
CREATE TRIGGER s4_dba05_lifecycle_guard
    BEFORE UPDATE ON public.payment
    FOR EACH ROW EXECUTE FUNCTION public.s4_dba05_guard_lifecycle();

CREATE OR REPLACE FUNCTION public.s4_dba05_block_hard_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $function$
BEGIN
    RAISE EXCEPTION USING
        ERRCODE = '42501',
        MESSAGE = format(
            'Hard delete/truncate not allowed on %s. Use the supported soft-delete operation.',
            TG_TABLE_NAME
        );
END;
$function$;

DO $hard_delete_guards$
DECLARE
    table_record RECORD;
    table_oid REGCLASS;
BEGIN
    FOR table_record IN
        SELECT unnest(ARRAY['sales', 'salesdetail', 'payment']) AS table_name
    LOOP
        table_oid := to_regclass(format('public.%I', table_record.table_name));

        IF NOT EXISTS (
            SELECT 1
              FROM pg_trigger AS trigger_row
             WHERE trigger_row.tgrelid = table_oid
               AND NOT trigger_row.tgisinternal
               AND (trigger_row.tgtype & 2) = 2
               AND (trigger_row.tgtype & 8) = 8
        ) THEN
            EXECUTE format(
                'CREATE TRIGGER s4_dba05_block_hard_delete
                   BEFORE DELETE ON public.%I
                   FOR EACH STATEMENT
                   EXECUTE FUNCTION public.s4_dba05_block_hard_delete()',
                table_record.table_name
            );
        END IF;

        IF NOT EXISTS (
            SELECT 1
              FROM pg_trigger AS trigger_row
             WHERE trigger_row.tgrelid = table_oid
               AND NOT trigger_row.tgisinternal
               AND (trigger_row.tgtype & 2) = 2
               AND (trigger_row.tgtype & 32) = 32
        ) THEN
            EXECUTE format(
                'CREATE TRIGGER s4_dba05_block_truncate
                   BEFORE TRUNCATE ON public.%I
                   FOR EACH STATEMENT
                   EXECUTE FUNCTION public.s4_dba05_block_hard_delete()',
                table_record.table_name
            );
        END IF;
    END LOOP;
END;
$hard_delete_guards$;

CREATE OR REPLACE FUNCTION public.change_sale_status(
    p_actor_id UUID,
    p_trans_no TEXT,
    p_operation TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $function$
DECLARE
    actor_role TEXT;
    trans_column TEXT;
    status_column TEXT;
    target_status TEXT;
    affected_rows BIGINT;
BEGIN
    SELECT profile.role
      INTO actor_role
      FROM public.profiles AS profile
     WHERE profile.id = p_actor_id
       AND profile.is_blocked IS FALSE
       AND profile.approval_status IN ('active', 'approved');

    IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
        RAISE EXCEPTION 'Invalid sales action actor.';
    END IF;

    IF p_trans_no IS NULL
       OR BTRIM(p_trans_no) = ''
       OR LENGTH(BTRIM(p_trans_no)) > 10
       OR p_operation IS NULL
       OR p_operation NOT IN ('delete', 'restore') THEN
        RAISE EXCEPTION 'Invalid sales status action.';
    END IF;

    IF p_operation = 'restore' AND actor_role NOT IN ('admin', 'superadmin') THEN
        RAISE EXCEPTION 'Only managers can restore sales.';
    END IF;

    IF p_operation = 'delete'
       AND actor_role = 'user'
       AND NOT EXISTS (
           SELECT 1
             FROM public.user_rights AS user_right
             JOIN public.rights AS right_row
               ON right_row.id = user_right.right_id
            WHERE user_right.user_id = p_actor_id
              AND right_row.code = 'SALES_SALE_DELETE'
       ) THEN
        RAISE EXCEPTION 'Sale delete permission required.';
    END IF;

    SELECT column_name
      INTO trans_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'sales'
       AND column_name IN ('trans_no', 'transno', 'transNo')
     ORDER BY CASE column_name
         WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
     LIMIT 1;

    SELECT column_name
      INTO status_column
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'sales'
       AND column_name IN ('status', 'is_deleted')
     ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
     LIMIT 1;

    IF trans_column IS NULL OR status_column IS NULL THEN
        RAISE EXCEPTION 'Unsupported public.sales schema for soft delete and restore.';
    END IF;

    target_status := CASE WHEN p_operation = 'delete' THEN 'Inactive' ELSE 'Active' END;
    PERFORM set_config('app.current_user', p_actor_id::TEXT, TRUE);
    IF status_column = 'status' THEN
        EXECUTE format(
            'UPDATE public.sales
                SET %I = $1
              WHERE %I = $2
                AND %I = $3',
            status_column,
            trans_column,
            status_column
        )
        USING
            target_status,
            BTRIM(p_trans_no),
            CASE WHEN p_operation = 'delete' THEN 'Active' ELSE 'Inactive' END;
    ELSE
        EXECUTE format(
            'UPDATE public.sales
                SET %I = $1
              WHERE %I = $2
                AND %I = $3',
            status_column,
            trans_column,
            status_column
        )
        USING
            p_operation = 'delete',
            BTRIM(p_trans_no),
            p_operation = 'restore';
    END IF;

    GET DIAGNOSTICS affected_rows = ROW_COUNT;
    IF affected_rows <> 1 THEN
        RAISE EXCEPTION 'Sale not found or status already changed.';
    END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.s4_dba05_block_hard_delete() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.s4_dba05_effective_status(JSONB) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.s4_dba05_guard_lifecycle() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.change_sale_status(UUID, TEXT, TEXT)
FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.change_sale_status(UUID, TEXT, TEXT)
TO service_role;

DO $privileges$
DECLARE
    application_role TEXT;
BEGIN
    FOREACH application_role IN ARRAY ARRAY['anon', 'authenticated', 'service_role'] LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = application_role) THEN
            EXECUTE format(
                'REVOKE DELETE, TRUNCATE ON TABLE public.sales, public.salesdetail, public.payment FROM %I',
                application_role
            );
        END IF;
    END LOOP;
    REVOKE DELETE, TRUNCATE ON TABLE public.sales, public.salesdetail, public.payment
    FROM PUBLIC;
END;
$privileges$;

COMMENT ON FUNCTION public.change_sale_status(UUID, TEXT, TEXT) IS
    'Server-only Sales soft delete/restore. Only the sale header changes; detail and payment rows retain their status and remain linked.';
COMMENT ON FUNCTION public.s4_dba05_block_hard_delete() IS
    'Rejects physical deletes and truncates from Sales, SalesDetail, and Payment to preserve transaction history.';
COMMENT ON FUNCTION public.s4_dba05_guard_lifecycle() IS
    'Requires active SalesDetail and Payment rows to be soft-deleted before their Sale, and restores related records only after their parent is active.';

NOTIFY pgrst, 'reload schema';
