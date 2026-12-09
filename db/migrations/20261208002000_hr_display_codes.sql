CREATE TABLE public.hr_display_codes (
  entity text NOT NULL CHECK (entity IN ('employee', 'job', 'department')),
  source_code text NOT NULL,
  display_code text NOT NULL,
  PRIMARY KEY (entity, source_code),
  UNIQUE (entity, display_code)
);

ALTER TABLE public.hr_display_codes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.hr_display_codes FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.hr_display_codes TO service_role;

CREATE FUNCTION public.assign_hr_display_code()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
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

DO $$
DECLARE
  employee_code_column text;
  job_code_column text;
  department_code_column text;
BEGIN
  IF to_regclass('public.employee') IS NULL
    OR to_regclass('public.job') IS NULL
    OR to_regclass('public.department') IS NULL THEN
    RAISE EXCEPTION 'Employee, Job, and Department tables are required.';
  END IF;

  SELECT CASE
    WHEN EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'emp_no'
    ) THEN 'emp_no'
    WHEN EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'employee' AND column_name = 'empno'
    ) THEN 'empno'
  END INTO employee_code_column;
  SELECT CASE
    WHEN EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'job_code'
    ) THEN 'job_code'
    WHEN EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'jobcode'
    ) THEN 'jobcode'
  END INTO job_code_column;
  SELECT CASE
    WHEN EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'department' AND column_name = 'dept_code'
    ) THEN 'dept_code'
    WHEN EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'department' AND column_name = 'deptcode'
    ) THEN 'deptcode'
  END INTO department_code_column;

  IF employee_code_column IS NULL OR job_code_column IS NULL OR department_code_column IS NULL THEN
    RAISE EXCEPTION 'Unsupported Employee, Job, or Department code columns.';
  END IF;

  EXECUTE format(
    'INSERT INTO public.hr_display_codes (entity, source_code, display_code)
     SELECT ''employee'', source_code,
            ''E-'' || lpad(display_number::text, greatest(3, length(display_number::text)), ''0'')
     FROM (
       SELECT %I::text AS source_code,
              row_number() OVER (ORDER BY %I)::bigint AS display_number
       FROM public.employee
     ) AS existing
     WHERE source_code IS NOT NULL
     ON CONFLICT (entity, source_code) DO NOTHING',
    employee_code_column, employee_code_column
  );
  EXECUTE format(
    'INSERT INTO public.hr_display_codes (entity, source_code, display_code)
     SELECT ''job'', source_code,
            ''J-'' || lpad(display_number::text, greatest(3, length(display_number::text)), ''0'')
     FROM (
       SELECT %I::text AS source_code,
              row_number() OVER (ORDER BY %I)::bigint AS display_number
       FROM public.job
     ) AS existing
     WHERE source_code IS NOT NULL
     ON CONFLICT (entity, source_code) DO NOTHING',
    job_code_column, job_code_column
  );
  EXECUTE format(
    'INSERT INTO public.hr_display_codes (entity, source_code, display_code)
     SELECT ''department'', source_code,
            ''D-'' || lpad(display_number::text, greatest(3, length(display_number::text)), ''0'')
     FROM (
       SELECT %I::text AS source_code,
              row_number() OVER (ORDER BY %I)::bigint AS display_number
       FROM public.department
     ) AS existing
     WHERE source_code IS NOT NULL
     ON CONFLICT (entity, source_code) DO NOTHING',
    department_code_column, department_code_column
  );
END;
$$;

DROP TRIGGER IF EXISTS employee_display_code_ai ON public.employee;
CREATE TRIGGER employee_display_code_ai
AFTER INSERT ON public.employee
FOR EACH ROW EXECUTE FUNCTION public.assign_hr_display_code();

DROP TRIGGER IF EXISTS job_display_code_ai ON public.job;
CREATE TRIGGER job_display_code_ai
AFTER INSERT ON public.job
FOR EACH ROW EXECUTE FUNCTION public.assign_hr_display_code();

DROP TRIGGER IF EXISTS department_display_code_ai ON public.department;
CREATE TRIGGER department_display_code_ai
AFTER INSERT ON public.department
FOR EACH ROW EXECUTE FUNCTION public.assign_hr_display_code();

NOTIFY pgrst, 'reload schema';
