DO $verify$
DECLARE
    checked_table_name TEXT;
    table_row_security BOOLEAN;
    foreign_key_count INTEGER;
    delete_guard_count INTEGER;
    truncate_guard_count INTEGER;
    lifecycle_guard_count INTEGER;
    manager_id UUID;
    unauthorized_user_id UUID;
    trans_column TEXT;
    detail_trans_column TEXT;
    payment_trans_column TEXT;
    sales_status_column TEXT;
    detail_status_column TEXT;
    payment_status_column TEXT;
    detail_product_column TEXT;
    payment_key_column TEXT;
    test_trans_no TEXT;
    sale_state TEXT;
    sale_stamp TEXT;
    detail_rows_before JSONB;
    detail_rows_after JSONB;
    payment_rows_before JSONB;
    payment_rows_after JSONB;
    active_detail_keys TEXT[];
    active_payment_keys TEXT[];
    initial_detail_count BIGINT;
    initial_payment_count BIGINT;
    active_child_count BIGINT;
    detail_count BIGINT;
    payment_count BIGINT;
    rejected BOOLEAN;
    expected_rejection TEXT;
BEGIN
    FOREACH checked_table_name IN ARRAY ARRAY['sales', 'salesdetail', 'payment'] LOOP
        SELECT relation.relrowsecurity
          INTO table_row_security
          FROM pg_class AS relation
          JOIN pg_namespace AS schema ON schema.oid = relation.relnamespace
         WHERE schema.nspname = 'public'
           AND relation.relname = checked_table_name;
        IF table_row_security IS DISTINCT FROM TRUE THEN
            RAISE EXCEPTION 'Row Level Security must remain enabled on public.%.', checked_table_name;
        END IF;
    END LOOP;

    SELECT COUNT(*)::INTEGER
      INTO foreign_key_count
      FROM pg_constraint AS foreign_key
     WHERE foreign_key.contype = 'f'
       AND foreign_key.conrelid IN (
           'public.salesdetail'::REGCLASS,
           'public.payment'::REGCLASS
       )
       AND foreign_key.confrelid = 'public.sales'::REGCLASS
       AND foreign_key.confdeltype IN ('a', 'r')
       AND foreign_key.convalidated
       AND NOT foreign_key.condeferrable;
    IF foreign_key_count <> 2 THEN
        RAISE EXCEPTION 'SalesDetail and Payment must each have a validated non-cascading Sales foreign key.';
    END IF;

    SELECT COUNT(DISTINCT trigger_row.tgrelid)::INTEGER
      INTO delete_guard_count
      FROM pg_trigger AS trigger_row
     WHERE NOT trigger_row.tgisinternal
       AND (trigger_row.tgtype & 2) = 2
       AND (trigger_row.tgtype & 8) = 8
       AND trigger_row.tgrelid IN (
           'public.sales'::REGCLASS,
           'public.salesdetail'::REGCLASS,
           'public.payment'::REGCLASS
       );
    SELECT COUNT(DISTINCT trigger_row.tgrelid)::INTEGER
      INTO truncate_guard_count
      FROM pg_trigger AS trigger_row
     WHERE NOT trigger_row.tgisinternal
       AND (trigger_row.tgtype & 2) = 2
       AND (trigger_row.tgtype & 32) = 32
       AND (trigger_row.tgtype & 1) = 0
       AND trigger_row.tgrelid IN (
           'public.sales'::REGCLASS,
           'public.salesdetail'::REGCLASS,
           'public.payment'::REGCLASS
       );
    SELECT COUNT(DISTINCT trigger_row.tgrelid)::INTEGER
      INTO lifecycle_guard_count
      FROM pg_trigger AS trigger_row
     WHERE NOT trigger_row.tgisinternal
       AND trigger_row.tgname = 's4_dba05_lifecycle_guard'
       AND (trigger_row.tgtype & 2) = 2
       AND (trigger_row.tgtype & 16) = 16
       AND (trigger_row.tgtype & 1) = 1
       AND trigger_row.tgrelid IN (
           'public.sales'::REGCLASS,
           'public.salesdetail'::REGCLASS,
           'public.payment'::REGCLASS
       );
    IF delete_guard_count <> 3
       OR truncate_guard_count <> 3
       OR lifecycle_guard_count <> 3 THEN
        RAISE EXCEPTION 'Sales lifecycle and physical-delete guards are required for all three history tables.';
    END IF;

    IF has_function_privilege(
           'anon',
           'public.change_sale_status(uuid,text,text)',
           'EXECUTE'
       )
       OR has_function_privilege(
           'authenticated',
           'public.change_sale_status(uuid,text,text)',
           'EXECUTE'
       )
       OR NOT has_function_privilege(
           'service_role',
           'public.change_sale_status(uuid,text,text)',
           'EXECUTE'
       ) THEN
        RAISE EXCEPTION 'Only the trusted server role may execute the Sales status operation.';
    END IF;

    IF has_table_privilege('anon', 'public.sales', 'DELETE')
       OR has_table_privilege('authenticated', 'public.sales', 'DELETE')
       OR has_table_privilege('service_role', 'public.sales', 'DELETE')
       OR has_table_privilege('anon', 'public.salesdetail', 'DELETE')
       OR has_table_privilege('authenticated', 'public.salesdetail', 'DELETE')
       OR has_table_privilege('service_role', 'public.salesdetail', 'DELETE')
       OR has_table_privilege('anon', 'public.payment', 'DELETE')
       OR has_table_privilege('authenticated', 'public.payment', 'DELETE')
       OR has_table_privilege('service_role', 'public.payment', 'DELETE') THEN
        RAISE EXCEPTION 'Application roles must not have direct DELETE privileges on Sales history.';
    END IF;

    SELECT column_name INTO trans_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'sales'
       AND column_name IN ('trans_no', 'transno', 'transNo')
     ORDER BY CASE column_name
         WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END
     LIMIT 1;
    SELECT column_name INTO detail_trans_column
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
    SELECT column_name INTO detail_status_column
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
    SELECT column_name INTO detail_product_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'salesdetail'
       AND column_name IN ('prod_code', 'prodcode', 'prodCode')
     ORDER BY CASE column_name
         WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
     LIMIT 1;
    SELECT column_name INTO payment_key_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'payment'
       AND column_name IN ('or_no', 'orno', 'orNo')
     ORDER BY CASE column_name
         WHEN 'or_no' THEN 1 WHEN 'orno' THEN 2 ELSE 3 END
     LIMIT 1;
    IF trans_column IS NULL
       OR detail_trans_column IS NULL
       OR payment_trans_column IS NULL
       OR sales_status_column IS NULL
       OR detail_status_column IS NULL
       OR payment_status_column IS NULL
       OR detail_product_column IS NULL
       OR payment_key_column IS NULL THEN
        RAISE EXCEPTION 'Verification requires supported Sales, SalesDetail, and Payment key columns.';
    END IF;

    SELECT profile.id
      INTO manager_id
      FROM public.profiles AS profile
     WHERE profile.role IN ('admin', 'superadmin')
       AND profile.is_blocked IS FALSE
       AND profile.approval_status IN ('active', 'approved')
     ORDER BY CASE profile.role WHEN 'superadmin' THEN 0 ELSE 1 END, profile.id
     LIMIT 1;

    SELECT profile.id
      INTO unauthorized_user_id
      FROM public.profiles AS profile
     WHERE profile.role = 'user'
       AND profile.is_blocked IS FALSE
       AND profile.approval_status IN ('active', 'approved')
       AND NOT EXISTS (
           SELECT 1
             FROM public.user_rights AS user_right
             JOIN public.rights AS right_row
               ON right_row.id = user_right.right_id
            WHERE user_right.user_id = profile.id
              AND right_row.code = 'SALES_SALE_DELETE'
       )
     ORDER BY profile.id
     LIMIT 1;

    IF manager_id IS NULL THEN
        RAISE EXCEPTION 'Verification requires an active admin or Superadmin profile.';
    END IF;
    IF unauthorized_user_id IS NULL THEN
        RAISE EXCEPTION 'Verification requires an active user without SALES_SALE_DELETE.';
    END IF;

    EXECUTE format(
        'SELECT to_jsonb(sale)->>%L
           FROM public.sales AS sale
          WHERE upper(COALESCE(
                    NULLIF(to_jsonb(sale)->>''status'', ''''),
                    CASE WHEN COALESCE((to_jsonb(sale)->>''is_deleted'')::BOOLEAN, FALSE)
                         THEN ''Inactive'' ELSE ''Active'' END
                )) = ''ACTIVE''
            AND EXISTS (
                SELECT 1 FROM public.salesdetail AS detail
                 WHERE detail.%I = sale.%I
                   AND upper(COALESCE(
                       NULLIF(to_jsonb(detail)->>''status'', ''''),
                       CASE WHEN COALESCE((to_jsonb(detail)->>''is_deleted'')::BOOLEAN, FALSE)
                            THEN ''Inactive'' ELSE ''Active'' END
                   )) = ''ACTIVE''
            )
            AND EXISTS (
                SELECT 1 FROM public.payment AS payment
                 WHERE payment.%I = sale.%I
                   AND upper(COALESCE(
                       NULLIF(to_jsonb(payment)->>''status'', ''''),
                       CASE WHEN COALESCE((to_jsonb(payment)->>''is_deleted'')::BOOLEAN, FALSE)
                            THEN ''Inactive'' ELSE ''Active'' END
                   )) = ''ACTIVE''
            )
            AND EXISTS (
                SELECT 1 FROM public.customer AS customer
                 WHERE COALESCE(
                           to_jsonb(customer)->>''cust_no'',
                           to_jsonb(customer)->>''custno'',
                           to_jsonb(customer)->>''custNo''
                       ) = COALESCE(
                           to_jsonb(sale)->>''cust_no'',
                           to_jsonb(sale)->>''custno'',
                           to_jsonb(sale)->>''custNo''
                       )
                   AND upper(COALESCE(
                       NULLIF(to_jsonb(customer)->>''status'', ''''),
                       CASE WHEN COALESCE((to_jsonb(customer)->>''is_deleted'')::BOOLEAN, FALSE)
                            THEN ''Inactive'' ELSE ''Active'' END
                   )) = ''ACTIVE''
            )
          ORDER BY to_jsonb(sale)->>%L
          LIMIT 1',
        trans_column,
        detail_trans_column,
        trans_column,
        payment_trans_column,
        trans_column,
        trans_column
    )
    INTO test_trans_no;

    IF test_trans_no IS NULL THEN
        RAISE EXCEPTION 'Development data requires an active sale with linked detail and payment rows.';
    END IF;

    EXECUTE format(
        'SELECT COUNT(*) FROM public.salesdetail WHERE %I::TEXT = $1',
        detail_trans_column
    )
    INTO initial_detail_count
    USING test_trans_no;
    EXECUTE format(
        'SELECT COUNT(*) FROM public.payment WHERE %I::TEXT = $1',
        payment_trans_column
    )
    INTO initial_payment_count
    USING test_trans_no;

    EXECUTE format(
        'SELECT array_agg(to_jsonb(detail)->>%L ORDER BY to_jsonb(detail)->>%L)
           FROM public.salesdetail AS detail
          WHERE detail.%I::TEXT = $1
            AND public.s4_dba05_effective_status(to_jsonb(detail)) = ''ACTIVE''',
        detail_product_column,
        detail_product_column,
        detail_trans_column
    )
    INTO active_detail_keys
    USING test_trans_no;
    EXECUTE format(
        'SELECT array_agg(to_jsonb(payment)->>%L ORDER BY to_jsonb(payment)->>%L)
           FROM public.payment AS payment
          WHERE payment.%I::TEXT = $1
            AND public.s4_dba05_effective_status(to_jsonb(payment)) = ''ACTIVE''',
        payment_key_column,
        payment_key_column,
        payment_trans_column
    )
    INTO active_payment_keys
    USING test_trans_no;

    IF initial_detail_count = 0
       OR initial_payment_count = 0
       OR COALESCE(cardinality(active_detail_keys), 0) = 0
       OR COALESCE(cardinality(active_payment_keys), 0) = 0 THEN
        RAISE EXCEPTION 'The chosen sale requires active linked detail and payment records.';
    END IF;

    rejected := FALSE;
    BEGIN
        PERFORM public.change_sale_status(manager_id, test_trans_no, 'delete');
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM NOT LIKE 'Cannot delete sales row:% active related record(s) still exist.' THEN
                RAISE;
            END IF;
            rejected := TRUE;
    END;
    IF NOT rejected THEN
        RAISE EXCEPTION 'A sale with active detail or payment rows was allowed to be deleted.';
    END IF;

    rejected := FALSE;
    BEGIN
        PERFORM public.change_sale_status(
            unauthorized_user_id,
            test_trans_no,
            'delete'
        );
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM <> 'Sale delete permission required.' THEN
                RAISE;
            END IF;
            rejected := TRUE;
    END;
    IF NOT rejected THEN
        RAISE EXCEPTION 'A user without SALES_SALE_DELETE was able to delete a sale.';
    END IF;

    rejected := FALSE;
    BEGIN
        PERFORM public.change_sale_status(
            unauthorized_user_id,
            test_trans_no,
            'restore'
        );
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM <> 'Only managers can restore sales.' THEN
                RAISE;
            END IF;
            rejected := TRUE;
    END;
    IF NOT rejected THEN
        RAISE EXCEPTION 'A regular user was able to restore a sale.';
    END IF;

    IF detail_status_column = 'status' THEN
        EXECUTE format(
            'UPDATE public.salesdetail
                SET %I = ''Inactive''
              WHERE %I::TEXT = $1
                AND public.s4_dba05_effective_status(to_jsonb(salesdetail)) = ''ACTIVE''',
            detail_status_column,
            detail_trans_column
        )
        USING test_trans_no;
    ELSE
        EXECUTE format(
            'UPDATE public.salesdetail
                SET %I = TRUE
              WHERE %I::TEXT = $1
                AND public.s4_dba05_effective_status(to_jsonb(salesdetail)) = ''ACTIVE''',
            detail_status_column,
            detail_trans_column
        )
        USING test_trans_no;
    END IF;

    IF payment_status_column = 'status' THEN
        EXECUTE format(
            'UPDATE public.payment
                SET %I = ''Inactive''
              WHERE %I::TEXT = $1
                AND public.s4_dba05_effective_status(to_jsonb(payment)) = ''ACTIVE''',
            payment_status_column,
            payment_trans_column
        )
        USING test_trans_no;
    ELSE
        EXECUTE format(
            'UPDATE public.payment
                SET %I = TRUE
              WHERE %I::TEXT = $1
                AND public.s4_dba05_effective_status(to_jsonb(payment)) = ''ACTIVE''',
            payment_status_column,
            payment_trans_column
        )
        USING test_trans_no;
    END IF;

    EXECUTE format(
        'SELECT COALESCE(jsonb_agg(to_jsonb(detail) ORDER BY to_jsonb(detail)::TEXT), ''[]''::JSONB)
           FROM public.salesdetail AS detail WHERE %I::TEXT = $1',
        detail_trans_column
    )
    INTO detail_rows_before
    USING test_trans_no;
    EXECUTE format(
        'SELECT COALESCE(jsonb_agg(to_jsonb(payment) ORDER BY to_jsonb(payment)::TEXT), ''[]''::JSONB)
           FROM public.payment AS payment WHERE %I::TEXT = $1',
        payment_trans_column
    )
    INTO payment_rows_before
    USING test_trans_no;

    EXECUTE format(
        'SELECT COUNT(*) FROM public.salesdetail
          WHERE %I::TEXT = $1
            AND public.s4_dba05_effective_status(to_jsonb(salesdetail)) = ''ACTIVE''',
        detail_trans_column
    )
    INTO active_child_count
    USING test_trans_no;
    IF active_child_count <> 0 THEN
        RAISE EXCEPTION 'Active SalesDetail rows must be soft-deleted before the Sale.';
    END IF;
    EXECUTE format(
        'SELECT COUNT(*) FROM public.payment
          WHERE %I::TEXT = $1
            AND public.s4_dba05_effective_status(to_jsonb(payment)) = ''ACTIVE''',
        payment_trans_column
    )
    INTO active_child_count
    USING test_trans_no;
    IF active_child_count <> 0 THEN
        RAISE EXCEPTION 'Active Payments must be soft-deleted before the Sale.';
    END IF;

    PERFORM public.change_sale_status(manager_id, test_trans_no, 'delete');

    EXECUTE format(
        'SELECT upper(COALESCE(
                    NULLIF(to_jsonb(sale)->>''status'', ''''),
                    CASE WHEN COALESCE((to_jsonb(sale)->>''is_deleted'')::BOOLEAN, FALSE)
                         THEN ''Inactive'' ELSE ''Active'' END
                )),
                to_jsonb(sale)->>''stamp''
           FROM public.sales AS sale
          WHERE %I::TEXT = $1',
        trans_column
    )
    INTO sale_state, sale_stamp
    USING test_trans_no;
    IF sale_state IS DISTINCT FROM 'INACTIVE'
       OR sale_stamp NOT ILIKE 'DELETED %' THEN
        RAISE EXCEPTION 'Sale soft delete did not mark and audit the sale header as deleted.';
    END IF;

    EXECUTE format(
        'SELECT COALESCE(jsonb_agg(to_jsonb(detail) ORDER BY to_jsonb(detail)::TEXT), ''[]''::JSONB)
           FROM public.salesdetail AS detail WHERE %I::TEXT = $1',
        detail_trans_column
    )
    INTO detail_rows_after
    USING test_trans_no;
    EXECUTE format(
        'SELECT COALESCE(jsonb_agg(to_jsonb(payment) ORDER BY to_jsonb(payment)::TEXT), ''[]''::JSONB)
           FROM public.payment AS payment WHERE %I::TEXT = $1',
        payment_trans_column
    )
    INTO payment_rows_after
    USING test_trans_no;
    EXECUTE format(
        'SELECT COUNT(*) FROM public.salesdetail WHERE %I::TEXT = $1',
        detail_trans_column
    )
    INTO detail_count
    USING test_trans_no;
    EXECUTE format(
        'SELECT COUNT(*) FROM public.payment WHERE %I::TEXT = $1',
        payment_trans_column
    )
    INTO payment_count
    USING test_trans_no;
    IF detail_rows_after IS DISTINCT FROM detail_rows_before
       OR payment_rows_after IS DISTINCT FROM payment_rows_before
       OR detail_count <> initial_detail_count
       OR payment_count <> initial_payment_count THEN
        RAISE EXCEPTION 'Soft-deleting a sale changed or removed its linked detail/payment history.';
    END IF;

    rejected := FALSE;
    BEGIN
        IF detail_status_column = 'status' THEN
            EXECUTE format(
                'UPDATE public.salesdetail SET %I = ''Active''
                  WHERE %I::TEXT = $1 AND %I::TEXT = $2',
                detail_status_column,
                detail_trans_column,
                detail_product_column
            )
            USING test_trans_no, active_detail_keys[1];
        ELSE
            EXECUTE format(
                'UPDATE public.salesdetail SET %I = FALSE
                  WHERE %I::TEXT = $1 AND %I::TEXT = $2',
                detail_status_column,
                detail_trans_column,
                detail_product_column
            )
            USING test_trans_no, active_detail_keys[1];
        END IF;
    EXCEPTION
        WHEN SQLSTATE 'P0403' THEN
            rejected := TRUE;
    END;
    IF NOT rejected THEN
        RAISE EXCEPTION 'An inactive Sale allowed its detail line to be restored.';
    END IF;

    rejected := FALSE;
    BEGIN
        IF payment_status_column = 'status' THEN
            EXECUTE format(
                'UPDATE public.payment SET %I = ''Active''
                  WHERE %I::TEXT = $1 AND %I::TEXT = $2',
                payment_status_column,
                payment_trans_column,
                payment_key_column
            )
            USING test_trans_no, active_payment_keys[1];
        ELSE
            EXECUTE format(
                'UPDATE public.payment SET %I = FALSE
                  WHERE %I::TEXT = $1 AND %I::TEXT = $2',
                payment_status_column,
                payment_trans_column,
                payment_key_column
            )
            USING test_trans_no, active_payment_keys[1];
        END IF;
    EXCEPTION
        WHEN SQLSTATE 'P0403' THEN
            rejected := TRUE;
    END;
    IF NOT rejected THEN
        RAISE EXCEPTION 'An inactive Sale allowed its payment to be restored.';
    END IF;

    PERFORM public.change_sale_status(manager_id, test_trans_no, 'restore');
    EXECUTE format(
        'SELECT upper(COALESCE(
                    NULLIF(to_jsonb(sale)->>''status'', ''''),
                    CASE WHEN COALESCE((to_jsonb(sale)->>''is_deleted'')::BOOLEAN, FALSE)
                         THEN ''Inactive'' ELSE ''Active'' END
                )),
                to_jsonb(sale)->>''stamp''
           FROM public.sales AS sale
          WHERE %I::TEXT = $1',
        trans_column
    )
    INTO sale_state, sale_stamp
    USING test_trans_no;
    IF sale_state IS DISTINCT FROM 'ACTIVE'
       OR sale_stamp NOT ILIKE 'RESTORED %' THEN
        RAISE EXCEPTION 'Sale restore did not reactivate and audit the sale header.';
    END IF;

    EXECUTE format(
        'SELECT COALESCE(jsonb_agg(to_jsonb(detail) ORDER BY to_jsonb(detail)::TEXT), ''[]''::JSONB)
           FROM public.salesdetail AS detail WHERE %I::TEXT = $1',
        detail_trans_column
    )
    INTO detail_rows_after
    USING test_trans_no;
    EXECUTE format(
        'SELECT COALESCE(jsonb_agg(to_jsonb(payment) ORDER BY to_jsonb(payment)::TEXT), ''[]''::JSONB)
           FROM public.payment AS payment WHERE %I::TEXT = $1',
        payment_trans_column
    )
    INTO payment_rows_after
    USING test_trans_no;
    IF detail_rows_after IS DISTINCT FROM detail_rows_before
       OR payment_rows_after IS DISTINCT FROM payment_rows_before THEN
        RAISE EXCEPTION 'Restoring a sale changed the existing detail/payment states.';
    END IF;

    EXECUTE format(
        'SELECT COUNT(*) FROM public.salesdetail
          WHERE %I::TEXT = $1
            AND public.s4_dba05_effective_status(to_jsonb(salesdetail)) = ''ACTIVE''',
        detail_trans_column
    )
    INTO active_child_count
    USING test_trans_no;
    IF active_child_count <> 0 THEN
        RAISE EXCEPTION 'Restoring a Sale must not implicitly restore its inactive detail rows.';
    END IF;
    EXECUTE format(
        'SELECT COUNT(*) FROM public.payment
          WHERE %I::TEXT = $1
            AND public.s4_dba05_effective_status(to_jsonb(payment)) = ''ACTIVE''',
        payment_trans_column
    )
    INTO active_child_count
    USING test_trans_no;
    IF active_child_count <> 0 THEN
        RAISE EXCEPTION 'Restoring a Sale must not implicitly restore its inactive payments.';
    END IF;

    IF detail_status_column = 'status' THEN
        EXECUTE format(
            'UPDATE public.salesdetail SET %I = ''Active''
              WHERE %I::TEXT = $1 AND %I::TEXT = ANY($2)',
            detail_status_column,
            detail_trans_column,
            detail_product_column
        )
        USING test_trans_no, active_detail_keys;
    ELSE
        EXECUTE format(
            'UPDATE public.salesdetail SET %I = FALSE
              WHERE %I::TEXT = $1 AND %I::TEXT = ANY($2)',
            detail_status_column,
            detail_trans_column,
            detail_product_column
        )
        USING test_trans_no, active_detail_keys;
    END IF;

    IF payment_status_column = 'status' THEN
        EXECUTE format(
            'UPDATE public.payment SET %I = ''Active''
              WHERE %I::TEXT = $1 AND %I::TEXT = ANY($2)',
            payment_status_column,
            payment_trans_column,
            payment_key_column
        )
        USING test_trans_no, active_payment_keys;
    ELSE
        EXECUTE format(
            'UPDATE public.payment SET %I = FALSE
              WHERE %I::TEXT = $1 AND %I::TEXT = ANY($2)',
            payment_status_column,
            payment_trans_column,
            payment_key_column
        )
        USING test_trans_no, active_payment_keys;
    END IF;

    EXECUTE format(
        'SELECT COUNT(*) FROM public.salesdetail
          WHERE %I::TEXT = $1
            AND public.s4_dba05_effective_status(to_jsonb(salesdetail)) = ''ACTIVE''',
        detail_trans_column
    )
    INTO active_child_count
    USING test_trans_no;
    IF active_child_count <> cardinality(active_detail_keys) THEN
        RAISE EXCEPTION 'Detail restoration after restoring the Sale did not preserve the original active-line set.';
    END IF;
    EXECUTE format(
        'SELECT COUNT(*) FROM public.payment
          WHERE %I::TEXT = $1
            AND public.s4_dba05_effective_status(to_jsonb(payment)) = ''ACTIVE''',
        payment_trans_column
    )
    INTO active_child_count
    USING test_trans_no;
    IF active_child_count <> cardinality(active_payment_keys) THEN
        RAISE EXCEPTION 'Payment restoration after restoring the Sale did not preserve the original active-payment set.';
    END IF;

    rejected := FALSE;
    BEGIN
        EXECUTE format(
            'DELETE FROM public.sales WHERE %I::TEXT = $1',
            trans_column
        ) USING test_trans_no;
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLERRM NOT LIKE 'Hard delete/truncate not allowed on sales.%'
               AND SQLERRM NOT LIKE 'S2DBA04_PHYSICAL_DELETE_FORBIDDEN:%' THEN
                RAISE;
            END IF;
            rejected := TRUE;
    END;
    IF NOT rejected THEN
        RAISE EXCEPTION 'Physical deletion of a sale was not blocked.';
    END IF;

    rejected := FALSE;
    BEGIN
        EXECUTE format(
            'DELETE FROM public.salesdetail WHERE %I::TEXT = $1',
            detail_trans_column
        ) USING test_trans_no;
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLERRM NOT LIKE 'Hard delete/truncate not allowed on salesdetail.%'
               AND SQLERRM NOT LIKE 'S2DBA04_PHYSICAL_DELETE_FORBIDDEN:%' THEN
                RAISE;
            END IF;
            rejected := TRUE;
    END;
    IF NOT rejected THEN
        RAISE EXCEPTION 'Physical deletion of sale detail history was not blocked.';
    END IF;

    rejected := FALSE;
    BEGIN
        EXECUTE format(
            'DELETE FROM public.payment WHERE %I::TEXT = $1',
            payment_trans_column
        ) USING test_trans_no;
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLERRM NOT LIKE 'Hard delete/truncate not allowed on payment.%'
               AND SQLERRM NOT LIKE 'S2DBA04_PHYSICAL_DELETE_FORBIDDEN:%' THEN
                RAISE;
            END IF;
            rejected := TRUE;
    END;
    IF NOT rejected THEN
        RAISE EXCEPTION 'Physical deletion of payment history was not blocked.';
    END IF;

    rejected := FALSE;
    BEGIN
        EXECUTE 'TRUNCATE TABLE public.payment';
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLERRM NOT LIKE 'Hard delete/truncate not allowed on payment.%'
               AND SQLERRM NOT LIKE 'S2DBA04_PHYSICAL_DELETE_FORBIDDEN:%' THEN
                RAISE;
            END IF;
            rejected := TRUE;
    END;
    IF NOT rejected THEN
        RAISE EXCEPTION 'Truncating payment history was not blocked.';
    END IF;

    RAISE NOTICE
        'S4-DBA-05 verified sale %, % detail rows, and % payment rows; soft delete/restore preserved history.',
        test_trans_no,
        detail_count,
        payment_count;
END;
$verify$;
