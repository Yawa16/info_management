ALTER TABLE public.employee ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
  has_legacy_columns boolean;
  has_normalized_columns boolean;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.module WHERE code = 'HUMAN_RESOURCES'
  ) THEN
    RAISE EXCEPTION 'Human Resources module is missing.';
  END IF;

  SELECT
    EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'empno'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'lastname'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'firstname'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'birthdate'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'hiredate'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'sepdate'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'is_deleted'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'gender'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'stamp'
    ),
    EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'emp_no'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'last_name'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'first_name'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'birth_date'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'hire_date'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'sep_date'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'status'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'gender'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'stamp'
    )
  INTO has_legacy_columns, has_normalized_columns;

  IF has_legacy_columns THEN
    EXECUTE 'CREATE OR REPLACE VIEW public.employee_management
      WITH (security_invoker = true) AS
      SELECT empno AS emp_no,
             lastname AS last_name,
             firstname AS first_name,
             gender,
             birthdate AS birth_date,
             hiredate AS hire_date,
             sepdate AS sep_date,
             CASE WHEN is_deleted THEN ''Inactive'' ELSE ''Active'' END AS status,
             stamp
      FROM public.employee';
  ELSIF has_normalized_columns THEN
    EXECUTE 'CREATE OR REPLACE VIEW public.employee_management
      WITH (security_invoker = true) AS
      SELECT emp_no, last_name, first_name, gender, birth_date, hire_date,
             sep_date, status, stamp
      FROM public.employee';
  ELSE
    RAISE EXCEPTION 'Unsupported public.employee schema; expected legacy or normalized Employee columns.';
  END IF;
END;
$$;

ALTER VIEW public.employee_management OWNER TO postgres;
REVOKE ALL ON public.employee_management FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.employee_management TO service_role;

INSERT INTO public.rights (code, module_id, action, label, sort_order)
SELECT
  'HR_EMPLOYEE_READ',
  module.id,
  'READ',
  'View Employees',
  (SELECT coalesce(max(right_row.sort_order), 0) + 1
   FROM public.rights AS right_row
   WHERE right_row.module_id = module.id)
FROM public.module AS module
WHERE module.code = 'HUMAN_RESOURCES'
ON CONFLICT (code) DO NOTHING;

NOTIFY pgrst, 'reload schema';
