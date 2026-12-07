BEGIN;

DO $$
DECLARE
  product_code text;
  product_column text;
  effective_column text;
  price_column text;
  has_status boolean;
  has_is_deleted boolean;
  has_stamp boolean;
  older_date date;
  zero_date date;
  days_back integer;
  dates_available boolean;
  column_list text;
  value_list text;
  current_price numeric;
  null_date_rejected boolean := false;
BEGIN
  IF to_regprocedure('public.get_current_product_price(text,date)') IS NULL THEN
    RAISE EXCEPTION 'get_current_product_price RPC is missing.';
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
  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'status'
  ) INTO has_status;
  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'is_deleted'
  ) INTO has_is_deleted;
  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pricehist' AND column_name = 'stamp'
  ) INTO has_stamp;

  SELECT prod_code INTO product_code
  FROM public.product
  WHERE status = 'Active' AND prod_code ~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$'
  LIMIT 1;
  IF product_code IS NULL THEN
    RAISE EXCEPTION 'Test requires an active Product with a valid product code.';
  END IF;

  BEGIN
    PERFORM public.get_current_product_price(product_code, NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM = 'Invalid as-of date.' THEN
      null_date_rejected := true;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT null_date_rejected THEN
    RAISE EXCEPTION 'Expected NULL as-of date to be rejected.';
  END IF;

  FOR days_back IN 1..3650 LOOP
    older_date := current_date - days_back;
    zero_date := older_date + 1;
    EXECUTE format(
      'SELECT NOT EXISTS (
         SELECT 1 FROM public.pricehist
         WHERE %I = $1 AND %I IN ($2, $3)
       )',
      product_column, effective_column
    ) INTO dates_available USING product_code, older_date, zero_date;
    EXIT WHEN dates_available;
  END LOOP;
  IF NOT dates_available THEN
    RAISE EXCEPTION 'Test could not find two consecutive unused price dates.';
  END IF;

  column_list := format('%I, %I, %I', product_column, effective_column, price_column);
  value_list := '$1, $2, $3';
  IF has_status THEN
    column_list := column_list || ', status';
    value_list := value_list || ', ''Active''';
  END IF;
  IF has_is_deleted THEN
    column_list := column_list || ', is_deleted';
    value_list := value_list || ', false';
  END IF;
  IF has_stamp THEN
    column_list := column_list || ', stamp';
    value_list := value_list || ', ''CURRENT_PRICE_TEST''';
  END IF;

  EXECUTE format(
    'INSERT INTO public.pricehist (%s) VALUES (%s)',
    column_list, value_list
  ) USING product_code, older_date, 12.50;
  EXECUTE format(
    'INSERT INTO public.pricehist (%s) VALUES (%s)',
    column_list, value_list
  ) USING product_code, zero_date, 0;

  SELECT public.get_current_product_price(product_code, zero_date)
  INTO current_price;
  IF current_price IS DISTINCT FROM 12.50 THEN
    RAISE EXCEPTION 'Expected the prior positive price when the latest price is zero; got %.', current_price;
  END IF;
END;
$$;

ROLLBACK;
