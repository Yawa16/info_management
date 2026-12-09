-- Exclude zero-value rows from current Product price lookup on deployed databases.
CREATE OR REPLACE FUNCTION public.get_current_product_price(
  p_prod_code text,
  p_as_of_date date DEFAULT CURRENT_DATE
)
RETURNS numeric
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  product_column text;
  effective_column text;
  price_column text;
  current_price numeric;
BEGIN
  IF p_prod_code IS NULL OR p_prod_code !~ '^(P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$' THEN
    RAISE EXCEPTION 'Invalid product code.';
  END IF;
  IF p_as_of_date IS NULL THEN
    RAISE EXCEPTION 'Invalid as-of date.';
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
$$;

REVOKE ALL ON FUNCTION public.get_current_product_price(text, date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_current_product_price(text, date) TO service_role;
NOTIFY pgrst, 'reload schema';
