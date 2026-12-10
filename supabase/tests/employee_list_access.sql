DO $$
BEGIN
  IF NOT (
    SELECT relrowsecurity
    FROM pg_class
    WHERE oid = 'public.employee'::regclass
  ) THEN
    RAISE EXCEPTION 'Employee RLS is disabled.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'employee'
  ) THEN
    RAISE EXCEPTION 'Employee direct-access policies require review.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.rights
    WHERE code = 'HR_EMPLOYEE_READ'
      AND status = 'Active'
  ) THEN
    RAISE EXCEPTION 'Active Employee Read right is missing.';
  END IF;

  IF to_regclass('public.employee_management') IS NULL
    OR NOT has_table_privilege('service_role', 'public.employee_management', 'SELECT')
    OR has_table_privilege('anon', 'public.employee_management', 'SELECT')
    OR has_table_privilege('authenticated', 'public.employee_management', 'SELECT') THEN
    RAISE EXCEPTION 'Employee list view has unexpected access grants.';
  END IF;
END;
$$;
