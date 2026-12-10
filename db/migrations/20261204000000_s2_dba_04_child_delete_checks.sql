-- Title: S2-DBA-04 customer and product child-record delete/restore checks.
-- The migration runner wraps this forward-only migration in one transaction.

CREATE OR REPLACE FUNCTION public.s2_dba04_effective_status(p_row JSONB)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
PARALLEL SAFE
SET search_path = pg_catalog
AS $$
    SELECT COALESCE(
        p_row ->> 'status',
        CASE
            WHEN COALESCE((p_row ->> 'is_deleted')::BOOLEAN, FALSE)
                THEN 'Inactive'
            ELSE 'Active'
        END
    );
$$;

COMMENT ON FUNCTION public.s2_dba04_effective_status(JSONB) IS
    'Reads canonical status or its legacy is_deleted equivalent from a row JSON value.';

CREATE OR REPLACE FUNCTION public.s2_dba04_enforce_parent_rules()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    old_row JSONB;
    new_row JSONB;
    old_status TEXT;
    new_status TEXT;
    parent_key TEXT;
    parent_status TEXT;
    active_count BIGINT;
BEGIN
    old_row := to_jsonb(OLD);
    new_row := to_jsonb(NEW);
    old_status := public.s2_dba04_effective_status(old_row);
    new_status := public.s2_dba04_effective_status(new_row);

    IF TG_TABLE_NAME = 'customer'
       AND old_status = 'Active'
       AND new_status = 'Inactive' THEN
        parent_key := COALESCE(old_row ->> 'cust_no', old_row ->> 'custno', old_row ->> 'custNo');

        SELECT COUNT(*)
          INTO active_count
          FROM public.sales AS sales
         WHERE COALESCE(
                   to_jsonb(sales) ->> 'cust_no',
                   to_jsonb(sales) ->> 'custno',
                   to_jsonb(sales) ->> 'custNo'
               ) = parent_key
           AND public.s2_dba04_effective_status(to_jsonb(sales)) = 'Active';

        IF active_count > 0 THEN
            RAISE EXCEPTION USING
                ERRCODE = 'P0401',
                MESSAGE = format(
                    'S2DBA04_CUSTOMER_HAS_ACTIVE_SALES: customer %s has %s active sale(s); deactivate those sales before deleting the customer.',
                    parent_key,
                    active_count
                );
        END IF;
    ELSIF TG_TABLE_NAME = 'product'
       AND old_status = 'Active'
       AND new_status = 'Inactive' THEN
        parent_key := COALESCE(old_row ->> 'prod_code', old_row ->> 'prodcode', old_row ->> 'prodCode');

        SELECT COUNT(*)
          INTO active_count
          FROM public.salesdetail AS salesdetail
         WHERE COALESCE(
                   to_jsonb(salesdetail) ->> 'prod_code',
                   to_jsonb(salesdetail) ->> 'prodcode',
                   to_jsonb(salesdetail) ->> 'prodCode'
               ) = parent_key
           AND public.s2_dba04_effective_status(to_jsonb(salesdetail)) = 'Active';

        IF active_count > 0 THEN
            RAISE EXCEPTION USING
                ERRCODE = 'P0402',
                MESSAGE = format(
                    'S2DBA04_PRODUCT_HAS_ACTIVE_LINES: product %s has %s active sales-detail line(s); deactivate those lines before deleting the product.',
                    parent_key,
                    active_count
                );
        END IF;
    ELSIF old_status = 'Inactive' AND new_status = 'Active' THEN
        IF TG_TABLE_NAME = 'sales' THEN
            parent_key := COALESCE(new_row ->> 'cust_no', new_row ->> 'custno', new_row ->> 'custNo');
            IF parent_key IS NOT NULL THEN
                SELECT public.s2_dba04_effective_status(to_jsonb(customer))
                  INTO parent_status
                  FROM public.customer AS customer
                 WHERE COALESCE(
                           to_jsonb(customer) ->> 'cust_no',
                           to_jsonb(customer) ->> 'custno',
                           to_jsonb(customer) ->> 'custNo'
                       ) = parent_key;

                IF parent_status IS DISTINCT FROM 'Active' THEN
                    RAISE EXCEPTION USING
                        ERRCODE = 'P0403',
                        MESSAGE = format(
                            'S2DBA04_INACTIVE_PARENT: cannot restore sales row while customer %s is inactive or missing.',
                            parent_key
                        );
                END IF;
            END IF;
        ELSIF TG_TABLE_NAME = 'salesdetail' THEN
            parent_key := COALESCE(new_row ->> 'trans_no', new_row ->> 'transno', new_row ->> 'transNo');
            SELECT public.s2_dba04_effective_status(to_jsonb(sales))
              INTO parent_status
              FROM public.sales AS sales
             WHERE COALESCE(
                       to_jsonb(sales) ->> 'trans_no',
                       to_jsonb(sales) ->> 'transno',
                       to_jsonb(sales) ->> 'transNo'
                   ) = parent_key;

            IF parent_status IS DISTINCT FROM 'Active' THEN
                RAISE EXCEPTION USING
                    ERRCODE = 'P0403',
                    MESSAGE = format(
                        'S2DBA04_INACTIVE_PARENT: cannot restore sales-detail row while sale %s is inactive or missing.',
                        parent_key
                    );
            END IF;

            parent_key := COALESCE(new_row ->> 'prod_code', new_row ->> 'prodcode', new_row ->> 'prodCode');
            SELECT public.s2_dba04_effective_status(to_jsonb(product))
              INTO parent_status
              FROM public.product AS product
             WHERE COALESCE(
                       to_jsonb(product) ->> 'prod_code',
                       to_jsonb(product) ->> 'prodcode',
                       to_jsonb(product) ->> 'prodCode'
                   ) = parent_key;

            IF parent_status IS DISTINCT FROM 'Active' THEN
                RAISE EXCEPTION USING
                    ERRCODE = 'P0403',
                    MESSAGE = format(
                        'S2DBA04_INACTIVE_PARENT: cannot restore sales-detail row while product %s is inactive or missing.',
                        parent_key
                    );
            END IF;
        ELSIF TG_TABLE_NAME = 'pricehist' THEN
            parent_key := COALESCE(new_row ->> 'prod_code', new_row ->> 'prodcode', new_row ->> 'prodCode');
            SELECT public.s2_dba04_effective_status(to_jsonb(product))
              INTO parent_status
              FROM public.product AS product
             WHERE COALESCE(
                       to_jsonb(product) ->> 'prod_code',
                       to_jsonb(product) ->> 'prodcode',
                       to_jsonb(product) ->> 'prodCode'
                   ) = parent_key;

            IF parent_status IS DISTINCT FROM 'Active' THEN
                RAISE EXCEPTION USING
                    ERRCODE = 'P0403',
                    MESSAGE = format(
                        'S2DBA04_INACTIVE_PARENT: cannot restore price-history row while product %s is inactive or missing.',
                        parent_key
                    );
            END IF;
        ELSIF TG_TABLE_NAME = 'payment' THEN
            parent_key := COALESCE(new_row ->> 'trans_no', new_row ->> 'transno', new_row ->> 'transNo');
            IF parent_key IS NOT NULL THEN
                SELECT public.s2_dba04_effective_status(to_jsonb(sales))
                  INTO parent_status
                  FROM public.sales AS sales
                 WHERE COALESCE(
                           to_jsonb(sales) ->> 'trans_no',
                           to_jsonb(sales) ->> 'transno',
                           to_jsonb(sales) ->> 'transNo'
                       ) = parent_key;

                IF parent_status IS DISTINCT FROM 'Active' THEN
                    RAISE EXCEPTION USING
                        ERRCODE = 'P0403',
                        MESSAGE = format(
                            'S2DBA04_INACTIVE_PARENT: cannot restore payment row while sale %s is inactive or missing.',
                            parent_key
                        );
                END IF;
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION public.s2_dba04_enforce_parent_rules() IS
    'Blocks Customer/Product soft deletes with active blocking children and prevents restoring children under inactive parents.';

DROP TRIGGER IF EXISTS customer_bu_check ON public.customer;
DROP TRIGGER IF EXISTS product_bu_check ON public.product;

CREATE TRIGGER s2_dba04_customer_parent_guard
    BEFORE UPDATE ON public.customer
    FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();
CREATE TRIGGER s2_dba04_product_parent_guard
    BEFORE UPDATE ON public.product
    FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();
CREATE TRIGGER s2_dba04_sales_restore_guard
    BEFORE UPDATE ON public.sales
    FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();
CREATE TRIGGER s2_dba04_salesdetail_restore_guard
    BEFORE UPDATE ON public.salesdetail
    FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();
CREATE TRIGGER s2_dba04_pricehist_restore_guard
    BEFORE UPDATE ON public.pricehist
    FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();
CREATE TRIGGER s2_dba04_payment_restore_guard
    BEFORE UPDATE ON public.payment
    FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();

COMMENT ON TRIGGER s2_dba04_customer_parent_guard ON public.customer IS
    'R1: blocks soft deletion when Active SALES exist; only Inactive or absent sales permit deletion.';
COMMENT ON TRIGGER s2_dba04_product_parent_guard ON public.product IS
    'R3-R4: blocks soft deletion for Active SALESDETAIL lines; PRICEHIST rows remain unchanged.';
COMMENT ON TRIGGER s2_dba04_sales_restore_guard ON public.sales IS
    'R5: blocks restoring a sale when its linked Customer is inactive.';
COMMENT ON TRIGGER s2_dba04_salesdetail_restore_guard ON public.salesdetail IS
    'R5: blocks restoring a line when its linked Sale or Product is inactive.';
COMMENT ON TRIGGER s2_dba04_pricehist_restore_guard ON public.pricehist IS
    'R5: blocks restoring a price row when its Product is inactive.';
COMMENT ON TRIGGER s2_dba04_payment_restore_guard ON public.payment IS
    'R5: blocks restoring a payment when its linked Sale is inactive.';

CREATE OR REPLACE FUNCTION public.count_customer_children(p_cust_no TEXT)
RETURNS BIGINT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    active_sales_count BIGINT;
BEGIN
    IF NOT public.current_app_has_right('CUSTOMER_DELETE') THEN
        RAISE EXCEPTION 'Customer delete permission required to inspect blocking children.'
            USING ERRCODE = '42501';
    END IF;

    SELECT COUNT(*)
      INTO active_sales_count
      FROM public.sales AS sales
     WHERE COALESCE(
               to_jsonb(sales) ->> 'cust_no',
               to_jsonb(sales) ->> 'custno',
               to_jsonb(sales) ->> 'custNo'
           ) = p_cust_no
       AND public.s2_dba04_effective_status(to_jsonb(sales)) = 'Active';

    RETURN active_sales_count;
END;
$$;

COMMENT ON FUNCTION public.count_customer_children(TEXT) IS
    'Read-only count of Active SALES that block soft deletion of the requested Customer.';

CREATE OR REPLACE FUNCTION public.count_product_children(p_prod_code TEXT)
RETURNS TABLE(active_salesdetail_lines BIGINT, active_price_rows BIGINT)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
    IF NOT public.current_app_has_right('PRODUCT_DELETE') THEN
        RAISE EXCEPTION 'Product delete permission required to inspect related children.'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        (
            SELECT COUNT(*)
              FROM public.salesdetail AS salesdetail
             WHERE COALESCE(
                       to_jsonb(salesdetail) ->> 'prod_code',
                       to_jsonb(salesdetail) ->> 'prodcode',
                       to_jsonb(salesdetail) ->> 'prodCode'
                   ) = p_prod_code
               AND public.s2_dba04_effective_status(to_jsonb(salesdetail)) = 'Active'
        ),
        (
            SELECT COUNT(*)
              FROM public.pricehist AS pricehist
             WHERE COALESCE(
                       to_jsonb(pricehist) ->> 'prod_code',
                       to_jsonb(pricehist) ->> 'prodcode',
                       to_jsonb(pricehist) ->> 'prodCode'
                   ) = p_prod_code
               AND public.s2_dba04_effective_status(to_jsonb(pricehist)) = 'Active'
        );
END;
$$;

COMMENT ON FUNCTION public.count_product_children(TEXT) IS
    'Read-only counts of Active SALESDETAIL lines (blocking) and Active PRICEHIST rows (preserved, non-blocking).';

REVOKE ALL ON FUNCTION public.s2_dba04_effective_status(JSONB) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.s2_dba04_enforce_parent_rules() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.count_customer_children(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.count_product_children(TEXT) FROM PUBLIC;

DO $$
DECLARE
    application_role TEXT;
BEGIN
    FOREACH application_role IN ARRAY ARRAY['anon', 'authenticated', 'service_role', 'hope_app'] LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = application_role) THEN
            EXECUTE format(
                'REVOKE ALL ON FUNCTION public.count_customer_children(TEXT) FROM %I',
                application_role
            );
            EXECUTE format(
                'REVOKE ALL ON FUNCTION public.count_product_children(TEXT) FROM %I',
                application_role
            );
            IF application_role IN ('authenticated', 'service_role', 'hope_app') THEN
                EXECUTE format(
                    'GRANT EXECUTE ON FUNCTION public.count_customer_children(TEXT) TO %I',
                    application_role
                );
                EXECUTE format(
                    'GRANT EXECUTE ON FUNCTION public.count_product_children(TEXT) TO %I',
                    application_role
                );
            END IF;
        END IF;
    END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION public.reject_customer_product_physical_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
BEGIN
    RAISE EXCEPTION
        'S2DBA04_PHYSICAL_DELETE_FORBIDDEN: use an audited status transition; Customer, Product, and related history rows cannot be physically deleted.'
        USING ERRCODE = '42501';
END;
$$;

COMMENT ON FUNCTION public.reject_customer_product_physical_delete() IS
    'Blocks physical DELETE and TRUNCATE on Customer, Product, PRICEHIST, SALES, SALESDETAIL, and PAYMENT.';

CREATE TRIGGER s2_dba04_no_physical_delete_sales
    BEFORE DELETE OR TRUNCATE ON public.sales
    FOR EACH STATEMENT EXECUTE FUNCTION public.reject_customer_product_physical_delete();
CREATE TRIGGER s2_dba04_no_physical_delete_salesdetail
    BEFORE DELETE OR TRUNCATE ON public.salesdetail
    FOR EACH STATEMENT EXECUTE FUNCTION public.reject_customer_product_physical_delete();
CREATE TRIGGER s2_dba04_no_physical_delete_payment
    BEFORE DELETE OR TRUNCATE ON public.payment
    FOR EACH STATEMENT EXECUTE FUNCTION public.reject_customer_product_physical_delete();

COMMENT ON TRIGGER s2_dba04_no_physical_delete_sales ON public.sales IS
    'R6: rejects physical deletion of sales history.';
COMMENT ON TRIGGER s2_dba04_no_physical_delete_salesdetail ON public.salesdetail IS
    'R6: rejects physical deletion of sales-detail history.';
COMMENT ON TRIGGER s2_dba04_no_physical_delete_payment ON public.payment IS
    'R6: rejects physical deletion of payment history.';
