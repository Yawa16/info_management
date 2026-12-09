DO $verify$
DECLARE
    missing_relations TEXT[];
    rls_disabled_relations TEXT[];
    missing_views TEXT[];
    insecure_views TEXT[];
    missing_indexes TEXT[];
    audit_function_volatility "char";
    audit_function_security_definer BOOLEAN;
    audit_function_result TEXT;
    sale_status_security_definer BOOLEAN;
BEGIN
    SELECT array_agg(required.name ORDER BY required.name)
      INTO missing_relations
      FROM unnest(ARRAY[
          'app_user',
          'audit_log',
          'customer',
          'customer_product_pricehist',
          'department',
          'employee',
          'job',
          'jobhistory',
          'module',
          'payment',
          'password_reset_token',
          'pricehist',
          'product',
          'profiles',
          'rights',
          'role',
          'sales',
          'salesdetail',
          'user_permission',
          'user_rights'
      ]) AS required(name)
     WHERE to_regclass(format('public.%I', required.name)) IS NULL;

    IF COALESCE(array_length(missing_relations, 1), 0) > 0 THEN
        RAISE EXCEPTION 'Missing required public relations: %',
            array_to_string(missing_relations, ', ');
    END IF;

    SELECT array_agg(relation.relname ORDER BY relation.relname)
      INTO rls_disabled_relations
      FROM pg_class AS relation
      JOIN pg_namespace AS schema ON schema.oid = relation.relnamespace
     WHERE schema.nspname = 'public'
       AND relation.relkind IN ('r', 'p')
       AND relation.relname = ANY(ARRAY[
           'app_user',
           'audit_log',
           'customer',
            'customer_product_pricehist',
           'department',
           'employee',
           'job',
           'jobhistory',
           'module',
           'payment',
           'password_reset_token',
           'pricehist',
           'product',
           'profiles',
           'rights',
           'role',
           'sales',
           'salesdetail',
           'user_permission',
           'user_rights'
       ])
       AND relation.relrowsecurity IS NOT TRUE;

    IF COALESCE(array_length(rls_disabled_relations, 1), 0) > 0 THEN
        RAISE EXCEPTION 'RLS is disabled on required public tables: %',
            array_to_string(rls_disabled_relations, ', ');
    END IF;

    SELECT array_agg(required.name ORDER BY required.name)
      INTO missing_views
      FROM unnest(ARRAY[
          'v_product_current_price',
          'v_saleline',
          'v_sale_balance',
          'v_report_sale_totals',
          'v_report_product_master_list',
          'v_report_active_employees',
          'v_report_all_employees',
          'v_report_employee_job_history'
      ]) AS required(name)
     WHERE NOT EXISTS (
         SELECT 1
         FROM pg_class AS relation
         JOIN pg_namespace AS schema ON schema.oid = relation.relnamespace
         WHERE schema.nspname = 'public'
           AND relation.relname = required.name
           AND relation.relkind = 'v'
     );

    IF COALESCE(array_length(missing_views, 1), 0) > 0 THEN
        RAISE EXCEPTION 'Missing required database views: %',
            array_to_string(missing_views, ', ');
    END IF;

    SELECT array_agg(required.name ORDER BY required.name)
      INTO insecure_views
      FROM unnest(ARRAY[
          'v_product_current_price',
          'v_saleline',
          'v_sale_balance',
          'v_report_sale_totals',
          'v_report_product_master_list',
          'v_report_active_employees',
          'v_report_all_employees',
          'v_report_employee_job_history'
      ]) AS required(name)
      JOIN pg_class AS relation
        ON relation.oid = to_regclass(format('public.%I', required.name))
     WHERE NOT COALESCE(relation.reloptions, ARRAY[]::TEXT[])
             @> ARRAY['security_invoker=true', 'security_barrier=true']::TEXT[];

    IF COALESCE(array_length(insecure_views, 1), 0) > 0 THEN
        RAISE EXCEPTION 'Views must preserve invoker RLS and security barriers: %',
            array_to_string(insecure_views, ', ');
    END IF;

    SELECT array_agg(
               format('%s(%s)', required.table_name, required.column_label)
               ORDER BY required.table_name
           )
      INTO missing_indexes
      FROM (VALUES
          ('audit_log', 'occurred_at', ARRAY['occurred_at']::TEXT[], FALSE),
          ('payment', 'sale number', ARRAY['trans_no', 'transno', 'transNo']::TEXT[], FALSE),
          ('pricehist', 'product code', ARRAY['prod_code', 'prodcode', 'prodCode']::TEXT[], TRUE),
          ('salesdetail', 'sale number', ARRAY['trans_no', 'transno', 'transNo']::TEXT[], FALSE)
      ) AS required(table_name, column_label, column_candidates, allow_active_partial)
     WHERE NOT EXISTS (
         SELECT 1
         FROM pg_index AS index_row
         JOIN pg_class AS table_row ON table_row.oid = index_row.indrelid
         JOIN pg_attribute AS indexed_column
           ON indexed_column.attrelid = table_row.oid
          AND indexed_column.attnum = index_row.indkey[0]
         WHERE table_row.oid = to_regclass(format('public.%I', required.table_name))
           AND index_row.indisvalid
           AND index_row.indisready
           AND (
               index_row.indpred IS NULL
               OR (
                   required.allow_active_partial
                   AND COALESCE(
                       LOWER(pg_get_expr(index_row.indpred, index_row.indrelid)),
                       ''
                   ) LIKE '%active%'
               )
           )
           AND indexed_column.attname = ANY(required.column_candidates)
     );

    IF COALESCE(array_length(missing_indexes, 1), 0) > 0 THEN
        RAISE EXCEPTION 'Missing indexes for required query/foreign-key lookups: %',
            array_to_string(missing_indexes, ', ');
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint AS constraint_row
        WHERE constraint_row.contype = 'p'
          AND constraint_row.conrelid = 'public.sales'::REGCLASS
    ) OR NOT EXISTS (
        SELECT 1
        FROM pg_constraint AS constraint_row
        WHERE constraint_row.contype = 'p'
          AND constraint_row.conrelid = 'public.salesdetail'::REGCLASS
    ) OR NOT EXISTS (
        SELECT 1
        FROM pg_constraint AS constraint_row
        WHERE constraint_row.contype = 'p'
          AND constraint_row.conrelid = 'public.payment'::REGCLASS
    ) THEN
        RAISE EXCEPTION 'Sales, SalesDetail, and Payment must retain primary keys.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint AS foreign_key
        WHERE foreign_key.contype = 'f'
          AND foreign_key.conrelid = 'public.salesdetail'::REGCLASS
          AND foreign_key.confrelid = 'public.sales'::REGCLASS
          AND foreign_key.convalidated
          AND foreign_key.confdeltype IN ('a', 'r')
    ) OR NOT EXISTS (
        SELECT 1
        FROM pg_constraint AS foreign_key
        WHERE foreign_key.contype = 'f'
          AND foreign_key.conrelid = 'public.payment'::REGCLASS
          AND foreign_key.confrelid = 'public.sales'::REGCLASS
          AND foreign_key.convalidated
          AND foreign_key.confdeltype IN ('a', 'r')
    ) THEN
        RAISE EXCEPTION 'Sales history foreign keys must be validated and non-cascading.';
    END IF;

    SELECT routine.provolatile,
           routine.prosecdef,
           pg_get_function_result(routine.oid)
      INTO audit_function_volatility,
           audit_function_security_definer,
           audit_function_result
      FROM pg_proc AS routine
      JOIN pg_namespace AS schema ON schema.oid = routine.pronamespace
     WHERE schema.nspname = 'public'
       AND routine.oid = to_regprocedure(
           'public.get_audit_log_filtered(date,date,text,text,text,integer,integer)'
       );

    IF NOT FOUND
       OR audit_function_volatility <> 's'
       OR audit_function_security_definer IS DISTINCT FROM FALSE
       OR audit_function_result ILIKE '%db_user%' THEN
        RAISE EXCEPTION 'Audit query must be STABLE, invoker-secure, and omit db_user.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_policies AS policy
        WHERE policy.schemaname = 'public'
          AND policy.tablename = 'audit_log'
          AND policy.policyname = 'audit_log_active_superadmin_read'
          AND policy.cmd = 'SELECT'
          AND policy.roles @> ARRAY['authenticated']::NAME[]
          AND COALESCE(LOWER(policy.qual), '') LIKE '%superadmin%'
          AND COALESCE(LOWER(policy.qual), '') LIKE '%is_blocked%'
    ) THEN
        RAISE EXCEPTION 'Audit log RLS must restrict reads to active Superadmins.';
    END IF;

    SELECT routine.prosecdef
      INTO sale_status_security_definer
      FROM pg_proc AS routine
      JOIN pg_namespace AS schema ON schema.oid = routine.pronamespace
     WHERE schema.nspname = 'public'
       AND routine.oid = to_regprocedure('public.change_sale_status(uuid,text,text)');

    IF NOT FOUND
       OR sale_status_security_definer IS DISTINCT FROM TRUE
       OR NOT has_function_privilege(
           'service_role',
           'public.change_sale_status(uuid,text,text)',
           'EXECUTE'
       )
       OR has_function_privilege(
           'authenticated',
           'public.change_sale_status(uuid,text,text)',
           'EXECUTE'
       )
       OR has_function_privilege(
           'anon',
           'public.change_sale_status(uuid,text,text)',
           'EXECUTE'
       ) THEN
        RAISE EXCEPTION 'Sales status operation must remain server-only.';
    END IF;

    IF NOT has_function_privilege(
           'authenticated',
           'public.get_audit_log_filtered(date,date,text,text,text,integer,integer)',
           'EXECUTE'
       )
       OR has_function_privilege(
           'anon',
           'public.get_audit_log_filtered(date,date,text,text,text,integer,integer)',
           'EXECUTE'
       )
       OR has_function_privilege(
           'service_role',
           'public.get_audit_log_filtered(date,date,text,text,text,integer,integer)',
           'EXECUTE'
       ) THEN
        RAISE EXCEPTION 'Audit query must retain its authenticated-only grant.';
    END IF;

    RAISE NOTICE 'S4-DBA-06 final schema contract passed.';
END;
$verify$;
