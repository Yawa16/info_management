-- Verify manual Customer numbers on a development database, then roll back.
CREATE TEMP TABLE s2_customer_manual_number_fixture (
    cust_no TEXT PRIMARY KEY
) ON COMMIT PRESERVE ROWS;

INSERT INTO pg_temp.s2_customer_manual_number_fixture (cust_no)
SELECT 'M-' || lpad((txid_current() % 100000000)::TEXT, 8, '0');

BEGIN;

DO $$
DECLARE
    actor_id UUID;
    test_cust_no TEXT;
    returned_cust_no TEXT;
    actual_name TEXT;
    error_message TEXT;
BEGIN
    SELECT profile.id
      INTO actor_id
      FROM public.profiles AS profile
     WHERE lower(profile.role) = 'superadmin'
       AND NOT profile.is_blocked
       AND profile.approval_status IN ('active', 'approved')
     ORDER BY profile.id
     LIMIT 1;

    IF actor_id IS NULL THEN
        RAISE EXCEPTION
            'Verification requires an active approved Superadmin profile.';
    END IF;

    SELECT fixture.cust_no
      INTO test_cust_no
      FROM pg_temp.s2_customer_manual_number_fixture AS fixture;

    IF EXISTS (
        SELECT 1 FROM public.customer WHERE cust_no = test_cust_no
    ) THEN
        RAISE EXCEPTION 'Generated test customer number already exists.';
    END IF;

    PERFORM set_config('app.current_user', actor_id::TEXT, TRUE);

    returned_cust_no := public.create_customer_form(
        actor_id, test_cust_no, 'Manual number test', NULL, 'Net 30'
    );
    IF returned_cust_no IS DISTINCT FROM test_cust_no THEN
        RAISE EXCEPTION 'Manual customer number was not returned unchanged.';
    END IF;

    returned_cust_no := public.save_customer_form(
        actor_id, test_cust_no, 'Manual number updated', NULL, 'Net 45'
    );
    IF returned_cust_no IS DISTINCT FROM test_cust_no THEN
        RAISE EXCEPTION 'Edit changed the customer number.';
    END IF;

    SELECT customer.cust_name
      INTO actual_name
      FROM public.customer AS customer
     WHERE customer.cust_no = test_cust_no
       AND customer.status = 'Active';

    IF actual_name IS DISTINCT FROM 'Manual number updated' THEN
        RAISE EXCEPTION 'Customer edit did not update the expected row.';
    END IF;

    BEGIN
        PERFORM public.create_customer_form(
            actor_id, NULL, 'Missing number test', NULL, 'Net 30'
        );
        RAISE EXCEPTION 'Expected a missing customer number to be rejected.';
    EXCEPTION
        WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS error_message = MESSAGE_TEXT;
            IF error_message <> 'Invalid customer fields.' THEN
                RAISE;
            END IF;
    END;

    BEGIN
        PERFORM public.save_customer_form(
            actor_id, 'CUSTOMER-NUMBER-TOO-LONG', 'Invalid number test', NULL, 'Net 30'
        );
        RAISE EXCEPTION 'Expected an overlength customer number to be rejected.';
    EXCEPTION
        WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS error_message = MESSAGE_TEXT;
            IF error_message <> 'Invalid customer fields.' THEN
                RAISE;
            END IF;
    END;

    BEGIN
        PERFORM public.save_customer_form(
            actor_id, 'BAD_ID', 'Unknown number test', NULL, 'Net 30'
        );
        RAISE EXCEPTION 'Expected an unknown customer number to be rejected.';
    EXCEPTION
        WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS error_message = MESSAGE_TEXT;
            IF error_message <> 'Customer not found or inactive.' THEN
                RAISE;
            END IF;
    END;

    RAISE NOTICE
        'PASS: manual Customer number create/edit and required/overlength/existing-row validation';
END;
$$;

SELECT jsonb_pretty(jsonb_build_object(
    'manual_number_create_edit_validation', 'PASS',
    'temporary_customer_number', cust_no
))
FROM pg_temp.s2_customer_manual_number_fixture;

ROLLBACK;

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM public.customer AS customer
        JOIN pg_temp.s2_customer_manual_number_fixture AS fixture
          ON fixture.cust_no = customer.cust_no
    ) THEN
        RAISE EXCEPTION 'FAIL: rollback left the temporary Customer fixture behind.';
    END IF;

    RAISE NOTICE 'PASS: rollback removed the temporary Customer fixture';
END;
$$;

DROP TABLE pg_temp.s2_customer_manual_number_fixture;
