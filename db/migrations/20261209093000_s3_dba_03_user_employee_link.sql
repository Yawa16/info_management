DO $$
DECLARE
    employee_key_column text;
    employee_key_type text;
BEGIN
    IF to_regclass('public.profiles') IS NULL
       OR to_regclass('public.employee') IS NULL THEN
        RAISE EXCEPTION 'The public.profiles and public.employee tables are required.';
    END IF;

    SELECT attribute.attname,
           pg_catalog.format_type(attribute.atttypid, attribute.atttypmod)
      INTO employee_key_column, employee_key_type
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
        RAISE EXCEPTION 'The employee table must have empno or emp_no as its primary key.';
    END IF;

    IF EXISTS (
        SELECT 1
          FROM information_schema.columns
         WHERE table_schema = 'public'
           AND table_name = 'profiles'
           AND column_name = 'empno'
    ) THEN
        RAISE EXCEPTION 'The profiles.empno column already exists; inspect the schema before applying this migration.';
    END IF;

    EXECUTE format(
        'ALTER TABLE public.profiles ADD COLUMN empno %s',
        employee_key_type
    );

    EXECUTE format(
        'ALTER TABLE public.profiles
           ADD CONSTRAINT profiles_empno_fkey
           FOREIGN KEY (empno)
           REFERENCES public.employee (%I)
           ON DELETE RESTRICT',
        employee_key_column
    );

    ALTER TABLE public.profiles
        ADD CONSTRAINT profiles_empno_key UNIQUE (empno);
END;
$$;

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

GRANT UPDATE (empno) ON TABLE public.profiles TO authenticated;

COMMENT ON COLUMN public.profiles.empno IS
    'Optional link to the employee record; NULL means no employee has been assigned.';
