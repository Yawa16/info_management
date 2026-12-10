-- Reassert manual Customer numbers in a new forward-only migration.
-- The deployed function statements are recoverable from pg_stat_statements,
-- but the original 20261129250000 migration bytes are not.
CREATE OR REPLACE FUNCTION public.create_customer_form(
    p_actor_id UUID,
    p_cust_no TEXT,
    p_name TEXT,
    p_address TEXT,
    p_pay_terms TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
    IF p_actor_id IS NULL OR NOT EXISTS (
        SELECT 1
        FROM public.profiles
        WHERE id = p_actor_id
          AND NOT is_blocked
          AND approval_status IN ('active', 'approved')
    ) THEN
        RAISE EXCEPTION 'Invalid customer action actor.';
    END IF;

    IF p_cust_no IS NULL
       OR length(p_cust_no) NOT BETWEEN 1 AND 10
       OR p_cust_no !~ '^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$'
       OR p_name IS NULL
       OR length(btrim(p_name)) NOT BETWEEN 1 AND 100
       OR (p_address IS NOT NULL AND length(btrim(p_address)) > 200)
       OR (
           p_pay_terms IS NOT NULL
           AND p_pay_terms NOT IN ('Net 15', 'Net 30', 'Net 45', 'COD', 'Prepaid')
       ) THEN
        RAISE EXCEPTION 'Invalid customer fields.';
    END IF;

    PERFORM set_config('app.current_user', p_actor_id::TEXT, TRUE);

    INSERT INTO public.customer (cust_no, cust_name, address, pay_terms, status)
    VALUES (
        p_cust_no,
        btrim(p_name),
        nullif(btrim(p_address), ''),
        p_pay_terms,
        'Active'
    )
    ON CONFLICT (cust_no) DO NOTHING;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Customer number already exists.';
    END IF;

    RETURN p_cust_no;
END;
$$;

CREATE OR REPLACE FUNCTION public.save_customer_form(
    p_actor_id UUID,
    p_cust_no TEXT,
    p_name TEXT,
    p_address TEXT,
    p_pay_terms TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
    IF p_actor_id IS NULL OR NOT EXISTS (
        SELECT 1
        FROM public.profiles
        WHERE id = p_actor_id
          AND NOT is_blocked
          AND approval_status IN ('active', 'approved')
    ) THEN
        RAISE EXCEPTION 'Invalid customer action actor.';
    END IF;

    IF p_cust_no IS NULL
       OR length(btrim(p_cust_no)) = 0
       OR length(p_cust_no) > 10
       OR p_name IS NULL
       OR length(btrim(p_name)) NOT BETWEEN 1 AND 100
       OR (p_address IS NOT NULL AND length(btrim(p_address)) > 200)
       OR (
           p_pay_terms IS NOT NULL
           AND p_pay_terms NOT IN ('Net 15', 'Net 30', 'Net 45', 'COD', 'Prepaid')
       ) THEN
        RAISE EXCEPTION 'Invalid customer fields.';
    END IF;

    PERFORM set_config('app.current_user', p_actor_id::TEXT, TRUE);

    UPDATE public.customer
    SET cust_name = btrim(p_name),
        address = nullif(btrim(p_address), ''),
        pay_terms = p_pay_terms
    WHERE cust_no = p_cust_no
      AND status = 'Active';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Customer not found or inactive.';
    END IF;

    RETURN p_cust_no;
END;
$$;

COMMENT ON FUNCTION public.create_customer_form(UUID, TEXT, TEXT, TEXT, TEXT) IS
    'Creates an Active customer using a validated caller-supplied customer number; no number is generated.';
COMMENT ON FUNCTION public.save_customer_form(UUID, TEXT, TEXT, TEXT, TEXT) IS
    'Updates an Active customer by its validated caller-supplied customer number.';

REVOKE ALL ON FUNCTION public.create_customer_form(UUID, TEXT, TEXT, TEXT, TEXT)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.save_customer_form(UUID, TEXT, TEXT, TEXT, TEXT)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_customer_form(UUID, TEXT, TEXT, TEXT, TEXT)
    TO service_role;
GRANT EXECUTE ON FUNCTION public.save_customer_form(UUID, TEXT, TEXT, TEXT, TEXT)
    TO service_role;

NOTIFY pgrst, 'reload schema';
