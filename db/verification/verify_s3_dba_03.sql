\set ON_ERROR_STOP on

BEGIN;

CREATE TEMP TABLE s3_dba03_profiles_before AS
SELECT id, role
FROM public.profiles;

CREATE TEMP TABLE s3_dba03_user_rights_before AS
SELECT *
FROM public.user_rights;

\ir ../migrations/20261209093000_s3_dba_03_user_employee_link.sql

SELECT set_config('request.jwt.claim.role', 'authenticated', true);
SELECT set_config(
    'request.jwt.claim.sub',
    (SELECT id::text FROM public.profiles WHERE role = 'superadmin' ORDER BY id LIMIT 1),
    true
);

DO $$
DECLARE
    employee_key_column text;
    valid_employee_key text;
    invalid_employee_key text;
    employee_key_length integer;
    first_profile_id uuid;
    second_profile_id uuid;
    candidate_exists boolean;
    attempt integer;
BEGIN
    IF NOT (
        SELECT relrowsecurity
          FROM pg_catalog.pg_class
         WHERE oid = 'public.profiles'::regclass
    ) THEN
        RAISE EXCEPTION 'RLS must remain enabled on public.profiles.';
    END IF;

    IF NOT has_column_privilege('authenticated', 'public.profiles', 'empno', 'UPDATE') THEN
        RAISE EXCEPTION 'Authenticated managers need column-level UPDATE privilege on profiles.empno.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
          FROM pg_catalog.pg_constraint
         WHERE conrelid = 'public.profiles'::regclass
           AND conname = 'profiles_empno_key'
           AND contype = 'u'
    ) THEN
        RAISE EXCEPTION 'The employee link must be unique.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
          FROM pg_catalog.pg_constraint
         WHERE conrelid = 'public.profiles'::regclass
           AND conname = 'profiles_empno_fkey'
           AND contype = 'f'
           AND confrelid = 'public.employee'::regclass
           AND confdeltype = 'r'
    ) THEN
        RAISE EXCEPTION 'The employee link must reference employee with ON DELETE RESTRICT.';
    END IF;

    SELECT attribute.attname
      INTO employee_key_column
      FROM pg_catalog.pg_attribute AS attribute
      JOIN pg_catalog.pg_index AS index_info
        ON index_info.indrelid = attribute.attrelid
       AND index_info.indisprimary
       AND index_info.indnkeyatts = 1
       AND index_info.indkey[0] = attribute.attnum
     WHERE attribute.attrelid = 'public.employee'::regclass
       AND attribute.attname IN ('empno', 'emp_no')
       AND attribute.attnum > 0
       AND NOT attribute.attisdropped
     ORDER BY CASE attribute.attname WHEN 'empno' THEN 0 ELSE 1 END
     LIMIT 1;

    IF employee_key_column IS NULL THEN
        RAISE EXCEPTION 'The employee primary key could not be identified.';
    END IF;

    EXECUTE format(
        'SELECT %I::text FROM public.employee ORDER BY %I LIMIT 1',
        employee_key_column,
        employee_key_column
    ) INTO valid_employee_key;

    IF valid_employee_key IS NULL THEN
        RAISE EXCEPTION 'At least one employee is required for verification.';
    END IF;

    SELECT character_maximum_length
      INTO employee_key_length
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'employee'
       AND column_name = employee_key_column;
    employee_key_length := COALESCE(employee_key_length, 32);

    SELECT id INTO first_profile_id
      FROM public.profiles
     WHERE role = 'user'
     ORDER BY id
     LIMIT 1;
    SELECT id INTO second_profile_id
      FROM public.profiles
     WHERE role = 'user'
     ORDER BY id
     OFFSET 1
     LIMIT 1;

    IF first_profile_id IS NULL OR second_profile_id IS NULL THEN
        RAISE EXCEPTION 'At least two profiles are required for verification.';
    END IF;

    UPDATE public.profiles
       SET empno = valid_employee_key
     WHERE id = first_profile_id;

    BEGIN
        UPDATE public.profiles
           SET empno = valid_employee_key
         WHERE id = second_profile_id;
        RAISE EXCEPTION 'A duplicate active employee link was unexpectedly accepted.';
    EXCEPTION
        WHEN unique_violation THEN
            NULL;
    END;

    FOR attempt IN 1..16 LOOP
        invalid_employee_key := left(
            md5(random()::text || attempt::text),
            employee_key_length
        );
        EXECUTE format(
            'SELECT EXISTS (
                 SELECT 1 FROM public.employee WHERE %I::text = $1
             )',
            employee_key_column
        )
        INTO candidate_exists
        USING invalid_employee_key;
        EXIT WHEN NOT candidate_exists;
    END LOOP;

    IF candidate_exists THEN
        RAISE EXCEPTION 'Could not produce a non-existent employee key for the FK test.';
    END IF;

    BEGIN
        UPDATE public.profiles
           SET empno = invalid_employee_key
         WHERE id = first_profile_id;
        RAISE EXCEPTION 'An employee link without an employee was unexpectedly accepted.';
    EXCEPTION
        WHEN foreign_key_violation THEN
            NULL;
    END;

    IF EXISTS (
        SELECT id, role FROM public.profiles
        EXCEPT ALL
        SELECT id, role FROM s3_dba03_profiles_before
    ) OR EXISTS (
        SELECT id, role FROM s3_dba03_profiles_before
        EXCEPT ALL
        SELECT id, role FROM public.profiles
    ) THEN
        RAISE EXCEPTION 'Profile roles changed during verification.';
    END IF;

    IF EXISTS (
        SELECT * FROM public.user_rights
        EXCEPT ALL
        SELECT * FROM s3_dba03_user_rights_before
    ) OR EXISTS (
        SELECT * FROM s3_dba03_user_rights_before
        EXCEPT ALL
        SELECT * FROM public.user_rights
    ) THEN
        RAISE EXCEPTION 'User rights changed during verification.';
    END IF;
END;
$$;

SELECT set_config(
    'request.jwt.claim.sub',
    (SELECT id::text FROM public.profiles WHERE role = 'superadmin' ORDER BY id LIMIT 1),
    true
);
SELECT set_config(
    'app.s3_dba03_test_empno',
    (SELECT empno::text FROM public.profiles WHERE empno IS NOT NULL ORDER BY id LIMIT 1),
    true
);

SET LOCAL ROLE authenticated;

DO $$
DECLARE
    affected_rows integer;
BEGIN
    UPDATE public.profiles
       SET empno = NULL
     WHERE id = (
         SELECT id
           FROM public.profiles
          WHERE role = 'user'
          ORDER BY id
          LIMIT 1
     );
    GET DIAGNOSTICS affected_rows = ROW_COUNT;
    IF affected_rows <> 1 THEN
        RAISE EXCEPTION 'An approved manager could not update a managed employee link.';
    END IF;

    PERFORM set_config(
        'request.jwt.claim.sub',
        (SELECT id::text FROM public.profiles WHERE role = 'user' ORDER BY id LIMIT 1),
        true
    );

    UPDATE public.profiles
       SET empno = current_setting('app.s3_dba03_test_empno')
     WHERE id = auth.uid();
    GET DIAGNOSTICS affected_rows = ROW_COUNT;
    IF affected_rows <> 0 THEN
        RAISE EXCEPTION 'An ordinary User changed their own employee link.';
    END IF;
END;
$$;

RESET ROLE;

ROLLBACK;
