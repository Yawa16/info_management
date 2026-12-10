--
-- PostgreSQL database dump
--


-- Dumped from database version 17.11
-- Dumped by pg_dump version 18.6

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA public;

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--



--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA public IS 'standard public schema';


--
-- Name: add_customer_product_price(uuid, text, text, date, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.add_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_eff_date date, p_unit_price numeric) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$
DECLARE
  actor_role text;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');

  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid customer product price action actor.';
  END IF;
  IF p_cust_no IS NULL OR length(p_cust_no) > 10
    OR p_cust_no !~ '^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$' THEN
    RAISE EXCEPTION 'Invalid customer number.';
  END IF;
  IF p_prod_code IS NULL
    OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN
    RAISE EXCEPTION 'Invalid product code.';
  END IF;
  IF p_eff_date IS NULL OR p_eff_date > CURRENT_DATE THEN
    RAISE EXCEPTION 'Price effective date cannot be in the future.';
  END IF;
  IF p_unit_price IS NULL OR p_unit_price <= 0 OR p_unit_price > 99999999.99 THEN
    RAISE EXCEPTION 'Invalid unit price.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND right_row.code = 'CUSTOMER_PRICE_ADD'
      AND right_row.status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Customer price add permission required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.customer
    WHERE cust_no = p_cust_no AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Customer not found or inactive.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.product
    WHERE prod_code = p_prod_code AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  INSERT INTO public.customer_product_pricehist (
    cust_no,
    prod_code,
    eff_date,
    unit_price,
    status
  )
  VALUES (p_cust_no, p_prod_code, p_eff_date, p_unit_price, 'Active');
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'A customer product price already exists for this effective date.';
END;
$_$;


--
-- Name: add_product_price(uuid, text, date, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.add_product_price(p_actor_id uuid, p_prod_code text, p_eff_date date, p_unit_price numeric) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$
DECLARE
  actor_role text;
  product_column text;
  effective_column text;
  price_column text;
  duplicate_exists boolean;
  insert_sql text;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid product price action actor.';
  END IF;
  IF p_prod_code IS NULL OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN
    RAISE EXCEPTION 'Invalid product code.';
  END IF;
  IF p_eff_date IS NULL THEN
    RAISE EXCEPTION 'Price effective date cannot be in the future.';
  END IF;
  IF p_unit_price IS NULL OR p_unit_price < 0 OR p_unit_price > 99999999.99 THEN
    RAISE EXCEPTION 'Invalid unit price.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND right_row.code = 'PRODUCT_PRICE_ADD'
      AND right_row.status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product price add permission required.';
  END IF;

  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END
  INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END
  INTO effective_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'unit_price'
  ) THEN 'unit_price' ELSE 'unitprice' END
  INTO price_column;

  IF NOT EXISTS (
    SELECT 1 FROM public.product
    WHERE prod_code = p_prod_code AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;

  EXECUTE format(
    'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2)',
    product_column,
    effective_column
  )
  INTO duplicate_exists
  USING p_prod_code, p_eff_date;
  IF duplicate_exists THEN
    RAISE EXCEPTION 'A price already exists for this product and effective date.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  insert_sql := format(
    'INSERT INTO public.pricehist (%I, %I, %I, stamp',
    product_column,
    effective_column,
    price_column
  );
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    insert_sql := insert_sql || ', status';
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
  ) THEN
    insert_sql := insert_sql || ', is_deleted';
  END IF;
  insert_sql := insert_sql || ') VALUES ($1, $2, $3, $4';
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    insert_sql := insert_sql || ', ''Active''';
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
  ) THEN
    insert_sql := insert_sql || ', false';
  END IF;
  insert_sql := insert_sql || ')';
  EXECUTE insert_sql USING p_prod_code, p_eff_date, p_unit_price, '';
END;
$_$;


--
-- Name: add_sale_detail(uuid, text, text, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.add_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text, p_quantity numeric) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

DECLARE

  trans_column text;

  product_column text;

  quantity_column text;

  status_column text;

  deleted_column text;

  stamp_column text;

  sale_status text;

  sale_date date;

  product_status text;

  unit_price numeric;

  existing_status text;

  action_stamp text;

BEGIN

  PERFORM public.s4_dev02_require_sale_detail_right(p_actor_id, 'SALES_SALE_DETAIL_ADD');



  IF p_trans_no IS NULL OR p_trans_no !~ '^T-[0-9]{1,8}$'

    OR p_prod_code IS NULL OR btrim(p_prod_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'

    OR p_quantity IS NULL OR p_quantity <= 0

    OR p_quantity > 99999999.99 OR p_quantity <> round(p_quantity, 2) THEN

    RAISE EXCEPTION 'Invalid Sale Detail fields.';

  END IF;



  SELECT column_name INTO trans_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail'

    AND column_name IN ('trans_no', 'transno', 'transNo')

  ORDER BY CASE column_name WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END

  LIMIT 1;

  SELECT column_name INTO product_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail'

    AND column_name IN ('prod_code', 'prodcode', 'prodCode')

  ORDER BY CASE column_name WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END

  LIMIT 1;

  SELECT column_name INTO quantity_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail'

    AND column_name IN ('quantity', 'qty')

  ORDER BY CASE column_name WHEN 'quantity' THEN 1 ELSE 2 END

  LIMIT 1;

  SELECT column_name INTO status_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'status';

  SELECT column_name INTO deleted_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'is_deleted';

  SELECT column_name INTO stamp_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'stamp';



  IF trans_column IS NULL OR product_column IS NULL OR quantity_column IS NULL

    OR stamp_column IS NULL OR (status_column IS NULL AND deleted_column IS NULL) THEN

    RAISE EXCEPTION 'The Sale Detail schema is incomplete.';

  END IF;



  SELECT public.s4_dev02_effective_status(to_jsonb(sale)),

         COALESCE(

           to_jsonb(sale) ->> 'sales_date',

           to_jsonb(sale) ->> 'salesdate',

           to_jsonb(sale) ->> 'salesDate'

         )::date

    INTO sale_status, sale_date

  FROM public.sales AS sale

  WHERE COALESCE(

    to_jsonb(sale) ->> 'trans_no',

    to_jsonb(sale) ->> 'transno',

    to_jsonb(sale) ->> 'transNo'

  ) = p_trans_no

  FOR UPDATE;



  IF sale_status IS DISTINCT FROM 'Active' OR sale_date IS NULL THEN

    RAISE EXCEPTION 'Sale not found or inactive.';

  END IF;



  SELECT public.s4_dev02_effective_status(to_jsonb(product))

    INTO product_status

  FROM public.product AS product

  WHERE COALESCE(

    to_jsonb(product) ->> 'prod_code',

    to_jsonb(product) ->> 'prodcode',

    to_jsonb(product) ->> 'prodCode'

  ) = btrim(p_prod_code)

  FOR KEY SHARE;



  IF product_status IS DISTINCT FROM 'Active' THEN

    RAISE EXCEPTION 'Product not found or inactive.';

  END IF;



  unit_price := public.get_price_as_of(btrim(p_prod_code), sale_date);

  IF unit_price IS NULL THEN

    RAISE EXCEPTION 'No active product price exists on the sale date.';

  END IF;



  EXECUTE format(

    'SELECT public.s4_dev02_effective_status(to_jsonb(detail))

       FROM public.salesdetail AS detail

      WHERE detail.%I = $1 AND detail.%I = $2

      FOR UPDATE',

    trans_column,

    product_column

  )

  INTO existing_status

  USING p_trans_no, btrim(p_prod_code);



  PERFORM set_config('app.current_user', p_actor_id::text, true);

  action_stamp := 'CREATED system';



  IF existing_status = 'Active' THEN

    RAISE EXCEPTION 'A Sale Detail line for this product already exists.';

  ELSIF existing_status = 'Inactive' THEN

    IF status_column IS NOT NULL THEN

      EXECUTE format(

        'UPDATE public.salesdetail

            SET %I = $1, %I = ''Active'', %I = $2

          WHERE %I = $3 AND %I = $4',

        quantity_column,

        status_column,

        stamp_column,

        trans_column,

        product_column

      )

      USING p_quantity, action_stamp, p_trans_no, btrim(p_prod_code);

    ELSE

      EXECUTE format(

        'UPDATE public.salesdetail

            SET %I = $1, %I = FALSE, %I = $2

          WHERE %I = $3 AND %I = $4',

        quantity_column,

        deleted_column,

        stamp_column,

        trans_column,

        product_column

      )

      USING p_quantity, action_stamp, p_trans_no, btrim(p_prod_code);

    END IF;

  ELSE

    IF status_column IS NOT NULL THEN

      EXECUTE format(

        'INSERT INTO public.salesdetail (%I, %I, %I, %I, %I)

         VALUES ($1, $2, $3, ''Active'', $4)',

        trans_column,

        product_column,

        quantity_column,

        status_column,

        stamp_column

      )

      USING p_trans_no, btrim(p_prod_code), p_quantity, action_stamp;

    ELSE

      EXECUTE format(

        'INSERT INTO public.salesdetail (%I, %I, %I, %I, %I)

         VALUES ($1, $2, $3, FALSE, $4)',

        trans_column,

        product_column,

        quantity_column,

        deleted_column,

        stamp_column

      )

      USING p_trans_no, btrim(p_prod_code), p_quantity, action_stamp;

    END IF;

  END IF;

EXCEPTION

  WHEN unique_violation THEN

    RAISE EXCEPTION 'A Sale Detail line for this product already exists.';

END;

$_$;


--
-- Name: FUNCTION add_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text, p_quantity numeric); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.add_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text, p_quantity numeric) IS 'Adds or reactivates a sale detail line after enforcing Add Sale Detail, active product, and effective price checks.';


--
-- Name: app_user_compat_sync_profile(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.app_user_compat_sync_profile() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'auth'
    AS $$

DECLARE

  role_name text;

BEGIN

  IF pg_catalog.pg_trigger_depth() > 1 THEN

    RETURN NEW;

  END IF;



  SELECT lower(role.name)

    INTO role_name

    FROM public.role AS role

   WHERE role.id = NEW.role_id;

  IF role_name IS NULL OR role_name NOT IN ('user', 'admin', 'superadmin') THEN

    RAISE EXCEPTION 'The app_user role cannot be represented by profiles.';

  END IF;



  INSERT INTO public.profiles (

    id,

    first_name,

    last_name,

    email,

    role,

    approval_status,

    created_at,

    is_blocked,

    must_change_password

  )

  SELECT NEW.auth_user_id,

         NEW.first_name,

         NEW.last_name,

         lower(btrim(NEW.email)),

         role_name,

         CASE

           WHEN NEW.approval_status = 'pending'

             AND NEW.status = 'Inactive' THEN 'rejected'

           ELSE NEW.approval_status

         END,

         auth_user.created_at,

         (

           NEW.is_blocked

           OR (

             NEW.status = 'Inactive'

             AND NEW.approval_status = 'approved'

           )

         ),

         NEW.must_set_password

    FROM auth.users AS auth_user

   WHERE auth_user.id = NEW.auth_user_id

  ON CONFLICT (id) DO UPDATE

    SET first_name = EXCLUDED.first_name,

        last_name = EXCLUDED.last_name,

        email = EXCLUDED.email,

        role = EXCLUDED.role,

        approval_status = EXCLUDED.approval_status,

        is_blocked = EXCLUDED.is_blocked,

        must_change_password = EXCLUDED.must_change_password;

  RETURN NEW;

END;

$$;


--
-- Name: app_user_set_default_role(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.app_user_set_default_role() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'public'
    AS $$

BEGIN

    NEW.email := lower(btrim(NEW.email));



    IF NEW.role_id IS NULL THEN

        SELECT id

          INTO NEW.role_id

          FROM public.role

         WHERE name = 'User'

           AND status = 'Active';



        IF NEW.role_id IS NULL THEN

            RAISE EXCEPTION 'Cannot create app_user: active User role is missing.';

        END IF;

    END IF;



    RETURN NEW;

END;

$$;


--
-- Name: assign_hr_display_code(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.assign_hr_display_code() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$
DECLARE
  row_values jsonb := to_jsonb(NEW);
  entity_value text;
  source_code_value text;
  prefix_value text;
  next_number bigint;
BEGIN
  CASE TG_TABLE_NAME
    WHEN 'employee' THEN
      entity_value := 'employee';
      prefix_value := 'E';
      source_code_value := coalesce(row_values ->> 'emp_no', row_values ->> 'empno');
    WHEN 'job' THEN
      entity_value := 'job';
      prefix_value := 'J';
      source_code_value := coalesce(row_values ->> 'job_code', row_values ->> 'jobcode');
    WHEN 'department' THEN
      entity_value := 'department';
      prefix_value := 'D';
      source_code_value := coalesce(row_values ->> 'dept_code', row_values ->> 'deptcode');
    ELSE
      RAISE EXCEPTION 'Unsupported HR display-code table: %.', TG_TABLE_NAME;
  END CASE;

  IF source_code_value IS NULL OR btrim(source_code_value) = '' THEN
    RAISE EXCEPTION 'Cannot assign a display code without a source code.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('hr_display_codes:' || entity_value)::bigint);
  IF EXISTS (
    SELECT 1
    FROM public.hr_display_codes
    WHERE entity = entity_value AND source_code = source_code_value
  ) THEN
    RETURN NEW;
  END IF;

  SELECT coalesce(max(substring(display_code FROM 3)::bigint), 0) + 1
    INTO next_number
    FROM public.hr_display_codes
   WHERE entity = entity_value;

  INSERT INTO public.hr_display_codes (entity, source_code, display_code)
  VALUES (
    entity_value,
    source_code_value,
    prefix_value || '-' || lpad(
      next_number::text,
      greatest(3, length(next_number::text)),
      '0'
    )
  );
  RETURN NEW;
END;
$$;


--
-- Name: audit_log_block_mutation(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.audit_log_block_mutation() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$

BEGIN

    RAISE EXCEPTION 'public.audit_log is append-only; UPDATE, DELETE, and TRUNCATE are forbidden.'

        USING ERRCODE = '42501';

END;

$$;


--
-- Name: audit_record_change(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.audit_record_change() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$

DECLARE

    actor TEXT := public.audit_user();

    action_name TEXT;

    old_row JSONB;

    new_row JSONB;

    key_row JSONB := '{}'::JSONB;

    record_key_value TEXT;

    old_status TEXT;

    new_status TEXT;

    old_is_deleted BOOLEAN;

    new_is_deleted BOOLEAN;

BEGIN

    IF TG_OP = 'INSERT' THEN

        action_name := 'CREATED';

        new_row := to_jsonb(NEW)

            - ARRAY['password_hash', 'token_hash', 'password', 'token', 'raw_token'];

        key_row := to_jsonb(NEW);

    ELSIF TG_OP = 'DELETE' THEN

        action_name := 'DELETED';

        old_row := to_jsonb(OLD)

            - ARRAY['password_hash', 'token_hash', 'password', 'token', 'raw_token'];

        key_row := to_jsonb(OLD);

    ELSE

        old_status := to_jsonb(OLD) ->> 'status';

        new_status := to_jsonb(NEW) ->> 'status';

        old_is_deleted := (to_jsonb(OLD) ->> 'is_deleted')::BOOLEAN;

        new_is_deleted := (to_jsonb(NEW) ->> 'is_deleted')::BOOLEAN;

        IF old_status = 'Active' AND new_status = 'Inactive' THEN

            action_name := 'DELETED';

        ELSIF old_status = 'Inactive' AND new_status = 'Active' THEN

            action_name := 'RESTORED';

        ELSIF old_is_deleted IS FALSE AND new_is_deleted IS TRUE THEN

            action_name := 'DELETED';

        ELSIF old_is_deleted IS TRUE AND new_is_deleted IS FALSE THEN

            action_name := 'RESTORED';

        ELSE

            action_name := 'EDITED';

        END IF;

        old_row := to_jsonb(OLD)

            - ARRAY['password_hash', 'token_hash', 'password', 'token', 'raw_token'];

        new_row := to_jsonb(NEW)

            - ARRAY['password_hash', 'token_hash', 'password', 'token', 'raw_token'];

        key_row := to_jsonb(NEW);

    END IF;



    SELECT jsonb_object_agg(keys.column_name, key_row -> keys.column_name)::TEXT

      INTO record_key_value

      FROM unnest(TG_ARGV) AS keys(column_name);



    INSERT INTO public.audit_log (

        table_name, record_key, action, app_user, db_user,

        occurred_at, old_values, new_values

    )

    VALUES (

        TG_TABLE_NAME,

        COALESCE(record_key_value, '{}'),

        action_name,

        actor,

        SESSION_USER,

        CURRENT_TIMESTAMP,

        old_row,

        new_row

    );



    IF TG_OP = 'DELETE' THEN

        RETURN OLD;

    END IF;

    RETURN NEW;

END;

$$;


--
-- Name: audit_set_stamp(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.audit_set_stamp() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$

DECLARE

    actor TEXT := public.audit_user();

    action_name TEXT;

    old_status TEXT;

    new_status TEXT;

    old_is_deleted BOOLEAN;

    new_is_deleted BOOLEAN;

BEGIN

    IF TG_OP = 'INSERT' THEN

        action_name := 'CREATED';

    ELSE

        old_status := to_jsonb(OLD) ->> 'status';

        new_status := to_jsonb(NEW) ->> 'status';

        old_is_deleted := (to_jsonb(OLD) ->> 'is_deleted')::BOOLEAN;

        new_is_deleted := (to_jsonb(NEW) ->> 'is_deleted')::BOOLEAN;

        IF old_status = 'Active' AND new_status = 'Inactive' THEN

            action_name := 'DELETED';

        ELSIF old_status = 'Inactive' AND new_status = 'Active' THEN

            action_name := 'RESTORED';

        ELSIF old_is_deleted IS FALSE AND new_is_deleted IS TRUE THEN

            action_name := 'DELETED';

        ELSIF old_is_deleted IS TRUE AND new_is_deleted IS FALSE THEN

            action_name := 'RESTORED';

        ELSE

            action_name := 'EDITED';

        END IF;

    END IF;



    NEW.stamp := format(

        '%s %s %s',

        action_name,

        actor,

        to_char(CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila', 'YYYY-MM-DD FMHH12:MI AM')

    );

    RETURN NEW;

END;

$$;


--
-- Name: audit_stamp(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.audit_stamp(p_action text) RETURNS text
    LANGUAGE sql STABLE
    AS $$

    SELECT p_action || ' ' || audit_user() || ' ' ||

           to_char(now() AT TIME ZONE 'Asia/Manila', 'YYYY-MM-DD HH12:MI AM');

$$;


--
-- Name: audit_user(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.audit_user() RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$
    SELECT COALESCE(
        (
            SELECT app_user.email
              FROM public.app_user AS app_user
             WHERE app_user.email =
                   lower(btrim(current_setting('app.current_user', TRUE)))
                OR app_user.auth_user_id::TEXT =
                   lower(btrim(current_setting('app.current_user', TRUE)))
             LIMIT 1
        ),
        NULLIF(btrim(current_setting('app.current_user', TRUE)), ''),
        'system'
    );
$$;


--
-- Name: FUNCTION audit_user(); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.audit_user() IS 'Returns the resolved email for trusted transaction-local app.current_user email or auth UUID, or system when unset.';


--
-- Name: can_manage_profile(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.can_manage_profile(target_profile_id uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$

  SELECT EXISTS (

    SELECT 1

    FROM public.profiles AS actor

    JOIN public.profiles AS target ON target.id = target_profile_id

    WHERE actor.id = (SELECT auth.uid())

      AND actor.approval_status = 'approved'

      AND NOT actor.is_blocked

      AND actor.id <> target.id

      AND (

        actor.role = 'superadmin'

        OR (actor.role = 'admin' AND target.role = 'user')

      )

  );

$$;


--
-- Name: can_manage_user(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.can_manage_user(target_profile_id uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$

  SELECT COALESCE(

    (

      SELECT actor.id <> target.id

        AND actor.approval_status IN ('active', 'approved')

        AND actor.is_blocked = false

        AND (

          actor.role = 'superadmin'

          OR (actor.role = 'admin' AND target.role = 'user')

        )

      FROM public.profiles AS actor

      JOIN public.profiles AS target ON target.id = target_profile_id

      WHERE actor.id = (SELECT auth.uid())

    ),

    false

  );

$$;


--
-- Name: can_view_managed_profile(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.can_view_managed_profile(target_profile_id uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$

  SELECT COALESCE(

    (

      SELECT actor.id <> target.id

        AND actor.approval_status IN ('active', 'approved')

        AND actor.is_blocked = false

        AND (

          actor.role = 'superadmin'

          OR (

            actor.role = 'admin'

            AND target.role IN ('admin', 'user')

          )

        )

      FROM public.profiles AS actor

      JOIN public.profiles AS target ON target.id = target_profile_id

      WHERE actor.id = (SELECT auth.uid())

    ),

    false

  );

$$;


--
-- Name: change_customer_status(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.change_customer_status(p_actor_id uuid, p_cust_no text, p_operation text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$

        DECLARE

          actor_role text;

          BEGIN

            SELECT role INTO actor_role FROM public.profiles

              WHERE id = p_actor_id AND NOT is_blocked

                  AND approval_status IN ('active', 'approved');

                    IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

                        RAISE EXCEPTION 'Invalid customer action actor.';

                          END IF;

                            IF p_cust_no IS NULL OR length(btrim(p_cust_no)) = 0 OR length(p_cust_no) > 10

                                OR p_operation IS NULL OR p_operation NOT IN ('delete', 'restore') THEN

                                    RAISE EXCEPTION 'Invalid customer status action.';

                                      END IF;

                                        IF p_operation = 'restore' AND actor_role NOT IN ('admin', 'superadmin') THEN

                                            RAISE EXCEPTION 'Only managers can restore customers.';

                                              END IF;

                                                IF p_operation = 'delete' AND actor_role = 'user' AND NOT EXISTS (

                                                    SELECT 1 FROM public.user_rights ur

                                                        JOIN public.rights r ON r.id = ur.right_id

                                                            WHERE ur.user_id = p_actor_id AND r.code = 'CUSTOMER_DELETE'

                                                              ) THEN

                                                                  RAISE EXCEPTION 'Customer delete permission required.';

                                                                    END IF;



                                                                      PERFORM set_config('app.current_user', p_actor_id::text, true);

                                                                        IF p_operation = 'delete' THEN

                                                                            UPDATE public.salesdetail AS detail

                                                                                SET is_deleted = true

                                                                                    FROM public.sales AS sale

                                                                                        WHERE sale.custno = p_cust_no

                                                                                              AND NOT sale.is_deleted

                                                                                                    AND detail.transno = sale.transno

                                                                                                          AND NOT detail.is_deleted;



                                                                                                              UPDATE public.payment AS payment

                                                                                                                  SET is_deleted = true

                                                                                                                      FROM public.sales AS sale

                                                                                                                          WHERE sale.custno = p_cust_no

                                                                                                                                AND NOT sale.is_deleted

                                                                                                                                      AND payment.transno = sale.transno

                                                                                                                                            AND NOT payment.is_deleted;



                                                                                                                                                UPDATE public.sales

                                                                                                                                                    SET is_deleted = true

                                                                                                                                                        WHERE custno = p_cust_no AND NOT is_deleted;

                                                                                                                                                          END IF;



                                                                                                                                                            UPDATE public.customer

                                                                                                                                                              SET status = CASE WHEN p_operation = 'delete' THEN 'Inactive' ELSE 'Active' END

                                                                                                                                                                WHERE cust_no = p_cust_no

                                                                                                                                                                    AND status = CASE WHEN p_operation = 'delete' THEN 'Active' ELSE 'Inactive' END;

                                                                                                                                                                      IF NOT FOUND THEN

                                                                                                                                                                          RAISE EXCEPTION 'Customer not found or status already changed.';

                                                                                                                                                                            END IF;

                                                                                                                                                                            END;

                                                                                                                                                                            $$;


--
-- Name: change_department_status(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.change_department_status(p_actor_id uuid, p_dept_code text, p_operation text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

                                                                                                                                                                                                                                                                                                                                                    DECLARE

                                                                                                                                                                                                                                                                                                                                                      actor_role text;

                                                                                                                                                                                                                                                                                                                                                        actor_internal_id bigint;

                                                                                                                                                                                                                                                                                                                                                          department_code text;

                                                                                                                                                                                                                                                                                                                                                          BEGIN

                                                                                                                                                                                                                                                                                                                                                            SELECT app_user.id, lower(role.name)

                                                                                                                                                                                                                                                                                                                                                                INTO actor_internal_id, actor_role

                                                                                                                                                                                                                                                                                                                                                                    FROM public.app_user AS app_user

                                                                                                                                                                                                                                                                                                                                                                        JOIN public.role AS role ON role.id = app_user.role_id

                                                                                                                                                                                                                                                                                                                                                                           WHERE app_user.auth_user_id = p_actor_id

                                                                                                                                                                                                                                                                                                                                                                                AND app_user.status = 'Active'

                                                                                                                                                                                                                                                                                                                                                                                     AND app_user.approval_status = 'approved'

                                                                                                                                                                                                                                                                                                                                                                                          AND app_user.is_blocked = false

                                                                                                                                                                                                                                                                                                                                                                                               AND role.status = 'Active';

                                                                                                                                                                                                                                                                                                                                                                                                 IF actor_internal_id IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

                                                                                                                                                                                                                                                                                                                                                                                                     RAISE EXCEPTION 'Invalid department action actor.';

                                                                                                                                                                                                                                                                                                                                                                                                       END IF;



                                                                                                                                                                                                                                                                                                                                                                                                         department_code := upper(btrim(p_dept_code));

                                                                                                                                                                                                                                                                                                                                                                                                           IF department_code IS NULL

                                                                                                                                                                                                                                                                                                                                                                                                               OR length(department_code) NOT BETWEEN 1 AND 3

                                                                                                                                                                                                                                                                                                                                                                                                                   OR department_code !~ '^[A-Z0-9]+$'

                                                                                                                                                                                                                                                                                                                                                                                                                       OR p_operation IS NULL

                                                                                                                                                                                                                                                                                                                                                                                                                           OR p_operation NOT IN ('delete', 'restore') THEN

                                                                                                                                                                                                                                                                                                                                                                                                                               RAISE EXCEPTION 'Invalid department status action.';

                                                                                                                                                                                                                                                                                                                                                                                                                                 END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                   IF p_operation = 'restore' AND actor_role NOT IN ('admin', 'superadmin') THEN

                                                                                                                                                                                                                                                                                                                                                                                                                                       RAISE EXCEPTION 'Only managers can restore departments.';

                                                                                                                                                                                                                                                                                                                                                                                                                                         END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                           IF p_operation = 'delete' AND actor_role = 'user' AND NOT EXISTS (

                                                                                                                                                                                                                                                                                                                                                                                                                                               SELECT 1

                                                                                                                                                                                                                                                                                                                                                                                                                                                     FROM public.user_permission AS permission

                                                                                                                                                                                                                                                                                                                                                                                                                                                           JOIN public.rights AS right_row ON right_row.id = permission.right_id

                                                                                                                                                                                                                                                                                                                                                                                                                                                                WHERE permission.user_id = actor_internal_id

                                                                                                                                                                                                                                                                                                                                                                                                                                                                       AND permission.status = 'Active'

                                                                                                                                                                                                                                                                                                                                                                                                                                                                              AND right_row.status = 'Active'

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     AND right_row.code = 'HR_DEPARTMENT_DELETE'

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       ) THEN

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           RAISE EXCEPTION 'Department delete permission required.';

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             END IF;



                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               PERFORM set_config('app.current_user', p_actor_id::text, true);

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 UPDATE public.department

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      SET is_deleted = (p_operation = 'delete')

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         WHERE deptcode = department_code

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              AND is_deleted = (p_operation = 'restore');

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                IF NOT FOUND THEN

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    RAISE EXCEPTION 'Department not found or status already changed.';

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      END;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      $_$;


--
-- Name: change_job_status(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.change_job_status(p_actor_id uuid, p_job_code text, p_operation text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

                                                                                                                                                                                                                                                                                                                                                                                    DECLARE

                                                                                                                                                                                                                                                                                                                                                                                      actor_role text;

                                                                                                                                                                                                                                                                                                                                                                                        has_legacy_columns boolean;

                                                                                                                                                                                                                                                                                                                                                                                        BEGIN

                                                                                                                                                                                                                                                                                                                                                                                          SELECT role INTO actor_role FROM public.profiles

                                                                                                                                                                                                                                                                                                                                                                                            WHERE id = p_actor_id AND NOT is_blocked

                                                                                                                                                                                                                                                                                                                                                                                                AND approval_status IN ('active', 'approved');

                                                                                                                                                                                                                                                                                                                                                                                                  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

                                                                                                                                                                                                                                                                                                                                                                                                      RAISE EXCEPTION 'Invalid job action actor.';

                                                                                                                                                                                                                                                                                                                                                                                                        END IF;

                                                                                                                                                                                                                                                                                                                                                                                                          IF p_job_code IS NULL OR length(btrim(p_job_code)) NOT BETWEEN 1 AND 10

                                                                                                                                                                                                                                                                                                                                                                                                              OR upper(btrim(p_job_code)) !~ '^[A-Z0-9][A-Z0-9_-]*$'

                                                                                                                                                                                                                                                                                                                                                                                                                  OR p_operation IS NULL OR p_operation NOT IN ('delete', 'restore') THEN

                                                                                                                                                                                                                                                                                                                                                                                                                      RAISE EXCEPTION 'Invalid job status action.';

                                                                                                                                                                                                                                                                                                                                                                                                                        END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                          IF p_operation = 'restore' AND actor_role NOT IN ('admin', 'superadmin') THEN

                                                                                                                                                                                                                                                                                                                                                                                                                              RAISE EXCEPTION 'Only managers can restore jobs.';

                                                                                                                                                                                                                                                                                                                                                                                                                                END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                  IF p_operation = 'delete' AND actor_role = 'user' AND NOT EXISTS (

                                                                                                                                                                                                                                                                                                                                                                                                                                      SELECT 1 FROM public.user_rights user_right

                                                                                                                                                                                                                                                                                                                                                                                                                                          JOIN public.rights right_row ON right_row.id = user_right.right_id

                                                                                                                                                                                                                                                                                                                                                                                                                                              WHERE user_right.user_id = p_actor_id AND right_row.code = 'HR_JOB_DELETE'

                                                                                                                                                                                                                                                                                                                                                                                                                                                ) THEN

                                                                                                                                                                                                                                                                                                                                                                                                                                                    RAISE EXCEPTION 'Job delete permission required.';

                                                                                                                                                                                                                                                                                                                                                                                                                                                      END IF;



                                                                                                                                                                                                                                                                                                                                                                                                                                                        SELECT EXISTS (

                                                                                                                                                                                                                                                                                                                                                                                                                                                            SELECT 1 FROM information_schema.columns

                                                                                                                                                                                                                                                                                                                                                                                                                                                                WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'jobcode'

                                                                                                                                                                                                                                                                                                                                                                                                                                                                  ) INTO has_legacy_columns;



                                                                                                                                                                                                                                                                                                                                                                                                                                                                    PERFORM set_config('app.current_user', p_actor_id::text, true);

                                                                                                                                                                                                                                                                                                                                                                                                                                                                      IF has_legacy_columns THEN

                                                                                                                                                                                                                                                                                                                                                                                                                                                                          UPDATE public.job

                                                                                                                                                                                                                                                                                                                                                                                                                                                                              SET is_deleted = (p_operation = 'delete')

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  WHERE jobcode = upper(btrim(p_job_code))

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        AND is_deleted = (p_operation = 'restore');

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          ELSE

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              UPDATE public.job

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  SET status = CASE WHEN p_operation = 'delete' THEN 'Inactive' ELSE 'Active' END

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      WHERE job_code = upper(btrim(p_job_code))

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            AND status = CASE WHEN p_operation = 'delete' THEN 'Active' ELSE 'Inactive' END;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                IF NOT FOUND THEN

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    RAISE EXCEPTION 'Job not found or status already changed.';

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      END;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      $_$;


--
-- Name: change_sale_status(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.change_sale_status(p_actor_id uuid, p_trans_no text, p_operation text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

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

$_$;


--
-- Name: FUNCTION change_sale_status(p_actor_id uuid, p_trans_no text, p_operation text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.change_sale_status(p_actor_id uuid, p_trans_no text, p_operation text) IS 'Soft-deletes or restores one sale header; sale detail and payment rows are never changed.';


--
-- Name: count_customer_children(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.count_customer_children(p_cust_no text) RETURNS bigint
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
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


--
-- Name: FUNCTION count_customer_children(p_cust_no text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.count_customer_children(p_cust_no text) IS 'Read-only count of Active SALES that block soft deletion of the requested Customer.';


--
-- Name: count_product_children(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.count_product_children(p_prod_code text) RETURNS TABLE(active_salesdetail_lines bigint, active_price_rows bigint)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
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


--
-- Name: FUNCTION count_product_children(p_prod_code text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.count_product_children(p_prod_code text) IS 'Read-only counts of Active SALESDETAIL lines (blocking) and Active PRICEHIST rows (preserved, non-blocking).';


--
-- Name: count_products_created_between(timestamp with time zone, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.count_products_created_between(p_start timestamp with time zone, p_end timestamp with time zone) RETURNS bigint
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$
    SELECT count(*)
    FROM public.audit_log
    WHERE table_name = 'product'
      AND action = 'CREATED'
      AND occurred_at >= p_start
      AND occurred_at < p_end;
$$;


--
-- Name: FUNCTION count_products_created_between(p_start timestamp with time zone, p_end timestamp with time zone); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.count_products_created_between(p_start timestamp with time zone, p_end timestamp with time zone) IS 'Returns only an aggregate count of Product creation audit events in the given time window for the trusted server.';


--
-- Name: create_customer_form(uuid, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$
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
$_$;


--
-- Name: FUNCTION create_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.create_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text) IS 'Creates an Active customer using a validated caller-supplied customer number; no number is generated.';


--
-- Name: create_sale_header(uuid, date, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_sale_header(p_actor_id uuid, p_sales_date date, p_cust_no text, p_emp_no text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

DECLARE

  actor_role text;

  transaction_column text;

  date_column text;

  customer_column text;

  employee_column text;

  status_column text;

  deleted_column text;

  stamp_column text;

  next_number bigint;

  transaction_number text;

  sale_stamp text;

  active_customer boolean;

  active_employee boolean;

BEGIN

  SELECT role

    INTO actor_role

  FROM public.profiles

  WHERE id = p_actor_id

    AND NOT is_blocked

    AND approval_status IN ('active', 'approved');



  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

    RAISE EXCEPTION 'Invalid Sales actor.';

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

    RAISE EXCEPTION 'Sale add permission required.';

  END IF;



  IF p_sales_date IS NULL OR NOT isfinite(p_sales_date)

    OR p_cust_no IS NULL OR btrim(p_cust_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'

    OR p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$' THEN

    RAISE EXCEPTION 'Invalid Sale fields.';

  END IF;



  SELECT EXISTS (

    SELECT 1

    FROM public.customer AS customer

    WHERE COALESCE(

      to_jsonb(customer) ->> 'cust_no',

      to_jsonb(customer) ->> 'custno',

      to_jsonb(customer) ->> 'custNo'

    ) = btrim(p_cust_no)

      AND (

        (to_jsonb(customer) ? 'status' AND to_jsonb(customer) ->> 'status' = 'Active')

        OR (

          NOT (to_jsonb(customer) ? 'status')

          AND NOT COALESCE((to_jsonb(customer) ->> 'is_deleted')::boolean, true)

        )

      )

  ) INTO active_customer;

  IF NOT active_customer THEN

    RAISE EXCEPTION 'Customer not found or inactive.';

  END IF;



  SELECT EXISTS (

    SELECT 1

    FROM public.employee AS employee

    WHERE COALESCE(

      to_jsonb(employee) ->> 'emp_no',

      to_jsonb(employee) ->> 'empno',

      to_jsonb(employee) ->> 'empNo'

    ) = btrim(p_emp_no)

      AND (

        (to_jsonb(employee) ? 'status' AND to_jsonb(employee) ->> 'status' = 'Active')

        OR (

          NOT (to_jsonb(employee) ? 'status')

          AND NOT COALESCE((to_jsonb(employee) ->> 'is_deleted')::boolean, true)

        )

      )

  ) INTO active_employee;

  IF NOT active_employee THEN

    RAISE EXCEPTION 'Employee not found or inactive.';

  END IF;



  SELECT column_name

    INTO transaction_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'sales'

    AND column_name IN ('trans_no', 'transno', 'transNo')

  ORDER BY CASE column_name

    WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3

  END

  LIMIT 1;



  SELECT column_name

    INTO date_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'sales'

    AND column_name IN ('sales_date', 'salesdate', 'salesDate')

  ORDER BY CASE column_name

    WHEN 'sales_date' THEN 1 WHEN 'salesdate' THEN 2 ELSE 3

  END

  LIMIT 1;



  SELECT column_name

    INTO customer_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'sales'

    AND column_name IN ('cust_no', 'custno', 'custNo')

  ORDER BY CASE column_name

    WHEN 'cust_no' THEN 1 WHEN 'custno' THEN 2 ELSE 3

  END

  LIMIT 1;



  SELECT column_name

    INTO employee_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'sales'

    AND column_name IN ('emp_no', 'empno', 'empNo')

  ORDER BY CASE column_name

    WHEN 'emp_no' THEN 1 WHEN 'empno' THEN 2 ELSE 3

  END

  LIMIT 1;



  SELECT column_name

    INTO status_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'sales' AND column_name = 'status';



  SELECT column_name

    INTO deleted_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'sales' AND column_name = 'is_deleted';



  SELECT column_name

    INTO stamp_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'sales' AND column_name = 'stamp';



  IF transaction_column IS NULL OR date_column IS NULL

    OR customer_column IS NULL OR employee_column IS NULL

    OR stamp_column IS NULL OR (status_column IS NULL AND deleted_column IS NULL) THEN

    RAISE EXCEPTION 'The Sales header schema is incomplete.';

  END IF;



  PERFORM set_config('app.current_user', p_actor_id::text, true);



  LOOP

    next_number := nextval('public.sales_trans_no_seq');

    IF next_number > 99999999 THEN

      RAISE EXCEPTION 'Transaction number capacity exhausted.';

    END IF;

    transaction_number := 'T-' || lpad(next_number::text, 8, '0');

    sale_stamp := format(

      'CREATED %s %s',

      p_actor_id,

      to_char(CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila', 'YYYY-MM-DD FMHH12:MI AM')

    );



    BEGIN

      IF status_column IS NOT NULL THEN

        EXECUTE format(

          'INSERT INTO public.sales (%I, %I, %I, %I, %I, %I)

           VALUES ($1, $2, $3, $4, $5, $6)',

          transaction_column,

          date_column,

          customer_column,

          employee_column,

          status_column,

          stamp_column

        )

        USING transaction_number, p_sales_date, btrim(p_cust_no), btrim(p_emp_no), 'Active', sale_stamp;

      ELSE

        EXECUTE format(

          'INSERT INTO public.sales (%I, %I, %I, %I, %I, %I)

           VALUES ($1, $2, $3, $4, $5, $6)',

          transaction_column,

          date_column,

          customer_column,

          employee_column,

          deleted_column,

          stamp_column

        )

        USING transaction_number, p_sales_date, btrim(p_cust_no), btrim(p_emp_no), false, sale_stamp;

      END IF;

      RETURN transaction_number;

    EXCEPTION

      WHEN unique_violation THEN

        IF next_number = 99999999 THEN

          RAISE EXCEPTION 'Transaction number capacity exhausted.';

        END IF;

    END;

  END LOOP;

END;

$_$;


--
-- Name: FUNCTION create_sale_header(p_actor_id uuid, p_sales_date date, p_cust_no text, p_emp_no text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.create_sale_header(p_actor_id uuid, p_sales_date date, p_cust_no text, p_emp_no text) IS 'Creates an Active sale with a sequence-generated transaction number after validating the actor and active references.';


--
-- Name: current_app_access_role(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.current_app_access_role() RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$
    SELECT role.name
    FROM public.app_user AS app_user
    JOIN public.role AS role
      ON role.id = app_user.role_id
     AND role.status = 'Active'
    WHERE (
              app_user.email = lower(btrim(current_setting('app.current_user', TRUE)))
              OR app_user.auth_user_id::TEXT =
                 lower(btrim(current_setting('app.current_user', TRUE)))
          )
      AND app_user.status = 'Active'
      AND app_user.approval_status = 'approved'
      AND app_user.is_blocked = FALSE
    LIMIT 1;
$$;


--
-- Name: FUNCTION current_app_access_role(); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.current_app_access_role() IS 'Returns the active, approved, unblocked application role for the trusted transaction-local email or Supabase Auth UUID.';


--
-- Name: current_app_has_right(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.current_app_has_right(required_right_code text) RETURNS boolean
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$
DECLARE
    actor_email TEXT;
    actor_role TEXT;
    actor_identity TEXT := lower(btrim(current_setting('app.current_user', TRUE)));
BEGIN
    IF required_right_code IS NULL OR required_right_code NOT IN (
        'CUSTOMER_ADD', 'CUSTOMER_EDIT', 'CUSTOMER_DELETE',
        'PRODUCT_ADD', 'PRODUCT_EDIT', 'PRODUCT_DELETE',
        'PRODUCT_PRICE_ADD', 'PRODUCT_PRICE_EDIT', 'PRODUCT_PRICE_DELETE',
        'HR_EMPLOYEE_READ', 'HR_JOB_HISTORY_VIEW'
    ) THEN
        RETURN FALSE;
    END IF;

    SELECT app_user.email, role.name
      INTO actor_email, actor_role
      FROM public.app_user AS app_user
      JOIN public.role AS role
        ON role.id = app_user.role_id
       AND role.status = 'Active'
     WHERE (
               app_user.email = actor_identity
               OR app_user.auth_user_id::TEXT = actor_identity
           )
       AND app_user.status = 'Active'
       AND app_user.approval_status = 'approved'
       AND app_user.is_blocked = FALSE
     LIMIT 1;

    IF actor_role = 'Superadmin' THEN
        RETURN TRUE;
    END IF;

    IF actor_role IS NULL OR actor_role NOT IN ('Admin', 'User') THEN
        RETURN FALSE;
    END IF;

    RETURN EXISTS (
        SELECT 1
          FROM public.v_user_effective_rights AS effective_right
         WHERE effective_right.email = actor_email
           AND effective_right.right_code = required_right_code
           AND effective_right.granted = TRUE
    );
END;
$$;


--
-- Name: FUNCTION current_app_has_right(required_right_code text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.current_app_has_right(required_right_code text) IS 'Checks approved Customer, Product, and HR read rights for the trusted transaction-local application identity; Superadmin receives implicit grants.';


--
-- Name: customer_check_active_sales(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.customer_check_active_sales() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'public'
    AS $$ DECLARE active_sales bigint; BEGIN IF NEW.is_deleted AND NOT OLD.is_deleted THEN SELECT count(*) INTO active_sales FROM public.sales WHERE custno = OLD.cust_no AND NOT is_deleted; IF active_sales > 0 THEN RAISE EXCEPTION 'Cannot delete customer row: % active related record(s) still exist.', active_sales; END IF; END IF; RETURN NEW; END; $$;


--
-- Name: customer_sync_status(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.customer_sync_status() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'public'
    AS $$ BEGIN IF TG_OP = 'INSERT' THEN IF NEW.status IS NULL THEN NEW.status := CASE WHEN NEW.is_deleted THEN 'Inactive' ELSE 'Active' END; ELSE IF NEW.status NOT IN ('Active', 'Inactive') THEN RAISE EXCEPTION 'Invalid customer status.'; END IF; NEW.is_deleted := NEW.status = 'Inactive'; END IF; ELSIF NEW.status IS DISTINCT FROM OLD.status THEN IF NEW.status IS NULL OR NEW.status NOT IN ('Active', 'Inactive') THEN RAISE EXCEPTION 'Invalid customer status.'; END IF; IF NEW.is_deleted IS DISTINCT FROM OLD.is_deleted AND NEW.is_deleted IS DISTINCT FROM (NEW.status = 'Inactive') THEN RAISE EXCEPTION 'Conflicting customer status and is_deleted values.'; END IF; NEW.is_deleted := NEW.status = 'Inactive'; ELSIF NEW.is_deleted IS DISTINCT FROM OLD.is_deleted THEN NEW.status := CASE WHEN NEW.is_deleted THEN 'Inactive' ELSE 'Active' END; END IF; RETURN NEW; END; $$;


--
-- Name: delete_customer_product_price(uuid, text, text, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_eff_date date) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

                                                                       DECLARE

                                                                         actor_role text;

                                                                           price_status text;

                                                                           BEGIN

                                                                             SELECT role INTO actor_role

                                                                               FROM public.profiles

                                                                                 WHERE id = p_actor_id

                                                                                     AND NOT is_blocked

                                                                                         AND approval_status IN ('active', 'approved');



                                                                                           IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

                                                                                               RAISE EXCEPTION 'Invalid customer product price action actor.';

                                                                                                 END IF;

                                                                                                   IF p_cust_no IS NULL OR length(p_cust_no) > 10

                                                                                                       OR p_cust_no !~ '^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$' THEN

                                                                                                           RAISE EXCEPTION 'Invalid customer number.';

                                                                                                             END IF;

                                                                                                               IF p_prod_code IS NULL

                                                                                                                   OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN

                                                                                                                       RAISE EXCEPTION 'Invalid product code.';

                                                                                                                         END IF;

                                                                                                                           IF p_eff_date IS NULL OR p_eff_date > CURRENT_DATE THEN

                                                                                                                               RAISE EXCEPTION 'Price effective date cannot be in the future.';

                                                                                                                                 END IF;

                                                                                                                                   IF actor_role = 'user' AND NOT EXISTS (

                                                                                                                                       SELECT 1

                                                                                                                                           FROM public.user_rights AS user_right

                                                                                                                                               JOIN public.rights AS right_row ON right_row.id = user_right.right_id

                                                                                                                                                   WHERE user_right.user_id = p_actor_id

                                                                                                                                                         AND right_row.code = 'CUSTOMER_PRICE_DELETE'

                                                                                                                                                               AND right_row.status = 'Active'

                                                                                                                                                                 ) THEN

                                                                                                                                                                     RAISE EXCEPTION 'Customer price delete permission required.';

                                                                                                                                                                       END IF;

                                                                                                                                                                         IF NOT EXISTS (

                                                                                                                                                                             SELECT 1 FROM public.customer

                                                                                                                                                                                 WHERE cust_no = p_cust_no AND status = 'Active'

                                                                                                                                                                                   ) THEN

                                                                                                                                                                                       RAISE EXCEPTION 'Customer not found or inactive.';

                                                                                                                                                                                         END IF;

                                                                                                                                                                                           IF NOT EXISTS (

                                                                                                                                                                                               SELECT 1 FROM public.product

                                                                                                                                                                                                   WHERE prod_code = p_prod_code AND status = 'Active'

                                                                                                                                                                                                     ) THEN

                                                                                                                                                                                                         RAISE EXCEPTION 'Product not found or inactive.';

                                                                                                                                                                                                           END IF;



                                                                                                                                                                                                             SELECT status INTO price_status

                                                                                                                                                                                                               FROM public.customer_product_pricehist

                                                                                                                                                                                                                 WHERE cust_no = p_cust_no

                                                                                                                                                                                                                     AND prod_code = p_prod_code

                                                                                                                                                                                                                         AND eff_date = p_eff_date

                                                                                                                                                                                                                           FOR UPDATE;

                                                                                                                                                                                                                             IF price_status IS DISTINCT FROM 'Active' THEN

                                                                                                                                                                                                                                 RAISE EXCEPTION 'Customer product price not found or inactive.';

                                                                                                                                                                                                                                   END IF;



                                                                                                                                                                                                                                     PERFORM set_config('app.current_user', p_actor_id::text, true);

                                                                                                                                                                                                                                       UPDATE public.customer_product_pricehist

                                                                                                                                                                                                                                         SET status = 'Inactive'

                                                                                                                                                                                                                                           WHERE cust_no = p_cust_no

                                                                                                                                                                                                                                               AND prod_code = p_prod_code

                                                                                                                                                                                                                                                   AND eff_date = p_eff_date

                                                                                                                                                                                                                                                       AND status = 'Active';

                                                                                                                                                                                                                                                         IF NOT FOUND THEN

                                                                                                                                                                                                                                                             RAISE EXCEPTION 'Customer product price not found or inactive.';

                                                                                                                                                                                                                                                               END IF;

                                                                                                                                                                                                                                                               END;

                                                                                                                                                                                                                                                               $_$;


--
-- Name: delete_product_price(uuid, text, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_product_price(p_actor_id uuid, p_prod_code text, p_eff_date date) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$
DECLARE
  actor_role text;
  product_column text;
  effective_column text;
  active_predicate text;
  price_exists boolean;
  updated_rows integer;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid product price action actor.';
  END IF;
  IF p_prod_code IS NULL OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN
    RAISE EXCEPTION 'Invalid product code.';
  END IF;
  IF p_eff_date IS NULL THEN
    RAISE EXCEPTION 'Price effective date cannot be in the future.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND right_row.code = 'PRODUCT_PRICE_DELETE'
      AND right_row.status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product price delete permission required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.product
    WHERE prod_code = p_prod_code AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;

  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END
  INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END
  INTO effective_column;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    active_predicate := 'status = ''Active''';
    IF EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
    ) THEN
      active_predicate := active_predicate || ' AND NOT is_deleted';
    END IF;
  ELSIF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
  ) THEN
    active_predicate := 'NOT is_deleted';
  ELSE
    RAISE EXCEPTION 'Product price history does not support soft delete.';
  END IF;

  EXECUTE format(
    'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2 AND %s)',
    product_column,
    effective_column,
    active_predicate
  )
  INTO price_exists
  USING p_prod_code, p_eff_date;
  IF NOT price_exists THEN
    RAISE EXCEPTION 'Product price not found or inactive.';
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    IF EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
    ) THEN
      EXECUTE format(
        'UPDATE public.pricehist SET status = ''Inactive'', is_deleted = true WHERE %I = $1 AND %I = $2 AND status = ''Active'' AND NOT is_deleted',
        product_column,
        effective_column
      )
      USING p_prod_code, p_eff_date;
    ELSE
      EXECUTE format(
        'UPDATE public.pricehist SET status = ''Inactive'' WHERE %I = $1 AND %I = $2 AND status = ''Active''',
        product_column,
        effective_column
      )
      USING p_prod_code, p_eff_date;
    END IF;
  ELSE
    EXECUTE format(
      'UPDATE public.pricehist SET is_deleted = true WHERE %I = $1 AND %I = $2 AND NOT is_deleted',
      product_column,
      effective_column
    )
    USING p_prod_code, p_eff_date;
  END IF;
  GET DIAGNOSTICS updated_rows = ROW_COUNT;
  IF updated_rows = 0 THEN
    RAISE EXCEPTION 'Product price not found or inactive.';
  END IF;
END;
$_$;


--
-- Name: delete_sale_detail(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

DECLARE

  trans_column text;

  product_column text;

  status_column text;

  deleted_column text;

  line_status text;

  sale_status text;

  action_stamp text;

BEGIN

  PERFORM public.s4_dev02_require_sale_detail_right(p_actor_id, 'SALES_SALE_DETAIL_DELETE');



  IF p_trans_no IS NULL OR p_trans_no !~ '^T-[0-9]{1,8}$'

    OR p_prod_code IS NULL OR btrim(p_prod_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$' THEN

    RAISE EXCEPTION 'Invalid Sale Detail key.';

  END IF;



  SELECT column_name INTO trans_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail'

    AND column_name IN ('trans_no', 'transno', 'transNo')

  ORDER BY CASE column_name WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END

  LIMIT 1;

  SELECT column_name INTO product_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail'

    AND column_name IN ('prod_code', 'prodcode', 'prodCode')

  ORDER BY CASE column_name WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END

  LIMIT 1;

  SELECT column_name INTO status_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'status';

  SELECT column_name INTO deleted_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'is_deleted';



  IF trans_column IS NULL OR product_column IS NULL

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

    trans_column,

    product_column

  )

  INTO line_status

  USING p_trans_no, btrim(p_prod_code);



  IF line_status IS DISTINCT FROM 'Active' THEN

    RAISE EXCEPTION 'Active Sale Detail line not found.';

  END IF;



  PERFORM set_config('app.current_user', p_actor_id::text, true);

  action_stamp := 'DELETED system';

  IF status_column IS NOT NULL THEN

    EXECUTE format(

      'UPDATE public.salesdetail

          SET %I = ''Inactive''

        WHERE %I = $1 AND %I = $2',

      status_column,

      trans_column,

      product_column

    )

    USING p_trans_no, btrim(p_prod_code);

  ELSE

    EXECUTE format(

      'UPDATE public.salesdetail

          SET %I = TRUE

        WHERE %I = $1 AND %I = $2',

      deleted_column,

      trans_column,

      product_column

    )

    USING p_trans_no, btrim(p_prod_code);

  END IF;

END;

$_$;


--
-- Name: FUNCTION delete_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.delete_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text) IS 'Soft-deletes an active sale detail line after enforcing Delete Sale Detail.';


--
-- Name: edit_customer_product_price(uuid, text, text, date, date, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.edit_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_original_eff_date date, p_eff_date date, p_unit_price numeric) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

              DECLARE

                actor_role text;

                  price_status text;

                  BEGIN

                    SELECT role INTO actor_role

                      FROM public.profiles

                        WHERE id = p_actor_id

                            AND NOT is_blocked

                                AND approval_status IN ('active', 'approved');



                                  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

                                      RAISE EXCEPTION 'Invalid customer product price action actor.';

                                        END IF;

                                          IF p_cust_no IS NULL OR length(p_cust_no) > 10

                                              OR p_cust_no !~ '^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$' THEN

                                                  RAISE EXCEPTION 'Invalid customer number.';

                                                    END IF;

                                                      IF p_prod_code IS NULL

                                                          OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN

                                                              RAISE EXCEPTION 'Invalid product code.';

                                                                END IF;

                                                                  IF p_original_eff_date IS NULL OR p_eff_date IS NULL

                                                                      OR p_original_eff_date > CURRENT_DATE OR p_eff_date > CURRENT_DATE THEN

                                                                          RAISE EXCEPTION 'Price effective date cannot be in the future.';

                                                                            END IF;

                                                                              IF p_unit_price IS NULL OR p_unit_price <= 0 OR p_unit_price > 99999999.99 THEN

                                                                                  RAISE EXCEPTION 'Invalid unit price.';

                                                                                    END IF;

                                                                                      IF actor_role = 'user' AND NOT EXISTS (

                                                                                          SELECT 1

                                                                                              FROM public.user_rights AS user_right

                                                                                                  JOIN public.rights AS right_row ON right_row.id = user_right.right_id

                                                                                                      WHERE user_right.user_id = p_actor_id

                                                                                                            AND right_row.code = 'CUSTOMER_PRICE_EDIT'

                                                                                                                  AND right_row.status = 'Active'

                                                                                                                    ) THEN

                                                                                                                        RAISE EXCEPTION 'Customer price edit permission required.';

                                                                                                                          END IF;

                                                                                                                            IF NOT EXISTS (

                                                                                                                                SELECT 1 FROM public.customer

                                                                                                                                    WHERE cust_no = p_cust_no AND status = 'Active'

                                                                                                                                      ) THEN

                                                                                                                                          RAISE EXCEPTION 'Customer not found or inactive.';

                                                                                                                                            END IF;

                                                                                                                                              IF NOT EXISTS (

                                                                                                                                                  SELECT 1 FROM public.product

                                                                                                                                                      WHERE prod_code = p_prod_code AND status = 'Active'

                                                                                                                                                        ) THEN

                                                                                                                                                            RAISE EXCEPTION 'Product not found or inactive.';

                                                                                                                                                              END IF;



                                                                                                                                                                SELECT status INTO price_status

                                                                                                                                                                  FROM public.customer_product_pricehist

                                                                                                                                                                    WHERE cust_no = p_cust_no

                                                                                                                                                                        AND prod_code = p_prod_code

                                                                                                                                                                            AND eff_date = p_original_eff_date

                                                                                                                                                                              FOR UPDATE;

                                                                                                                                                                                IF price_status IS DISTINCT FROM 'Active' THEN

                                                                                                                                                                                    RAISE EXCEPTION 'Customer product price not found or inactive.';

                                                                                                                                                                                      END IF;



                                                                                                                                                                                        IF p_eff_date <> p_original_eff_date AND EXISTS (

                                                                                                                                                                                            SELECT 1

                                                                                                                                                                                                FROM public.customer_product_pricehist

                                                                                                                                                                                                    WHERE cust_no = p_cust_no

                                                                                                                                                                                                          AND prod_code = p_prod_code

                                                                                                                                                                                                                AND eff_date = p_eff_date

                                                                                                                                                                                                                  ) THEN

                                                                                                                                                                                                                      RAISE EXCEPTION 'A customer product price already exists for this effective date.';

                                                                                                                                                                                                                        END IF;



                                                                                                                                                                                                                          PERFORM set_config('app.current_user', p_actor_id::text, true);

                                                                                                                                                                                                                            UPDATE public.customer_product_pricehist

                                                                                                                                                                                                                              SET eff_date = p_eff_date,

                                                                                                                                                                                                                                    unit_price = p_unit_price

                                                                                                                                                                                                                                      WHERE cust_no = p_cust_no

                                                                                                                                                                                                                                          AND prod_code = p_prod_code

                                                                                                                                                                                                                                              AND eff_date = p_original_eff_date

                                                                                                                                                                                                                                                  AND status = 'Active';

                                                                                                                                                                                                                                                    IF NOT FOUND THEN

                                                                                                                                                                                                                                                        RAISE EXCEPTION 'Customer product price not found or inactive.';

                                                                                                                                                                                                                                                          END IF;

                                                                                                                                                                                                                                                          EXCEPTION

                                                                                                                                                                                                                                                            WHEN unique_violation THEN

                                                                                                                                                                                                                                                                RAISE EXCEPTION 'A customer product price already exists for this effective date.';

                                                                                                                                                                                                                                                                END;

                                                                                                                                                                                                                                                                $_$;


--
-- Name: edit_product_form(uuid, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.edit_product_form(p_actor_id uuid, p_prod_code text, p_description text, p_unit text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$ DECLARE actor_role text; BEGIN SELECT role INTO actor_role FROM public.profiles WHERE id=p_actor_id AND NOT is_blocked AND approval_status IN ('active','approved'); IF actor_role IS NULL THEN RAISE EXCEPTION 'Invalid product action actor.'; END IF; IF p_prod_code IS NULL OR p_prod_code !~ '^P-[0-9]{1,8}$' THEN RAISE EXCEPTION 'Invalid product code.'; END IF; IF p_description IS NULL OR length(btrim(p_description)) NOT BETWEEN 1 AND 200 THEN RAISE EXCEPTION 'Invalid product description.'; END IF; IF p_unit IS NULL OR length(btrim(p_unit)) NOT BETWEEN 1 AND 20 THEN RAISE EXCEPTION 'Invalid product unit.'; END IF; IF actor_role='user' AND NOT EXISTS (SELECT 1 FROM public.user_rights ur JOIN public.rights r ON r.id=ur.right_id WHERE ur.user_id=p_actor_id AND r.code='PRODUCT_EDIT') THEN RAISE EXCEPTION 'Product edit permission required.'; END IF; PERFORM set_config('app.current_user',p_actor_id::text,true); UPDATE public.product SET description=btrim(p_description),unit=btrim(p_unit) WHERE prod_code=p_prod_code AND status='Active'; IF NOT FOUND THEN RAISE EXCEPTION 'Product not found or inactive.'; END IF; END; $_$;


--
-- Name: edit_product_price(uuid, text, date, date, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.edit_product_price(p_actor_id uuid, p_prod_code text, p_original_eff_date date, p_eff_date date, p_unit_price numeric) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$
DECLARE
  actor_role text;
  product_column text;
  effective_column text;
  price_column text;
  active_predicate text;
  price_exists boolean;
  duplicate_exists boolean;
  updated_rows integer;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid product price action actor.';
  END IF;
  IF p_prod_code IS NULL OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN
    RAISE EXCEPTION 'Invalid product code.';
  END IF;
  IF p_original_eff_date IS NULL OR p_eff_date IS NULL THEN
    RAISE EXCEPTION 'Price effective date cannot be in the future.';
  END IF;
  IF p_unit_price IS NULL OR p_unit_price < 0 OR p_unit_price > 99999999.99 THEN
    RAISE EXCEPTION 'Invalid unit price.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND right_row.code = 'PRODUCT_PRICE_EDIT'
      AND right_row.status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product price edit permission required.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.product
    WHERE prod_code = p_prod_code AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Product not found or inactive.';
  END IF;

  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'
  ) THEN 'prod_code' ELSE 'prodcode' END
  INTO product_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'
  ) THEN 'eff_date' ELSE 'effdate' END
  INTO effective_column;
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'unit_price'
  ) THEN 'unit_price' ELSE 'unitprice' END
  INTO price_column;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) THEN
    active_predicate := 'status = ''Active''';
    IF EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
    ) THEN
      active_predicate := active_predicate || ' AND NOT is_deleted';
    END IF;
  ELSIF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
  ) THEN
    active_predicate := 'NOT is_deleted';
  ELSE
    active_predicate := 'TRUE';
  END IF;

  EXECUTE format(
    'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2 AND %s)',
    product_column,
    effective_column,
    active_predicate
  )
  INTO price_exists
  USING p_prod_code, p_original_eff_date;
  IF NOT price_exists THEN
    RAISE EXCEPTION 'Product price not found or inactive.';
  END IF;

  IF p_original_eff_date IS DISTINCT FROM p_eff_date THEN
    EXECUTE format(
      'SELECT EXISTS (SELECT 1 FROM public.pricehist WHERE %I = $1 AND %I = $2)',
      product_column,
      effective_column
    )
    INTO duplicate_exists
    USING p_prod_code, p_eff_date;
    IF duplicate_exists THEN
      RAISE EXCEPTION 'A price already exists for this product and effective date.';
    END IF;
  END IF;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  EXECUTE format(
    'UPDATE public.pricehist SET %I = $1, %I = $2 WHERE %I = $3 AND %I = $4 AND %s',
    effective_column,
    price_column,
    product_column,
    effective_column,
    active_predicate
  )
  USING p_eff_date, p_unit_price, p_prod_code, p_original_eff_date;
  GET DIAGNOSTICS updated_rows = ROW_COUNT;
  IF updated_rows = 0 THEN
    RAISE EXCEPTION 'Product price not found or inactive.';
  END IF;
END;
$_$;


--
-- Name: edit_sale_detail(uuid, text, text, text, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.edit_sale_detail(p_actor_id uuid, p_trans_no text, p_original_prod_code text, p_prod_code text, p_quantity numeric) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

DECLARE

  trans_column text;

  product_column text;

  quantity_column text;

  status_column text;

  deleted_column text;

  stamp_column text;

  sale_status text;

  sale_date date;

  product_status text;

  line_status text;

  unit_price numeric;

BEGIN

  PERFORM public.s4_dev02_require_sale_detail_right(p_actor_id, 'SALES_SALE_DETAIL_EDIT');



  IF p_trans_no IS NULL OR p_trans_no !~ '^T-[0-9]{1,8}$'

    OR p_original_prod_code IS NULL

    OR btrim(p_original_prod_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'

    OR p_prod_code IS NULL

    OR btrim(p_prod_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'

    OR p_quantity IS NULL OR p_quantity <= 0

    OR p_quantity > 99999999.99 OR p_quantity <> round(p_quantity, 2) THEN

    RAISE EXCEPTION 'Invalid Sale Detail fields.';

  END IF;



  SELECT column_name INTO trans_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail'

    AND column_name IN ('trans_no', 'transno', 'transNo')

  ORDER BY CASE column_name WHEN 'trans_no' THEN 1 WHEN 'transno' THEN 2 ELSE 3 END

  LIMIT 1;

  SELECT column_name INTO product_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail'

    AND column_name IN ('prod_code', 'prodcode', 'prodCode')

  ORDER BY CASE column_name WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END

  LIMIT 1;

  SELECT column_name INTO quantity_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail'

    AND column_name IN ('quantity', 'qty')

  ORDER BY CASE column_name WHEN 'quantity' THEN 1 ELSE 2 END

  LIMIT 1;

  SELECT column_name INTO status_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'status';

  SELECT column_name INTO deleted_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'is_deleted';

  SELECT column_name INTO stamp_column

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'salesdetail' AND column_name = 'stamp';



  IF trans_column IS NULL OR product_column IS NULL OR quantity_column IS NULL

    OR stamp_column IS NULL OR (status_column IS NULL AND deleted_column IS NULL) THEN

    RAISE EXCEPTION 'The Sale Detail schema is incomplete.';

  END IF;



  SELECT public.s4_dev02_effective_status(to_jsonb(sale)),

         COALESCE(

           to_jsonb(sale) ->> 'sales_date',

           to_jsonb(sale) ->> 'salesdate',

           to_jsonb(sale) ->> 'salesDate'

         )::date

    INTO sale_status, sale_date

  FROM public.sales AS sale

  WHERE COALESCE(

    to_jsonb(sale) ->> 'trans_no',

    to_jsonb(sale) ->> 'transno',

    to_jsonb(sale) ->> 'transNo'

  ) = p_trans_no

  FOR UPDATE;



  IF sale_status IS DISTINCT FROM 'Active' OR sale_date IS NULL THEN

    RAISE EXCEPTION 'Sale not found or inactive.';

  END IF;



  EXECUTE format(

    'SELECT public.s4_dev02_effective_status(to_jsonb(detail))

       FROM public.salesdetail AS detail

      WHERE detail.%I = $1 AND detail.%I = $2

      FOR UPDATE',

    trans_column,

    product_column

  )

  INTO line_status

  USING p_trans_no, btrim(p_original_prod_code);



  IF line_status IS DISTINCT FROM 'Active' THEN

    RAISE EXCEPTION 'Active Sale Detail line not found.';

  END IF;



  SELECT public.s4_dev02_effective_status(to_jsonb(product))

    INTO product_status

  FROM public.product AS product

  WHERE COALESCE(

    to_jsonb(product) ->> 'prod_code',

    to_jsonb(product) ->> 'prodcode',

    to_jsonb(product) ->> 'prodCode'

  ) = btrim(p_prod_code)

  FOR KEY SHARE;



  IF product_status IS DISTINCT FROM 'Active' THEN

    RAISE EXCEPTION 'Product not found or inactive.';

  END IF;



  unit_price := public.get_price_as_of(btrim(p_prod_code), sale_date);

  IF unit_price IS NULL THEN

    RAISE EXCEPTION 'No active product price exists on the sale date.';

  END IF;



  PERFORM set_config('app.current_user', p_actor_id::text, true);

  IF status_column IS NOT NULL THEN

    EXECUTE format(

      'UPDATE public.salesdetail

          SET %I = $1, %I = $2

        WHERE %I = $3 AND %I = $4',

      product_column,

      quantity_column,

      trans_column,

      product_column

    )

    USING btrim(p_prod_code), p_quantity, p_trans_no, btrim(p_original_prod_code);

  ELSE

    EXECUTE format(

      'UPDATE public.salesdetail

          SET %I = $1, %I = $2

        WHERE %I = $3 AND %I = $4',

      product_column,

      quantity_column,

      trans_column,

      product_column

    )

    USING btrim(p_prod_code), p_quantity, p_trans_no, btrim(p_original_prod_code);

  END IF;

EXCEPTION

  WHEN unique_violation THEN

    RAISE EXCEPTION 'A Sale Detail line for the selected product already exists.';

END;

$_$;


--
-- Name: FUNCTION edit_sale_detail(p_actor_id uuid, p_trans_no text, p_original_prod_code text, p_prod_code text, p_quantity numeric); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.edit_sale_detail(p_actor_id uuid, p_trans_no text, p_original_prod_code text, p_prod_code text, p_quantity numeric) IS 'Edits an active sale detail line after enforcing Edit Sale Detail and active product/effective price checks.';


--
-- Name: get_current_product_price(text, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_current_product_price(p_prod_code text, p_as_of_date date DEFAULT CURRENT_DATE) RETURNS numeric
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

    DECLARE

      product_column text;

        effective_column text;

          price_column text;

            current_price numeric;

            BEGIN

              IF p_prod_code IS NULL OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN

                  RAISE EXCEPTION 'Invalid product code.';

                    END IF;



                      SELECT CASE WHEN EXISTS (

                          SELECT 1 FROM information_schema.columns

                              WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'prod_code'

                                ) THEN 'prod_code' ELSE 'prodcode' END INTO product_column;

                                  SELECT CASE WHEN EXISTS (

                                      SELECT 1 FROM information_schema.columns

                                          WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'eff_date'

                                            ) THEN 'eff_date' ELSE 'effdate' END INTO effective_column;

                                              SELECT CASE WHEN EXISTS (

                                                  SELECT 1 FROM information_schema.columns

                                                      WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'unit_price'

                                                        ) THEN 'unit_price' ELSE 'unitprice' END INTO price_column;



                                                          IF EXISTS (

                                                              SELECT 1 FROM information_schema.columns

                                                                  WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'

                                                                    ) THEN

                                                                        EXECUTE format(

                                                                              'SELECT %I FROM public.pricehist WHERE %I = $1 AND %I <= $2 AND status = ''Active'' AND %I > 0 ORDER BY %I DESC LIMIT 1',

                                                                                    price_column, product_column, effective_column, price_column, effective_column

                                                                                        ) INTO current_price USING p_prod_code, p_as_of_date;

                                                                                          ELSE

                                                                                              EXECUTE format(

                                                                                                    'SELECT %I FROM public.pricehist WHERE %I = $1 AND %I <= $2 AND NOT is_deleted AND %I > 0 ORDER BY %I DESC LIMIT 1',

                                                                                                          price_column, product_column, effective_column, price_column, effective_column

                                                                                                              ) INTO current_price USING p_prod_code, p_as_of_date;

                                                                                                                END IF;



                                                                                                                  RETURN current_price;

                                                                                                                  END;

                                                                                                                  $_$;


--
-- Name: get_price_as_of(text, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_price_as_of(p_prod_code text, p_as_of date) RETURNS numeric
    LANGUAGE sql STABLE
    AS $$

            SELECT pricehist.unitprice

            FROM public.pricehist AS pricehist

            WHERE pricehist.prodcode = p_prod_code

              AND pricehist.effdate <= p_as_of

              AND NOT pricehist.is_deleted

            ORDER BY pricehist.effdate DESC

            LIMIT 1

        $$;


--
-- Name: FUNCTION get_price_as_of(p_prod_code text, p_as_of date); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.get_price_as_of(p_prod_code text, p_as_of date) IS 'Returns the latest Active price effective on or before the requested date; Inactive rows are soft-deleted history and must not affect prices.';


--
-- Name: get_prices_as_of(date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_prices_as_of(p_as_of date) RETURNS TABLE(prod_code text, description text, unit text, price numeric)
    LANGUAGE sql STABLE
    AS $$

            SELECT product.prod_code::TEXT,

                   product.description::TEXT,

                   product.unit::TEXT,

                   public.get_price_as_of(product.prod_code::TEXT, p_as_of)

            FROM public.product AS product

            ORDER BY product.prod_code

        $$;


--
-- Name: FUNCTION get_prices_as_of(p_as_of date); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.get_prices_as_of(p_as_of date) IS 'Returns every product and its effective Active price on the requested date, including products with no qualifying price.';


--
-- Name: guard_customer_product_write(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.guard_customer_product_write() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'public'
    AS $$
DECLARE
    add_right TEXT;
    edit_right TEXT;
    delete_right TEXT;
    data_changed BOOLEAN;
BEGIN
    CASE TG_TABLE_NAME
        WHEN 'customer' THEN
            add_right := 'CUSTOMER_ADD';
            edit_right := 'CUSTOMER_EDIT';
            delete_right := 'CUSTOMER_DELETE';
        WHEN 'product' THEN
            add_right := 'PRODUCT_ADD';
            edit_right := 'PRODUCT_EDIT';
            delete_right := 'PRODUCT_DELETE';
        WHEN 'pricehist' THEN
            add_right := 'PRODUCT_PRICE_ADD';
            edit_right := 'PRODUCT_PRICE_EDIT';
            delete_right := 'PRODUCT_PRICE_DELETE';
        ELSE
            RAISE EXCEPTION 'Unsupported table for customer/product write guard: %', TG_TABLE_NAME
                USING ERRCODE = '22023';
    END CASE;

    IF TG_OP = 'INSERT' THEN
        IF NEW.status <> 'Active' THEN
            RAISE EXCEPTION 'New customer, product, and price-history rows must start Active.'
                USING ERRCODE = '23514';
        END IF;

        IF NOT public.current_app_has_right(add_right) THEN
            RAISE EXCEPTION 'The current application user lacks permission %.', add_right
                USING ERRCODE = '42501';
        END IF;
        RETURN NEW;
    END IF;

    data_changed :=
        (to_jsonb(NEW) - ARRAY['status', 'stamp', 'is_deleted'])
        IS DISTINCT FROM
        (to_jsonb(OLD) - ARRAY['status', 'stamp', 'is_deleted']);

    IF OLD.status IS DISTINCT FROM NEW.status THEN
        IF OLD.status = 'Active' AND NEW.status = 'Inactive' THEN
            IF NOT public.current_app_has_right(delete_right) THEN
                RAISE EXCEPTION 'The current application user lacks permission %.', delete_right
                    USING ERRCODE = '42501';
            END IF;
        ELSIF OLD.status = 'Inactive' AND NEW.status = 'Active' THEN
            IF NOT public.current_app_has_right(edit_right) THEN
                RAISE EXCEPTION 'The current application user lacks permission % to restore the row.', edit_right
                    USING ERRCODE = '42501';
            END IF;
        ELSE
            RAISE EXCEPTION 'Unsupported status transition from % to %.', OLD.status, NEW.status
                USING ERRCODE = '23514';
        END IF;
    END IF;

    IF data_changed AND NOT public.current_app_has_right(edit_right) THEN
        RAISE EXCEPTION 'The current application user lacks permission %.', edit_right
            USING ERRCODE = '42501';
    END IF;

    RETURN NEW;
END;
$$;


--
-- Name: FUNCTION guard_customer_product_write(); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.guard_customer_product_write() IS 'Enforces module add/edit/delete rights, requires new rows to start Active, and permits soft deletion only through status.';


--
-- Name: guard_user_permission_changes(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.guard_user_permission_changes() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$

DECLARE

    grantor_role TEXT;

BEGIN

    IF TG_OP IN ('DELETE', 'TRUNCATE') THEN

        RAISE EXCEPTION 'Physical deletion of user permissions is forbidden; set status to Inactive.';

    END IF;



    IF NEW.status = 'Active' THEN

        SELECT role.name

          INTO grantor_role

          FROM public.app_user AS grantor

          JOIN public.role AS role ON role.id = grantor.role_id

         WHERE grantor.id = NEW.granted_by

           AND grantor.status = 'Active'

           AND grantor.is_blocked = FALSE

           AND role.status = 'Active';



        IF grantor_role IS NULL OR grantor_role NOT IN ('Admin', 'Superadmin') THEN

            RAISE EXCEPTION 'Only an active Admin or Superadmin may grant or reactivate permissions.';

        END IF;

    END IF;



    RETURN NEW;

END;

$$;


--
-- Name: health_check(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.health_check() RETURNS boolean
    LANGUAGE sql STABLE
    AS $$

  select true;

$$;


--
-- Name: list_audit_log(uuid, text, text, text, text, timestamp with time zone, timestamp with time zone, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.list_audit_log(p_actor_id uuid, p_search text DEFAULT NULL::text, p_table_name text DEFAULT NULL::text, p_action text DEFAULT NULL::text, p_actor text DEFAULT NULL::text, p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0) RETURNS TABLE(id bigint, table_name text, record_key text, action text, app_user text, db_user text, occurred_at timestamp with time zone, old_values jsonb, new_values jsonb)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$

DECLARE

  actor_role text;

BEGIN

  SELECT role

    INTO actor_role

  FROM public.profiles

  WHERE id = p_actor_id

    AND NOT is_blocked

    AND approval_status IN ('active', 'approved');



  IF actor_role IS DISTINCT FROM 'superadmin' THEN

    RAISE EXCEPTION 'Only Superadmins can view the Audit Log.';

  END IF;



  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 200 THEN

    RAISE EXCEPTION 'Invalid Audit Log limit.';

  END IF;

  IF p_offset IS NULL OR p_offset < 0 THEN

    RAISE EXCEPTION 'Invalid Audit Log offset.';

  END IF;

  IF p_action IS NOT NULL

    AND btrim(p_action) NOT IN ('CREATED', 'EDITED', 'DELETED', 'RESTORED') THEN

    RAISE EXCEPTION 'Invalid Audit Log action.';

  END IF;

  IF p_from IS NOT NULL AND p_to IS NOT NULL AND p_from > p_to THEN

    RAISE EXCEPTION 'Invalid Audit Log date range.';

  END IF;



  RETURN QUERY

  SELECT audit_row.id,

         audit_row.table_name,

         audit_row.record_key,

         audit_row.action,

         audit_row.app_user,

         audit_row.db_user,

         audit_row.occurred_at,

         audit_row.old_values,

         audit_row.new_values

  FROM public.audit_log AS audit_row

  WHERE (p_search IS NULL OR btrim(p_search) = ''

         OR audit_row.table_name ILIKE '%' || btrim(p_search) || '%'

         OR audit_row.record_key ILIKE '%' || btrim(p_search) || '%'

         OR audit_row.app_user ILIKE '%' || btrim(p_search) || '%'

         OR audit_row.db_user ILIKE '%' || btrim(p_search) || '%')

    AND (p_table_name IS NULL OR btrim(p_table_name) = ''

         OR audit_row.table_name = btrim(p_table_name))

    AND (p_action IS NULL OR btrim(p_action) = ''

         OR audit_row.action = btrim(p_action))

    AND (p_actor IS NULL OR btrim(p_actor) = ''

         OR audit_row.app_user = btrim(p_actor))

    AND (p_from IS NULL OR audit_row.occurred_at >= p_from)

    AND (p_to IS NULL OR audit_row.occurred_at <= p_to)

  ORDER BY audit_row.occurred_at DESC, audit_row.id DESC

  LIMIT p_limit

  OFFSET p_offset;

END;

$$;


--
-- Name: FUNCTION list_audit_log(p_actor_id uuid, p_search text, p_table_name text, p_action text, p_actor text, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer, p_offset integer); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.list_audit_log(p_actor_id uuid, p_search text, p_table_name text, p_action text, p_actor text, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer, p_offset integer) IS 'Returns filtered audit rows only to an approved Superadmin holding SYSTEM_AUDIT_LOG_VIEW.';


--
-- Name: manage_employee_job_history(uuid, text, text, text, date, text, text, date, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.manage_employee_job_history(p_actor_id uuid, p_operation text, p_emp_no text, p_original_job_code text, p_original_eff_date date, p_job_code text, p_dept_code text, p_eff_date date, p_salary numeric) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

DECLARE

  actor_role text;

  operation_name text := lower(btrim(coalesce(p_operation, '')));

  required_right text;

  legacy_employee boolean;

  legacy_history boolean;

  employee_no_column text;

  employee_hire_column text;

  employee_active_predicate text;

  history_employee_column text;

  history_job_column text;

  history_department_column text;

  history_effective_column text;

  history_active_predicate text;

  employee_no_value text;

  employee_hire_date date;

  original_job_code text;

  original_department_code text;

  job_code_value text;

  department_code_value text;

  duplicate_date boolean;

  affected_rows bigint;

BEGIN

  SELECT role INTO actor_role

  FROM public.profiles

  WHERE id = p_actor_id AND NOT is_blocked

    AND approval_status IN ('active', 'approved');

  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

    RAISE EXCEPTION 'Invalid Employee Job History actor.';

  END IF;



  required_right := CASE operation_name

    WHEN 'add' THEN 'HR_JOB_HISTORY_ADD'

    WHEN 'edit' THEN 'HR_JOB_HISTORY_EDIT'

    WHEN 'delete' THEN 'HR_JOB_HISTORY_DELETE'

    ELSE NULL

  END;

  IF required_right IS NULL THEN

    RAISE EXCEPTION 'Invalid Employee Job History action.';

  END IF;

  IF actor_role = 'user' AND NOT EXISTS (

    SELECT 1

    FROM public.user_rights AS user_right

    JOIN public.rights AS right_row ON right_row.id = user_right.right_id

    WHERE user_right.user_id = p_actor_id

      AND right_row.code = required_right

  ) THEN

    RAISE EXCEPTION 'Job History permission required.';

  END IF;



  IF p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$' THEN

    RAISE EXCEPTION 'Invalid Employee Job History key.';

  END IF;

  IF operation_name = 'add' AND (

    p_original_job_code IS NOT NULL OR p_original_eff_date IS NOT NULL

  ) THEN

    RAISE EXCEPTION 'Invalid Employee Job History key.';

  END IF;

  IF operation_name IN ('edit', 'delete') AND (

    p_original_job_code IS NULL

    OR btrim(p_original_job_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'

    OR p_original_eff_date IS NULL

    OR NOT isfinite(p_original_eff_date)

  ) THEN

    RAISE EXCEPTION 'Invalid Employee Job History key.';

  END IF;

  IF operation_name = 'delete' THEN

    IF p_job_code IS NOT NULL OR p_dept_code IS NOT NULL

      OR p_eff_date IS NOT NULL OR p_salary IS NOT NULL THEN

      RAISE EXCEPTION 'Invalid Employee Job History action.';

    END IF;

  ELSIF p_job_code IS NULL

    OR btrim(p_job_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'

    OR p_dept_code IS NULL

    OR btrim(p_dept_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$'

    OR p_eff_date IS NULL

    OR NOT isfinite(p_eff_date)

    OR p_salary IS NULL

    OR p_salary < 0

    OR p_salary > 99999999.99

    OR p_salary <> round(p_salary, 2)

    OR p_salary::text IN ('NaN', 'Infinity', '-Infinity') THEN

    RAISE EXCEPTION 'Invalid Employee Job History fields.';

  END IF;



  SELECT EXISTS (

    SELECT 1 FROM information_schema.columns

    WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'empno'

  ) INTO legacy_employee;

  SELECT EXISTS (

    SELECT 1 FROM information_schema.columns

    WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = 'empno'

  ) INTO legacy_history;



  IF legacy_employee THEN

    employee_no_column := 'empno';

    employee_hire_column := 'hiredate';

    employee_active_predicate := 'NOT is_deleted';

  ELSE

    employee_no_column := 'emp_no';

    employee_hire_column := 'hire_date';

    employee_active_predicate := 'status = ''Active''';

  END IF;

  IF legacy_history THEN

    history_employee_column := 'empno';

    history_job_column := 'jobcode';

    history_department_column := 'deptcode';

    history_effective_column := 'effdate';

    history_active_predicate := 'NOT is_deleted';

  ELSE

    history_employee_column := 'emp_no';

    history_job_column := 'job_code';

    history_department_column := 'dept_code';

    history_effective_column := 'eff_date';

    history_active_predicate := 'status = ''Active''';

  END IF;



  EXECUTE format(

    'SELECT %I::text, %I::date

     FROM public.employee

     WHERE upper(%I::text) = upper($1) AND %s

     FOR UPDATE',

    employee_no_column, employee_hire_column, employee_no_column, employee_active_predicate

  )

  INTO employee_no_value, employee_hire_date

  USING btrim(p_emp_no);

  IF employee_no_value IS NULL OR employee_hire_date IS NULL THEN

    RAISE EXCEPTION 'Employee not found or inactive.';

  END IF;



  IF operation_name IN ('edit', 'delete') THEN

    EXECUTE format(

      'SELECT %I::text, %I::text

       FROM public.jobhistory

       WHERE %I = $1

         AND upper(%I::text) = upper($2)

         AND %I = $3

         AND %s

       FOR UPDATE',

      history_job_column, history_department_column,

      history_employee_column, history_job_column,

      history_effective_column, history_active_predicate

    )

    INTO original_job_code, original_department_code

    USING employee_no_value, btrim(p_original_job_code), p_original_eff_date;

    IF original_job_code IS NULL THEN

      RAISE EXCEPTION 'Employee Job History record not found or inactive.';

    END IF;

  END IF;



  IF operation_name = 'delete' THEN

    PERFORM set_config('app.current_user', p_actor_id::text, true);

    IF legacy_history THEN

      EXECUTE format(

        'UPDATE public.jobhistory SET is_deleted = true

         WHERE %I = $1 AND upper(%I::text) = upper($2) AND %I = $3 AND %s',

        history_employee_column, history_job_column,

        history_effective_column, history_active_predicate

      )

      USING employee_no_value, btrim(p_original_job_code), p_original_eff_date;

    ELSE

      EXECUTE format(

        'UPDATE public.jobhistory SET status = ''Inactive''

         WHERE %I = $1 AND upper(%I::text) = upper($2) AND %I = $3 AND %s',

        history_employee_column, history_job_column,

        history_effective_column, history_active_predicate

      )

      USING employee_no_value, btrim(p_original_job_code), p_original_eff_date;

    END IF;

    GET DIAGNOSTICS affected_rows = ROW_COUNT;

    IF affected_rows <> 1 THEN

      RAISE EXCEPTION 'Employee Job History record not found or already inactive.';

    END IF;

    RETURN;

  END IF;



  IF p_eff_date < employee_hire_date THEN

    RAISE EXCEPTION 'Invalid effective date: it must be on or after the employee hire date.';

  END IF;



  SELECT job_code INTO job_code_value

  FROM public.employee_form_jobs

  WHERE upper(job_code) = upper(btrim(p_job_code)) AND status = 'Active';

  IF job_code_value IS NULL AND operation_name = 'edit'

    AND upper(btrim(p_job_code)) = upper(original_job_code) THEN

    job_code_value := original_job_code;

  END IF;

  SELECT dept_code INTO department_code_value

  FROM public.employee_form_departments

  WHERE upper(dept_code) = upper(btrim(p_dept_code)) AND status = 'Active';

  IF department_code_value IS NULL AND operation_name = 'edit'

    AND upper(btrim(p_dept_code)) = upper(original_department_code) THEN

    department_code_value := original_department_code;

  END IF;

  IF job_code_value IS NULL OR department_code_value IS NULL THEN

    RAISE EXCEPTION 'Invalid Job History Job or Department.';

  END IF;



  IF operation_name = 'add' THEN

    EXECUTE format(

      'SELECT EXISTS (

         SELECT 1 FROM public.jobhistory

         WHERE %I = $1 AND %I = $2

       )',

      history_employee_column, history_effective_column

    )

    INTO duplicate_date

    USING employee_no_value, p_eff_date;

  ELSE

    EXECUTE format(

      'SELECT EXISTS (

         SELECT 1 FROM public.jobhistory

         WHERE %I = $1 AND %I = $2

           AND NOT (upper(%I::text) = upper($3) AND %I = $4)

       )',

      history_employee_column, history_effective_column,

      history_job_column, history_effective_column

    )

    INTO duplicate_date

    USING employee_no_value, p_eff_date, btrim(p_original_job_code), p_original_eff_date;

  END IF;

  IF duplicate_date THEN

    RAISE EXCEPTION 'A Job History record already exists for that effective date.';

  END IF;



  PERFORM set_config('app.current_user', p_actor_id::text, true);

  IF operation_name = 'add' THEN

    IF legacy_history THEN

      EXECUTE 'INSERT INTO public.jobhistory

        (empno, jobcode, deptcode, effdate, salary, is_deleted)

        VALUES ($1, $2, $3, $4, $5, false)'

      USING employee_no_value, job_code_value, department_code_value, p_eff_date, p_salary;

    ELSE

      EXECUTE 'INSERT INTO public.jobhistory

        (emp_no, job_code, dept_code, eff_date, salary, status)

        VALUES ($1, $2, $3, $4, $5, ''Active'')'

      USING employee_no_value, job_code_value, department_code_value, p_eff_date, p_salary;

    END IF;

    RETURN;

  END IF;



  EXECUTE format(

    'UPDATE public.jobhistory

     SET %I = $1, %I = $2, %I = $3, salary = $4

     WHERE %I = $5

       AND upper(%I::text) = upper($6)

       AND %I = $7

       AND %s',

    history_job_column, history_department_column, history_effective_column,

    history_employee_column, history_job_column,

    history_effective_column, history_active_predicate

  )

  USING job_code_value, department_code_value, p_eff_date, p_salary,

        employee_no_value, btrim(p_original_job_code), p_original_eff_date;

  GET DIAGNOSTICS affected_rows = ROW_COUNT;

  IF affected_rows <> 1 THEN

    RAISE EXCEPTION 'Employee Job History record not found or inactive.';

  END IF;

END;

$_$;


--
-- Name: prevent_last_active_superadmin_loss(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.prevent_last_active_superadmin_loss() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$

DECLARE

  active_superadmin_count bigint;

  removes_active_superadmin boolean;

BEGIN

  IF TG_OP = 'DELETE' THEN

    removes_active_superadmin :=

      OLD.role = 'superadmin'

      AND OLD.approval_status IN ('active', 'approved')

      AND OLD.is_blocked = false;

  ELSE

    removes_active_superadmin :=

      OLD.role = 'superadmin'

      AND OLD.approval_status IN ('active', 'approved')

      AND OLD.is_blocked = false

      AND NOT (

        NEW.role = 'superadmin'

        AND NEW.approval_status IN ('active', 'approved')

        AND NEW.is_blocked = false

      );

  END IF;



  IF removes_active_superadmin THEN

    PERFORM pg_catalog.pg_advisory_xact_lock(641235901);



    SELECT count(*)

      INTO active_superadmin_count

      FROM public.profiles

      WHERE role = 'superadmin'

        AND approval_status IN ('active', 'approved')

        AND is_blocked = false;



    IF active_superadmin_count <= 1 THEN

      RAISE EXCEPTION

        'This action is blocked because at least one active Superadmin must remain.'

        USING ERRCODE = '23514';

    END IF;

  END IF;



  IF TG_OP = 'DELETE' THEN

    RETURN OLD;

  END IF;

  RETURN NEW;

END;

$$;


--
-- Name: product_check_active_children(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.product_check_active_children() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'public'
    AS $$

DECLARE

  active_children bigint;

BEGIN

  IF NEW.is_deleted AND NOT OLD.is_deleted THEN

    SELECT count(*) INTO active_children

    FROM public.salesdetail

    WHERE prodcode = OLD.prod_code

      AND NOT is_deleted;

    IF active_children > 0 THEN

      RAISE EXCEPTION 'Cannot delete product row: % active related record(s) still exist.', active_children;

    END IF;

  END IF;

  RETURN NEW;

END;

$$;


--
-- Name: product_sync_status(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.product_sync_status() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'public'
    AS $$ BEGIN IF TG_OP = 'INSERT' THEN IF NEW.status IS NULL THEN NEW.status := CASE WHEN NEW.is_deleted THEN 'Inactive' ELSE 'Active' END; ELSE IF NEW.status NOT IN ('Active', 'Inactive') THEN RAISE EXCEPTION 'Invalid product status.'; END IF; NEW.is_deleted := NEW.status = 'Inactive'; END IF; ELSIF NEW.status IS DISTINCT FROM OLD.status THEN IF NEW.status IS NULL OR NEW.status NOT IN ('Active', 'Inactive') THEN RAISE EXCEPTION 'Invalid product status.'; END IF; IF NEW.is_deleted IS DISTINCT FROM OLD.is_deleted AND NEW.is_deleted IS DISTINCT FROM (NEW.status = 'Inactive') THEN RAISE EXCEPTION 'Conflicting product status and is_deleted values.'; END IF; NEW.is_deleted := NEW.status = 'Inactive'; ELSIF NEW.is_deleted IS DISTINCT FROM OLD.is_deleted THEN NEW.status := CASE WHEN NEW.is_deleted THEN 'Inactive' ELSE 'Active' END; END IF; RETURN NEW; END; $$;


--
-- Name: profiles_compat_write(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.profiles_compat_write() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'auth'
    AS $$

DECLARE

  caller_role text := auth.role();

  actor_id uuid := auth.uid();

  actor_role text;

  target_role text;

  actor_status text;

  actor_approval text;

  actor_blocked boolean;

  target public.app_user%ROWTYPE;

  next_role_id bigint;

  next_approval_status text;

  next_status text;

BEGIN

  IF pg_catalog.pg_trigger_depth() > 1 THEN

    RETURN NEW;

  END IF;



  IF TG_OP = 'INSERT' THEN

    IF caller_role IS DISTINCT FROM 'service_role' THEN

      RAISE EXCEPTION 'Only the trusted server may create user profiles.'

        USING ERRCODE = '42501';

    END IF;

    IF NEW.id IS NULL

      OR NEW.first_name IS NULL

      OR length(btrim(NEW.first_name)) NOT BETWEEN 1 AND 80

      OR NEW.last_name IS NULL

      OR length(btrim(NEW.last_name)) NOT BETWEEN 1 AND 80

      OR NEW.email IS NULL

      OR length(btrim(NEW.email)) NOT BETWEEN 3 AND 254

      OR NEW.role IS NULL

      OR NEW.role NOT IN ('user', 'admin', 'superadmin')

      OR NEW.approval_status IS NULL

      OR NEW.approval_status NOT IN ('pending', 'active', 'approved') THEN

      RAISE EXCEPTION 'Invalid user profile fields.';

    END IF;



    SELECT role.id

      INTO next_role_id

      FROM public.role AS role

     WHERE lower(role.name) = NEW.role

       AND role.status = 'Active';

    IF next_role_id IS NULL THEN

      RAISE EXCEPTION 'Requested user role is unavailable.';

    END IF;

    IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = NEW.id) THEN

      RAISE EXCEPTION 'The authenticated account does not exist.';

    END IF;



    INSERT INTO public.app_user (

      auth_user_id,

      first_name,

      last_name,

      email,

      role_id,

      is_blocked,

      approval_status,

      must_set_password,

      status

    )

    VALUES (

      NEW.id,

      btrim(NEW.first_name),

      btrim(NEW.last_name),

      lower(btrim(NEW.email)),

      next_role_id,

      COALESCE(NEW.is_blocked, false),

      CASE WHEN NEW.approval_status = 'pending' THEN 'pending' ELSE 'approved' END,

      COALESCE(NEW.must_change_password, true),

      'Active'

    );

    RETURN NEW;

  END IF;



  SELECT *

    INTO target

    FROM public.app_user

   WHERE auth_user_id = OLD.id

   FOR UPDATE;

  IF NOT FOUND THEN

    RAISE EXCEPTION 'User profile not found.';

  END IF;

  SELECT lower(role.name)

    INTO target_role

    FROM public.role AS role

   WHERE role.id = target.role_id;



  IF NEW.id IS DISTINCT FROM OLD.id

    OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN

    RAISE EXCEPTION 'User identity and creation time cannot be changed.'

      USING ERRCODE = '42501';

  END IF;



  IF caller_role IS DISTINCT FROM 'service_role' THEN

    IF actor_id IS NULL THEN

      RAISE EXCEPTION 'A signed-in account is required to update a profile.'

        USING ERRCODE = '42501';

    END IF;

    SELECT lower(role.name), app_user.status, app_user.approval_status, app_user.is_blocked

      INTO actor_role, actor_status, actor_approval, actor_blocked

      FROM public.app_user AS app_user

      JOIN public.role AS role ON role.id = app_user.role_id

     WHERE app_user.auth_user_id = actor_id

       AND role.status = 'Active';

    IF NOT FOUND

      OR actor_status <> 'Active'

      OR actor_approval <> 'approved'

      OR actor_blocked THEN

      RAISE EXCEPTION 'An active, approved account is required to update profiles.'

        USING ERRCODE = '42501';

    END IF;



    IF OLD.id = actor_id THEN

      IF NEW.role IS DISTINCT FROM OLD.role

        OR NEW.approval_status IS DISTINCT FROM OLD.approval_status

        OR NEW.is_blocked IS DISTINCT FROM OLD.is_blocked THEN

        RAISE EXCEPTION 'You cannot change your own role, approval, or blocked status.'

          USING ERRCODE = '42501';

      END IF;

    ELSE

      IF actor_role NOT IN ('admin', 'superadmin')

        OR (

          actor_role = 'admin'

          AND target_role <> 'user'

        ) THEN

        RAISE EXCEPTION 'You are not allowed to manage this account.'

          USING ERRCODE = '42501';

      END IF;



      IF NEW.role IS DISTINCT FROM OLD.role

        AND (

          actor_role <> 'superadmin'

          OR target_role NOT IN ('admin', 'user')

          OR NEW.role NOT IN ('admin', 'user')

        ) THEN

        RAISE EXCEPTION 'Only a Superadmin may change an Admin or User role.'

          USING ERRCODE = '42501';

      END IF;



      IF NEW.approval_status IS DISTINCT FROM OLD.approval_status

        AND (

          actor_role <> 'superadmin'

          OR target_role <> 'user'

          OR OLD.approval_status <> 'pending'

          OR NEW.approval_status NOT IN ('active', 'approved', 'rejected')

        ) THEN

        RAISE EXCEPTION 'Only a Superadmin may approve or reject a pending User.'

          USING ERRCODE = '42501';

      END IF;

    END IF;

  END IF;



  IF NEW.first_name IS NULL

    OR length(btrim(NEW.first_name)) NOT BETWEEN 1 AND 80

    OR NEW.last_name IS NULL

    OR length(btrim(NEW.last_name)) NOT BETWEEN 1 AND 80

    OR NEW.email IS NULL

    OR length(btrim(NEW.email)) NOT BETWEEN 3 AND 254 THEN

    RAISE EXCEPTION 'Invalid user profile fields.';

  END IF;



  next_role_id := target.role_id;

  IF NEW.role IS DISTINCT FROM OLD.role THEN

    SELECT role.id

      INTO next_role_id

      FROM public.role AS role

     WHERE lower(role.name) = NEW.role

       AND role.status = 'Active';

    IF next_role_id IS NULL THEN

      RAISE EXCEPTION 'Requested user role is unavailable.';

    END IF;

  END IF;



  next_approval_status := target.approval_status;

  next_status := target.status;

  IF NEW.approval_status IS DISTINCT FROM OLD.approval_status THEN

    CASE NEW.approval_status

      WHEN 'active' THEN

        next_approval_status := 'approved';

        next_status := 'Active';

      WHEN 'approved' THEN

        next_approval_status := 'approved';

        next_status := 'Active';

      WHEN 'pending' THEN

        next_approval_status := 'pending';

        next_status := 'Active';

      WHEN 'rejected' THEN

        next_approval_status := 'pending';

        next_status := 'Inactive';

      ELSE

        RAISE EXCEPTION 'Invalid approval status.';

    END CASE;

  END IF;



  IF NEW.is_blocked IS DISTINCT FROM OLD.is_blocked THEN

    IF NOT (caller_role = 'service_role')

      AND (OLD.id = actor_id OR actor_role NOT IN ('admin', 'superadmin')) THEN

      RAISE EXCEPTION 'You are not allowed to change this account status.'

        USING ERRCODE = '42501';

    END IF;

    IF NEW.is_blocked = false AND next_status = 'Inactive'

      AND next_approval_status = 'approved' THEN

      next_status := 'Active';

    END IF;

  END IF;



  IF target_role = 'superadmin'

    AND target.approval_status = 'approved'

    AND target.status = 'Active'

    AND target.is_blocked = false

    AND (

      next_role_id <> target.role_id

      OR next_approval_status <> 'approved'

      OR next_status <> 'Active'

      OR COALESCE(NEW.is_blocked, false)

    ) THEN

    PERFORM pg_advisory_xact_lock(641235901);

    IF (

      SELECT count(*)

        FROM public.app_user AS active_user

        JOIN public.role AS active_role ON active_role.id = active_user.role_id

       WHERE active_role.name = 'Superadmin'

         AND active_user.approval_status = 'approved'

         AND active_user.status = 'Active'

         AND active_user.is_blocked = false

    ) <= 1 THEN

      RAISE EXCEPTION 'This action is blocked because at least one active Superadmin must remain.'

        USING ERRCODE = '23514';

    END IF;

  END IF;



  IF actor_id IS NOT NULL THEN

    PERFORM set_config('app.current_user', actor_id::text, true);

  END IF;

  UPDATE public.app_user

     SET first_name = btrim(NEW.first_name),

         last_name = btrim(NEW.last_name),

         email = lower(btrim(NEW.email)),

         role_id = next_role_id,

         approval_status = next_approval_status,

         status = next_status,

         is_blocked = CASE

           WHEN NEW.is_blocked IS DISTINCT FROM OLD.is_blocked

             THEN NEW.is_blocked

           ELSE target.is_blocked

         END,

         must_set_password = NEW.must_change_password

   WHERE id = target.id;



  RETURN NEW;

END;

$$;


--
-- Name: record_sale_payment(uuid, text, text, date, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.record_sale_payment(p_actor_id uuid, p_trans_no text, p_or_no text, p_pay_date date, p_amount numeric) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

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

$_$;


--
-- Name: FUNCTION record_sale_payment(p_actor_id uuid, p_trans_no text, p_or_no text, p_pay_date date, p_amount numeric); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.record_sale_payment(p_actor_id uuid, p_trans_no text, p_or_no text, p_pay_date date, p_amount numeric) IS 'Records one Active payment after checking an active actor, SALES_SALE_ADD, an Active sale, official receipt uniqueness, date, and positive amount.';


--
-- Name: reject_customer_product_physical_delete(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.reject_customer_product_physical_delete() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    RAISE EXCEPTION
        'S2DBA04_PHYSICAL_DELETE_FORBIDDEN: use an audited status transition; Customer, Product, and related history rows cannot be physically deleted.'
        USING ERRCODE = '42501';
END;
$$;


--
-- Name: FUNCTION reject_customer_product_physical_delete(); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.reject_customer_product_physical_delete() IS 'Blocks physical DELETE and TRUNCATE on Customer, Product, PRICEHIST, SALES, SALESDETAIL, and PAYMENT.';


--
-- Name: reject_duplicate_active_jobhistory_date(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.reject_duplicate_active_jobhistory_date() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$
    DECLARE
        employee_column TEXT;
        job_column TEXT;
        effective_date_column TEXT;
        active_column TEXT;
        active_column_type TEXT;
        active_predicate TEXT;
        new_row JSONB := to_jsonb(NEW);
        old_row JSONB;
        employee_value TEXT;
        effective_date_value DATE;
        old_employee_value TEXT;
        old_job_value TEXT;
        old_effective_date_value DATE;
        duplicate_exists BOOLEAN;
        active_row BOOLEAN;
    BEGIN
        SELECT column_name
          INTO employee_column
          FROM information_schema.columns
         WHERE table_schema = TG_TABLE_SCHEMA
           AND table_name = TG_TABLE_NAME
           AND column_name IN ('emp_no', 'empno')
         ORDER BY CASE column_name WHEN 'emp_no' THEN 1 ELSE 2 END
         LIMIT 1;

        SELECT column_name
          INTO job_column
          FROM information_schema.columns
         WHERE table_schema = TG_TABLE_SCHEMA
           AND table_name = TG_TABLE_NAME
           AND column_name IN ('job_code', 'jobcode')
         ORDER BY CASE column_name WHEN 'job_code' THEN 1 ELSE 2 END
         LIMIT 1;

        SELECT column_name
          INTO effective_date_column
          FROM information_schema.columns
         WHERE table_schema = TG_TABLE_SCHEMA
           AND table_name = TG_TABLE_NAME
           AND column_name IN ('eff_date', 'effdate', 'effDate')
         ORDER BY CASE column_name
             WHEN 'eff_date' THEN 1
             WHEN 'effdate' THEN 2
             ELSE 3
         END
         LIMIT 1;

        SELECT column_name, data_type
          INTO active_column, active_column_type
          FROM information_schema.columns
         WHERE table_schema = TG_TABLE_SCHEMA
           AND table_name = TG_TABLE_NAME
           AND column_name IN ('status', 'is_deleted')
         ORDER BY CASE column_name WHEN 'status' THEN 1 ELSE 2 END
         LIMIT 1;

        IF employee_column IS NULL OR job_column IS NULL
           OR effective_date_column IS NULL OR active_column IS NULL THEN
            RAISE EXCEPTION 'Cannot validate duplicate job-history dates: required columns are missing.';
        END IF;

        employee_value := new_row ->> employee_column;
        effective_date_value := (new_row ->> effective_date_column)::DATE;
        IF active_column = 'status' THEN
            active_row := new_row ->> active_column = 'Active';
            active_predicate := format('candidate.%I = %L', active_column, 'Active');
        ELSIF active_column_type = 'boolean' THEN
            active_row := NOT coalesce((new_row ->> active_column)::BOOLEAN, FALSE);
            active_predicate := format('candidate.%I IS FALSE', active_column);
        ELSE
            RAISE EXCEPTION 'Cannot validate duplicate job-history dates: is_deleted must be boolean.';
        END IF;

        IF NOT active_row OR employee_value IS NULL OR effective_date_value IS NULL THEN
            RETURN NEW;
        END IF;

        PERFORM pg_advisory_xact_lock(
            hashtextextended(
                TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME || ':' ||
                employee_value || ':' || effective_date_value::TEXT,
                0
            )
        );

        IF TG_OP = 'UPDATE' THEN
            old_row := to_jsonb(OLD);
            old_employee_value := old_row ->> employee_column;
            old_job_value := old_row ->> job_column;
            old_effective_date_value := (old_row ->> effective_date_column)::DATE;
        END IF;

        EXECUTE format(
            'SELECT EXISTS ('
            '  SELECT 1 FROM %I.%I AS candidate '
            '  WHERE candidate.%I = $1 '
            '    AND candidate.%I = $2 '
            '    AND %s '
            '    AND ($3 IS NULL OR NOT ('
            '      candidate.%I = $3 AND candidate.%I = $4 AND candidate.%I = $5'
            '    ))'
            ')',
            TG_TABLE_SCHEMA,
            TG_TABLE_NAME,
            employee_column,
            effective_date_column,
            active_predicate,
            employee_column,
            job_column,
            effective_date_column
        )
        INTO duplicate_exists
        USING employee_value,
              effective_date_value,
              old_employee_value,
              old_job_value,
              old_effective_date_value;

        IF duplicate_exists THEN
            RAISE EXCEPTION USING
                ERRCODE = '23505',
                MESSAGE = 'An active job-history entry already exists for this employee and effective date.',
                CONSTRAINT = 'jobhistory_active_employee_effective_date_uidx';
        END IF;

        RETURN NEW;
    END;
    $_$;


--
-- Name: FUNCTION reject_duplicate_active_jobhistory_date(); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.reject_duplicate_active_jobhistory_date() IS 'Raises a clear unique-violation message for duplicate active employee/effective-date job-history rows; the unique index remains the final integrity guard.';


--
-- Name: restore_employee(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.restore_employee(p_actor_id uuid, p_emp_no text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

                                                                                                                                                                                                              DECLARE

                                                                                                                                                                                                                actor_role text;

                                                                                                                                                                                                                  legacy_employee boolean;

                                                                                                                                                                                                                    affected_rows bigint;

                                                                                                                                                                                                                    BEGIN

                                                                                                                                                                                                                      SELECT role INTO actor_role FROM public.profiles

                                                                                                                                                                                                                        WHERE id = p_actor_id AND NOT is_blocked

                                                                                                                                                                                                                            AND approval_status IN ('active', 'approved');

                                                                                                                                                                                                                              IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

                                                                                                                                                                                                                                  RAISE EXCEPTION 'Invalid employee action actor.';

                                                                                                                                                                                                                                    END IF;

                                                                                                                                                                                                                                      IF actor_role NOT IN ('admin', 'superadmin') THEN

                                                                                                                                                                                                                                          RAISE EXCEPTION 'Only managers can restore employees.';

                                                                                                                                                                                                                                            END IF;

                                                                                                                                                                                                                                              IF p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$' THEN

                                                                                                                                                                                                                                                  RAISE EXCEPTION 'Invalid employee number.';

                                                                                                                                                                                                                                                    END IF;



                                                                                                                                                                                                                                                      SELECT EXISTS (

                                                                                                                                                                                                                                                          SELECT 1 FROM information_schema.columns

                                                                                                                                                                                                                                                              WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'empno'

                                                                                                                                                                                                                                                                ) INTO legacy_employee;



                                                                                                                                                                                                                                                                  PERFORM set_config('app.current_user', p_actor_id::text, true);

                                                                                                                                                                                                                                                                    IF legacy_employee THEN

                                                                                                                                                                                                                                                                        UPDATE public.employee SET is_deleted = false

                                                                                                                                                                                                                                                                            WHERE empno = btrim(p_emp_no) AND is_deleted;

                                                                                                                                                                                                                                                                              ELSE

                                                                                                                                                                                                                                                                                  UPDATE public.employee SET status = 'Active'

                                                                                                                                                                                                                                                                                      WHERE emp_no = btrim(p_emp_no) AND status = 'Inactive';

                                                                                                                                                                                                                                                                                        END IF;

                                                                                                                                                                                                                                                                                          GET DIAGNOSTICS affected_rows = ROW_COUNT;

                                                                                                                                                                                                                                                                                            IF affected_rows <> 1 THEN

                                                                                                                                                                                                                                                                                                RAISE EXCEPTION 'Employee not found or already active.';

                                                                                                                                                                                                                                                                                                  END IF;

                                                                                                                                                                                                                                                                                                  END;

                                                                                                                                                                                                                                                                                                  $_$;


--
-- Name: restore_product(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.restore_product(p_actor_id uuid, p_prod_code text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$
DECLARE
    actor_role TEXT;
BEGIN
    SELECT profile.role
      INTO actor_role
      FROM public.profiles AS profile
     WHERE profile.id = p_actor_id
       AND NOT profile.is_blocked
       AND profile.approval_status IN ('active', 'approved');

    IF actor_role IS NULL
       OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
        RAISE EXCEPTION 'Invalid product action actor.';
    END IF;

    IF actor_role NOT IN ('admin', 'superadmin') THEN
        RAISE EXCEPTION 'Only managers can restore products.';
    END IF;

    IF p_prod_code IS NULL OR p_prod_code !~ '^P-[0-9]{1,8}$' THEN
        RAISE EXCEPTION 'Invalid product code.';
    END IF;

    PERFORM set_config('app.current_user', p_actor_id::TEXT, TRUE);

    UPDATE public.product
       SET status = 'Active'
     WHERE prod_code = p_prod_code
       AND status = 'Inactive';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product not found or already active.';
    END IF;
END;
$_$;


--
-- Name: FUNCTION restore_product(p_actor_id uuid, p_prod_code text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.restore_product(p_actor_id uuid, p_prod_code text) IS 'Forward-only replacement: manager-only Product restore; price history remains unchanged.';


--
-- Name: restore_sale_detail(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.restore_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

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

$_$;


--
-- Name: FUNCTION restore_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.restore_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text) IS 'Restores one sale detail line only for a manager and an active parent sale.';


--
-- Name: s2_dba04_effective_status(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.s2_dba04_effective_status(p_row jsonb) RETURNS text
    LANGUAGE sql IMMUTABLE PARALLEL SAFE
    SET search_path TO 'pg_catalog'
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


--
-- Name: FUNCTION s2_dba04_effective_status(p_row jsonb); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.s2_dba04_effective_status(p_row jsonb) IS 'Reads canonical status or its legacy is_deleted equivalent from a row JSON value.';


--
-- Name: s2_dba04_enforce_parent_rules(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.s2_dba04_enforce_parent_rules() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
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


--
-- Name: FUNCTION s2_dba04_enforce_parent_rules(); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.s2_dba04_enforce_parent_rules() IS 'Blocks Customer/Product soft deletes with active blocking children and prevents restoring children under inactive parents.';


--
-- Name: s3_dba04_block_parent_physical_delete(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.s3_dba04_block_parent_physical_delete() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    RAISE EXCEPTION USING
        ERRCODE = 'P0001',
        MESSAGE = format(
            'Hard delete/truncate not allowed on %s. Use UPDATE ... SET is_deleted = true.',
            TG_TABLE_NAME
        );
END;
$$;


--
-- Name: s3_dba04_effective_status(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.s3_dba04_effective_status(p_row jsonb) RETURNS text
    LANGUAGE sql IMMUTABLE PARALLEL SAFE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT upper(COALESCE(
        NULLIF(p_row ->> 'status', ''),
        CASE
            WHEN COALESCE((p_row ->> 'is_deleted')::BOOLEAN, FALSE)
                THEN 'INACTIVE'
            ELSE 'ACTIVE'
        END
    ));
$$;


--
-- Name: s3_dba04_guard_active_jobhistory(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.s3_dba04_guard_active_jobhistory() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$
DECLARE
    old_row JSONB := to_jsonb(OLD);
    new_row JSONB := to_jsonb(NEW);
    parent_key TEXT;
    active_count BIGINT;
BEGIN
    IF public.s3_dba04_effective_status(old_row) <> 'ACTIVE'
       OR public.s3_dba04_effective_status(new_row) <> 'INACTIVE' THEN
        RETURN NEW;
    END IF;

    IF TG_TABLE_NAME = 'department' THEN
        parent_key := COALESCE(old_row ->> 'deptcode', old_row ->> 'dept_code', old_row ->> 'deptCode');

        SELECT COUNT(*)
          INTO active_count
          FROM public.jobhistory AS history
         WHERE COALESCE(
                   to_jsonb(history) ->> 'deptcode',
                   to_jsonb(history) ->> 'dept_code',
                   to_jsonb(history) ->> 'deptCode'
               ) = parent_key
           AND public.s3_dba04_effective_status(to_jsonb(history)) = 'ACTIVE';
    ELSIF TG_TABLE_NAME = 'job' THEN
        parent_key := COALESCE(old_row ->> 'jobcode', old_row ->> 'job_code', old_row ->> 'jobCode');

        SELECT COUNT(*)
          INTO active_count
          FROM public.jobhistory AS history
         WHERE COALESCE(
                   to_jsonb(history) ->> 'jobcode',
                   to_jsonb(history) ->> 'job_code',
                   to_jsonb(history) ->> 'jobCode'
               ) = parent_key
           AND public.s3_dba04_effective_status(to_jsonb(history)) = 'ACTIVE';
    ELSE
        RAISE EXCEPTION 'Unsupported parent table for S3-DBA-04: %.', TG_TABLE_NAME;
    END IF;

    IF active_count > 0 THEN
        RAISE EXCEPTION USING
            ERRCODE = 'P0001',
            MESSAGE = format(
                'Cannot delete %s row: %s active related record(s) still exist.',
                TG_TABLE_NAME,
                active_count
            );
    END IF;

    RETURN NEW;
END;
$$;


--
-- Name: s4_dev02_effective_status(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.s4_dev02_effective_status(p_row jsonb) RETURNS text
    LANGUAGE sql IMMUTABLE PARALLEL SAFE
    SET search_path TO 'pg_catalog'
    AS $$

  SELECT COALESCE(

    p_row ->> 'status',

    CASE

      WHEN COALESCE((p_row ->> 'is_deleted')::boolean, false) THEN 'Inactive'

      ELSE 'Active'

    END

  );

$$;


--
-- Name: s4_dev02_require_sale_detail_right(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.s4_dev02_require_sale_detail_right(p_actor_id uuid, p_right_code text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$

DECLARE

  actor_role text;

BEGIN

  IF p_right_code NOT IN (

    'SALES_SALE_DETAIL_VIEW',

    'SALES_SALE_DETAIL_ADD',

    'SALES_SALE_DETAIL_EDIT',

    'SALES_SALE_DETAIL_DELETE'

  ) THEN

    RAISE EXCEPTION 'Invalid Sale Detail permission.';

  END IF;



  SELECT role

    INTO actor_role

  FROM public.profiles

  WHERE id = p_actor_id

    AND NOT is_blocked

    AND approval_status IN ('active', 'approved');



  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

    RAISE EXCEPTION 'Invalid Sale Detail actor.';

  END IF;



  IF actor_role = 'user' AND NOT EXISTS (

    SELECT 1

    FROM public.user_rights AS user_right

    JOIN public.rights AS right_row ON right_row.id = user_right.right_id

    WHERE user_right.user_id = p_actor_id

      AND user_right.status = 'Active'

      AND right_row.status = 'Active'

      AND right_row.code = p_right_code

  ) THEN

    RAISE EXCEPTION 'Sale Detail permission required.';

  END IF;

END;

$$;


--
-- Name: FUNCTION s4_dev02_require_sale_detail_right(p_actor_id uuid, p_right_code text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.s4_dev02_require_sale_detail_right(p_actor_id uuid, p_right_code text) IS 'Checks the active actor and exact Sale Detail right; Admins and Superadmins retain the application-wide access rule.';


--
-- Name: s4_dev03_effective_status(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.s4_dev03_effective_status(p_row jsonb) RETURNS text
    LANGUAGE sql IMMUTABLE PARALLEL SAFE
    SET search_path TO 'pg_catalog'
    AS $$

  SELECT COALESCE(

    p_row ->> 'status',

    CASE

      WHEN COALESCE((p_row ->> 'is_deleted')::boolean, false) THEN 'Inactive'

      ELSE 'Active'

    END

  );

$$;


--
-- Name: s4_dev07_require_status_actor(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.s4_dev07_require_status_actor(p_actor_id uuid, p_operation text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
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


--
-- Name: save_customer_form(uuid, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.save_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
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


--
-- Name: FUNCTION save_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.save_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text) IS 'Updates an Active customer by its validated caller-supplied customer number.';


--
-- Name: save_department_form(uuid, text, text, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.save_department_form(p_actor_id uuid, p_dept_code text, p_dept_name text, p_is_edit boolean) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

                                                                                  DECLARE

                                                                                    actor_role text;

                                                                                      actor_internal_id bigint;

                                                                                        department_code text;

                                                                                          department_name text;

                                                                                            required_right text;

                                                                                            BEGIN

                                                                                              SELECT app_user.id, lower(role.name)

                                                                                                  INTO actor_internal_id, actor_role

                                                                                                      FROM public.app_user AS app_user

                                                                                                          JOIN public.role AS role ON role.id = app_user.role_id

                                                                                                             WHERE app_user.auth_user_id = p_actor_id

                                                                                                                  AND app_user.status = 'Active'

                                                                                                                       AND app_user.approval_status = 'approved'

                                                                                                                            AND app_user.is_blocked = false

                                                                                                                                 AND role.status = 'Active';

                                                                                                                                   IF actor_internal_id IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

                                                                                                                                       RAISE EXCEPTION 'Invalid department action actor.';

                                                                                                                                         END IF;



                                                                                                                                           department_code := upper(btrim(p_dept_code));

                                                                                                                                             department_name := btrim(p_dept_name);

                                                                                                                                               IF department_code IS NULL

                                                                                                                                                   OR length(department_code) NOT BETWEEN 1 AND 3

                                                                                                                                                       OR department_code !~ '^[A-Z0-9]+$'

                                                                                                                                                           OR department_name IS NULL

                                                                                                                                                               OR length(department_name) NOT BETWEEN 1 AND 20

                                                                                                                                                                   OR p_is_edit IS NULL THEN

                                                                                                                                                                       RAISE EXCEPTION 'Invalid department fields.';

                                                                                                                                                                         END IF;



                                                                                                                                                                           required_right := CASE WHEN p_is_edit

                                                                                                                                                                               THEN 'HR_DEPARTMENT_EDIT'

                                                                                                                                                                                   ELSE 'HR_DEPARTMENT_ADD'

                                                                                                                                                                                     END;

                                                                                                                                                                                       IF actor_role = 'user' AND NOT EXISTS (

                                                                                                                                                                                           SELECT 1

                                                                                                                                                                                                 FROM public.user_permission AS permission

                                                                                                                                                                                                       JOIN public.rights AS right_row ON right_row.id = permission.right_id

                                                                                                                                                                                                            WHERE permission.user_id = actor_internal_id

                                                                                                                                                                                                                   AND permission.status = 'Active'

                                                                                                                                                                                                                          AND right_row.status = 'Active'

                                                                                                                                                                                                                                 AND right_row.code = required_right

                                                                                                                                                                                                                                   ) THEN

                                                                                                                                                                                                                                       RAISE EXCEPTION 'Department permission required: %.', required_right;

                                                                                                                                                                                                                                         END IF;



                                                                                                                                                                                                                                           PERFORM set_config('app.current_user', p_actor_id::text, true);

                                                                                                                                                                                                                                             IF NOT p_is_edit THEN

                                                                                                                                                                                                                                                 IF EXISTS (

                                                                                                                                                                                                                                                       SELECT 1 FROM public.department WHERE deptcode = department_code

                                                                                                                                                                                                                                                           ) THEN

                                                                                                                                                                                                                                                                 RAISE EXCEPTION 'Department code already exists.';

                                                                                                                                                                                                                                                                     END IF;

                                                                                                                                                                                                                                                                         BEGIN

                                                                                                                                                                                                                                                                               INSERT INTO public.department (deptcode, deptname, is_deleted)

                                                                                                                                                                                                                                                                                     VALUES (department_code, department_name, false);

                                                                                                                                                                                                                                                                                         EXCEPTION WHEN unique_violation THEN

                                                                                                                                                                                                                                                                                               RAISE EXCEPTION 'Department code already exists.';

                                                                                                                                                                                                                                                                                                   END;

                                                                                                                                                                                                                                                                                                     ELSE

                                                                                                                                                                                                                                                                                                         UPDATE public.department

                                                                                                                                                                                                                                                                                                                SET deptname = department_name

                                                                                                                                                                                                                                                                                                                     WHERE deptcode = department_code

                                                                                                                                                                                                                                                                                                                            AND is_deleted = false;

                                                                                                                                                                                                                                                                                                                                IF NOT FOUND THEN

                                                                                                                                                                                                                                                                                                                                      RAISE EXCEPTION 'Department not found or inactive.';

                                                                                                                                                                                                                                                                                                                                          END IF;

                                                                                                                                                                                                                                                                                                                                            END IF;

                                                                                                                                                                                                                                                                                                                                              RETURN department_code;

                                                                                                                                                                                                                                                                                                                                              END;

                                                                                                                                                                                                                                                                                                                                              $_$;


--
-- Name: save_employee_form(uuid, text, text, text, text, date, date, date, text, text, date, numeric, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.save_employee_form(p_actor_id uuid, p_emp_no text, p_first_name text, p_last_name text, p_gender text, p_birth_date date, p_hire_date date, p_sep_date date, p_job_code text, p_dept_code text, p_eff_date date, p_salary numeric, p_is_edit boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

DECLARE

  actor_role text;

  required_right text;

  employee_no_column text;

  first_name_column text;

  last_name_column text;

  birth_date_column text;

  hire_date_column text;

  sep_date_column text;

  employee_active_predicate text;

  history_employee_column text;

  history_job_column text;

  history_department_column text;

  history_effective_column text;

  history_active_predicate text;

  legacy_employee boolean;

  legacy_history boolean;

  employee_no_limit integer;

  first_name_limit integer;

  last_name_limit integer;

  job_code_value text;

  department_code_value text;

  latest_job_code text;

  latest_department_code text;

  latest_effective_date date;

  latest_salary numeric;

  latest_max_date date;

  has_latest boolean;

  assignment_changed boolean;

BEGIN

  SELECT role INTO actor_role FROM public.profiles

  WHERE id = p_actor_id AND NOT is_blocked

    AND approval_status IN ('active', 'approved');

  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

    RAISE EXCEPTION 'Invalid employee action actor.';

  END IF;

  IF p_is_edit IS NULL THEN

    RAISE EXCEPTION 'Invalid employee action.';

  END IF;



  required_right := CASE WHEN p_is_edit THEN 'HR_EMPLOYEE_EDIT' ELSE 'HR_EMPLOYEE_ADD' END;

  IF actor_role = 'user' AND NOT EXISTS (

    SELECT 1 FROM public.user_rights user_right

    JOIN public.rights right_row ON right_row.id = user_right.right_id

    WHERE user_right.user_id = p_actor_id AND right_row.code = required_right

  ) THEN

    RAISE EXCEPTION 'Employee permission required.';

  END IF;



  SELECT EXISTS (

    SELECT 1 FROM information_schema.columns

    WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'empno'

  ) INTO legacy_employee;

  SELECT EXISTS (

    SELECT 1 FROM information_schema.columns

    WHERE table_schema = 'public' AND table_name = 'jobhistory' AND column_name = 'empno'

  ) INTO legacy_history;



  IF legacy_employee THEN

    employee_no_column := 'empno';

    first_name_column := 'firstname';

    last_name_column := 'lastname';

    birth_date_column := 'birthdate';

    hire_date_column := 'hiredate';

    sep_date_column := 'sepdate';

    employee_active_predicate := 'NOT is_deleted';

  ELSE

    employee_no_column := 'emp_no';

    first_name_column := 'first_name';

    last_name_column := 'last_name';

    birth_date_column := 'birth_date';

    hire_date_column := 'hire_date';

    sep_date_column := 'sep_date';

    employee_active_predicate := 'status = ''Active''';

  END IF;



  IF legacy_history THEN

    history_employee_column := 'empno';

    history_job_column := 'jobcode';

    history_department_column := 'deptcode';

    history_effective_column := 'effdate';

    history_active_predicate := 'NOT is_deleted';

  ELSE

    history_employee_column := 'emp_no';

    history_job_column := 'job_code';

    history_department_column := 'dept_code';

    history_effective_column := 'eff_date';

    history_active_predicate := 'status = ''Active''';

  END IF;



  SELECT

    max(character_maximum_length) FILTER (WHERE column_name = employee_no_column),

    max(character_maximum_length) FILTER (WHERE column_name = first_name_column),

    max(character_maximum_length) FILTER (WHERE column_name = last_name_column)

  INTO employee_no_limit, first_name_limit, last_name_limit

  FROM information_schema.columns

  WHERE table_schema = 'public' AND table_name = 'employee';



  IF p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]*$'

    OR length(btrim(p_emp_no)) > coalesce(employee_no_limit, 10)

    OR p_first_name IS NULL OR length(btrim(p_first_name)) = 0

    OR length(btrim(p_first_name)) > coalesce(first_name_limit, 50)

    OR p_last_name IS NULL OR length(btrim(p_last_name)) = 0

    OR length(btrim(p_last_name)) > coalesce(last_name_limit, 50)

    OR p_gender IS NULL OR upper(btrim(p_gender)) NOT IN ('M', 'F')

    OR p_hire_date IS NULL

    OR p_birth_date IS NOT NULL AND (p_birth_date > CURRENT_DATE OR p_birth_date > p_hire_date)

    OR p_sep_date IS NOT NULL AND p_sep_date < p_hire_date

    OR p_job_code IS NULL OR btrim(p_job_code) = ''

    OR p_dept_code IS NULL OR btrim(p_dept_code) = ''

    OR p_eff_date IS NULL OR p_eff_date < p_hire_date

    OR p_salary < 0 OR p_salary > 99999999.99

    OR p_salary IS NULL AND NOT p_is_edit

    OR p_is_edit IS NULL THEN

    RAISE EXCEPTION 'Invalid employee fields.';

  END IF;



  SELECT job_code INTO job_code_value

  FROM public.employee_form_jobs

  WHERE upper(job_code) = upper(btrim(p_job_code)) AND status = 'Active';

  SELECT dept_code INTO department_code_value

  FROM public.employee_form_departments

  WHERE upper(dept_code) = upper(btrim(p_dept_code)) AND status = 'Active';

  IF job_code_value IS NULL OR department_code_value IS NULL THEN

    RAISE EXCEPTION 'Invalid Job or Department: select active records.';

  END IF;



  PERFORM set_config('app.current_user', p_actor_id::text, true);



  IF p_is_edit THEN

    EXECUTE format(

      'UPDATE public.employee

       SET %I = $1, %I = $2, gender = $3, %I = $4, %I = $5, %I = $6

       WHERE %I = $7 AND %s',

      first_name_column, last_name_column, birth_date_column, hire_date_column,

      sep_date_column, employee_no_column, employee_active_predicate

    )

    USING btrim(p_first_name), btrim(p_last_name), upper(btrim(p_gender)),

          p_birth_date, p_hire_date, p_sep_date, btrim(p_emp_no);

    IF NOT FOUND THEN

      RAISE EXCEPTION 'Employee not found or inactive.';

    END IF;

  ELSE

    IF legacy_employee THEN

      EXECUTE format(

        'INSERT INTO public.employee

           (%I, %I, %I, gender, %I, %I, %I, is_deleted)

         VALUES ($1, $2, $3, $4, $5, $6, $7, false)',

        employee_no_column, last_name_column, first_name_column,

        birth_date_column, hire_date_column, sep_date_column

      )

      USING btrim(p_emp_no), btrim(p_last_name), btrim(p_first_name),

            upper(btrim(p_gender)), p_birth_date, p_hire_date, p_sep_date;

    ELSE

      EXECUTE format(

        'INSERT INTO public.employee

           (%I, %I, %I, gender, %I, %I, %I, status)

         VALUES ($1, $2, $3, $4, $5, $6, $7, ''Active'')',

        employee_no_column, last_name_column, first_name_column,

        birth_date_column, hire_date_column, sep_date_column

      )

      USING btrim(p_emp_no), btrim(p_last_name), btrim(p_first_name),

            upper(btrim(p_gender)), p_birth_date, p_hire_date, p_sep_date;

    END IF;

  END IF;



  IF legacy_history THEN

    EXECUTE format(

      'SELECT %I, %I, %I, salary

       FROM public.jobhistory

       WHERE %I = $1 AND %s

       ORDER BY %I DESC, %I, %I

       LIMIT 1',

      history_job_column, history_department_column, history_effective_column,

      history_employee_column, history_active_predicate,

      history_effective_column, history_job_column, history_department_column

    )

    INTO latest_job_code, latest_department_code, latest_effective_date, latest_salary

    USING btrim(p_emp_no);

    EXECUTE format(

      'SELECT max(%I) FROM public.jobhistory WHERE %I = $1 AND %s',

      history_effective_column, history_employee_column, history_active_predicate

    )

    INTO latest_max_date

    USING btrim(p_emp_no);

  ELSE

    EXECUTE format(

      'SELECT %I, %I, %I, salary

       FROM public.jobhistory

       WHERE %I = $1 AND %s

       ORDER BY %I DESC, %I, %I

       LIMIT 1',

      history_job_column, history_department_column, history_effective_column,

      history_employee_column, history_active_predicate,

      history_effective_column, history_job_column, history_department_column

    )

    INTO latest_job_code, latest_department_code, latest_effective_date, latest_salary

    USING btrim(p_emp_no);

    EXECUTE format(

      'SELECT max(%I) FROM public.jobhistory WHERE %I = $1 AND %s',

      history_effective_column, history_employee_column, history_active_predicate

    )

    INTO latest_max_date

    USING btrim(p_emp_no);

  END IF;



  has_latest := latest_effective_date IS NOT NULL;

  assignment_changed := NOT has_latest

    OR latest_job_code IS DISTINCT FROM job_code_value

    OR latest_department_code IS DISTINCT FROM department_code_value

    OR latest_salary IS DISTINCT FROM p_salary

    OR latest_effective_date IS DISTINCT FROM p_eff_date;



  IF assignment_changed THEN

    IF p_salary IS NULL THEN

      RAISE EXCEPTION 'Invalid employee fields.';

    END IF;

    IF latest_max_date IS NOT NULL AND p_eff_date <= latest_max_date THEN

      RAISE EXCEPTION 'Invalid assignment effective date: it must follow the latest active assignment.';

    END IF;



    IF legacy_history THEN

      EXECUTE 'INSERT INTO public.jobhistory

        (empno, jobcode, deptcode, effdate, salary, is_deleted)

        VALUES ($1, $2, $3, $4, $5, false)'

      USING btrim(p_emp_no), job_code_value, department_code_value, p_eff_date, p_salary;

    ELSE

      EXECUTE 'INSERT INTO public.jobhistory

        (emp_no, job_code, dept_code, eff_date, salary, status)

        VALUES ($1, $2, $3, $4, $5, ''Active'')'

      USING btrim(p_emp_no), job_code_value, department_code_value, p_eff_date, p_salary;

    END IF;

  END IF;

END;

$_$;


--
-- Name: save_job_form(uuid, text, text, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.save_job_form(p_actor_id uuid, p_job_code text, p_job_desc text, p_is_edit boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

                                                                                                                                                                                        DECLARE

                                                                                                                                                                                          actor_role text;

                                                                                                                                                                                            job_code_value text;

                                                                                                                                                                                              required_right text;

                                                                                                                                                                                                has_legacy_columns boolean;

                                                                                                                                                                                                BEGIN

                                                                                                                                                                                                  SELECT role INTO actor_role FROM public.profiles

                                                                                                                                                                                                    WHERE id = p_actor_id AND NOT is_blocked

                                                                                                                                                                                                        AND approval_status IN ('active', 'approved');

                                                                                                                                                                                                          IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN

                                                                                                                                                                                                              RAISE EXCEPTION 'Invalid job action actor.';

                                                                                                                                                                                                                END IF;

                                                                                                                                                                                                                  IF p_is_edit IS NULL THEN

                                                                                                                                                                                                                      RAISE EXCEPTION 'Invalid job action.';

                                                                                                                                                                                                                        END IF;



                                                                                                                                                                                                                          job_code_value := upper(btrim(coalesce(p_job_code, '')));

                                                                                                                                                                                                                            IF length(job_code_value) NOT BETWEEN 1 AND 10

                                                                                                                                                                                                                                OR job_code_value !~ '^[A-Z0-9][A-Z0-9_-]*$'

                                                                                                                                                                                                                                    OR p_job_desc IS NULL OR length(btrim(p_job_desc)) NOT BETWEEN 1 AND 50 THEN

                                                                                                                                                                                                                                        RAISE EXCEPTION 'Invalid job fields.';

                                                                                                                                                                                                                                          END IF;



                                                                                                                                                                                                                                            required_right := CASE WHEN p_is_edit THEN 'HR_JOB_EDIT' ELSE 'HR_JOB_ADD' END;

                                                                                                                                                                                                                                              IF actor_role = 'user' AND NOT EXISTS (

                                                                                                                                                                                                                                                  SELECT 1 FROM public.user_rights user_right

                                                                                                                                                                                                                                                      JOIN public.rights right_row ON right_row.id = user_right.right_id

                                                                                                                                                                                                                                                          WHERE user_right.user_id = p_actor_id AND right_row.code = required_right

                                                                                                                                                                                                                                                            ) THEN

                                                                                                                                                                                                                                                                RAISE EXCEPTION 'Job permission required.';

                                                                                                                                                                                                                                                                  END IF;



                                                                                                                                                                                                                                                                    SELECT EXISTS (

                                                                                                                                                                                                                                                                        SELECT 1 FROM information_schema.columns

                                                                                                                                                                                                                                                                            WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'jobcode'

                                                                                                                                                                                                                                                                              ) INTO has_legacy_columns;



                                                                                                                                                                                                                                                                                PERFORM set_config('app.current_user', p_actor_id::text, true);

                                                                                                                                                                                                                                                                                  IF has_legacy_columns THEN

                                                                                                                                                                                                                                                                                      IF p_is_edit THEN

                                                                                                                                                                                                                                                                                            UPDATE public.job SET jobdesc = btrim(p_job_desc)

                                                                                                                                                                                                                                                                                                  WHERE jobcode = job_code_value AND NOT is_deleted;

                                                                                                                                                                                                                                                                                                        IF NOT FOUND THEN

                                                                                                                                                                                                                                                                                                                RAISE EXCEPTION 'Job not found or inactive.';

                                                                                                                                                                                                                                                                                                                      END IF;

                                                                                                                                                                                                                                                                                                                          ELSE

                                                                                                                                                                                                                                                                                                                                INSERT INTO public.job (jobcode, jobdesc, is_deleted)

                                                                                                                                                                                                                                                                                                                                      VALUES (job_code_value, btrim(p_job_desc), false);

                                                                                                                                                                                                                                                                                                                                          END IF;

                                                                                                                                                                                                                                                                                                                                            ELSIF p_is_edit THEN

                                                                                                                                                                                                                                                                                                                                                UPDATE public.job SET job_desc = btrim(p_job_desc)

                                                                                                                                                                                                                                                                                                                                                    WHERE job_code = job_code_value AND status = 'Active';

                                                                                                                                                                                                                                                                                                                                                        IF NOT FOUND THEN

                                                                                                                                                                                                                                                                                                                                                              RAISE EXCEPTION 'Job not found or inactive.';

                                                                                                                                                                                                                                                                                                                                                                  END IF;

                                                                                                                                                                                                                                                                                                                                                                    ELSE

                                                                                                                                                                                                                                                                                                                                                                        INSERT INTO public.job (job_code, job_desc, status)

                                                                                                                                                                                                                                                                                                                                                                            VALUES (job_code_value, btrim(p_job_desc), 'Active');

                                                                                                                                                                                                                                                                                                                                                                              END IF;

                                                                                                                                                                                                                                                                                                                                                                              END;

                                                                                                                                                                                                                                                                                                                                                                              $_$;


--
-- Name: save_product_form(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.save_product_form(p_actor_id uuid, p_description text, p_unit text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$

                          DECLARE

                            actor_role text;

                              next_number bigint;

                                product_code text;

                                BEGIN

                                  SELECT role INTO actor_role

                                    FROM public.profiles

                                      WHERE id = p_actor_id

                                          AND NOT is_blocked

                                              AND approval_status IN ('active', 'approved');

                                                IF actor_role IS NULL THEN

                                                    RAISE EXCEPTION 'Invalid product action actor.';

                                                      END IF;



                                                        IF p_description IS NULL OR length(btrim(p_description)) NOT BETWEEN 1 AND 200 THEN

                                                            RAISE EXCEPTION 'Invalid product description.';

                                                              END IF;

                                                                IF p_unit IS NULL OR length(btrim(p_unit)) NOT BETWEEN 1 AND 20 THEN

                                                                    RAISE EXCEPTION 'Invalid product unit.';

                                                                      END IF;



                                                                        IF actor_role = 'user' AND NOT EXISTS (

                                                                            SELECT 1

                                                                                FROM public.user_rights ur

                                                                                    JOIN public.rights r ON r.id = ur.right_id

                                                                                        WHERE ur.user_id = p_actor_id

                                                                                              AND r.code = 'PRODUCT_ADD'

                                                                                                ) THEN

                                                                                                    RAISE EXCEPTION 'Product add permission required.';

                                                                                                      END IF;



                                                                                                        PERFORM set_config('app.current_user', p_actor_id::text, true);

                                                                                                          PERFORM pg_advisory_xact_lock(684221);

                                                                                                            SELECT coalesce(max(substring(prod_code FROM 3)::bigint), 0) + 1

                                                                                                                INTO next_number

                                                                                                                  FROM public.product

                                                                                                                    WHERE prod_code ~ '^P-[0-9]{1,8}$';

                                                                                                                      IF next_number > 99999999 THEN

                                                                                                                          RAISE EXCEPTION 'Product number capacity exhausted.';

                                                                                                                            END IF;

                                                                                                                              product_code := 'P-' || lpad(next_number::text, greatest(3, length(next_number::text)), '0');



                                                                                                                                INSERT INTO public.product (prod_code, description, unit, status)

                                                                                                                                  VALUES (product_code, btrim(p_description), btrim(p_unit), 'Active');

                                                                                                                                    RETURN product_code;

                                                                                                                                    END;

                                                                                                                                    $_$;


--
-- Name: save_user_rights(uuid, uuid, bigint[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.save_user_rights(p_actor_id uuid, p_target_id uuid, p_right_ids bigint[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$

DECLARE

  actor_user record;

  target_user record;

  selected_rights bigint[];

  granted_count integer;

  revoked_count integer;

BEGIN

  SELECT app_user.id, lower(role.name) AS role_name,

         app_user.status, app_user.approval_status, app_user.is_blocked,

         role.status AS role_status

    INTO actor_user

    FROM public.app_user AS app_user

    JOIN public.role AS role ON role.id = app_user.role_id

   WHERE app_user.auth_user_id = p_actor_id;

  IF NOT FOUND

    OR actor_user.role_name NOT IN ('admin', 'superadmin')

    OR actor_user.status <> 'Active'

    OR actor_user.approval_status <> 'approved'

    OR actor_user.is_blocked

    OR actor_user.role_status <> 'Active' THEN

    RAISE EXCEPTION 'Only an active Admin or Superadmin can change rights.'

      USING ERRCODE = '42501';

  END IF;

  IF p_actor_id = p_target_id THEN

    RAISE EXCEPTION 'You cannot change your own rights.'

      USING ERRCODE = '42501';

  END IF;



  SELECT app_user.id, lower(role.name) AS role_name,

         app_user.status, app_user.approval_status, app_user.is_blocked,

         role.status AS role_status

    INTO target_user

    FROM public.app_user AS app_user

    JOIN public.role AS role ON role.id = app_user.role_id

   WHERE app_user.auth_user_id = p_target_id

   FOR UPDATE OF app_user;

  IF NOT FOUND

    OR target_user.role_name <> 'user'

    OR target_user.status <> 'Active'

    OR target_user.approval_status <> 'approved'

    OR target_user.is_blocked

    OR target_user.role_status <> 'Active' THEN

    RAISE EXCEPTION 'Rights can only be set for active regular Users.'

      USING ERRCODE = '42501';

  END IF;



  SELECT COALESCE(array_agg(DISTINCT selected.right_id), ARRAY[]::bigint[])

    INTO selected_rights

    FROM unnest(COALESCE(p_right_ids, ARRAY[]::bigint[]))

      AS selected(right_id);

  IF EXISTS (

    SELECT 1

      FROM unnest(selected_rights) AS selected(right_id)

     WHERE NOT EXISTS (

       SELECT 1

         FROM public.rights AS right_row

        WHERE right_row.id = selected.right_id

          AND right_row.status = 'Active'

     )

  ) THEN

    RAISE EXCEPTION 'One or more selected rights are not in the catalogue.'

      USING ERRCODE = '23514';

  END IF;



  PERFORM set_config('app.current_user', p_actor_id::text, true);

  UPDATE public.user_permission AS permission

     SET status = 'Inactive'

   WHERE permission.user_id = target_user.id

     AND permission.status = 'Active'

     AND NOT (permission.right_id = ANY(selected_rights));

  GET DIAGNOSTICS revoked_count = ROW_COUNT;



  INSERT INTO public.user_permission AS existing_permission (

    user_id,

    right_id,

    granted_by,

    granted_at,

    status

  )

  SELECT target_user.id,

         selected.right_id,

         actor_user.id,

         CURRENT_TIMESTAMP,

         'Active'

    FROM unnest(selected_rights) AS selected(right_id)

  ON CONFLICT (user_id, right_id)

  DO UPDATE SET status = 'Active',

                granted_by = EXCLUDED.granted_by,

                granted_at = CURRENT_TIMESTAMP

        WHERE existing_permission.status <> 'Active';

  GET DIAGNOSTICS granted_count = ROW_COUNT;



  RETURN jsonb_build_object('granted', granted_count, 'revoked', revoked_count);

END;

$$;


--
-- Name: soft_delete_employee(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.soft_delete_employee(p_actor_id uuid, p_emp_no text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$
DECLARE
  actor_role text;
  legacy_employee boolean;
  affected_rows bigint;
BEGIN
  SELECT role INTO actor_role
  FROM public.profiles
  WHERE id = p_actor_id
    AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid employee action actor.';
  END IF;
  IF p_emp_no IS NULL OR btrim(p_emp_no) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$' THEN
    RAISE EXCEPTION 'Invalid employee number.';
  END IF;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1
    FROM public.user_rights AS user_right
    JOIN public.rights AS right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id
      AND right_row.code = 'HR_EMPLOYEE_DELETE'
  ) THEN
    RAISE EXCEPTION 'Employee delete permission required.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'employee'
      AND column_name = 'empno'
  ) INTO legacy_employee;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF legacy_employee THEN
    UPDATE public.employee
    SET is_deleted = true
    WHERE empno = btrim(p_emp_no)
      AND NOT is_deleted;
  ELSE
    UPDATE public.employee
    SET status = 'Inactive'
    WHERE emp_no = btrim(p_emp_no)
      AND status = 'Active';
  END IF;
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  IF affected_rows <> 1 THEN
    RAISE EXCEPTION 'Employee not found or already inactive.';
  END IF;
END;
$_$;


--
-- Name: soft_delete_product(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.soft_delete_product(p_actor_id uuid, p_prod_code text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $_$
DECLARE
    actor_role TEXT;
BEGIN
    SELECT profile.role
      INTO actor_role
      FROM public.profiles AS profile
     WHERE profile.id = p_actor_id
       AND NOT profile.is_blocked
       AND profile.approval_status IN ('active', 'approved');

    IF actor_role IS NULL
       OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
        RAISE EXCEPTION 'Invalid product action actor.';
    END IF;

    IF p_prod_code IS NULL OR p_prod_code !~ '^P-[0-9]{1,8}$' THEN
        RAISE EXCEPTION 'Invalid product code.';
    END IF;

    IF actor_role = 'user'
       AND NOT EXISTS (
           SELECT 1
             FROM public.user_rights AS user_right
             JOIN public.rights AS permission
               ON permission.id = user_right.right_id
            WHERE user_right.user_id = p_actor_id
              AND permission.code = 'PRODUCT_DELETE'
       ) THEN
        RAISE EXCEPTION 'Product delete permission required.';
    END IF;

    PERFORM set_config('app.current_user', p_actor_id::TEXT, TRUE);

    UPDATE public.product
       SET status = 'Inactive'
     WHERE prod_code = p_prod_code
       AND status = 'Active';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product not found or already inactive.';
    END IF;
END;
$_$;


--
-- Name: FUNCTION soft_delete_product(p_actor_id uuid, p_prod_code text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.soft_delete_product(p_actor_id uuid, p_prod_code text) IS 'Forward-only replacement: manager-role/Product-right guarded soft delete for the live Product RPC.';


--
-- Name: sync_customer_product_soft_delete_status(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sync_customer_product_soft_delete_status() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'public'
    AS $$
DECLARE
    old_status TEXT;
    new_status TEXT;
    old_is_deleted BOOLEAN;
    new_is_deleted BOOLEAN;
BEGIN
    IF NOT (to_jsonb(NEW) ? 'is_deleted') THEN
        RETURN NEW;
    END IF;

    new_status := to_jsonb(NEW) ->> 'status';
    new_is_deleted := COALESCE((to_jsonb(NEW) ->> 'is_deleted')::BOOLEAN, FALSE);

    IF new_status IS NOT NULL AND new_status NOT IN ('Active', 'Inactive') THEN
        RAISE EXCEPTION 'Unsupported status value % for public.%.', new_status, TG_TABLE_NAME
            USING ERRCODE = '23514';
    END IF;

    IF TG_OP = 'INSERT' THEN
        IF new_status = 'Inactive' OR new_is_deleted THEN
            NEW := jsonb_populate_record(
                NEW,
                jsonb_build_object('status', 'Inactive', 'is_deleted', TRUE)
            );
        ELSE
            NEW := jsonb_populate_record(
                NEW,
                jsonb_build_object('status', 'Active', 'is_deleted', FALSE)
            );
        END IF;
        RETURN NEW;
    END IF;

    old_status := to_jsonb(OLD) ->> 'status';
    old_is_deleted := COALESCE((to_jsonb(OLD) ->> 'is_deleted')::BOOLEAN, FALSE);

    IF old_status IS DISTINCT FROM new_status
       AND old_is_deleted IS DISTINCT FROM new_is_deleted THEN
        IF (new_status = 'Inactive') IS DISTINCT FROM new_is_deleted THEN
            RAISE EXCEPTION 'Conflicting status and is_deleted values for public.%.', TG_TABLE_NAME
                USING ERRCODE = '23514';
        END IF;
    ELSIF old_status IS DISTINCT FROM new_status THEN
        NEW := jsonb_populate_record(
            NEW,
            jsonb_build_object('is_deleted', new_status = 'Inactive')
        );
    ELSIF old_is_deleted IS DISTINCT FROM new_is_deleted THEN
        NEW := jsonb_populate_record(
            NEW,
            jsonb_build_object(
                'status',
                CASE WHEN new_is_deleted THEN 'Inactive' ELSE 'Active' END
            )
        );
    END IF;

    RETURN NEW;
END;
$$;


--
-- Name: FUNCTION sync_customer_product_soft_delete_status(); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.sync_customer_product_soft_delete_status() IS 'Keeps status and legacy is_deleted synchronized without renaming columns referenced by existing objects.';


--
-- Name: trg_audit_log(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_audit_log() RETURNS trigger
    LANGUAGE plpgsql
    AS $$

DECLARE

    v_action TEXT;

    v_key    TEXT;

BEGIN

    SELECT string_agg(to_jsonb(NEW) ->> k, '|' ORDER BY ord)

      INTO v_key

      FROM unnest(TG_ARGV) WITH ORDINALITY AS t(k, ord);



    IF TG_OP = 'INSERT' THEN

        INSERT INTO audit_log (table_name, action, record_key, old_values, new_values, action_by)

        VALUES (TG_TABLE_NAME, 'ADD', v_key, NULL, to_jsonb(NEW), audit_user());

    ELSE

        IF (to_jsonb(OLD) - 'stamp') = (to_jsonb(NEW) - 'stamp') THEN

            RETURN NULL;                             -- nothing changed, no log

        END IF;

        v_action := CASE

                      WHEN NOT OLD.is_deleted AND NEW.is_deleted THEN 'DELETE'

                      WHEN OLD.is_deleted AND NOT NEW.is_deleted THEN 'RESTORE'

                      ELSE 'EDIT'

                    END;

        INSERT INTO audit_log (table_name, action, record_key, old_values, new_values, action_by)

        VALUES (TG_TABLE_NAME, v_action, v_key, to_jsonb(OLD), to_jsonb(NEW), audit_user());

    END IF;

    RETURN NULL;

END;

$$;


--
-- Name: trg_block_hard_delete(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_block_hard_delete() RETURNS trigger
    LANGUAGE plpgsql
    AS $$

BEGIN

    RAISE EXCEPTION 'Hard delete/truncate not allowed on %. Use UPDATE ... SET is_deleted = true.', TG_TABLE_NAME;

END;

$$;


--
-- Name: trg_check_children(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_check_children() RETURNS trigger
    LANGUAGE plpgsql
    AS $$

DECLARE

    v_n INT := 0;

BEGIN

    IF NOT (NEW.is_deleted AND NOT OLD.is_deleted) THEN

        RETURN NEW;                                  -- not a soft delete

    END IF;



    CASE TG_TABLE_NAME

        WHEN 'employee' THEN

            SELECT count(*) INTO v_n FROM (

                SELECT 1 FROM jobhistory WHERE empno = OLD.empno AND NOT is_deleted

                UNION ALL

                SELECT 1 FROM sales      WHERE empno = OLD.empno AND NOT is_deleted) c;

        WHEN 'department' THEN

            SELECT count(*) INTO v_n FROM jobhistory

             WHERE deptcode = OLD.deptcode AND NOT is_deleted;

        WHEN 'job' THEN

            SELECT count(*) INTO v_n FROM jobhistory

             WHERE jobcode = OLD.jobcode AND NOT is_deleted;

        WHEN 'customer' THEN

            SELECT count(*) INTO v_n FROM sales

             WHERE custno = OLD.custno AND NOT is_deleted;

        WHEN 'sales' THEN

            SELECT count(*) INTO v_n FROM (

                SELECT 1 FROM salesdetail WHERE transno = OLD.transno AND NOT is_deleted

                UNION ALL

                SELECT 1 FROM payment     WHERE transno = OLD.transno AND NOT is_deleted) c;

        WHEN 'product' THEN

            SELECT count(*) INTO v_n FROM (

                SELECT 1 FROM salesdetail WHERE prodcode = OLD.prodcode AND NOT is_deleted

                UNION ALL

                SELECT 1 FROM pricehist   WHERE prodcode = OLD.prodcode AND NOT is_deleted) c;

        ELSE

            NULL;                                    -- child tables: nothing to check

    END CASE;



    IF v_n > 0 THEN

        RAISE EXCEPTION 'Cannot delete % row: % active related record(s) still exist.', TG_TABLE_NAME, v_n;

    END IF;

    RETURN NEW;

END;

$$;


--
-- Name: trg_protect_audit_log(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_protect_audit_log() RETURNS trigger
    LANGUAGE plpgsql
    AS $$

BEGIN

    RAISE EXCEPTION 'audit_log is append-only.';

END;

$$;


--
-- Name: trg_set_stamp(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_set_stamp() RETURNS trigger
    LANGUAGE plpgsql
    AS $$

BEGIN

    IF TG_OP = 'INSERT' THEN

        NEW.stamp := audit_stamp('ADD');

    ELSIF (to_jsonb(OLD) - 'stamp') = (to_jsonb(NEW) - 'stamp') THEN

        NEW.stamp := OLD.stamp;                      -- nothing changed

    ELSIF NOT OLD.is_deleted AND NEW.is_deleted THEN

        NEW.stamp := audit_stamp('DELETE');

    ELSIF OLD.is_deleted AND NOT NEW.is_deleted THEN

        NEW.stamp := audit_stamp('RESTORE');

    ELSE

        NEW.stamp := audit_stamp('EDIT');

    END IF;

    RETURN NEW;

END;

$$;


--
-- Name: user_permission_compat_sync_rights(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.user_permission_compat_sync_rights() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public'
    AS $$

DECLARE

  target_auth_id uuid;

  grantor_auth_id uuid;

BEGIN

  IF TG_OP = 'DELETE' THEN

    SELECT app_user.auth_user_id

      INTO target_auth_id

      FROM public.app_user AS app_user

     WHERE app_user.id = OLD.user_id;

    DELETE FROM public.user_rights

     WHERE user_id = target_auth_id

       AND right_id = OLD.right_id;

    RETURN OLD;

  END IF;



  IF TG_OP = 'UPDATE'

    AND (

      OLD.user_id IS DISTINCT FROM NEW.user_id

      OR OLD.right_id IS DISTINCT FROM NEW.right_id

    ) THEN

    SELECT app_user.auth_user_id

      INTO target_auth_id

      FROM public.app_user AS app_user

     WHERE app_user.id = OLD.user_id;

    DELETE FROM public.user_rights

     WHERE user_id = target_auth_id

       AND right_id = OLD.right_id;

  END IF;



  IF NEW.status = 'Active' THEN

    SELECT target.auth_user_id, grantor.auth_user_id

      INTO target_auth_id, grantor_auth_id

      FROM public.app_user AS target

      JOIN public.app_user AS grantor

        ON grantor.id = NEW.granted_by

     WHERE target.id = NEW.user_id;

    IF target_auth_id IS NULL OR grantor_auth_id IS NULL THEN

      RAISE EXCEPTION

        'An active permission must map to existing authenticated accounts.';

    END IF;



    INSERT INTO public.user_rights (user_id, right_id, granted_by, granted_at)

    VALUES (target_auth_id, NEW.right_id, grantor_auth_id, NEW.granted_at)

    ON CONFLICT (user_id, right_id)

    DO UPDATE SET granted_by = EXCLUDED.granted_by,

                  granted_at = EXCLUDED.granted_at;

  ELSE

    SELECT app_user.auth_user_id

      INTO target_auth_id

      FROM public.app_user AS app_user

     WHERE app_user.id = NEW.user_id;

    DELETE FROM public.user_rights

     WHERE user_id = target_auth_id

       AND right_id = NEW.right_id;

  END IF;

  RETURN NEW;

END;

$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: app_user; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.app_user (
    id bigint NOT NULL,
    auth_user_id uuid NOT NULL,
    first_name character varying(100) NOT NULL,
    last_name character varying(100) NOT NULL,
    email character varying(254) NOT NULL,
    password_hash text,
    role_id bigint NOT NULL,
    employee_id character varying(10),
    is_blocked boolean DEFAULT false NOT NULL,
    approval_status character varying(8) DEFAULT 'pending'::character varying NOT NULL,
    must_set_password boolean DEFAULT true NOT NULL,
    failed_login_count integer DEFAULT 0 NOT NULL,
    locked_until timestamp with time zone,
    last_login_at timestamp with time zone,
    status character varying(8) DEFAULT 'Active'::character varying NOT NULL,
    stamp text DEFAULT ('CREATED system '::text || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD FMHH12:MI AM'::text)) NOT NULL,
    CONSTRAINT app_user_approval_status_check CHECK (((approval_status)::text = ANY ((ARRAY['pending'::character varying, 'approved'::character varying])::text[]))),
    CONSTRAINT app_user_email_lower_check CHECK (((email)::text = lower(btrim((email)::text)))),
    CONSTRAINT app_user_email_not_empty_check CHECK (((email)::text <> ''::text)),
    CONSTRAINT app_user_failed_login_count_check CHECK ((failed_login_count >= 0)),
    CONSTRAINT app_user_password_hash_not_empty_check CHECK (((password_hash IS NULL) OR (btrim(password_hash) <> ''::text))),
    CONSTRAINT app_user_status_check CHECK (((status)::text = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::text[])))
);


--
-- Name: app_user_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.app_user ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.app_user_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: audit_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.audit_log (
    id bigint NOT NULL,
    table_name text NOT NULL,
    record_key text NOT NULL,
    action text NOT NULL,
    app_user text NOT NULL,
    db_user text NOT NULL,
    occurred_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    old_values jsonb,
    new_values jsonb,
    CONSTRAINT audit_log_action_check1 CHECK ((action = ANY (ARRAY['CREATED'::text, 'EDITED'::text, 'DELETED'::text, 'RESTORED'::text]))),
    CONSTRAINT audit_log_sensitive_values_check CHECK ((((old_values IS NULL) OR (NOT (old_values ?| ARRAY['password_hash'::text, 'token_hash'::text, 'password'::text, 'token'::text, 'raw_token'::text]))) AND ((new_values IS NULL) OR (NOT (new_values ?| ARRAY['password_hash'::text, 'token_hash'::text, 'password'::text, 'token'::text, 'raw_token'::text])))))
);


--
-- Name: TABLE audit_log; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.audit_log IS 'Append-only row change history. app_user is the trusted application identity from transaction-local app.current_user; db_user is SESSION_USER.';


--
-- Name: COLUMN audit_log.record_key; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.audit_log.record_key IS 'JSON object containing the primary-key column values for the changed row.';


--
-- Name: COLUMN audit_log.app_user; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.audit_log.app_user IS 'Authenticated application identity from app.current_user, or system if absent.';


--
-- Name: COLUMN audit_log.db_user; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.audit_log.db_user IS 'PostgreSQL session login for forensic context; not the application user.';


--
-- Name: COLUMN audit_log.old_values; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.audit_log.old_values IS 'Prior row values excluding password_hash, token_hash, password, token, and raw_token.';


--
-- Name: COLUMN audit_log.new_values; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.audit_log.new_values IS 'New row values excluding password_hash, token_hash, password, token, and raw_token.';


--
-- Name: audit_log_legacy_task6; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.audit_log_legacy_task6 (
    audit_id bigint NOT NULL,
    table_name character varying(30) NOT NULL,
    action character varying(7) NOT NULL,
    record_key character varying(60),
    old_values jsonb,
    new_values jsonb,
    action_by character varying(50) NOT NULL,
    action_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT audit_log_action_check CHECK (((action)::text = ANY ((ARRAY['ADD'::character varying, 'EDIT'::character varying, 'DELETE'::character varying, 'RESTORE'::character varying])::text[])))
);


--
-- Name: audit_log_audit_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.audit_log_legacy_task6 ALTER COLUMN audit_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.audit_log_audit_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: audit_log_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.audit_log ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.audit_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: audit_log_management; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.audit_log_management WITH (security_invoker='true') AS
 SELECT id,
    table_name,
    record_key,
    action,
    app_user,
    db_user,
    occurred_at,
    old_values,
    new_values
   FROM public.audit_log;


--
-- Name: VIEW audit_log_management; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.audit_log_management IS 'Server-controlled Audit Log projection; direct public access is revoked.';


--
-- Name: customer; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.customer (
    cust_no character varying(10) NOT NULL,
    cust_name character varying(100) NOT NULL,
    address character varying(200),
    pay_terms character varying(20),
    is_deleted boolean DEFAULT false NOT NULL,
    stamp text,
    status text DEFAULT 'Active'::text NOT NULL,
    CONSTRAINT chk_customer_custname_trimmed CHECK (((cust_name)::text ~ '^[^[:space:]](.*[^[:space:]])?$'::text)),
    CONSTRAINT customer_status_check CHECK ((status = ANY (ARRAY['Active'::text, 'Inactive'::text]))),
    CONSTRAINT customer_status_matches_deleted CHECK (((status = 'Inactive'::text) = is_deleted))
);


--
-- Name: TABLE customer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.customer IS 'Customer master. Use status = Inactive for soft deletion; use the role-filtered Sprint 2 views for reads.';


--
-- Name: COLUMN customer.status; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.customer.status IS 'Record state; Inactive is a soft delete and is synchronized with legacy is_deleted when present.';


--
-- Name: CONSTRAINT chk_customer_custname_trimmed ON customer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON CONSTRAINT chk_customer_custname_trimmed ON public.customer IS 'Customer names are required and cannot have leading or trailing whitespace.';


--
-- Name: customer_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.customer_active WITH (security_invoker='true') AS
 SELECT cust_no AS custno,
    cust_name AS custname,
    address,
    pay_terms AS payterm,
    is_deleted,
    stamp
   FROM public.customer
  WHERE (NOT is_deleted);


--
-- Name: employee; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.employee (
    empno character varying(5) NOT NULL,
    lastname character varying(15),
    firstname character varying(15),
    gender character(1),
    birthdate date,
    hiredate date,
    sepdate date,
    is_deleted boolean DEFAULT false NOT NULL,
    stamp text,
    CONSTRAINT gender_ck CHECK ((gender = ANY (ARRAY['M'::bpchar, 'F'::bpchar])))
);


--
-- Name: payment; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.payment (
    orno character varying(8) NOT NULL,
    paydate date,
    amount numeric(10,2),
    transno character varying(8),
    is_deleted boolean DEFAULT false NOT NULL,
    stamp text
);


--
-- Name: sale_payment_totals; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.sale_payment_totals WITH (security_invoker='true') AS
 SELECT COALESCE((to_jsonb(payment.*) ->> 'trans_no'::text), (to_jsonb(payment.*) ->> 'transno'::text), (to_jsonb(payment.*) ->> 'transNo'::text)) AS trans_no,
    sum((COALESCE((to_jsonb(payment.*) ->> 'amount'::text), (to_jsonb(payment.*) ->> 'payment_amount'::text), (to_jsonb(payment.*) ->> 'paymentAmount'::text)))::numeric) AS paid_amount
   FROM public.payment payment
  WHERE (public.s4_dev03_effective_status(to_jsonb(payment.*)) = 'Active'::text)
  GROUP BY COALESCE((to_jsonb(payment.*) ->> 'trans_no'::text), (to_jsonb(payment.*) ->> 'transno'::text), (to_jsonb(payment.*) ->> 'transNo'::text));


--
-- Name: VIEW sale_payment_totals; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.sale_payment_totals IS 'Paid amount derived solely from Active payment records, grouped by transaction.';


--
-- Name: sales; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sales (
    transno character varying(8) NOT NULL,
    salesdate date,
    custno character varying(10),
    empno character varying(5),
    is_deleted boolean DEFAULT false NOT NULL,
    stamp text
);


--
-- Name: salesdetail; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.salesdetail (
    transno character varying(8) NOT NULL,
    prodcode character varying(6) NOT NULL,
    quantity numeric(10,2),
    is_deleted boolean DEFAULT false NOT NULL,
    stamp text,
    CONSTRAINT quantity_ck CHECK ((quantity >= 0.0))
);


--
-- Name: sales_management; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.sales_management WITH (security_invoker='true') AS
 SELECT COALESCE((to_jsonb(sale.*) ->> 'trans_no'::text), (to_jsonb(sale.*) ->> 'transno'::text), (to_jsonb(sale.*) ->> 'transNo'::text)) AS trans_no,
    COALESCE((to_jsonb(sale.*) ->> 'sales_date'::text), (to_jsonb(sale.*) ->> 'salesdate'::text), (to_jsonb(sale.*) ->> 'salesDate'::text)) AS sales_date,
    COALESCE((to_jsonb(sale.*) ->> 'cust_no'::text), (to_jsonb(sale.*) ->> 'custno'::text), (to_jsonb(sale.*) ->> 'custNo'::text)) AS cust_no,
    COALESCE((to_jsonb(customer.*) ->> 'cust_name'::text), (to_jsonb(customer.*) ->> 'custname'::text)) AS customer_name,
    COALESCE((to_jsonb(sale.*) ->> 'emp_no'::text), (to_jsonb(sale.*) ->> 'empno'::text), (to_jsonb(sale.*) ->> 'empNo'::text)) AS emp_no,
    concat_ws(' '::text, NULLIF(COALESCE((to_jsonb(employee.*) ->> 'first_name'::text), (to_jsonb(employee.*) ->> 'firstname'::text)), ''::text), NULLIF(COALESCE((to_jsonb(employee.*) ->> 'last_name'::text), (to_jsonb(employee.*) ->> 'lastname'::text)), ''::text)) AS employee_name,
        CASE
            WHEN (to_jsonb(sale.*) ? 'status'::text) THEN (to_jsonb(sale.*) ->> 'status'::text)
            WHEN COALESCE(((to_jsonb(sale.*) ->> 'is_deleted'::text))::boolean, false) THEN 'Inactive'::text
            ELSE 'Active'::text
        END AS status,
    (to_jsonb(sale.*) ->> 'stamp'::text) AS stamp,
        CASE
            WHEN (totals.trans_no IS NULL) THEN (0)::numeric
            ELSE totals.sale_total
        END AS sale_total
   FROM (((public.sales sale
     LEFT JOIN public.customer customer ON ((COALESCE((to_jsonb(customer.*) ->> 'cust_no'::text), (to_jsonb(customer.*) ->> 'custno'::text), (to_jsonb(customer.*) ->> 'custNo'::text)) = COALESCE((to_jsonb(sale.*) ->> 'cust_no'::text), (to_jsonb(sale.*) ->> 'custno'::text), (to_jsonb(sale.*) ->> 'custNo'::text)))))
     LEFT JOIN public.employee employee ON ((COALESCE((to_jsonb(employee.*) ->> 'emp_no'::text), (to_jsonb(employee.*) ->> 'empno'::text), (to_jsonb(employee.*) ->> 'empNo'::text)) = COALESCE((to_jsonb(sale.*) ->> 'emp_no'::text), (to_jsonb(sale.*) ->> 'empno'::text), (to_jsonb(sale.*) ->> 'empNo'::text)))))
     LEFT JOIN ( SELECT COALESCE((to_jsonb(sale_1.*) ->> 'trans_no'::text), (to_jsonb(sale_1.*) ->> 'transno'::text), (to_jsonb(sale_1.*) ->> 'transNo'::text)) AS trans_no,
                CASE
                    WHEN (count(*) = count(price.unit_price)) THEN sum(((COALESCE((to_jsonb(detail.*) ->> 'quantity'::text), (to_jsonb(detail.*) ->> 'qty'::text)))::numeric * price.unit_price))
                    ELSE NULL::numeric
                END AS sale_total
           FROM ((public.sales sale_1
             JOIN public.salesdetail detail ON ((COALESCE((to_jsonb(sale_1.*) ->> 'trans_no'::text), (to_jsonb(sale_1.*) ->> 'transno'::text), (to_jsonb(sale_1.*) ->> 'transNo'::text)) = COALESCE((to_jsonb(detail.*) ->> 'trans_no'::text), (to_jsonb(detail.*) ->> 'transno'::text), (to_jsonb(detail.*) ->> 'transNo'::text)))))
             JOIN LATERAL ( SELECT public.get_price_as_of(COALESCE((to_jsonb(detail.*) ->> 'prod_code'::text), (to_jsonb(detail.*) ->> 'prodcode'::text), (to_jsonb(detail.*) ->> 'prodCode'::text)), (COALESCE((to_jsonb(sale_1.*) ->> 'sales_date'::text), (to_jsonb(sale_1.*) ->> 'salesdate'::text), (to_jsonb(sale_1.*) ->> 'salesDate'::text)))::date) AS unit_price) price ON (true))
          WHERE (((to_jsonb(detail.*) ? 'status'::text) AND ((to_jsonb(detail.*) ->> 'status'::text) = 'Active'::text)) OR ((NOT (to_jsonb(detail.*) ? 'status'::text)) AND (NOT COALESCE(((to_jsonb(detail.*) ->> 'is_deleted'::text))::boolean, true))))
          GROUP BY COALESCE((to_jsonb(sale_1.*) ->> 'trans_no'::text), (to_jsonb(sale_1.*) ->> 'transno'::text), (to_jsonb(sale_1.*) ->> 'transNo'::text))) totals ON ((totals.trans_no = COALESCE((to_jsonb(sale.*) ->> 'trans_no'::text), (to_jsonb(sale.*) ->> 'transno'::text), (to_jsonb(sale.*) ->> 'transNo'::text)))));


--
-- Name: VIEW sales_management; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.sales_management IS 'Role-filtered by the server; derives totals from active detail lines priced on the sale date.';


--
-- Name: transaction_balance_management; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.transaction_balance_management WITH (security_invoker='true') AS
 SELECT sale.trans_no,
    sale.sales_date,
    sale.cust_no,
    sale.customer_name,
    sale.sale_total,
    COALESCE(payment.paid_amount, (0)::numeric) AS paid_amount,
    (sale.sale_total - COALESCE(payment.paid_amount, (0)::numeric)) AS balance,
    sale.status,
    sale.stamp
   FROM (public.sales_management sale
     LEFT JOIN public.sale_payment_totals payment ON ((payment.trans_no = sale.trans_no)));


--
-- Name: VIEW transaction_balance_management; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.transaction_balance_management IS 'One row per transaction; combines pre-aggregated active-detail totals with pre-aggregated active-payment totals.';


--
-- Name: customer_balance_management; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.customer_balance_management WITH (security_invoker='true') AS
 WITH transaction_totals AS (
         SELECT transaction_row.cust_no,
            count(*) FILTER (WHERE (transaction_row.status = 'Active'::text)) AS active_transaction_count,
            count(*) FILTER (WHERE (transaction_row.status = 'Inactive'::text)) AS inactive_transaction_count,
                CASE
                    WHEN (count(*) FILTER (WHERE (transaction_row.status = 'Active'::text)) = count(transaction_row.sale_total) FILTER (WHERE (transaction_row.status = 'Active'::text))) THEN COALESCE(sum(transaction_row.sale_total) FILTER (WHERE (transaction_row.status = 'Active'::text)), (0)::numeric)
                    ELSE NULL::numeric
                END AS active_total,
            COALESCE(sum(transaction_row.paid_amount) FILTER (WHERE (transaction_row.status = 'Active'::text)), (0)::numeric) AS active_paid_amount,
                CASE
                    WHEN (count(*) FILTER (WHERE (transaction_row.status = 'Active'::text)) = count(transaction_row.balance) FILTER (WHERE (transaction_row.status = 'Active'::text))) THEN COALESCE(sum(transaction_row.balance) FILTER (WHERE (transaction_row.status = 'Active'::text)), (0)::numeric)
                    ELSE NULL::numeric
                END AS active_balance,
                CASE
                    WHEN (count(*) FILTER (WHERE (transaction_row.status = 'Inactive'::text)) = count(transaction_row.sale_total) FILTER (WHERE (transaction_row.status = 'Inactive'::text))) THEN COALESCE(sum(transaction_row.sale_total) FILTER (WHERE (transaction_row.status = 'Inactive'::text)), (0)::numeric)
                    ELSE NULL::numeric
                END AS inactive_total,
            COALESCE(sum(transaction_row.paid_amount) FILTER (WHERE (transaction_row.status = 'Inactive'::text)), (0)::numeric) AS inactive_paid_amount,
                CASE
                    WHEN (count(*) FILTER (WHERE (transaction_row.status = 'Inactive'::text)) = count(transaction_row.balance) FILTER (WHERE (transaction_row.status = 'Inactive'::text))) THEN COALESCE(sum(transaction_row.balance) FILTER (WHERE (transaction_row.status = 'Inactive'::text)), (0)::numeric)
                    ELSE NULL::numeric
                END AS inactive_balance
           FROM public.transaction_balance_management transaction_row
          GROUP BY transaction_row.cust_no
        )
 SELECT customer.cust_no,
    customer.cust_name,
    COALESCE(totals.active_transaction_count, (0)::bigint) AS active_transaction_count,
        CASE
            WHEN (COALESCE(totals.active_transaction_count, (0)::bigint) = 0) THEN (0)::numeric
            ELSE totals.active_total
        END AS active_total,
    COALESCE(totals.active_paid_amount, (0)::numeric) AS active_paid_amount,
        CASE
            WHEN (COALESCE(totals.active_transaction_count, (0)::bigint) = 0) THEN (0)::numeric
            ELSE totals.active_balance
        END AS active_balance,
    COALESCE(totals.inactive_transaction_count, (0)::bigint) AS inactive_transaction_count,
        CASE
            WHEN (COALESCE(totals.inactive_transaction_count, (0)::bigint) = 0) THEN (0)::numeric
            ELSE totals.inactive_total
        END AS inactive_total,
    COALESCE(totals.inactive_paid_amount, (0)::numeric) AS inactive_paid_amount,
        CASE
            WHEN (COALESCE(totals.inactive_transaction_count, (0)::bigint) = 0) THEN (0)::numeric
            ELSE totals.inactive_balance
        END AS inactive_balance,
    customer.status,
    customer.stamp
   FROM (public.customer customer
     LEFT JOIN transaction_totals totals ON ((totals.cust_no = (customer.cust_no)::text)));


--
-- Name: VIEW customer_balance_management; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.customer_balance_management IS 'Customer balances aggregate transaction rows after detail and payment aggregation, preventing join multiplication.';


--
-- Name: customer_product_pricehist; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.customer_product_pricehist (
    cust_no character varying(10) NOT NULL,
    prod_code character varying(10) NOT NULL,
    eff_date date NOT NULL,
    unit_price numeric(10,2) NOT NULL,
    status character varying(8) DEFAULT 'Active'::character varying NOT NULL,
    stamp character varying(80) DEFAULT ('CREATED system '::text || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD FMHH12:MI AM'::text)) NOT NULL,
    CONSTRAINT customer_product_pricehist_status_check CHECK (((status)::text = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::text[]))),
    CONSTRAINT customer_product_pricehist_unit_price_check CHECK ((unit_price > (0)::numeric))
);


--
-- Name: TABLE customer_product_pricehist; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.customer_product_pricehist IS 'Effective-dated customer-specific Product prices, keyed by Customer, Product, and effective date.';


--
-- Name: department; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.department (
    deptcode character varying(5) NOT NULL,
    deptname character varying(20),
    is_deleted boolean DEFAULT false NOT NULL,
    stamp text
);


--
-- Name: department_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.department_active AS
 SELECT deptcode,
    deptname,
    is_deleted,
    stamp
   FROM public.department
  WHERE (NOT is_deleted);


--
-- Name: employee_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.employee_active AS
 SELECT empno,
    lastname,
    firstname,
    gender,
    birthdate,
    hiredate,
    sepdate,
    is_deleted,
    stamp
   FROM public.employee
  WHERE (NOT is_deleted);


--
-- Name: employee_form_config; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.employee_form_config WITH (security_invoker='true') AS
 SELECT 5 AS emp_no_max_length,
    15 AS first_name_max_length,
    15 AS last_name_max_length;


--
-- Name: jobhistory; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.jobhistory (
    empno character varying(5) NOT NULL,
    jobcode character varying(5) NOT NULL,
    effdate date NOT NULL,
    salary numeric(10,2),
    deptcode character varying(5),
    is_deleted boolean DEFAULT false NOT NULL,
    stamp text,
    CONSTRAINT salary_ck CHECK ((salary >= 0.0))
);


--
-- Name: employee_form_current_assignments; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.employee_form_current_assignments WITH (security_invoker='true') AS
 SELECT emp_no,
    job_code,
    dept_code,
    eff_date,
    salary
   FROM ( SELECT history.empno AS emp_no,
            history.jobcode AS job_code,
            history.deptcode AS dept_code,
            history.effdate AS eff_date,
            history.salary,
            row_number() OVER (PARTITION BY history.empno ORDER BY history.effdate DESC, history.jobcode, history.deptcode) AS assignment_rank
           FROM public.jobhistory history
          WHERE ((NOT history.is_deleted) AND (history.effdate <= CURRENT_DATE))) current_history
  WHERE (assignment_rank = 1);


--
-- Name: employee_form_departments; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.employee_form_departments WITH (security_invoker='true') AS
 SELECT deptcode AS dept_code,
    deptname AS dept_name,
        CASE
            WHEN is_deleted THEN 'Inactive'::text
            ELSE 'Active'::text
        END AS status
   FROM public.department;


--
-- Name: job; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.job (
    jobcode character varying(5) NOT NULL,
    jobdesc character varying(20),
    is_deleted boolean DEFAULT false NOT NULL,
    stamp text
);


--
-- Name: employee_form_jobs; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.employee_form_jobs WITH (security_invoker='true') AS
 SELECT jobcode AS job_code,
    jobdesc AS job_desc,
        CASE
            WHEN is_deleted THEN 'Inactive'::text
            ELSE 'Active'::text
        END AS status
   FROM public.job;


--
-- Name: employee_job_history_management; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.employee_job_history_management WITH (security_invoker='true') AS
 WITH normalized_history AS (
         SELECT (h.empno)::text AS emp_no,
            h.effdate AS effective_date,
            (h.jobcode)::text AS job_code,
            (h.deptcode)::text AS dept_code,
            (h.salary)::numeric AS salary,
                CASE
                    WHEN h.is_deleted THEN 'Inactive'::text
                    ELSE 'Active'::text
                END AS status,
            h.stamp
           FROM public.jobhistory h
        ), current_history AS (
         SELECT ranked_history.emp_no,
            ranked_history.effective_date,
            ranked_history.job_code
           FROM ( SELECT normalized_history.emp_no,
                    normalized_history.effective_date,
                    normalized_history.job_code,
                    row_number() OVER (PARTITION BY normalized_history.emp_no ORDER BY normalized_history.effective_date DESC, normalized_history.job_code, normalized_history.dept_code) AS assignment_rank
                   FROM normalized_history
                  WHERE ((normalized_history.status = 'Active'::text) AND (normalized_history.effective_date <= CURRENT_DATE))) ranked_history
          WHERE (ranked_history.assignment_rank = 1)
        )
 SELECT history.emp_no,
    history.effective_date,
    history.job_code,
    (job.jobdesc)::text AS job_desc,
    history.dept_code,
    (department.deptname)::text AS dept_name,
    history.salary,
    history.status,
    history.stamp,
    (current_history.emp_no IS NOT NULL) AS is_current
   FROM (((normalized_history history
     LEFT JOIN public.job job ON (((job.jobcode)::text = history.job_code)))
     LEFT JOIN public.department department ON (((department.deptcode)::text = history.dept_code)))
     LEFT JOIN current_history ON (((current_history.emp_no = history.emp_no) AND (current_history.effective_date = history.effective_date) AND (current_history.job_code = history.job_code))));


--
-- Name: employee_management; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.employee_management WITH (security_invoker='true') AS
 SELECT empno AS emp_no,
    lastname AS last_name,
    firstname AS first_name,
    gender,
    birthdate AS birth_date,
    hiredate AS hire_date,
    sepdate AS sep_date,
        CASE
            WHEN is_deleted THEN 'Inactive'::text
            ELSE 'Active'::text
        END AS status,
    stamp,
    (gender)::text AS gender_search
   FROM public.employee;


--
-- Name: hr_display_codes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.hr_display_codes (
    entity text NOT NULL,
    source_code text NOT NULL,
    display_code text NOT NULL,
    CONSTRAINT hr_display_codes_entity_check CHECK ((entity = ANY (ARRAY['employee'::text, 'job'::text, 'department'::text])))
);


--
-- Name: job_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.job_active AS
 SELECT jobcode,
    jobdesc,
    is_deleted,
    stamp
   FROM public.job
  WHERE (NOT is_deleted);


--
-- Name: job_management; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.job_management WITH (security_invoker='true') AS
 SELECT jobcode AS job_code,
    jobdesc AS job_desc,
        CASE
            WHEN is_deleted THEN 'Inactive'::text
            ELSE 'Active'::text
        END AS status,
    stamp
   FROM public.job;


--
-- Name: jobhistory_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.jobhistory_active WITH (security_barrier='true') AS
 SELECT empno,
    jobcode,
    effdate,
    salary,
    deptcode,
    (
        CASE
            WHEN COALESCE(is_deleted, false) THEN 'Inactive'::text
            ELSE 'Active'::text
        END = 'Inactive'::text) AS is_deleted,
    stamp
   FROM public.jobhistory jobhistory
  WHERE ((
        CASE
            WHEN COALESCE(is_deleted, false) THEN 'Inactive'::text
            ELSE 'Active'::text
        END = 'Active'::text) AND public.current_app_has_right('HR_JOB_HISTORY_VIEW'::text));


--
-- Name: module; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.module (
    id bigint NOT NULL,
    code character varying(30) NOT NULL,
    name character varying(50) NOT NULL,
    sort_order smallint NOT NULL,
    status character varying(8) DEFAULT 'Active'::character varying NOT NULL,
    stamp text DEFAULT ('CREATED system '::text || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD FMHH12:MI AM'::text)) NOT NULL,
    CONSTRAINT module_sort_order_check CHECK ((sort_order > 0)),
    CONSTRAINT module_status_check CHECK (((status)::text = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::text[])))
);


--
-- Name: module_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.module ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.module_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: password_reset_token; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.password_reset_token (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    token_hash character varying(64) NOT NULL,
    purpose character varying(20) NOT NULL,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    used_at timestamp with time zone,
    requested_ip inet,
    status character varying(8) DEFAULT 'Active'::character varying NOT NULL,
    stamp text DEFAULT ('CREATED system '::text || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD FMHH12:MI AM'::text)) NOT NULL,
    CONSTRAINT password_reset_token_expiry_check CHECK ((expires_at > created_at)),
    CONSTRAINT password_reset_token_hash_format_check CHECK (((token_hash)::text ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT password_reset_token_purpose_check CHECK (((purpose)::text = ANY ((ARRAY['set_password'::character varying, 'reset_password'::character varying])::text[]))),
    CONSTRAINT password_reset_token_status_check CHECK (((status)::text = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::text[])))
);


--
-- Name: TABLE password_reset_token; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.password_reset_token IS 'Single-use, expiring password setup/reset tokens; the raw token is never stored.';


--
-- Name: COLUMN password_reset_token.token_hash; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.password_reset_token.token_hash IS 'Lowercase hexadecimal SHA-256 digest of the raw URL-safe token.';


--
-- Name: COLUMN password_reset_token.purpose; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.password_reset_token.purpose IS 'Whether this token sets an initial password or resets an existing password.';


--
-- Name: COLUMN password_reset_token.expires_at; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.password_reset_token.expires_at IS 'Absolute expiry selected by application configuration; must be later than created_at.';


--
-- Name: COLUMN password_reset_token.used_at; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.password_reset_token.used_at IS 'NULL while unused; otherwise records when consumed or invalidated, preserving lifecycle time.';


--
-- Name: COLUMN password_reset_token.requested_ip; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.password_reset_token.requested_ip IS 'Optional IP address that requested the token; retain only as needed for security.';


--
-- Name: COLUMN password_reset_token.status; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.password_reset_token.status IS 'Soft status; inactive rows cannot validate, while expired/used rows may later be purged.';


--
-- Name: COLUMN password_reset_token.stamp; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.password_reset_token.stamp IS 'Latest token-record action, actor, and time; not a full audit history.';


--
-- Name: password_reset_token_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.password_reset_token ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.password_reset_token_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: pay_terms; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pay_terms (
    code text NOT NULL,
    description text NOT NULL,
    sort_order smallint NOT NULL,
    status text DEFAULT 'Active'::text NOT NULL,
    stamp character varying(80) DEFAULT ('CREATED migration S2-DBA-03 '::text || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD HH24:MI:SS'::text)) NOT NULL,
    CONSTRAINT chk_pay_terms_status CHECK ((status = ANY (ARRAY['Active'::text, 'Inactive'::text])))
);


--
-- Name: TABLE pay_terms; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.pay_terms IS 'Payment-term options. Inactive rows remain valid for existing customer records but are omitted from active dropdowns.';


--
-- Name: payment_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.payment_active AS
 SELECT orno,
    paydate,
    amount,
    transno,
    is_deleted,
    stamp
   FROM public.payment
  WHERE (NOT is_deleted);


--
-- Name: payment_management; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.payment_management WITH (security_invoker='true') AS
 SELECT COALESCE((to_jsonb(payment.*) ->> 'or_no'::text), (to_jsonb(payment.*) ->> 'orno'::text), (to_jsonb(payment.*) ->> 'orNo'::text)) AS or_no,
    COALESCE((to_jsonb(payment.*) ->> 'trans_no'::text), (to_jsonb(payment.*) ->> 'transno'::text), (to_jsonb(payment.*) ->> 'transNo'::text)) AS trans_no,
    COALESCE((to_jsonb(payment.*) ->> 'pay_date'::text), (to_jsonb(payment.*) ->> 'paydate'::text), (to_jsonb(payment.*) ->> 'payDate'::text)) AS pay_date,
    (COALESCE((to_jsonb(payment.*) ->> 'amount'::text), (to_jsonb(payment.*) ->> 'payment_amount'::text), (to_jsonb(payment.*) ->> 'paymentAmount'::text)))::numeric AS amount,
    public.s4_dev03_effective_status(to_jsonb(payment.*)) AS status,
    (to_jsonb(payment.*) ->> 'stamp'::text) AS stamp
   FROM public.payment payment;


--
-- Name: VIEW payment_management; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.payment_management IS 'Trusted-server payment projection; the application applies Sales authorization and role-specific metadata visibility.';


--
-- Name: pricehist; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pricehist (
    effdate date NOT NULL,
    prodcode character varying(6) NOT NULL,
    unitprice numeric(10,2) NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    stamp text,
    status character varying(8) DEFAULT 'Active'::character varying NOT NULL,
    CONSTRAINT chk_pricehist_unitprice_nonneg CHECK ((unitprice >= (0)::numeric)),
    CONSTRAINT pricehist_sprint2_status_check CHECK (((status)::text = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::text[])))
);


--
-- Name: TABLE pricehist; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.pricehist IS 'Effective-dated product prices. Use status = Inactive for soft deletion; current price is the latest active effective price.';


--
-- Name: COLUMN pricehist.status; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.pricehist.status IS 'Record state; Inactive is a soft delete and is synchronized with legacy is_deleted when present.';


--
-- Name: CONSTRAINT chk_pricehist_unitprice_nonneg ON pricehist; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON CONSTRAINT chk_pricehist_unitprice_nonneg ON public.pricehist IS 'Unit prices are required and cannot be negative; zero remains valid.';


--
-- Name: pricehist_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.pricehist_active AS
 SELECT effdate,
    prodcode,
    unitprice,
    is_deleted,
    stamp
   FROM public.pricehist
  WHERE (NOT is_deleted);


--
-- Name: product; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.product (
    prod_code character varying(6) NOT NULL,
    description character varying(200) NOT NULL,
    unit character varying(20),
    is_deleted boolean DEFAULT false NOT NULL,
    stamp text,
    status text DEFAULT 'Active'::text NOT NULL,
    CONSTRAINT chk_product_description_trimmed CHECK (((description)::text ~ '^[^[:space:]](.*[^[:space:]])?$'::text)),
    CONSTRAINT product_description_required CHECK ((btrim((description)::text) <> ''::text)),
    CONSTRAINT product_status_check CHECK ((status = ANY (ARRAY['Active'::text, 'Inactive'::text]))),
    CONSTRAINT product_status_matches_deleted CHECK (((status = 'Inactive'::text) = is_deleted)),
    CONSTRAINT product_unit_required CHECK ((btrim((unit)::text) <> ''::text))
);


--
-- Name: TABLE product; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.product IS 'Product master. Current price is derived from PRICEHIST and is not stored on this table.';


--
-- Name: COLUMN product.status; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.product.status IS 'Record state; Inactive is a soft delete and is synchronized with legacy is_deleted when present.';


--
-- Name: CONSTRAINT chk_product_description_trimmed ON product; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON CONSTRAINT chk_product_description_trimmed ON public.product IS 'Product descriptions are required and cannot have leading or trailing whitespace.';


--
-- Name: product_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.product_active WITH (security_invoker='true') AS
 SELECT prod_code AS prodcode,
    description,
    unit,
    is_deleted,
    stamp
   FROM public.product
  WHERE (NOT is_deleted);


--
-- Name: profiles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.profiles (
    id uuid NOT NULL,
    first_name text,
    last_name text,
    email text NOT NULL,
    role text DEFAULT 'user'::text NOT NULL,
    approval_status text DEFAULT 'pending'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    must_change_password boolean DEFAULT false NOT NULL,
    is_blocked boolean DEFAULT false NOT NULL,
    empno character varying(5),
    CONSTRAINT profiles_approval_status_check CHECK ((approval_status = ANY (ARRAY['pending'::text, 'approved'::text, 'active'::text, 'rejected'::text]))),
    CONSTRAINT profiles_first_name_check CHECK (((first_name IS NULL) OR ((char_length(btrim(first_name)) >= 1) AND (char_length(btrim(first_name)) <= 80)))),
    CONSTRAINT profiles_last_name_check CHECK (((last_name IS NULL) OR ((char_length(btrim(last_name)) >= 1) AND (char_length(btrim(last_name)) <= 80)))),
    CONSTRAINT profiles_role_check CHECK ((role = ANY (ARRAY['superadmin'::text, 'admin'::text, 'user'::text])))
);


--
-- Name: COLUMN profiles.empno; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.profiles.empno IS 'Optional link to the employee record; NULL means no employee has been assigned.';


--
-- Name: registration_password_setup_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.registration_password_setup_sessions (
    user_id uuid NOT NULL,
    token_hash text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    consumed_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT registration_password_setup_sessions_token_hash_check CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text))
);


--
-- Name: rights; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.rights (
    id bigint NOT NULL,
    code character varying(50) NOT NULL,
    module_id bigint NOT NULL,
    action character varying(30) NOT NULL,
    label character varying(100) NOT NULL,
    sort_order smallint NOT NULL,
    status character varying(8) DEFAULT 'Active'::character varying NOT NULL,
    stamp text DEFAULT ('CREATED system '::text || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD FMHH12:MI AM'::text)) NOT NULL,
    CONSTRAINT rights_sort_order_check CHECK ((sort_order > 0)),
    CONSTRAINT rights_status_check CHECK (((status)::text = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::text[])))
);


--
-- Name: rights_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.rights ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.rights_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: role; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.role (
    id bigint NOT NULL,
    name character varying(30) NOT NULL,
    description character varying(200) NOT NULL,
    status character varying(8) DEFAULT 'Active'::character varying NOT NULL,
    stamp text DEFAULT ('CREATED system '::text || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD FMHH12:MI AM'::text)) NOT NULL,
    CONSTRAINT role_status_check CHECK (((status)::text = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::text[])))
);


--
-- Name: role_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.role ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.role_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: s2_dba05_demo_seed_registry; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.s2_dba05_demo_seed_registry (
    entity text NOT NULL,
    record_key text NOT NULL,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT s2_dba05_demo_seed_registry_entity_check CHECK ((entity = ANY (ARRAY['customer'::text, 'product'::text, 'pricehist'::text])))
);


--
-- Name: s2_dba05_demo_state; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.s2_dba05_demo_state (
    state_key text NOT NULL,
    state_value numeric(20,6) NOT NULL,
    updated_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: sales_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.sales_active AS
 SELECT transno,
    salesdate,
    custno,
    empno,
    is_deleted,
    stamp
   FROM public.sales
  WHERE (NOT is_deleted);


--
-- Name: sales_detail_management; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.sales_detail_management WITH (security_invoker='true') AS
 SELECT COALESCE((to_jsonb(detail.*) ->> 'trans_no'::text), (to_jsonb(detail.*) ->> 'transno'::text), (to_jsonb(detail.*) ->> 'transNo'::text)) AS trans_no,
    COALESCE((to_jsonb(detail.*) ->> 'prod_code'::text), (to_jsonb(detail.*) ->> 'prodcode'::text), (to_jsonb(detail.*) ->> 'prodCode'::text)) AS prod_code,
    COALESCE((to_jsonb(product.*) ->> 'description'::text), (to_jsonb(product.*) ->> 'prod_desc'::text)) AS product_description,
    (COALESCE((to_jsonb(detail.*) ->> 'quantity'::text), (to_jsonb(detail.*) ->> 'qty'::text)))::numeric AS quantity,
    price.unit_price,
    ((COALESCE((to_jsonb(detail.*) ->> 'quantity'::text), (to_jsonb(detail.*) ->> 'qty'::text)))::numeric * price.unit_price) AS line_total,
    public.s4_dev02_effective_status(to_jsonb(detail.*)) AS status,
    (to_jsonb(detail.*) ->> 'stamp'::text) AS stamp
   FROM (((public.salesdetail detail
     JOIN public.sales sale ON ((COALESCE((to_jsonb(sale.*) ->> 'trans_no'::text), (to_jsonb(sale.*) ->> 'transno'::text), (to_jsonb(sale.*) ->> 'transNo'::text)) = COALESCE((to_jsonb(detail.*) ->> 'trans_no'::text), (to_jsonb(detail.*) ->> 'transno'::text), (to_jsonb(detail.*) ->> 'transNo'::text)))))
     LEFT JOIN public.product product ON ((COALESCE((to_jsonb(product.*) ->> 'prod_code'::text), (to_jsonb(product.*) ->> 'prodcode'::text), (to_jsonb(product.*) ->> 'prodCode'::text)) = COALESCE((to_jsonb(detail.*) ->> 'prod_code'::text), (to_jsonb(detail.*) ->> 'prodcode'::text), (to_jsonb(detail.*) ->> 'prodCode'::text)))))
     JOIN LATERAL ( SELECT public.get_price_as_of(COALESCE((to_jsonb(detail.*) ->> 'prod_code'::text), (to_jsonb(detail.*) ->> 'prodcode'::text), (to_jsonb(detail.*) ->> 'prodCode'::text)), (COALESCE((to_jsonb(sale.*) ->> 'sales_date'::text), (to_jsonb(sale.*) ->> 'salesdate'::text), (to_jsonb(sale.*) ->> 'salesDate'::text)))::date) AS unit_price) price ON (true));


--
-- Name: VIEW sales_detail_management; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.sales_detail_management IS 'Sale detail projection with unit prices derived from the latest active PRICEHIST entry on or before each sale date.';


--
-- Name: sales_trans_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sales_trans_no_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 99999999
    CACHE 1;


--
-- Name: salesdetail_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.salesdetail_active AS
 SELECT transno,
    prodcode,
    quantity,
    is_deleted,
    stamp
   FROM public.salesdetail
  WHERE (NOT is_deleted);


--
-- Name: unit_of_measure; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.unit_of_measure (
    code text NOT NULL,
    description text NOT NULL,
    sort_order smallint NOT NULL,
    status text DEFAULT 'Active'::text NOT NULL,
    stamp character varying(80) DEFAULT ('CREATED migration S2-DBA-03 '::text || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD HH24:MI:SS'::text)) NOT NULL,
    CONSTRAINT chk_unit_of_measure_status CHECK ((status = ANY (ARRAY['Active'::text, 'Inactive'::text])))
);


--
-- Name: TABLE unit_of_measure; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.unit_of_measure IS 'Unit options. Inactive rows remain valid for existing product records but are omitted from active dropdowns.';


--
-- Name: user_permission; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_permission (
    user_id bigint NOT NULL,
    right_id bigint NOT NULL,
    granted_by bigint NOT NULL,
    granted_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    status character varying(8) DEFAULT 'Active'::character varying NOT NULL,
    stamp text DEFAULT ('CREATED system '::text || to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD FMHH12:MI AM'::text)) NOT NULL,
    CONSTRAINT user_permission_status_check CHECK (((status)::text = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::text[])))
);


--
-- Name: user_registration_requests; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_registration_requests (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    first_name text NOT NULL,
    last_name text NOT NULL,
    email text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT user_registration_requests_email_check CHECK ((email = lower(btrim(email)))),
    CONSTRAINT user_registration_requests_first_name_check CHECK (((char_length(btrim(first_name)) >= 1) AND (char_length(btrim(first_name)) <= 80))),
    CONSTRAINT user_registration_requests_last_name_check CHECK (((char_length(btrim(last_name)) >= 1) AND (char_length(btrim(last_name)) <= 80)))
);


--
-- Name: user_rights; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_rights (
    user_id uuid NOT NULL,
    right_id bigint NOT NULL,
    granted_by uuid,
    granted_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: v_customer_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_customer_active WITH (security_invoker='true', security_barrier='true') AS
 SELECT cust_no,
    cust_name,
    address,
    pay_terms
   FROM public.customer
  WHERE ((public.current_app_access_role() = 'User'::text) AND (status = 'Active'::text));


--
-- Name: VIEW v_customer_active; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_customer_active IS 'Security-invoker User view: Active customers only, with no Status or Stamp columns.';


--
-- Name: v_customer_admin; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_customer_admin WITH (security_invoker='true', security_barrier='true') AS
 SELECT cust_no,
    cust_name,
    address,
    pay_terms,
    status,
    stamp
   FROM public.customer
  WHERE (public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text]));


--
-- Name: VIEW v_customer_admin; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_customer_admin IS 'Security-invoker Admin/Superadmin view: all customers with Status and Stamp.';


--
-- Name: v_customer_status_counts; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_customer_status_counts WITH (security_invoker='true', security_barrier='true') AS
 SELECT filters.status_filter,
        CASE filters.status_filter
            WHEN 'Active'::text THEN totals.count_active
            WHEN 'Inactive'::text THEN totals.count_inactive
            ELSE totals.count_all
        END AS row_count
   FROM (( SELECT count(*) FILTER (WHERE (customer.status = 'Active'::text)) AS count_active,
            count(*) FILTER (WHERE (customer.status = 'Inactive'::text)) AS count_inactive,
            count(*) AS count_all
           FROM public.customer) totals
     CROSS JOIN ( VALUES ('Active'::text), ('Inactive'::text), ('All'::text)) filters(status_filter))
  WHERE (public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text]));


--
-- Name: VIEW v_customer_status_counts; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_customer_status_counts IS 'Active, Inactive, and All Customer tab counts for Admin/Superadmin contexts.';


--
-- Name: v_customer_user; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_customer_user WITH (security_barrier='true') AS
 SELECT cust_no,
    cust_name,
    address,
    pay_terms
   FROM public.customer
  WHERE ((public.current_app_access_role() = 'User'::text) AND (status = 'Active'::text));


--
-- Name: VIEW v_customer_user; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_customer_user IS 'Active customers for User contexts; intentionally excludes Status and Stamp columns.';


--
-- Name: v_employee_current_admin; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_employee_current_admin WITH (security_invoker='true', security_barrier='true') AS
 SELECT employee.empno AS emp_no,
    employee.firstname AS first_name,
    employee.lastname AS last_name,
    employee.hiredate AS hire_date,
    employee.sepdate AS sep_date,
    job.jobcode AS job_code,
    job.jobdesc AS job_desc,
    department.deptcode AS dept_code,
    department.deptname AS dept_name,
        CASE
            WHEN COALESCE(employee.is_deleted, false) THEN 'Inactive'::text
            ELSE 'Active'::text
        END AS status,
    employee.stamp
   FROM (((public.employee employee
     LEFT JOIN LATERAL ( SELECT jobhistory.jobcode AS job_code,
            jobhistory.deptcode AS dept_code
           FROM public.jobhistory jobhistory
          WHERE (((jobhistory.empno)::text = (employee.empno)::text) AND (
                CASE
                    WHEN COALESCE(jobhistory.is_deleted, false) THEN 'Inactive'::text
                    ELSE 'Active'::text
                END = 'Active'::text) AND (jobhistory.effdate <= CURRENT_DATE))
          ORDER BY jobhistory.effdate DESC, jobhistory.jobcode
         LIMIT 1) current_assignment ON (true))
     LEFT JOIN public.job job ON (((job.jobcode)::text = (current_assignment.job_code)::text)))
     LEFT JOIN public.department department ON (((department.deptcode)::text = (current_assignment.dept_code)::text)))
  WHERE ((public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text])) AND public.current_app_has_right('HR_EMPLOYEE_READ'::text));


--
-- Name: VIEW v_employee_current_admin; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_employee_current_admin IS 'Security-invoker employee list for Admin and Superadmin: all employee records with Status and Stamp and their latest active job-history assignment effective today or earlier; omits salary.';


--
-- Name: v_employee_current_user; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_employee_current_user WITH (security_invoker='true', security_barrier='true') AS
 SELECT employee.empno AS emp_no,
    employee.firstname AS first_name,
    employee.lastname AS last_name,
    employee.hiredate AS hire_date,
    employee.sepdate AS sep_date,
    job.jobcode AS job_code,
    job.jobdesc AS job_desc,
    department.deptcode AS dept_code,
    department.deptname AS dept_name
   FROM (((public.employee employee
     LEFT JOIN LATERAL ( SELECT jobhistory.jobcode AS job_code,
            jobhistory.deptcode AS dept_code
           FROM public.jobhistory jobhistory
          WHERE (((jobhistory.empno)::text = (employee.empno)::text) AND (
                CASE
                    WHEN COALESCE(jobhistory.is_deleted, false) THEN 'Inactive'::text
                    ELSE 'Active'::text
                END = 'Active'::text) AND (jobhistory.effdate <= CURRENT_DATE))
          ORDER BY jobhistory.effdate DESC, jobhistory.jobcode
         LIMIT 1) current_assignment ON (true))
     LEFT JOIN public.job job ON (((job.jobcode)::text = (current_assignment.job_code)::text)))
     LEFT JOIN public.department department ON (((department.deptcode)::text = (current_assignment.dept_code)::text)))
  WHERE ((public.current_app_access_role() = 'User'::text) AND public.current_app_has_right('HR_EMPLOYEE_READ'::text) AND (
        CASE
            WHEN COALESCE(employee.is_deleted, false) THEN 'Inactive'::text
            ELSE 'Active'::text
        END = 'Active'::text));


--
-- Name: VIEW v_employee_current_user; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_employee_current_user IS 'Security-invoker employee list for Users: active employees and their latest active job-history assignment effective today or earlier; omits Status, Stamp, and salary.';


--
-- Name: v_pricehist_admin; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_pricehist_admin WITH (security_barrier='true') AS
 SELECT prodcode AS prod_code,
    effdate AS eff_date,
    unitprice AS unit_price,
    status,
    stamp
   FROM public.pricehist
  WHERE (public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text]));


--
-- Name: VIEW v_pricehist_admin; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_pricehist_admin IS 'All price-history rows, including Status and Stamp, for Admin and Superadmin contexts.';


--
-- Name: v_pricehist_user; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_pricehist_user WITH (security_barrier='true') AS
 SELECT prodcode AS prod_code,
    effdate AS eff_date,
    unitprice AS unit_price
   FROM public.pricehist
  WHERE ((public.current_app_access_role() = 'User'::text) AND ((status)::text = 'Active'::text));


--
-- Name: VIEW v_pricehist_user; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_pricehist_user IS 'Active price-history rows for User contexts; intentionally excludes Status and Stamp columns.';


--
-- Name: v_product_active; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_product_active WITH (security_invoker='true', security_barrier='true') AS
 SELECT product.prod_code,
    product.description,
    product.unit,
    current_price.unit_price AS current_price
   FROM (public.product product
     LEFT JOIN LATERAL ( SELECT pricehist.unitprice AS unit_price
           FROM public.pricehist pricehist
          WHERE (((pricehist.prodcode)::text = (product.prod_code)::text) AND (pricehist.effdate <= CURRENT_DATE) AND ((pricehist.status)::text = 'Active'::text))
          ORDER BY pricehist.effdate DESC
         LIMIT 1) current_price ON (true))
  WHERE ((public.current_app_access_role() = 'User'::text) AND (product.status = 'Active'::text));


--
-- Name: VIEW v_product_active; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_product_active IS 'Security-invoker User view: Active products with current price derived from active PRICEHIST rows, without Status or Stamp.';


--
-- Name: v_product_admin; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_product_admin WITH (security_invoker='true', security_barrier='true') AS
 SELECT product.prod_code,
    product.description,
    product.unit,
    current_price.unit_price AS current_price,
    product.status,
    product.stamp
   FROM (public.product product
     LEFT JOIN LATERAL ( SELECT pricehist.unitprice AS unit_price
           FROM public.pricehist pricehist
          WHERE (((pricehist.prodcode)::text = (product.prod_code)::text) AND (pricehist.effdate <= CURRENT_DATE) AND ((pricehist.status)::text = 'Active'::text))
          ORDER BY pricehist.effdate DESC
         LIMIT 1) current_price ON (true))
  WHERE (public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text]));


--
-- Name: VIEW v_product_admin; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_product_admin IS 'Security-invoker Admin/Superadmin view: all products with derived current price, Status, and Stamp.';


--
-- Name: v_product_current_price; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_product_current_price WITH (security_invoker='true', security_barrier='true') AS
 SELECT prod_code,
    description,
    unit,
    public.get_price_as_of((prod_code)::text, CURRENT_DATE) AS current_price
   FROM public.product product;


--
-- Name: VIEW v_product_current_price; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_product_current_price IS 'Product list projection with current price derived as of CURRENT_DATE; includes all product statuses.';


--
-- Name: v_product_status_counts; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_product_status_counts WITH (security_invoker='true', security_barrier='true') AS
 SELECT filters.status_filter,
        CASE filters.status_filter
            WHEN 'Active'::text THEN totals.count_active
            WHEN 'Inactive'::text THEN totals.count_inactive
            ELSE totals.count_all
        END AS row_count
   FROM (( SELECT count(*) FILTER (WHERE (product.status = 'Active'::text)) AS count_active,
            count(*) FILTER (WHERE (product.status = 'Inactive'::text)) AS count_inactive,
            count(*) AS count_all
           FROM public.product) totals
     CROSS JOIN ( VALUES ('Active'::text), ('Inactive'::text), ('All'::text)) filters(status_filter))
  WHERE (public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text]));


--
-- Name: VIEW v_product_status_counts; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_product_status_counts IS 'Active, Inactive, and All Product tab counts for Admin/Superadmin contexts.';


--
-- Name: v_product_user; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_product_user WITH (security_barrier='true') AS
 SELECT product.prod_code,
    product.description,
    product.unit,
    current_price.unit_price AS current_price
   FROM (public.product product
     LEFT JOIN LATERAL ( SELECT pricehist.unitprice AS unit_price
           FROM public.pricehist pricehist
          WHERE (((pricehist.prodcode)::text = (product.prod_code)::text) AND (pricehist.effdate <= CURRENT_DATE) AND ((pricehist.status)::text = 'Active'::text))
          ORDER BY pricehist.effdate DESC
         LIMIT 1) current_price ON (true))
  WHERE ((public.current_app_access_role() = 'User'::text) AND (product.status = 'Active'::text));


--
-- Name: VIEW v_product_user; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_product_user IS 'Active products for User contexts without Status or Stamp; current price is derived from PRICEHIST.';


--
-- Name: COLUMN v_product_user.current_price; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.v_product_user.current_price IS 'Derived at query time from the latest Active PRICEHIST row effective on or before CURRENT_DATE.';


--
-- Name: v_rights_counts_by_module; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_rights_counts_by_module WITH (security_invoker='true') AS
 SELECT module.code AS module_code,
    module.name AS module_name,
    (count(rights.id))::integer AS active_right_count
   FROM (public.module module
     LEFT JOIN public.rights rights ON (((rights.module_id = module.id) AND ((rights.status)::text = 'Active'::text))))
  WHERE ((module.status)::text = 'Active'::text)
  GROUP BY module.id, module.code, module.name, module.sort_order
  ORDER BY module.sort_order;


--
-- Name: v_saleline; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_saleline WITH (security_invoker='true', security_barrier='true') AS
 SELECT salesdetail.transno AS trans_no,
    salesdetail.prodcode AS prod_code,
    salesdetail.quantity,
    price.unit_price,
    (salesdetail.quantity * price.unit_price) AS line_total,
    sales.custno AS cust_no,
    sales.salesdate AS sales_date
   FROM ((public.salesdetail salesdetail
     JOIN public.sales sales ON (((sales.transno)::text = (salesdetail.transno)::text)))
     JOIN LATERAL ( SELECT public.get_price_as_of((salesdetail.prodcode)::text, sales.salesdate) AS unit_price) price ON (true))
  WHERE ((NOT salesdetail.is_deleted) AND (NOT sales.is_deleted));


--
-- Name: VIEW v_saleline; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.v_saleline IS 'Active sale lines on Active sales, priced from Active PRICEHIST rows effective on each sales date.';


--
-- Name: v_user_effective_rights; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_user_effective_rights WITH (security_invoker='true') AS
 SELECT app_user.id AS user_id,
    app_user.email,
    module.code AS module_code,
    rights.code AS right_code,
        CASE
            WHEN ((role.name)::text = 'Superadmin'::text) THEN true
            ELSE COALESCE(((permission.status)::text = 'Active'::text), false)
        END AS granted
   FROM ((((public.app_user app_user
     JOIN public.role role ON (((role.id = app_user.role_id) AND ((role.status)::text = 'Active'::text))))
     CROSS JOIN public.module module)
     JOIN public.rights rights ON (((rights.module_id = module.id) AND ((rights.status)::text = 'Active'::text))))
     LEFT JOIN public.user_permission permission ON (((permission.user_id = app_user.id) AND (permission.right_id = rights.id) AND ((permission.status)::text = 'Active'::text))))
  WHERE (((app_user.status)::text = 'Active'::text) AND ((app_user.approval_status)::text = 'approved'::text) AND ((module.status)::text = 'Active'::text));


--
-- Name: app_user app_user_auth_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_user
    ADD CONSTRAINT app_user_auth_user_id_key UNIQUE (auth_user_id);


--
-- Name: app_user app_user_employee_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_user
    ADD CONSTRAINT app_user_employee_id_key UNIQUE (employee_id);


--
-- Name: app_user app_user_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_user
    ADD CONSTRAINT app_user_pkey PRIMARY KEY (id);


--
-- Name: audit_log_legacy_task6 audit_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audit_log_legacy_task6
    ADD CONSTRAINT audit_log_pkey PRIMARY KEY (audit_id);


--
-- Name: audit_log audit_log_pkey1; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT audit_log_pkey1 PRIMARY KEY (id);


--
-- Name: customer customer_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customer
    ADD CONSTRAINT customer_pkey PRIMARY KEY (cust_no);


--
-- Name: customer_product_pricehist customer_product_pricehist_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customer_product_pricehist
    ADD CONSTRAINT customer_product_pricehist_pkey PRIMARY KEY (cust_no, prod_code, eff_date);


--
-- Name: department department_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.department
    ADD CONSTRAINT department_pkey PRIMARY KEY (deptcode);


--
-- Name: employee employee_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.employee
    ADD CONSTRAINT employee_pkey PRIMARY KEY (empno);


--
-- Name: hr_display_codes hr_display_codes_entity_display_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hr_display_codes
    ADD CONSTRAINT hr_display_codes_entity_display_code_key UNIQUE (entity, display_code);


--
-- Name: hr_display_codes hr_display_codes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hr_display_codes
    ADD CONSTRAINT hr_display_codes_pkey PRIMARY KEY (entity, source_code);


--
-- Name: job job_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.job
    ADD CONSTRAINT job_pkey PRIMARY KEY (jobcode);


--
-- Name: jobhistory jobhistory_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.jobhistory
    ADD CONSTRAINT jobhistory_pkey PRIMARY KEY (empno, jobcode, effdate);


--
-- Name: module module_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.module
    ADD CONSTRAINT module_code_key UNIQUE (code);


--
-- Name: module module_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.module
    ADD CONSTRAINT module_name_key UNIQUE (name);


--
-- Name: module module_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.module
    ADD CONSTRAINT module_pkey PRIMARY KEY (id);


--
-- Name: module module_sort_order_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.module
    ADD CONSTRAINT module_sort_order_key UNIQUE (sort_order);


--
-- Name: password_reset_token password_reset_token_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_reset_token
    ADD CONSTRAINT password_reset_token_pkey PRIMARY KEY (id);


--
-- Name: password_reset_token password_reset_token_token_hash_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_reset_token
    ADD CONSTRAINT password_reset_token_token_hash_key UNIQUE (token_hash);


--
-- Name: pay_terms pay_terms_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pay_terms
    ADD CONSTRAINT pay_terms_pkey PRIMARY KEY (code);


--
-- Name: payment payment_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.payment
    ADD CONSTRAINT payment_pkey PRIMARY KEY (orno);


--
-- Name: pricehist pricehist_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pricehist
    ADD CONSTRAINT pricehist_pkey PRIMARY KEY (effdate, prodcode);


--
-- Name: product product_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product
    ADD CONSTRAINT product_pkey PRIMARY KEY (prod_code);


--
-- Name: profiles profiles_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_email_key UNIQUE (email);


--
-- Name: profiles profiles_empno_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_empno_key UNIQUE (empno);


--
-- Name: profiles profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);


--
-- Name: registration_password_setup_sessions registration_password_setup_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.registration_password_setup_sessions
    ADD CONSTRAINT registration_password_setup_sessions_pkey PRIMARY KEY (user_id);


--
-- Name: registration_password_setup_sessions registration_password_setup_sessions_token_hash_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.registration_password_setup_sessions
    ADD CONSTRAINT registration_password_setup_sessions_token_hash_key UNIQUE (token_hash);


--
-- Name: rights rights_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rights
    ADD CONSTRAINT rights_code_key UNIQUE (code);


--
-- Name: rights rights_module_sort_order_uq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rights
    ADD CONSTRAINT rights_module_sort_order_uq UNIQUE (module_id, sort_order);


--
-- Name: rights rights_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rights
    ADD CONSTRAINT rights_pkey PRIMARY KEY (id);


--
-- Name: role role_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.role
    ADD CONSTRAINT role_name_key UNIQUE (name);


--
-- Name: role role_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.role
    ADD CONSTRAINT role_pkey PRIMARY KEY (id);


--
-- Name: s2_dba05_demo_seed_registry s2_dba05_demo_seed_registry_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.s2_dba05_demo_seed_registry
    ADD CONSTRAINT s2_dba05_demo_seed_registry_pkey PRIMARY KEY (entity, record_key);


--
-- Name: s2_dba05_demo_state s2_dba05_demo_state_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.s2_dba05_demo_state
    ADD CONSTRAINT s2_dba05_demo_state_pkey PRIMARY KEY (state_key);


--
-- Name: sales sales_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sales
    ADD CONSTRAINT sales_pkey PRIMARY KEY (transno);


--
-- Name: salesdetail salesdetail_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.salesdetail
    ADD CONSTRAINT salesdetail_pkey PRIMARY KEY (transno, prodcode);


--
-- Name: unit_of_measure unit_of_measure_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.unit_of_measure
    ADD CONSTRAINT unit_of_measure_pkey PRIMARY KEY (code);


--
-- Name: user_permission user_permission_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_permission
    ADD CONSTRAINT user_permission_pkey PRIMARY KEY (user_id, right_id);


--
-- Name: user_registration_requests user_registration_requests_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_registration_requests
    ADD CONSTRAINT user_registration_requests_email_key UNIQUE (email);


--
-- Name: user_registration_requests user_registration_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_registration_requests
    ADD CONSTRAINT user_registration_requests_pkey PRIMARY KEY (id);


--
-- Name: user_rights user_rights_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_rights
    ADD CONSTRAINT user_rights_pkey PRIMARY KEY (user_id, right_id);


--
-- Name: app_user_approval_status_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX app_user_approval_status_idx ON public.app_user USING btree (approval_status);


--
-- Name: app_user_email_lower_uq; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX app_user_email_lower_uq ON public.app_user USING btree (lower((email)::text));


--
-- Name: app_user_employee_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX app_user_employee_idx ON public.app_user USING btree (employee_id) WHERE (employee_id IS NOT NULL);


--
-- Name: app_user_role_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX app_user_role_idx ON public.app_user USING btree (role_id);


--
-- Name: app_user_status_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX app_user_status_idx ON public.app_user USING btree (status);


--
-- Name: audit_log_occurred_at_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX audit_log_occurred_at_idx ON public.audit_log USING btree (occurred_at);


--
-- Name: audit_log_table_record_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX audit_log_table_record_idx ON public.audit_log USING btree (table_name, record_key, id);


--
-- Name: customer_active_partial_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX customer_active_partial_idx ON public.customer USING btree (cust_no) WHERE (status = 'Active'::text);


--
-- Name: INDEX customer_active_partial_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.customer_active_partial_idx IS 'Serves Customer active-filtered lists and v_customer_active by cust_no.';


--
-- Name: customer_product_pricehist_product_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX customer_product_pricehist_product_idx ON public.customer_product_pricehist USING btree (prod_code, eff_date DESC);


--
-- Name: customer_search_trgm_gin_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX customer_search_trgm_gin_idx ON public.customer USING gin (cust_no public.gin_trgm_ops, cust_name public.gin_trgm_ops, address public.gin_trgm_ops);


--
-- Name: INDEX customer_search_trgm_gin_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.customer_search_trgm_gin_idx IS 'Supports case-insensitive substring searches on Customer code, name, and address.';


--
-- Name: department_legacy_status_code_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX department_legacy_status_code_idx ON public.department USING btree ((
CASE
    WHEN is_deleted THEN 'Inactive'::text
    ELSE 'Active'::text
END), deptcode);


--
-- Name: INDEX department_legacy_status_code_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.department_legacy_status_code_idx IS 'Supports active department-option filtering and department-code ordering in the Employee form.';


--
-- Name: employee_legacy_status_empno_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX employee_legacy_status_empno_idx ON public.employee USING btree ((
CASE
    WHEN is_deleted THEN 'Inactive'::text
    ELSE 'Active'::text
END), empno);


--
-- Name: INDEX employee_legacy_status_empno_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.employee_legacy_status_empno_idx IS 'Supports employee status filters and empno ordering in employee_management.';


--
-- Name: employee_search_empno_trgm_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX employee_search_empno_trgm_idx ON public.employee USING gin (empno public.gin_trgm_ops);


--
-- Name: INDEX employee_search_empno_trgm_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.employee_search_empno_trgm_idx IS 'Supports substring ILIKE search in the Employee Management list.';


--
-- Name: employee_search_firstname_trgm_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX employee_search_firstname_trgm_idx ON public.employee USING gin (firstname public.gin_trgm_ops);


--
-- Name: INDEX employee_search_firstname_trgm_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.employee_search_firstname_trgm_idx IS 'Supports substring ILIKE search in the Employee Management list.';


--
-- Name: employee_search_gender_trgm_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX employee_search_gender_trgm_idx ON public.employee USING gin (((gender)::text) public.gin_trgm_ops);


--
-- Name: INDEX employee_search_gender_trgm_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.employee_search_gender_trgm_idx IS 'Supports substring ILIKE search through employee_management.gender_search.';


--
-- Name: employee_search_lastname_trgm_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX employee_search_lastname_trgm_idx ON public.employee USING gin (lastname public.gin_trgm_ops);


--
-- Name: INDEX employee_search_lastname_trgm_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.employee_search_lastname_trgm_idx IS 'Supports substring ILIKE search in the Employee Management list.';


--
-- Name: job_legacy_status_code_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX job_legacy_status_code_idx ON public.job USING btree ((
CASE
    WHEN is_deleted THEN 'Inactive'::text
    ELSE 'Active'::text
END), jobcode);


--
-- Name: INDEX job_legacy_status_code_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.job_legacy_status_code_idx IS 'Supports active job-option filtering and job-code ordering in the Employee form.';


--
-- Name: jobhistory_active_employee_effective_date_uidx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX jobhistory_active_employee_effective_date_uidx ON public.jobhistory USING btree (empno, effdate DESC) WHERE (is_deleted IS FALSE);


--
-- Name: INDEX jobhistory_active_employee_effective_date_uidx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.jobhistory_active_employee_effective_date_uidx IS 'Preserves active employee/effective-date uniqueness and supports descending current-assignment lookup.';


--
-- Name: jobhistory_department_fk_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX jobhistory_department_fk_idx ON public.jobhistory USING btree (deptcode);


--
-- Name: INDEX jobhistory_department_fk_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.jobhistory_department_fk_idx IS 'Supports restrictive child-row checks and joins for the jobhistory foreign key.';


--
-- Name: jobhistory_job_fk_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX jobhistory_job_fk_idx ON public.jobhistory USING btree (jobcode);


--
-- Name: INDEX jobhistory_job_fk_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.jobhistory_job_fk_idx IS 'Supports restrictive child-row checks and joins for the jobhistory foreign key.';


--
-- Name: password_reset_token_expires_at_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX password_reset_token_expires_at_idx ON public.password_reset_token USING btree (expires_at);


--
-- Name: password_reset_token_open_user_purpose_uq; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX password_reset_token_open_user_purpose_uq ON public.password_reset_token USING btree (user_id, purpose) WHERE ((used_at IS NULL) AND ((status)::text = 'Active'::text));


--
-- Name: password_reset_token_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX password_reset_token_user_idx ON public.password_reset_token USING btree (user_id);


--
-- Name: pricehist_active_product_effdate_desc_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX pricehist_active_product_effdate_desc_idx ON public.pricehist USING btree (prodcode, effdate DESC) WHERE ((status)::text = 'Active'::text);


--
-- Name: INDEX pricehist_active_product_effdate_desc_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.pricehist_active_product_effdate_desc_idx IS 'Serves ORDER BY effective date DESC for the latest active price lookup per product.';


--
-- Name: product_active_partial_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX product_active_partial_idx ON public.product USING btree (prod_code) WHERE (status = 'Active'::text);


--
-- Name: INDEX product_active_partial_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.product_active_partial_idx IS 'Serves Product active-filtered lists and v_product_active by prod_code.';


--
-- Name: product_search_trgm_gin_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX product_search_trgm_gin_idx ON public.product USING gin (prod_code public.gin_trgm_ops, description public.gin_trgm_ops);


--
-- Name: INDEX product_search_trgm_gin_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.product_search_trgm_gin_idx IS 'Supports case-insensitive substring searches on Product code and description.';


--
-- Name: rights_module_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX rights_module_idx ON public.rights USING btree (module_id);


--
-- Name: rights_status_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX rights_status_idx ON public.rights USING btree (status);


--
-- Name: sales_customer_lookup_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX sales_customer_lookup_idx ON public.sales USING btree (custno);


--
-- Name: INDEX sales_customer_lookup_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.sales_customer_lookup_idx IS 'Serves the Customer delete guard query filtering SALES by its customer foreign key.';


--
-- Name: salesdetail_product_lookup_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX salesdetail_product_lookup_idx ON public.salesdetail USING btree (prodcode);


--
-- Name: INDEX salesdetail_product_lookup_idx; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON INDEX public.salesdetail_product_lookup_idx IS 'Serves the Product delete guard query filtering SALESDETAIL by its product foreign key.';


--
-- Name: user_permission_active_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX user_permission_active_user_idx ON public.user_permission USING btree (user_id, right_id) WHERE ((status)::text = 'Active'::text);


--
-- Name: user_permission_granted_by_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX user_permission_granted_by_idx ON public.user_permission USING btree (granted_by);


--
-- Name: user_permission_right_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX user_permission_right_idx ON public.user_permission USING btree (right_id);


--
-- Name: user_permission_status_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX user_permission_status_idx ON public.user_permission USING btree (status);


--
-- Name: user_rights_right_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX user_rights_right_idx ON public.user_rights USING btree (right_id);


--
-- Name: customer a_sprint2_no_physical_delete_customer; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER a_sprint2_no_physical_delete_customer BEFORE DELETE OR TRUNCATE ON public.customer FOR EACH STATEMENT EXECUTE FUNCTION public.reject_customer_product_physical_delete();


--
-- Name: TRIGGER a_sprint2_no_physical_delete_customer ON customer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER a_sprint2_no_physical_delete_customer ON public.customer IS 'Rejects physical DELETE and TRUNCATE; use the audited status transition instead.';


--
-- Name: pricehist a_sprint2_no_physical_delete_pricehist; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER a_sprint2_no_physical_delete_pricehist BEFORE DELETE OR TRUNCATE ON public.pricehist FOR EACH STATEMENT EXECUTE FUNCTION public.reject_customer_product_physical_delete();


--
-- Name: TRIGGER a_sprint2_no_physical_delete_pricehist ON pricehist; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER a_sprint2_no_physical_delete_pricehist ON public.pricehist IS 'Rejects physical DELETE and TRUNCATE; use the audited status transition instead.';


--
-- Name: product a_sprint2_no_physical_delete_product; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER a_sprint2_no_physical_delete_product BEFORE DELETE OR TRUNCATE ON public.product FOR EACH STATEMENT EXECUTE FUNCTION public.reject_customer_product_physical_delete();


--
-- Name: TRIGGER a_sprint2_no_physical_delete_product ON product; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER a_sprint2_no_physical_delete_product ON public.product IS 'Rejects physical DELETE and TRUNCATE; use the audited status transition instead.';


--
-- Name: customer a_sprint2_status_sync_customer; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER a_sprint2_status_sync_customer BEFORE INSERT OR UPDATE ON public.customer FOR EACH ROW EXECUTE FUNCTION public.sync_customer_product_soft_delete_status();


--
-- Name: TRIGGER a_sprint2_status_sync_customer ON customer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER a_sprint2_status_sync_customer ON public.customer IS 'Synchronizes customer status with is_deleted when the legacy column exists.';


--
-- Name: pricehist a_sprint2_status_sync_pricehist; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER a_sprint2_status_sync_pricehist BEFORE INSERT OR UPDATE ON public.pricehist FOR EACH ROW EXECUTE FUNCTION public.sync_customer_product_soft_delete_status();


--
-- Name: TRIGGER a_sprint2_status_sync_pricehist ON pricehist; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER a_sprint2_status_sync_pricehist ON public.pricehist IS 'Synchronizes price-history status with is_deleted when the legacy column exists.';


--
-- Name: product a_sprint2_status_sync_product; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER a_sprint2_status_sync_product BEFORE INSERT OR UPDATE ON public.product FOR EACH ROW EXECUTE FUNCTION public.sync_customer_product_soft_delete_status();


--
-- Name: TRIGGER a_sprint2_status_sync_product ON product; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER a_sprint2_status_sync_product ON public.product IS 'Synchronizes product status with is_deleted when the legacy column exists.';


--
-- Name: customer aa_customer_sync_status; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER aa_customer_sync_status BEFORE INSERT OR UPDATE ON public.customer FOR EACH ROW EXECUTE FUNCTION public.customer_sync_status();


--
-- Name: product aa_product_sync_status; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER aa_product_sync_status BEFORE INSERT OR UPDATE ON public.product FOR EACH ROW EXECUTE FUNCTION public.product_sync_status();


--
-- Name: app_user app_user_compat_sync_profile; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER app_user_compat_sync_profile AFTER INSERT OR UPDATE OF first_name, last_name, email, role_id, is_blocked, approval_status, must_set_password, status ON public.app_user FOR EACH ROW EXECUTE FUNCTION public.app_user_compat_sync_profile();


--
-- Name: app_user app_user_default_role_before_insert; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER app_user_default_role_before_insert BEFORE INSERT ON public.app_user FOR EACH ROW EXECUTE FUNCTION public.app_user_set_default_role();


--
-- Name: audit_log audit_log_no_truncate; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER audit_log_no_truncate BEFORE TRUNCATE ON public.audit_log FOR EACH STATEMENT EXECUTE FUNCTION public.audit_log_block_mutation();


--
-- Name: audit_log audit_log_no_update_delete; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER audit_log_no_update_delete BEFORE DELETE OR UPDATE ON public.audit_log FOR EACH ROW EXECUTE FUNCTION public.audit_log_block_mutation();


--
-- Name: audit_log_legacy_task6 audit_log_protect_row; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER audit_log_protect_row BEFORE DELETE OR UPDATE ON public.audit_log_legacy_task6 FOR EACH ROW EXECUTE FUNCTION public.trg_protect_audit_log();


--
-- Name: audit_log_legacy_task6 audit_log_protect_truncate; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER audit_log_protect_truncate BEFORE TRUNCATE ON public.audit_log_legacy_task6 FOR EACH STATEMENT EXECUTE FUNCTION public.trg_protect_audit_log();


--
-- Name: customer customer_bd_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER customer_bd_block BEFORE DELETE ON public.customer FOR EACH ROW EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: customer customer_biu_stamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER customer_biu_stamp BEFORE INSERT OR UPDATE ON public.customer FOR EACH ROW EXECUTE FUNCTION public.trg_set_stamp();


--
-- Name: customer customer_bt_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER customer_bt_block BEFORE TRUNCATE ON public.customer FOR EACH STATEMENT EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: customer customer_sprint2_write_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER customer_sprint2_write_guard BEFORE INSERT OR UPDATE ON public.customer FOR EACH ROW EXECUTE FUNCTION public.guard_customer_product_write();


--
-- Name: TRIGGER customer_sprint2_write_guard ON customer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER customer_sprint2_write_guard ON public.customer IS 'Enforces customer rights and directs soft deletion through status = Inactive.';


--
-- Name: department department_bd_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER department_bd_block BEFORE DELETE ON public.department FOR EACH ROW EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();


--
-- Name: department department_biu_stamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER department_biu_stamp BEFORE INSERT OR UPDATE ON public.department FOR EACH ROW EXECUTE FUNCTION public.trg_set_stamp();


--
-- Name: department department_bt_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER department_bt_block BEFORE TRUNCATE ON public.department FOR EACH STATEMENT EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();


--
-- Name: department department_bu_check; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER department_bu_check BEFORE UPDATE ON public.department FOR EACH ROW EXECUTE FUNCTION public.s3_dba04_guard_active_jobhistory();


--
-- Name: department department_display_code_ai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER department_display_code_ai AFTER INSERT ON public.department FOR EACH ROW EXECUTE FUNCTION public.assign_hr_display_code();


--
-- Name: employee employee_bd_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER employee_bd_block BEFORE DELETE ON public.employee FOR EACH ROW EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();


--
-- Name: employee employee_biu_stamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER employee_biu_stamp BEFORE INSERT OR UPDATE ON public.employee FOR EACH ROW EXECUTE FUNCTION public.trg_set_stamp();


--
-- Name: employee employee_bt_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER employee_bt_block BEFORE TRUNCATE ON public.employee FOR EACH STATEMENT EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();


--
-- Name: employee employee_display_code_ai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER employee_display_code_ai AFTER INSERT ON public.employee FOR EACH ROW EXECUTE FUNCTION public.assign_hr_display_code();


--
-- Name: job job_bd_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER job_bd_block BEFORE DELETE ON public.job FOR EACH ROW EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();


--
-- Name: job job_biu_stamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER job_biu_stamp BEFORE INSERT OR UPDATE ON public.job FOR EACH ROW EXECUTE FUNCTION public.trg_set_stamp();


--
-- Name: job job_bt_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER job_bt_block BEFORE TRUNCATE ON public.job FOR EACH STATEMENT EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();


--
-- Name: job job_bu_check; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER job_bu_check BEFORE UPDATE ON public.job FOR EACH ROW EXECUTE FUNCTION public.s3_dba04_guard_active_jobhistory();


--
-- Name: job job_display_code_ai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER job_display_code_ai AFTER INSERT ON public.job FOR EACH ROW EXECUTE FUNCTION public.assign_hr_display_code();


--
-- Name: jobhistory jobhistory_bd_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER jobhistory_bd_block BEFORE DELETE ON public.jobhistory FOR EACH ROW EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: jobhistory jobhistory_biu_stamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER jobhistory_biu_stamp BEFORE INSERT OR UPDATE ON public.jobhistory FOR EACH ROW EXECUTE FUNCTION public.trg_set_stamp();


--
-- Name: jobhistory jobhistory_bt_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER jobhistory_bt_block BEFORE TRUNCATE ON public.jobhistory FOR EACH STATEMENT EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: jobhistory jobhistory_bu_check; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER jobhistory_bu_check BEFORE UPDATE ON public.jobhistory FOR EACH ROW EXECUTE FUNCTION public.trg_check_children();


--
-- Name: jobhistory jobhistory_s3_dba02_duplicate_date_message; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER jobhistory_s3_dba02_duplicate_date_message BEFORE INSERT OR UPDATE ON public.jobhistory FOR EACH ROW EXECUTE FUNCTION public.reject_duplicate_active_jobhistory_date();


--
-- Name: payment payment_bd_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER payment_bd_block BEFORE DELETE ON public.payment FOR EACH ROW EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: payment payment_biu_stamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER payment_biu_stamp BEFORE INSERT OR UPDATE ON public.payment FOR EACH ROW EXECUTE FUNCTION public.trg_set_stamp();


--
-- Name: payment payment_bt_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER payment_bt_block BEFORE TRUNCATE ON public.payment FOR EACH STATEMENT EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: payment payment_bu_check; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER payment_bu_check BEFORE UPDATE ON public.payment FOR EACH ROW EXECUTE FUNCTION public.trg_check_children();


--
-- Name: profiles prevent_last_active_superadmin_loss; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER prevent_last_active_superadmin_loss BEFORE DELETE OR UPDATE OF role, approval_status, is_blocked ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.prevent_last_active_superadmin_loss();


--
-- Name: pricehist pricehist_bd_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pricehist_bd_block BEFORE DELETE ON public.pricehist FOR EACH ROW EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: pricehist pricehist_biu_stamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pricehist_biu_stamp BEFORE INSERT OR UPDATE ON public.pricehist FOR EACH ROW EXECUTE FUNCTION public.trg_set_stamp();


--
-- Name: pricehist pricehist_bt_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pricehist_bt_block BEFORE TRUNCATE ON public.pricehist FOR EACH STATEMENT EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: pricehist pricehist_bu_check; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pricehist_bu_check BEFORE UPDATE ON public.pricehist FOR EACH ROW EXECUTE FUNCTION public.trg_check_children();


--
-- Name: pricehist pricehist_sprint2_write_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pricehist_sprint2_write_guard BEFORE INSERT OR UPDATE ON public.pricehist FOR EACH ROW EXECUTE FUNCTION public.guard_customer_product_write();


--
-- Name: TRIGGER pricehist_sprint2_write_guard ON pricehist; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER pricehist_sprint2_write_guard ON public.pricehist IS 'Enforces price-history rights and directs soft deletion through status = Inactive.';


--
-- Name: product product_bd_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER product_bd_block BEFORE DELETE ON public.product FOR EACH ROW EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: product product_biu_stamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER product_biu_stamp BEFORE INSERT OR UPDATE ON public.product FOR EACH ROW EXECUTE FUNCTION public.trg_set_stamp();


--
-- Name: product product_bt_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER product_bt_block BEFORE TRUNCATE ON public.product FOR EACH STATEMENT EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: product product_sprint2_write_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER product_sprint2_write_guard BEFORE INSERT OR UPDATE ON public.product FOR EACH ROW EXECUTE FUNCTION public.guard_customer_product_write();


--
-- Name: TRIGGER product_sprint2_write_guard ON product; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER product_sprint2_write_guard ON public.product IS 'Enforces product rights and directs soft deletion through status = Inactive.';


--
-- Name: profiles profiles_compat_write; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER profiles_compat_write BEFORE INSERT OR UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.profiles_compat_write();


--
-- Name: customer s2_dba04_customer_parent_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER s2_dba04_customer_parent_guard BEFORE UPDATE ON public.customer FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();


--
-- Name: TRIGGER s2_dba04_customer_parent_guard ON customer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER s2_dba04_customer_parent_guard ON public.customer IS 'R1: blocks soft deletion when Active SALES exist; only Inactive or absent sales permit deletion.';


--
-- Name: payment s2_dba04_no_physical_delete_payment; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER s2_dba04_no_physical_delete_payment BEFORE DELETE OR TRUNCATE ON public.payment FOR EACH STATEMENT EXECUTE FUNCTION public.reject_customer_product_physical_delete();


--
-- Name: TRIGGER s2_dba04_no_physical_delete_payment ON payment; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER s2_dba04_no_physical_delete_payment ON public.payment IS 'R6: rejects physical deletion of payment history.';


--
-- Name: sales s2_dba04_no_physical_delete_sales; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER s2_dba04_no_physical_delete_sales BEFORE DELETE OR TRUNCATE ON public.sales FOR EACH STATEMENT EXECUTE FUNCTION public.reject_customer_product_physical_delete();


--
-- Name: TRIGGER s2_dba04_no_physical_delete_sales ON sales; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER s2_dba04_no_physical_delete_sales ON public.sales IS 'R6: rejects physical deletion of sales history.';


--
-- Name: salesdetail s2_dba04_no_physical_delete_salesdetail; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER s2_dba04_no_physical_delete_salesdetail BEFORE DELETE OR TRUNCATE ON public.salesdetail FOR EACH STATEMENT EXECUTE FUNCTION public.reject_customer_product_physical_delete();


--
-- Name: TRIGGER s2_dba04_no_physical_delete_salesdetail ON salesdetail; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER s2_dba04_no_physical_delete_salesdetail ON public.salesdetail IS 'R6: rejects physical deletion of sales-detail history.';


--
-- Name: payment s2_dba04_payment_restore_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER s2_dba04_payment_restore_guard BEFORE UPDATE ON public.payment FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();


--
-- Name: TRIGGER s2_dba04_payment_restore_guard ON payment; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER s2_dba04_payment_restore_guard ON public.payment IS 'R5: blocks restoring a payment when its linked Sale is inactive.';


--
-- Name: pricehist s2_dba04_pricehist_restore_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER s2_dba04_pricehist_restore_guard BEFORE UPDATE ON public.pricehist FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();


--
-- Name: TRIGGER s2_dba04_pricehist_restore_guard ON pricehist; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER s2_dba04_pricehist_restore_guard ON public.pricehist IS 'R5: blocks restoring a price row when its Product is inactive.';


--
-- Name: product s2_dba04_product_parent_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER s2_dba04_product_parent_guard BEFORE UPDATE ON public.product FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();


--
-- Name: TRIGGER s2_dba04_product_parent_guard ON product; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER s2_dba04_product_parent_guard ON public.product IS 'R3-R4: blocks soft deletion for Active SALESDETAIL lines; PRICEHIST rows remain unchanged.';


--
-- Name: sales s2_dba04_sales_restore_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER s2_dba04_sales_restore_guard BEFORE UPDATE ON public.sales FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();


--
-- Name: TRIGGER s2_dba04_sales_restore_guard ON sales; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER s2_dba04_sales_restore_guard ON public.sales IS 'R5: blocks restoring a sale when its linked Customer is inactive.';


--
-- Name: salesdetail s2_dba04_salesdetail_restore_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER s2_dba04_salesdetail_restore_guard BEFORE UPDATE ON public.salesdetail FOR EACH ROW EXECUTE FUNCTION public.s2_dba04_enforce_parent_rules();


--
-- Name: TRIGGER s2_dba04_salesdetail_restore_guard ON salesdetail; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TRIGGER s2_dba04_salesdetail_restore_guard ON public.salesdetail IS 'R5: blocks restoring a line when its linked Sale or Product is inactive.';


--
-- Name: sales sales_bd_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER sales_bd_block BEFORE DELETE ON public.sales FOR EACH ROW EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: sales sales_biu_stamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER sales_biu_stamp BEFORE INSERT OR UPDATE ON public.sales FOR EACH ROW EXECUTE FUNCTION public.trg_set_stamp();


--
-- Name: sales sales_bt_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER sales_bt_block BEFORE TRUNCATE ON public.sales FOR EACH STATEMENT EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: sales sales_bu_check; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER sales_bu_check BEFORE UPDATE ON public.sales FOR EACH ROW EXECUTE FUNCTION public.trg_check_children();


--
-- Name: salesdetail salesdetail_bd_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER salesdetail_bd_block BEFORE DELETE ON public.salesdetail FOR EACH ROW EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: salesdetail salesdetail_biu_stamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER salesdetail_biu_stamp BEFORE INSERT OR UPDATE ON public.salesdetail FOR EACH ROW EXECUTE FUNCTION public.trg_set_stamp();


--
-- Name: salesdetail salesdetail_bt_block; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER salesdetail_bt_block BEFORE TRUNCATE ON public.salesdetail FOR EACH STATEMENT EXECUTE FUNCTION public.trg_block_hard_delete();


--
-- Name: salesdetail salesdetail_bu_check; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER salesdetail_bu_check BEFORE UPDATE ON public.salesdetail FOR EACH ROW EXECUTE FUNCTION public.trg_check_children();


--
-- Name: user_permission user_permission_compat_sync_rights; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER user_permission_compat_sync_rights AFTER INSERT OR DELETE OR UPDATE ON public.user_permission FOR EACH ROW EXECUTE FUNCTION public.user_permission_compat_sync_rights();


--
-- Name: user_permission user_permission_guard_before_change; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER user_permission_guard_before_change BEFORE INSERT OR DELETE OR UPDATE ON public.user_permission FOR EACH ROW EXECUTE FUNCTION public.guard_user_permission_changes();


--
-- Name: user_permission user_permission_guard_before_truncate; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER user_permission_guard_before_truncate BEFORE TRUNCATE ON public.user_permission FOR EACH STATEMENT EXECUTE FUNCTION public.guard_user_permission_changes();


--
-- Name: customer zz_audit_legacy_log_customer; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_log_customer AFTER INSERT OR DELETE OR UPDATE ON public.customer FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('cust_no');


--
-- Name: department zz_audit_legacy_log_department; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_log_department AFTER INSERT OR DELETE OR UPDATE ON public.department FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('deptcode');


--
-- Name: employee zz_audit_legacy_log_employee; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_log_employee AFTER INSERT OR DELETE OR UPDATE ON public.employee FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('empno');


--
-- Name: job zz_audit_legacy_log_job; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_log_job AFTER INSERT OR DELETE OR UPDATE ON public.job FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('jobcode');


--
-- Name: jobhistory zz_audit_legacy_log_jobhistory; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_log_jobhistory AFTER INSERT OR DELETE OR UPDATE ON public.jobhistory FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('empno', 'jobcode', 'effdate');


--
-- Name: payment zz_audit_legacy_log_payment; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_log_payment AFTER INSERT OR DELETE OR UPDATE ON public.payment FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('orno');


--
-- Name: pricehist zz_audit_legacy_log_pricehist; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_log_pricehist AFTER INSERT OR DELETE OR UPDATE ON public.pricehist FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('effdate', 'prodcode');


--
-- Name: product zz_audit_legacy_log_product; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_log_product AFTER INSERT OR DELETE OR UPDATE ON public.product FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('prod_code');


--
-- Name: sales zz_audit_legacy_log_sales; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_log_sales AFTER INSERT OR DELETE OR UPDATE ON public.sales FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('transno');


--
-- Name: salesdetail zz_audit_legacy_log_salesdetail; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_log_salesdetail AFTER INSERT OR DELETE OR UPDATE ON public.salesdetail FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('transno', 'prodcode');


--
-- Name: customer zz_audit_legacy_stamp_customer; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_stamp_customer BEFORE INSERT OR UPDATE ON public.customer FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: department zz_audit_legacy_stamp_department; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_stamp_department BEFORE INSERT OR UPDATE ON public.department FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: employee zz_audit_legacy_stamp_employee; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_stamp_employee BEFORE INSERT OR UPDATE ON public.employee FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: job zz_audit_legacy_stamp_job; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_stamp_job BEFORE INSERT OR UPDATE ON public.job FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: jobhistory zz_audit_legacy_stamp_jobhistory; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_stamp_jobhistory BEFORE INSERT OR UPDATE ON public.jobhistory FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: payment zz_audit_legacy_stamp_payment; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_stamp_payment BEFORE INSERT OR UPDATE ON public.payment FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: pricehist zz_audit_legacy_stamp_pricehist; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_stamp_pricehist BEFORE INSERT OR UPDATE ON public.pricehist FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: product zz_audit_legacy_stamp_product; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_stamp_product BEFORE INSERT OR UPDATE ON public.product FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: sales zz_audit_legacy_stamp_sales; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_stamp_sales BEFORE INSERT OR UPDATE ON public.sales FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: salesdetail zz_audit_legacy_stamp_salesdetail; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_legacy_stamp_salesdetail BEFORE INSERT OR UPDATE ON public.salesdetail FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: app_user zz_audit_log_app_user; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_log_app_user AFTER INSERT OR DELETE OR UPDATE ON public.app_user FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('id');


--
-- Name: customer_product_pricehist zz_audit_log_customer_product_pricehist; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_log_customer_product_pricehist AFTER INSERT OR DELETE OR UPDATE ON public.customer_product_pricehist FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('cust_no', 'prod_code', 'eff_date');


--
-- Name: module zz_audit_log_module; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_log_module AFTER INSERT OR DELETE OR UPDATE ON public.module FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('id');


--
-- Name: password_reset_token zz_audit_log_password_reset_token; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_log_password_reset_token AFTER INSERT OR DELETE OR UPDATE ON public.password_reset_token FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('id');


--
-- Name: rights zz_audit_log_rights; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_log_rights AFTER INSERT OR DELETE OR UPDATE ON public.rights FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('id');


--
-- Name: role zz_audit_log_role; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_log_role AFTER INSERT OR DELETE OR UPDATE ON public.role FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('id');


--
-- Name: user_permission zz_audit_log_user_permission; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_log_user_permission AFTER INSERT OR DELETE OR UPDATE ON public.user_permission FOR EACH ROW EXECUTE FUNCTION public.audit_record_change('user_id', 'right_id');


--
-- Name: app_user zz_audit_stamp_app_user; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_stamp_app_user BEFORE INSERT OR UPDATE ON public.app_user FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: customer_product_pricehist zz_audit_stamp_customer_product_pricehist; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_stamp_customer_product_pricehist BEFORE INSERT OR UPDATE ON public.customer_product_pricehist FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: module zz_audit_stamp_module; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_stamp_module BEFORE INSERT OR UPDATE ON public.module FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: password_reset_token zz_audit_stamp_password_reset_token; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_stamp_password_reset_token BEFORE INSERT OR UPDATE ON public.password_reset_token FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: rights zz_audit_stamp_rights; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_stamp_rights BEFORE INSERT OR UPDATE ON public.rights FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: role zz_audit_stamp_role; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_stamp_role BEFORE INSERT OR UPDATE ON public.role FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: user_permission zz_audit_stamp_user_permission; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER zz_audit_stamp_user_permission BEFORE INSERT OR UPDATE ON public.user_permission FOR EACH ROW EXECUTE FUNCTION public.audit_set_stamp();


--
-- Name: app_user app_user_auth_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_user
    ADD CONSTRAINT app_user_auth_user_id_fkey FOREIGN KEY (auth_user_id) REFERENCES auth.users(id) ON DELETE RESTRICT;


--
-- Name: app_user app_user_employee_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_user
    ADD CONSTRAINT app_user_employee_id_fkey FOREIGN KEY (employee_id) REFERENCES public.employee(empno) ON DELETE RESTRICT;


--
-- Name: app_user app_user_role_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_user
    ADD CONSTRAINT app_user_role_id_fkey FOREIGN KEY (role_id) REFERENCES public.role(id) ON DELETE RESTRICT;


--
-- Name: customer_product_pricehist customer_product_pricehist_cust_no_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customer_product_pricehist
    ADD CONSTRAINT customer_product_pricehist_cust_no_fkey FOREIGN KEY (cust_no) REFERENCES public.customer(cust_no) ON DELETE RESTRICT;


--
-- Name: customer_product_pricehist customer_product_pricehist_prod_code_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customer_product_pricehist
    ADD CONSTRAINT customer_product_pricehist_prod_code_fkey FOREIGN KEY (prod_code) REFERENCES public.product(prod_code) ON DELETE RESTRICT;


--
-- Name: customer fk_customer_payterms; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customer
    ADD CONSTRAINT fk_customer_payterms FOREIGN KEY (pay_terms) REFERENCES public.pay_terms(code) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: CONSTRAINT fk_customer_payterms ON customer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON CONSTRAINT fk_customer_payterms ON public.customer IS 'Ensures customer payment terms reference a maintained lookup value.';


--
-- Name: product fk_product_unit; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product
    ADD CONSTRAINT fk_product_unit FOREIGN KEY (unit) REFERENCES public.unit_of_measure(code) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: CONSTRAINT fk_product_unit ON product; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON CONSTRAINT fk_product_unit ON public.product IS 'Ensures product units reference a maintained lookup value.';


--
-- Name: jobhistory jobhistory_deptcode_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.jobhistory
    ADD CONSTRAINT jobhistory_deptcode_fkey FOREIGN KEY (deptcode) REFERENCES public.department(deptcode);


--
-- Name: jobhistory jobhistory_empno_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.jobhistory
    ADD CONSTRAINT jobhistory_empno_fkey FOREIGN KEY (empno) REFERENCES public.employee(empno);


--
-- Name: jobhistory jobhistory_jobcode_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.jobhistory
    ADD CONSTRAINT jobhistory_jobcode_fkey FOREIGN KEY (jobcode) REFERENCES public.job(jobcode);


--
-- Name: password_reset_token password_reset_token_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_reset_token
    ADD CONSTRAINT password_reset_token_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.app_user(id) ON DELETE RESTRICT;


--
-- Name: payment payment_transno_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.payment
    ADD CONSTRAINT payment_transno_fkey FOREIGN KEY (transno) REFERENCES public.sales(transno);


--
-- Name: pricehist pricehist_prodcode_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pricehist
    ADD CONSTRAINT pricehist_prodcode_fkey FOREIGN KEY (prodcode) REFERENCES public.product(prod_code);


--
-- Name: profiles profiles_empno_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_empno_fkey FOREIGN KEY (empno) REFERENCES public.employee(empno) ON DELETE RESTRICT;


--
-- Name: profiles profiles_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;


--
-- Name: registration_password_setup_sessions registration_password_setup_sessions_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.registration_password_setup_sessions
    ADD CONSTRAINT registration_password_setup_sessions_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: rights rights_module_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rights
    ADD CONSTRAINT rights_module_id_fkey FOREIGN KEY (module_id) REFERENCES public.module(id) ON DELETE RESTRICT;


--
-- Name: sales sales_custno_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sales
    ADD CONSTRAINT sales_custno_fkey FOREIGN KEY (custno) REFERENCES public.customer(cust_no);


--
-- Name: sales sales_empno_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sales
    ADD CONSTRAINT sales_empno_fkey FOREIGN KEY (empno) REFERENCES public.employee(empno);


--
-- Name: salesdetail salesdetail_prodcode_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.salesdetail
    ADD CONSTRAINT salesdetail_prodcode_fkey FOREIGN KEY (prodcode) REFERENCES public.product(prod_code);


--
-- Name: salesdetail salesdetail_transno_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.salesdetail
    ADD CONSTRAINT salesdetail_transno_fkey FOREIGN KEY (transno) REFERENCES public.sales(transno);


--
-- Name: user_permission user_permission_granted_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_permission
    ADD CONSTRAINT user_permission_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES public.app_user(id) ON DELETE RESTRICT;


--
-- Name: user_permission user_permission_right_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_permission
    ADD CONSTRAINT user_permission_right_id_fkey FOREIGN KEY (right_id) REFERENCES public.rights(id) ON DELETE RESTRICT;


--
-- Name: user_permission user_permission_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_permission
    ADD CONSTRAINT user_permission_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.app_user(id) ON DELETE RESTRICT;


--
-- Name: user_rights user_rights_right_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_rights
    ADD CONSTRAINT user_rights_right_id_fkey FOREIGN KEY (right_id) REFERENCES public.rights(id) ON DELETE RESTRICT;


--
-- Name: user_rights user_rights_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_rights
    ADD CONSTRAINT user_rights_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: profiles Approved managers can update managed profiles; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Approved managers can update managed profiles" ON public.profiles FOR UPDATE TO authenticated USING (public.can_manage_profile(id)) WITH CHECK (public.can_manage_profile(id));


--
-- Name: profiles Approved managers can view managed profiles; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Approved managers can view managed profiles" ON public.profiles FOR SELECT TO authenticated USING (public.can_view_managed_profile(id));


--
-- Name: profiles Users can read their own profile; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can read their own profile" ON public.profiles FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = id));


--
-- Name: user_rights Users can read their own rights; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can read their own rights" ON public.user_rights FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));


--
-- Name: app_user; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.app_user ENABLE ROW LEVEL SECURITY;

--
-- Name: audit_log; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.audit_log ENABLE ROW LEVEL SECURITY;

--
-- Name: audit_log_legacy_task6; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.audit_log_legacy_task6 ENABLE ROW LEVEL SECURITY;

--
-- Name: customer; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.customer ENABLE ROW LEVEL SECURITY;

--
-- Name: customer_product_pricehist; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.customer_product_pricehist ENABLE ROW LEVEL SECURITY;

--
-- Name: customer customer_sprint2_insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY customer_sprint2_insert ON public.customer FOR INSERT WITH CHECK (public.current_app_has_right('CUSTOMER_ADD'::text));


--
-- Name: POLICY customer_sprint2_insert ON customer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON POLICY customer_sprint2_insert ON public.customer IS 'Requires the effective CUSTOMER_ADD right.';


--
-- Name: customer customer_sprint2_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY customer_sprint2_select ON public.customer FOR SELECT USING (((public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text])) OR ((public.current_app_access_role() = 'User'::text) AND (status = 'Active'::text))));


--
-- Name: POLICY customer_sprint2_select ON customer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON POLICY customer_sprint2_select ON public.customer IS 'Admins and Superadmins see all customers; Users see only Active customers.';


--
-- Name: customer customer_sprint2_update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY customer_sprint2_update ON public.customer FOR UPDATE USING ((public.current_app_has_right('CUSTOMER_EDIT'::text) OR public.current_app_has_right('CUSTOMER_DELETE'::text))) WITH CHECK ((public.current_app_has_right('CUSTOMER_EDIT'::text) OR public.current_app_has_right('CUSTOMER_DELETE'::text)));


--
-- Name: POLICY customer_sprint2_update ON customer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON POLICY customer_sprint2_update ON public.customer IS 'Requires the effective CUSTOMER_EDIT or CUSTOMER_DELETE right; the trigger checks which action is being performed.';


--
-- Name: department; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.department ENABLE ROW LEVEL SECURITY;

--
-- Name: employee; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.employee ENABLE ROW LEVEL SECURITY;

--
-- Name: hr_display_codes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.hr_display_codes ENABLE ROW LEVEL SECURITY;

--
-- Name: job; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.job ENABLE ROW LEVEL SECURITY;

--
-- Name: jobhistory; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.jobhistory ENABLE ROW LEVEL SECURITY;

--
-- Name: module; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.module ENABLE ROW LEVEL SECURITY;

--
-- Name: password_reset_token; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.password_reset_token ENABLE ROW LEVEL SECURITY;

--
-- Name: pay_terms; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pay_terms ENABLE ROW LEVEL SECURITY;

--
-- Name: pay_terms pay_terms_read_active; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY pay_terms_read_active ON public.pay_terms FOR SELECT TO authenticated USING ((status = 'Active'::text));


--
-- Name: payment; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.payment ENABLE ROW LEVEL SECURITY;

--
-- Name: pricehist; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pricehist ENABLE ROW LEVEL SECURITY;

--
-- Name: pricehist pricehist_sprint2_insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY pricehist_sprint2_insert ON public.pricehist FOR INSERT WITH CHECK (public.current_app_has_right('PRODUCT_PRICE_ADD'::text));


--
-- Name: POLICY pricehist_sprint2_insert ON pricehist; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON POLICY pricehist_sprint2_insert ON public.pricehist IS 'Requires the effective PRODUCT_PRICE_ADD right.';


--
-- Name: pricehist pricehist_sprint2_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY pricehist_sprint2_select ON public.pricehist FOR SELECT USING (((public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text])) OR ((public.current_app_access_role() = 'User'::text) AND ((status)::text = 'Active'::text))));


--
-- Name: POLICY pricehist_sprint2_select ON pricehist; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON POLICY pricehist_sprint2_select ON public.pricehist IS 'Admins and Superadmins see all price history; Users see only Active price-history rows.';


--
-- Name: pricehist pricehist_sprint2_update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY pricehist_sprint2_update ON public.pricehist FOR UPDATE USING ((public.current_app_has_right('PRODUCT_PRICE_EDIT'::text) OR public.current_app_has_right('PRODUCT_PRICE_DELETE'::text))) WITH CHECK ((public.current_app_has_right('PRODUCT_PRICE_EDIT'::text) OR public.current_app_has_right('PRODUCT_PRICE_DELETE'::text)));


--
-- Name: POLICY pricehist_sprint2_update ON pricehist; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON POLICY pricehist_sprint2_update ON public.pricehist IS 'Requires the effective PRODUCT_PRICE_EDIT or PRODUCT_PRICE_DELETE right; the trigger checks which action is being performed.';


--
-- Name: product; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.product ENABLE ROW LEVEL SECURITY;

--
-- Name: product product_sprint2_insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY product_sprint2_insert ON public.product FOR INSERT WITH CHECK (public.current_app_has_right('PRODUCT_ADD'::text));


--
-- Name: POLICY product_sprint2_insert ON product; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON POLICY product_sprint2_insert ON public.product IS 'Requires the effective PRODUCT_ADD right.';


--
-- Name: product product_sprint2_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY product_sprint2_select ON public.product FOR SELECT USING (((public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text])) OR ((public.current_app_access_role() = 'User'::text) AND (status = 'Active'::text))));


--
-- Name: POLICY product_sprint2_select ON product; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON POLICY product_sprint2_select ON public.product IS 'Admins and Superadmins see all products; Users see only Active products.';


--
-- Name: product product_sprint2_update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY product_sprint2_update ON public.product FOR UPDATE USING ((public.current_app_has_right('PRODUCT_EDIT'::text) OR public.current_app_has_right('PRODUCT_DELETE'::text))) WITH CHECK ((public.current_app_has_right('PRODUCT_EDIT'::text) OR public.current_app_has_right('PRODUCT_DELETE'::text)));


--
-- Name: POLICY product_sprint2_update ON product; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON POLICY product_sprint2_update ON public.product IS 'Requires the effective PRODUCT_EDIT or PRODUCT_DELETE right; the trigger checks which action is being performed.';


--
-- Name: profiles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

--
-- Name: registration_password_setup_sessions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.registration_password_setup_sessions ENABLE ROW LEVEL SECURITY;

--
-- Name: rights; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.rights ENABLE ROW LEVEL SECURITY;

--
-- Name: role; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.role ENABLE ROW LEVEL SECURITY;

--
-- Name: s2_dba05_demo_seed_registry; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.s2_dba05_demo_seed_registry ENABLE ROW LEVEL SECURITY;

--
-- Name: s2_dba05_demo_state; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.s2_dba05_demo_state ENABLE ROW LEVEL SECURITY;

--
-- Name: department s3_dba01_department_read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY s3_dba01_department_read ON public.department FOR SELECT TO authenticated USING ((public.current_app_has_right('HR_EMPLOYEE_READ'::text) AND ((public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text])) OR ((public.current_app_access_role() = 'User'::text) AND (
CASE
    WHEN COALESCE(is_deleted, false) THEN 'Inactive'::text
    ELSE 'Active'::text
END = 'Active'::text)))));


--
-- Name: employee s3_dba01_employee_read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY s3_dba01_employee_read ON public.employee FOR SELECT TO authenticated USING ((public.current_app_has_right('HR_EMPLOYEE_READ'::text) AND ((public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text])) OR ((public.current_app_access_role() = 'User'::text) AND (
CASE
    WHEN COALESCE(is_deleted, false) THEN 'Inactive'::text
    ELSE 'Active'::text
END = 'Active'::text)))));


--
-- Name: job s3_dba01_job_read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY s3_dba01_job_read ON public.job FOR SELECT TO authenticated USING ((public.current_app_has_right('HR_EMPLOYEE_READ'::text) AND ((public.current_app_access_role() = ANY (ARRAY['Admin'::text, 'Superadmin'::text])) OR ((public.current_app_access_role() = 'User'::text) AND (
CASE
    WHEN COALESCE(is_deleted, false) THEN 'Inactive'::text
    ELSE 'Active'::text
END = 'Active'::text)))));


--
-- Name: jobhistory s3_dba01_jobhistory_read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY s3_dba01_jobhistory_read ON public.jobhistory FOR SELECT TO authenticated USING ((public.current_app_has_right('HR_EMPLOYEE_READ'::text) AND (
CASE
    WHEN COALESCE(is_deleted, false) THEN 'Inactive'::text
    ELSE 'Active'::text
END = 'Active'::text)));


--
-- Name: sales; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;

--
-- Name: salesdetail; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.salesdetail ENABLE ROW LEVEL SECURITY;

--
-- Name: unit_of_measure; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.unit_of_measure ENABLE ROW LEVEL SECURITY;

--
-- Name: unit_of_measure unit_of_measure_read_active; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY unit_of_measure_read_active ON public.unit_of_measure FOR SELECT TO authenticated USING ((status = 'Active'::text));


--
-- Name: user_permission; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.user_permission ENABLE ROW LEVEL SECURITY;

--
-- Name: user_registration_requests; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.user_registration_requests ENABLE ROW LEVEL SECURITY;

--
-- Name: user_rights; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.user_rights ENABLE ROW LEVEL SECURITY;

--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: -
--

GRANT USAGE ON SCHEMA public TO postgres;
GRANT USAGE ON SCHEMA public TO anon;
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT USAGE ON SCHEMA public TO service_role;


--
-- Name: FUNCTION add_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_eff_date date, p_unit_price numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.add_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_eff_date date, p_unit_price numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.add_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_eff_date date, p_unit_price numeric) TO service_role;


--
-- Name: FUNCTION add_product_price(p_actor_id uuid, p_prod_code text, p_eff_date date, p_unit_price numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.add_product_price(p_actor_id uuid, p_prod_code text, p_eff_date date, p_unit_price numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.add_product_price(p_actor_id uuid, p_prod_code text, p_eff_date date, p_unit_price numeric) TO service_role;


--
-- Name: FUNCTION add_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text, p_quantity numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.add_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text, p_quantity numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.add_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text, p_quantity numeric) TO service_role;


--
-- Name: FUNCTION app_user_compat_sync_profile(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.app_user_compat_sync_profile() FROM PUBLIC;
GRANT ALL ON FUNCTION public.app_user_compat_sync_profile() TO anon;
GRANT ALL ON FUNCTION public.app_user_compat_sync_profile() TO authenticated;
GRANT ALL ON FUNCTION public.app_user_compat_sync_profile() TO service_role;


--
-- Name: FUNCTION app_user_set_default_role(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.app_user_set_default_role() TO anon;
GRANT ALL ON FUNCTION public.app_user_set_default_role() TO authenticated;
GRANT ALL ON FUNCTION public.app_user_set_default_role() TO service_role;


--
-- Name: FUNCTION assign_hr_display_code(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.assign_hr_display_code() TO anon;
GRANT ALL ON FUNCTION public.assign_hr_display_code() TO authenticated;
GRANT ALL ON FUNCTION public.assign_hr_display_code() TO service_role;


--
-- Name: FUNCTION audit_log_block_mutation(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.audit_log_block_mutation() FROM PUBLIC;
GRANT ALL ON FUNCTION public.audit_log_block_mutation() TO anon;
GRANT ALL ON FUNCTION public.audit_log_block_mutation() TO authenticated;
GRANT ALL ON FUNCTION public.audit_log_block_mutation() TO service_role;


--
-- Name: FUNCTION audit_record_change(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.audit_record_change() FROM PUBLIC;
GRANT ALL ON FUNCTION public.audit_record_change() TO anon;
GRANT ALL ON FUNCTION public.audit_record_change() TO authenticated;
GRANT ALL ON FUNCTION public.audit_record_change() TO service_role;


--
-- Name: FUNCTION audit_set_stamp(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.audit_set_stamp() FROM PUBLIC;
GRANT ALL ON FUNCTION public.audit_set_stamp() TO anon;
GRANT ALL ON FUNCTION public.audit_set_stamp() TO authenticated;
GRANT ALL ON FUNCTION public.audit_set_stamp() TO service_role;


--
-- Name: FUNCTION audit_stamp(p_action text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.audit_stamp(p_action text) TO anon;
GRANT ALL ON FUNCTION public.audit_stamp(p_action text) TO authenticated;
GRANT ALL ON FUNCTION public.audit_stamp(p_action text) TO service_role;


--
-- Name: FUNCTION audit_user(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.audit_user() TO anon;
GRANT ALL ON FUNCTION public.audit_user() TO authenticated;
GRANT ALL ON FUNCTION public.audit_user() TO service_role;


--
-- Name: FUNCTION can_manage_profile(target_profile_id uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.can_manage_profile(target_profile_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.can_manage_profile(target_profile_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.can_manage_profile(target_profile_id uuid) TO service_role;


--
-- Name: FUNCTION can_manage_user(target_profile_id uuid); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.can_manage_user(target_profile_id uuid) TO anon;
GRANT ALL ON FUNCTION public.can_manage_user(target_profile_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.can_manage_user(target_profile_id uuid) TO service_role;


--
-- Name: FUNCTION can_view_managed_profile(target_profile_id uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.can_view_managed_profile(target_profile_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.can_view_managed_profile(target_profile_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.can_view_managed_profile(target_profile_id uuid) TO service_role;


--
-- Name: FUNCTION change_customer_status(p_actor_id uuid, p_cust_no text, p_operation text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.change_customer_status(p_actor_id uuid, p_cust_no text, p_operation text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.change_customer_status(p_actor_id uuid, p_cust_no text, p_operation text) TO service_role;


--
-- Name: FUNCTION change_department_status(p_actor_id uuid, p_dept_code text, p_operation text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.change_department_status(p_actor_id uuid, p_dept_code text, p_operation text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.change_department_status(p_actor_id uuid, p_dept_code text, p_operation text) TO service_role;


--
-- Name: FUNCTION change_job_status(p_actor_id uuid, p_job_code text, p_operation text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.change_job_status(p_actor_id uuid, p_job_code text, p_operation text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.change_job_status(p_actor_id uuid, p_job_code text, p_operation text) TO service_role;


--
-- Name: FUNCTION change_sale_status(p_actor_id uuid, p_trans_no text, p_operation text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.change_sale_status(p_actor_id uuid, p_trans_no text, p_operation text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.change_sale_status(p_actor_id uuid, p_trans_no text, p_operation text) TO service_role;


--
-- Name: FUNCTION count_customer_children(p_cust_no text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.count_customer_children(p_cust_no text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.count_customer_children(p_cust_no text) TO authenticated;
GRANT ALL ON FUNCTION public.count_customer_children(p_cust_no text) TO service_role;


--
-- Name: FUNCTION count_product_children(p_prod_code text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.count_product_children(p_prod_code text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.count_product_children(p_prod_code text) TO authenticated;
GRANT ALL ON FUNCTION public.count_product_children(p_prod_code text) TO service_role;


--
-- Name: FUNCTION count_products_created_between(p_start timestamp with time zone, p_end timestamp with time zone); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.count_products_created_between(p_start timestamp with time zone, p_end timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION public.count_products_created_between(p_start timestamp with time zone, p_end timestamp with time zone) TO service_role;


--
-- Name: FUNCTION create_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.create_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.create_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text) TO service_role;


--
-- Name: FUNCTION create_sale_header(p_actor_id uuid, p_sales_date date, p_cust_no text, p_emp_no text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.create_sale_header(p_actor_id uuid, p_sales_date date, p_cust_no text, p_emp_no text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.create_sale_header(p_actor_id uuid, p_sales_date date, p_cust_no text, p_emp_no text) TO service_role;


--
-- Name: FUNCTION current_app_access_role(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.current_app_access_role() FROM PUBLIC;
GRANT ALL ON FUNCTION public.current_app_access_role() TO anon;
GRANT ALL ON FUNCTION public.current_app_access_role() TO authenticated;
GRANT ALL ON FUNCTION public.current_app_access_role() TO service_role;


--
-- Name: FUNCTION current_app_has_right(required_right_code text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.current_app_has_right(required_right_code text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.current_app_has_right(required_right_code text) TO anon;
GRANT ALL ON FUNCTION public.current_app_has_right(required_right_code text) TO authenticated;
GRANT ALL ON FUNCTION public.current_app_has_right(required_right_code text) TO service_role;


--
-- Name: FUNCTION customer_check_active_sales(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.customer_check_active_sales() TO anon;
GRANT ALL ON FUNCTION public.customer_check_active_sales() TO authenticated;
GRANT ALL ON FUNCTION public.customer_check_active_sales() TO service_role;


--
-- Name: FUNCTION customer_sync_status(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.customer_sync_status() TO anon;
GRANT ALL ON FUNCTION public.customer_sync_status() TO authenticated;
GRANT ALL ON FUNCTION public.customer_sync_status() TO service_role;


--
-- Name: FUNCTION delete_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_eff_date date); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.delete_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_eff_date date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.delete_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_eff_date date) TO service_role;


--
-- Name: FUNCTION delete_product_price(p_actor_id uuid, p_prod_code text, p_eff_date date); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.delete_product_price(p_actor_id uuid, p_prod_code text, p_eff_date date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.delete_product_price(p_actor_id uuid, p_prod_code text, p_eff_date date) TO service_role;


--
-- Name: FUNCTION delete_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.delete_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.delete_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text) TO service_role;


--
-- Name: FUNCTION edit_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_original_eff_date date, p_eff_date date, p_unit_price numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.edit_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_original_eff_date date, p_eff_date date, p_unit_price numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.edit_customer_product_price(p_actor_id uuid, p_cust_no text, p_prod_code text, p_original_eff_date date, p_eff_date date, p_unit_price numeric) TO service_role;


--
-- Name: FUNCTION edit_product_form(p_actor_id uuid, p_prod_code text, p_description text, p_unit text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.edit_product_form(p_actor_id uuid, p_prod_code text, p_description text, p_unit text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.edit_product_form(p_actor_id uuid, p_prod_code text, p_description text, p_unit text) TO service_role;


--
-- Name: FUNCTION edit_product_price(p_actor_id uuid, p_prod_code text, p_original_eff_date date, p_eff_date date, p_unit_price numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.edit_product_price(p_actor_id uuid, p_prod_code text, p_original_eff_date date, p_eff_date date, p_unit_price numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.edit_product_price(p_actor_id uuid, p_prod_code text, p_original_eff_date date, p_eff_date date, p_unit_price numeric) TO service_role;


--
-- Name: FUNCTION edit_sale_detail(p_actor_id uuid, p_trans_no text, p_original_prod_code text, p_prod_code text, p_quantity numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.edit_sale_detail(p_actor_id uuid, p_trans_no text, p_original_prod_code text, p_prod_code text, p_quantity numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.edit_sale_detail(p_actor_id uuid, p_trans_no text, p_original_prod_code text, p_prod_code text, p_quantity numeric) TO service_role;


--
-- Name: FUNCTION get_current_product_price(p_prod_code text, p_as_of_date date); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.get_current_product_price(p_prod_code text, p_as_of_date date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.get_current_product_price(p_prod_code text, p_as_of_date date) TO service_role;


--
-- Name: FUNCTION get_price_as_of(p_prod_code text, p_as_of date); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_price_as_of(p_prod_code text, p_as_of date) TO anon;
GRANT ALL ON FUNCTION public.get_price_as_of(p_prod_code text, p_as_of date) TO authenticated;
GRANT ALL ON FUNCTION public.get_price_as_of(p_prod_code text, p_as_of date) TO service_role;


--
-- Name: FUNCTION get_prices_as_of(p_as_of date); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_prices_as_of(p_as_of date) TO anon;
GRANT ALL ON FUNCTION public.get_prices_as_of(p_as_of date) TO authenticated;
GRANT ALL ON FUNCTION public.get_prices_as_of(p_as_of date) TO service_role;


--
-- Name: FUNCTION guard_customer_product_write(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.guard_customer_product_write() FROM PUBLIC;
GRANT ALL ON FUNCTION public.guard_customer_product_write() TO anon;
GRANT ALL ON FUNCTION public.guard_customer_product_write() TO authenticated;
GRANT ALL ON FUNCTION public.guard_customer_product_write() TO service_role;


--
-- Name: FUNCTION guard_user_permission_changes(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.guard_user_permission_changes() FROM PUBLIC;
GRANT ALL ON FUNCTION public.guard_user_permission_changes() TO anon;
GRANT ALL ON FUNCTION public.guard_user_permission_changes() TO authenticated;
GRANT ALL ON FUNCTION public.guard_user_permission_changes() TO service_role;


--
-- Name: FUNCTION health_check(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.health_check() FROM PUBLIC;
GRANT ALL ON FUNCTION public.health_check() TO anon;
GRANT ALL ON FUNCTION public.health_check() TO authenticated;
GRANT ALL ON FUNCTION public.health_check() TO service_role;


--
-- Name: FUNCTION list_audit_log(p_actor_id uuid, p_search text, p_table_name text, p_action text, p_actor text, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer, p_offset integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.list_audit_log(p_actor_id uuid, p_search text, p_table_name text, p_action text, p_actor text, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer, p_offset integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.list_audit_log(p_actor_id uuid, p_search text, p_table_name text, p_action text, p_actor text, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer, p_offset integer) TO service_role;


--
-- Name: FUNCTION manage_employee_job_history(p_actor_id uuid, p_operation text, p_emp_no text, p_original_job_code text, p_original_eff_date date, p_job_code text, p_dept_code text, p_eff_date date, p_salary numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.manage_employee_job_history(p_actor_id uuid, p_operation text, p_emp_no text, p_original_job_code text, p_original_eff_date date, p_job_code text, p_dept_code text, p_eff_date date, p_salary numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.manage_employee_job_history(p_actor_id uuid, p_operation text, p_emp_no text, p_original_job_code text, p_original_eff_date date, p_job_code text, p_dept_code text, p_eff_date date, p_salary numeric) TO service_role;


--
-- Name: FUNCTION prevent_last_active_superadmin_loss(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.prevent_last_active_superadmin_loss() TO anon;
GRANT ALL ON FUNCTION public.prevent_last_active_superadmin_loss() TO authenticated;
GRANT ALL ON FUNCTION public.prevent_last_active_superadmin_loss() TO service_role;


--
-- Name: FUNCTION product_check_active_children(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.product_check_active_children() TO anon;
GRANT ALL ON FUNCTION public.product_check_active_children() TO authenticated;
GRANT ALL ON FUNCTION public.product_check_active_children() TO service_role;


--
-- Name: FUNCTION product_sync_status(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.product_sync_status() TO anon;
GRANT ALL ON FUNCTION public.product_sync_status() TO authenticated;
GRANT ALL ON FUNCTION public.product_sync_status() TO service_role;


--
-- Name: FUNCTION profiles_compat_write(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.profiles_compat_write() FROM PUBLIC;
GRANT ALL ON FUNCTION public.profiles_compat_write() TO anon;
GRANT ALL ON FUNCTION public.profiles_compat_write() TO authenticated;
GRANT ALL ON FUNCTION public.profiles_compat_write() TO service_role;


--
-- Name: FUNCTION record_sale_payment(p_actor_id uuid, p_trans_no text, p_or_no text, p_pay_date date, p_amount numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.record_sale_payment(p_actor_id uuid, p_trans_no text, p_or_no text, p_pay_date date, p_amount numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.record_sale_payment(p_actor_id uuid, p_trans_no text, p_or_no text, p_pay_date date, p_amount numeric) TO service_role;


--
-- Name: FUNCTION reject_customer_product_physical_delete(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.reject_customer_product_physical_delete() FROM PUBLIC;
GRANT ALL ON FUNCTION public.reject_customer_product_physical_delete() TO anon;
GRANT ALL ON FUNCTION public.reject_customer_product_physical_delete() TO authenticated;
GRANT ALL ON FUNCTION public.reject_customer_product_physical_delete() TO service_role;


--
-- Name: FUNCTION reject_duplicate_active_jobhistory_date(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.reject_duplicate_active_jobhistory_date() TO anon;
GRANT ALL ON FUNCTION public.reject_duplicate_active_jobhistory_date() TO authenticated;
GRANT ALL ON FUNCTION public.reject_duplicate_active_jobhistory_date() TO service_role;


--
-- Name: FUNCTION restore_employee(p_actor_id uuid, p_emp_no text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.restore_employee(p_actor_id uuid, p_emp_no text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.restore_employee(p_actor_id uuid, p_emp_no text) TO service_role;


--
-- Name: FUNCTION restore_product(p_actor_id uuid, p_prod_code text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.restore_product(p_actor_id uuid, p_prod_code text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.restore_product(p_actor_id uuid, p_prod_code text) TO service_role;


--
-- Name: FUNCTION restore_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.restore_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.restore_sale_detail(p_actor_id uuid, p_trans_no text, p_prod_code text) TO service_role;


--
-- Name: FUNCTION s2_dba04_effective_status(p_row jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.s2_dba04_effective_status(p_row jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.s2_dba04_effective_status(p_row jsonb) TO anon;
GRANT ALL ON FUNCTION public.s2_dba04_effective_status(p_row jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.s2_dba04_effective_status(p_row jsonb) TO service_role;


--
-- Name: FUNCTION s2_dba04_enforce_parent_rules(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.s2_dba04_enforce_parent_rules() FROM PUBLIC;
GRANT ALL ON FUNCTION public.s2_dba04_enforce_parent_rules() TO anon;
GRANT ALL ON FUNCTION public.s2_dba04_enforce_parent_rules() TO authenticated;
GRANT ALL ON FUNCTION public.s2_dba04_enforce_parent_rules() TO service_role;


--
-- Name: FUNCTION s3_dba04_block_parent_physical_delete(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.s3_dba04_block_parent_physical_delete() FROM PUBLIC;
GRANT ALL ON FUNCTION public.s3_dba04_block_parent_physical_delete() TO anon;
GRANT ALL ON FUNCTION public.s3_dba04_block_parent_physical_delete() TO authenticated;
GRANT ALL ON FUNCTION public.s3_dba04_block_parent_physical_delete() TO service_role;


--
-- Name: FUNCTION s3_dba04_effective_status(p_row jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.s3_dba04_effective_status(p_row jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.s3_dba04_effective_status(p_row jsonb) TO anon;
GRANT ALL ON FUNCTION public.s3_dba04_effective_status(p_row jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.s3_dba04_effective_status(p_row jsonb) TO service_role;


--
-- Name: FUNCTION s3_dba04_guard_active_jobhistory(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.s3_dba04_guard_active_jobhistory() FROM PUBLIC;
GRANT ALL ON FUNCTION public.s3_dba04_guard_active_jobhistory() TO anon;
GRANT ALL ON FUNCTION public.s3_dba04_guard_active_jobhistory() TO authenticated;
GRANT ALL ON FUNCTION public.s3_dba04_guard_active_jobhistory() TO service_role;


--
-- Name: FUNCTION s4_dev02_effective_status(p_row jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.s4_dev02_effective_status(p_row jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.s4_dev02_effective_status(p_row jsonb) TO service_role;


--
-- Name: FUNCTION s4_dev02_require_sale_detail_right(p_actor_id uuid, p_right_code text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.s4_dev02_require_sale_detail_right(p_actor_id uuid, p_right_code text) FROM PUBLIC;


--
-- Name: FUNCTION s4_dev03_effective_status(p_row jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.s4_dev03_effective_status(p_row jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.s4_dev03_effective_status(p_row jsonb) TO service_role;


--
-- Name: FUNCTION s4_dev07_require_status_actor(p_actor_id uuid, p_operation text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.s4_dev07_require_status_actor(p_actor_id uuid, p_operation text) FROM PUBLIC;


--
-- Name: FUNCTION save_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.save_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.save_customer_form(p_actor_id uuid, p_cust_no text, p_name text, p_address text, p_pay_terms text) TO service_role;


--
-- Name: FUNCTION save_department_form(p_actor_id uuid, p_dept_code text, p_dept_name text, p_is_edit boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.save_department_form(p_actor_id uuid, p_dept_code text, p_dept_name text, p_is_edit boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.save_department_form(p_actor_id uuid, p_dept_code text, p_dept_name text, p_is_edit boolean) TO service_role;


--
-- Name: FUNCTION save_employee_form(p_actor_id uuid, p_emp_no text, p_first_name text, p_last_name text, p_gender text, p_birth_date date, p_hire_date date, p_sep_date date, p_job_code text, p_dept_code text, p_eff_date date, p_salary numeric, p_is_edit boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.save_employee_form(p_actor_id uuid, p_emp_no text, p_first_name text, p_last_name text, p_gender text, p_birth_date date, p_hire_date date, p_sep_date date, p_job_code text, p_dept_code text, p_eff_date date, p_salary numeric, p_is_edit boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.save_employee_form(p_actor_id uuid, p_emp_no text, p_first_name text, p_last_name text, p_gender text, p_birth_date date, p_hire_date date, p_sep_date date, p_job_code text, p_dept_code text, p_eff_date date, p_salary numeric, p_is_edit boolean) TO service_role;


--
-- Name: FUNCTION save_job_form(p_actor_id uuid, p_job_code text, p_job_desc text, p_is_edit boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.save_job_form(p_actor_id uuid, p_job_code text, p_job_desc text, p_is_edit boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.save_job_form(p_actor_id uuid, p_job_code text, p_job_desc text, p_is_edit boolean) TO service_role;


--
-- Name: FUNCTION save_product_form(p_actor_id uuid, p_description text, p_unit text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.save_product_form(p_actor_id uuid, p_description text, p_unit text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.save_product_form(p_actor_id uuid, p_description text, p_unit text) TO service_role;


--
-- Name: FUNCTION save_user_rights(p_actor_id uuid, p_target_id uuid, p_right_ids bigint[]); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.save_user_rights(p_actor_id uuid, p_target_id uuid, p_right_ids bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION public.save_user_rights(p_actor_id uuid, p_target_id uuid, p_right_ids bigint[]) TO service_role;


--
-- Name: FUNCTION soft_delete_employee(p_actor_id uuid, p_emp_no text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.soft_delete_employee(p_actor_id uuid, p_emp_no text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.soft_delete_employee(p_actor_id uuid, p_emp_no text) TO service_role;


--
-- Name: FUNCTION soft_delete_product(p_actor_id uuid, p_prod_code text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.soft_delete_product(p_actor_id uuid, p_prod_code text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.soft_delete_product(p_actor_id uuid, p_prod_code text) TO service_role;


--
-- Name: FUNCTION sync_customer_product_soft_delete_status(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.sync_customer_product_soft_delete_status() FROM PUBLIC;
GRANT ALL ON FUNCTION public.sync_customer_product_soft_delete_status() TO anon;
GRANT ALL ON FUNCTION public.sync_customer_product_soft_delete_status() TO authenticated;
GRANT ALL ON FUNCTION public.sync_customer_product_soft_delete_status() TO service_role;


--
-- Name: FUNCTION trg_audit_log(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.trg_audit_log() TO anon;
GRANT ALL ON FUNCTION public.trg_audit_log() TO authenticated;
GRANT ALL ON FUNCTION public.trg_audit_log() TO service_role;


--
-- Name: FUNCTION trg_block_hard_delete(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.trg_block_hard_delete() TO anon;
GRANT ALL ON FUNCTION public.trg_block_hard_delete() TO authenticated;
GRANT ALL ON FUNCTION public.trg_block_hard_delete() TO service_role;


--
-- Name: FUNCTION trg_check_children(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.trg_check_children() TO anon;
GRANT ALL ON FUNCTION public.trg_check_children() TO authenticated;
GRANT ALL ON FUNCTION public.trg_check_children() TO service_role;


--
-- Name: FUNCTION trg_protect_audit_log(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.trg_protect_audit_log() TO anon;
GRANT ALL ON FUNCTION public.trg_protect_audit_log() TO authenticated;
GRANT ALL ON FUNCTION public.trg_protect_audit_log() TO service_role;


--
-- Name: FUNCTION trg_set_stamp(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.trg_set_stamp() TO anon;
GRANT ALL ON FUNCTION public.trg_set_stamp() TO authenticated;
GRANT ALL ON FUNCTION public.trg_set_stamp() TO service_role;


--
-- Name: FUNCTION user_permission_compat_sync_rights(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.user_permission_compat_sync_rights() FROM PUBLIC;
GRANT ALL ON FUNCTION public.user_permission_compat_sync_rights() TO anon;
GRANT ALL ON FUNCTION public.user_permission_compat_sync_rights() TO authenticated;
GRANT ALL ON FUNCTION public.user_permission_compat_sync_rights() TO service_role;


--
-- Name: TABLE app_user; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.app_user TO anon;
GRANT ALL ON TABLE public.app_user TO authenticated;
GRANT ALL ON TABLE public.app_user TO service_role;


--
-- Name: SEQUENCE app_user_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.app_user_id_seq TO anon;
GRANT ALL ON SEQUENCE public.app_user_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.app_user_id_seq TO service_role;


--
-- Name: TABLE audit_log; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.audit_log TO service_role;


--
-- Name: TABLE audit_log_management; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.audit_log_management TO service_role;


--
-- Name: TABLE customer; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.customer TO anon;
GRANT ALL ON TABLE public.customer TO service_role;


--
-- Name: COLUMN customer.cust_no; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(cust_no),INSERT(cust_no) ON TABLE public.customer TO authenticated;


--
-- Name: COLUMN customer.cust_name; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(cust_name),INSERT(cust_name),UPDATE(cust_name) ON TABLE public.customer TO authenticated;


--
-- Name: COLUMN customer.address; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(address),INSERT(address),UPDATE(address) ON TABLE public.customer TO authenticated;


--
-- Name: COLUMN customer.pay_terms; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(pay_terms),INSERT(pay_terms),UPDATE(pay_terms) ON TABLE public.customer TO authenticated;


--
-- Name: COLUMN customer.status; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(status) ON TABLE public.customer TO authenticated;


--
-- Name: TABLE customer_active; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.customer_active TO anon;
GRANT ALL ON TABLE public.customer_active TO authenticated;
GRANT ALL ON TABLE public.customer_active TO service_role;


--
-- Name: TABLE employee; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.employee TO anon;
GRANT ALL ON TABLE public.employee TO authenticated;
GRANT ALL ON TABLE public.employee TO service_role;


--
-- Name: TABLE payment; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.payment TO anon;
GRANT ALL ON TABLE public.payment TO authenticated;
GRANT ALL ON TABLE public.payment TO service_role;


--
-- Name: TABLE sale_payment_totals; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.sale_payment_totals TO service_role;


--
-- Name: TABLE sales; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.sales TO anon;
GRANT ALL ON TABLE public.sales TO authenticated;
GRANT ALL ON TABLE public.sales TO service_role;


--
-- Name: TABLE salesdetail; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.salesdetail TO anon;
GRANT ALL ON TABLE public.salesdetail TO authenticated;
GRANT ALL ON TABLE public.salesdetail TO service_role;


--
-- Name: TABLE sales_management; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.sales_management TO service_role;


--
-- Name: TABLE transaction_balance_management; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.transaction_balance_management TO service_role;


--
-- Name: TABLE customer_balance_management; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.customer_balance_management TO service_role;


--
-- Name: TABLE customer_product_pricehist; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.customer_product_pricehist TO service_role;


--
-- Name: TABLE department; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.department TO anon;
GRANT ALL ON TABLE public.department TO authenticated;
GRANT ALL ON TABLE public.department TO service_role;


--
-- Name: TABLE department_active; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.department_active TO anon;
GRANT ALL ON TABLE public.department_active TO authenticated;
GRANT ALL ON TABLE public.department_active TO service_role;


--
-- Name: TABLE employee_active; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.employee_active TO service_role;


--
-- Name: TABLE employee_form_config; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.employee_form_config TO service_role;


--
-- Name: TABLE jobhistory; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.jobhistory TO service_role;


--
-- Name: TABLE employee_form_current_assignments; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.employee_form_current_assignments TO service_role;


--
-- Name: TABLE employee_form_departments; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.employee_form_departments TO service_role;


--
-- Name: TABLE job; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.job TO anon;
GRANT ALL ON TABLE public.job TO authenticated;
GRANT ALL ON TABLE public.job TO service_role;


--
-- Name: TABLE employee_form_jobs; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.employee_form_jobs TO service_role;


--
-- Name: TABLE employee_job_history_management; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.employee_job_history_management TO service_role;


--
-- Name: TABLE employee_management; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.employee_management TO service_role;


--
-- Name: TABLE hr_display_codes; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.hr_display_codes TO service_role;


--
-- Name: TABLE job_active; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.job_active TO anon;
GRANT ALL ON TABLE public.job_active TO authenticated;
GRANT ALL ON TABLE public.job_active TO service_role;


--
-- Name: TABLE job_management; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.job_management TO service_role;


--
-- Name: TABLE jobhistory_active; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.jobhistory_active TO authenticated;
GRANT ALL ON TABLE public.jobhistory_active TO service_role;


--
-- Name: TABLE module; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.module TO anon;
GRANT ALL ON TABLE public.module TO authenticated;
GRANT ALL ON TABLE public.module TO service_role;


--
-- Name: SEQUENCE module_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.module_id_seq TO anon;
GRANT ALL ON SEQUENCE public.module_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.module_id_seq TO service_role;


--
-- Name: TABLE password_reset_token; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.password_reset_token TO anon;
GRANT ALL ON TABLE public.password_reset_token TO authenticated;
GRANT ALL ON TABLE public.password_reset_token TO service_role;


--
-- Name: SEQUENCE password_reset_token_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.password_reset_token_id_seq TO anon;
GRANT ALL ON SEQUENCE public.password_reset_token_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.password_reset_token_id_seq TO service_role;


--
-- Name: TABLE pay_terms; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.pay_terms TO anon;
GRANT ALL ON TABLE public.pay_terms TO authenticated;
GRANT ALL ON TABLE public.pay_terms TO service_role;


--
-- Name: TABLE payment_active; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.payment_active TO anon;
GRANT ALL ON TABLE public.payment_active TO authenticated;
GRANT ALL ON TABLE public.payment_active TO service_role;


--
-- Name: TABLE payment_management; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.payment_management TO service_role;


--
-- Name: TABLE pricehist; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.pricehist TO service_role;


--
-- Name: TABLE pricehist_active; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.pricehist_active TO anon;
GRANT ALL ON TABLE public.pricehist_active TO authenticated;
GRANT ALL ON TABLE public.pricehist_active TO service_role;


--
-- Name: TABLE product; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.product TO anon;
GRANT ALL ON TABLE public.product TO service_role;


--
-- Name: COLUMN product.prod_code; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(prod_code),INSERT(prod_code) ON TABLE public.product TO authenticated;


--
-- Name: COLUMN product.description; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(description),INSERT(description),UPDATE(description) ON TABLE public.product TO authenticated;


--
-- Name: COLUMN product.unit; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(unit),INSERT(unit),UPDATE(unit) ON TABLE public.product TO authenticated;


--
-- Name: COLUMN product.status; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(status) ON TABLE public.product TO authenticated;


--
-- Name: TABLE product_active; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.product_active TO anon;
GRANT ALL ON TABLE public.product_active TO authenticated;
GRANT ALL ON TABLE public.product_active TO service_role;


--
-- Name: TABLE profiles; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.profiles TO service_role;
GRANT SELECT ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.first_name; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(first_name) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.last_name; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(last_name) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.email; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(email) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.role; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(role) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.is_blocked; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(is_blocked) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.empno; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(empno) ON TABLE public.profiles TO authenticated;


--
-- Name: TABLE registration_password_setup_sessions; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.registration_password_setup_sessions TO service_role;


--
-- Name: TABLE rights; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.rights TO anon;
GRANT ALL ON TABLE public.rights TO authenticated;
GRANT ALL ON TABLE public.rights TO service_role;


--
-- Name: SEQUENCE rights_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.rights_id_seq TO anon;
GRANT ALL ON SEQUENCE public.rights_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.rights_id_seq TO service_role;


--
-- Name: TABLE role; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.role TO anon;
GRANT ALL ON TABLE public.role TO authenticated;
GRANT ALL ON TABLE public.role TO service_role;


--
-- Name: SEQUENCE role_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.role_id_seq TO anon;
GRANT ALL ON SEQUENCE public.role_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.role_id_seq TO service_role;


--
-- Name: TABLE s2_dba05_demo_state; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.s2_dba05_demo_state TO anon;
GRANT ALL ON TABLE public.s2_dba05_demo_state TO authenticated;
GRANT ALL ON TABLE public.s2_dba05_demo_state TO service_role;


--
-- Name: TABLE sales_active; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.sales_active TO anon;
GRANT ALL ON TABLE public.sales_active TO authenticated;
GRANT ALL ON TABLE public.sales_active TO service_role;


--
-- Name: TABLE sales_detail_management; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.sales_detail_management TO service_role;


--
-- Name: TABLE salesdetail_active; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.salesdetail_active TO anon;
GRANT ALL ON TABLE public.salesdetail_active TO authenticated;
GRANT ALL ON TABLE public.salesdetail_active TO service_role;


--
-- Name: TABLE unit_of_measure; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.unit_of_measure TO anon;
GRANT ALL ON TABLE public.unit_of_measure TO authenticated;
GRANT ALL ON TABLE public.unit_of_measure TO service_role;


--
-- Name: TABLE user_permission; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.user_permission TO anon;
GRANT ALL ON TABLE public.user_permission TO authenticated;
GRANT ALL ON TABLE public.user_permission TO service_role;


--
-- Name: TABLE user_registration_requests; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.user_registration_requests TO service_role;


--
-- Name: TABLE user_rights; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.user_rights TO service_role;
GRANT SELECT ON TABLE public.user_rights TO authenticated;


--
-- Name: TABLE v_customer_active; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_customer_active TO anon;
GRANT ALL ON TABLE public.v_customer_active TO authenticated;
GRANT ALL ON TABLE public.v_customer_active TO service_role;


--
-- Name: TABLE v_customer_admin; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_customer_admin TO anon;
GRANT ALL ON TABLE public.v_customer_admin TO authenticated;
GRANT ALL ON TABLE public.v_customer_admin TO service_role;


--
-- Name: TABLE v_customer_status_counts; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_customer_status_counts TO anon;
GRANT ALL ON TABLE public.v_customer_status_counts TO authenticated;
GRANT ALL ON TABLE public.v_customer_status_counts TO service_role;


--
-- Name: TABLE v_customer_user; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_customer_user TO anon;
GRANT ALL ON TABLE public.v_customer_user TO authenticated;
GRANT ALL ON TABLE public.v_customer_user TO service_role;


--
-- Name: TABLE v_employee_current_admin; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_employee_current_admin TO anon;
GRANT ALL ON TABLE public.v_employee_current_admin TO authenticated;
GRANT ALL ON TABLE public.v_employee_current_admin TO service_role;


--
-- Name: TABLE v_employee_current_user; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_employee_current_user TO anon;
GRANT ALL ON TABLE public.v_employee_current_user TO authenticated;
GRANT ALL ON TABLE public.v_employee_current_user TO service_role;


--
-- Name: TABLE v_pricehist_admin; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_pricehist_admin TO anon;
GRANT ALL ON TABLE public.v_pricehist_admin TO authenticated;
GRANT ALL ON TABLE public.v_pricehist_admin TO service_role;


--
-- Name: TABLE v_pricehist_user; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_pricehist_user TO anon;
GRANT ALL ON TABLE public.v_pricehist_user TO authenticated;
GRANT ALL ON TABLE public.v_pricehist_user TO service_role;


--
-- Name: TABLE v_product_active; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_product_active TO anon;
GRANT ALL ON TABLE public.v_product_active TO authenticated;
GRANT ALL ON TABLE public.v_product_active TO service_role;


--
-- Name: TABLE v_product_admin; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_product_admin TO anon;
GRANT ALL ON TABLE public.v_product_admin TO authenticated;
GRANT ALL ON TABLE public.v_product_admin TO service_role;


--
-- Name: TABLE v_product_current_price; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_product_current_price TO anon;
GRANT ALL ON TABLE public.v_product_current_price TO authenticated;
GRANT ALL ON TABLE public.v_product_current_price TO service_role;


--
-- Name: TABLE v_product_status_counts; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_product_status_counts TO anon;
GRANT ALL ON TABLE public.v_product_status_counts TO authenticated;
GRANT ALL ON TABLE public.v_product_status_counts TO service_role;


--
-- Name: TABLE v_product_user; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_product_user TO anon;
GRANT ALL ON TABLE public.v_product_user TO authenticated;
GRANT ALL ON TABLE public.v_product_user TO service_role;


--
-- Name: TABLE v_rights_counts_by_module; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_rights_counts_by_module TO anon;
GRANT ALL ON TABLE public.v_rights_counts_by_module TO authenticated;
GRANT ALL ON TABLE public.v_rights_counts_by_module TO service_role;


--
-- Name: TABLE v_saleline; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_saleline TO anon;
GRANT ALL ON TABLE public.v_saleline TO authenticated;
GRANT ALL ON TABLE public.v_saleline TO service_role;


--
-- Name: TABLE v_user_effective_rights; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.v_user_effective_rights TO anon;
GRANT ALL ON TABLE public.v_user_effective_rights TO authenticated;
GRANT ALL ON TABLE public.v_user_effective_rights TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO service_role;


--
-- PostgreSQL database dump complete
--
