-- Retain the existing authorization and schema-compatibility checks, removing
-- only the guards that prohibited future effective dates.
DO $$
DECLARE
  function_definition text;
  updated_definition text;
BEGIN
  function_definition := pg_get_functiondef(
    'public.add_product_price(uuid,text,date,numeric)'::regprocedure
  );
  updated_definition := replace(
    function_definition,
    'IF p_eff_date IS NULL OR p_eff_date > CURRENT_DATE THEN',
    'IF p_eff_date IS NULL THEN'
  );
  IF updated_definition = function_definition THEN
    RAISE EXCEPTION 'Could not update add_product_price future-date validation.';
  END IF;
  EXECUTE updated_definition;

  function_definition := pg_get_functiondef(
    'public.edit_product_price(uuid,text,date,date,numeric)'::regprocedure
  );
  updated_definition := regexp_replace(
    function_definition,
    'IF p_original_eff_date IS NULL OR p_eff_date IS NULL[[:space:]]+OR p_original_eff_date > CURRENT_DATE OR p_eff_date > CURRENT_DATE THEN',
    'IF p_original_eff_date IS NULL OR p_eff_date IS NULL THEN'
  );
  IF updated_definition = function_definition THEN
    RAISE EXCEPTION 'Could not update edit_product_price future-date validation.';
  END IF;
  EXECUTE updated_definition;

  function_definition := pg_get_functiondef(
    'public.delete_product_price(uuid,text,date)'::regprocedure
  );
  updated_definition := replace(
    function_definition,
    'IF p_eff_date IS NULL OR p_eff_date > CURRENT_DATE THEN',
    'IF p_eff_date IS NULL THEN'
  );
  IF updated_definition = function_definition THEN
    RAISE EXCEPTION 'Could not update delete_product_price future-date validation.';
  END IF;
  EXECUTE updated_definition;
END;
$$;

REVOKE ALL ON FUNCTION public.add_product_price(uuid, text, date, numeric)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.add_product_price(uuid, text, date, numeric)
  TO service_role;
REVOKE ALL ON FUNCTION public.edit_product_price(uuid, text, date, date, numeric)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.edit_product_price(uuid, text, date, date, numeric)
  TO service_role;
REVOKE ALL ON FUNCTION public.delete_product_price(uuid, text, date)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.delete_product_price(uuid, text, date)
  TO service_role;

NOTIFY pgrst, 'reload schema';
