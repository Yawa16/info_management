DO $$
BEGIN
  IF to_regclass('public.department') IS NULL THEN
    RAISE EXCEPTION 'The Production Department table is required.';
  END IF;
END;
$$;

ALTER TABLE public.department ENABLE ROW LEVEL SECURITY;
