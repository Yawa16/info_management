CREATE TABLE IF NOT EXISTS public.hr_display_codes (
    entity TEXT NOT NULL CHECK (entity IN ('employee', 'job', 'department')),
    source_code TEXT NOT NULL,
    display_code TEXT NOT NULL,
    CONSTRAINT hr_display_codes_pkey PRIMARY KEY (entity, source_code),
    CONSTRAINT hr_display_codes_entity_display_code_key UNIQUE (entity, display_code)
);

ALTER TABLE public.hr_display_codes OWNER TO postgres;
ALTER TABLE public.hr_display_codes ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
    ON public.hr_display_codes TO service_role;

CREATE OR REPLACE FUNCTION public.assign_hr_display_code()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO pg_catalog, public
AS $function$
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
$function$;

ALTER FUNCTION public.assign_hr_display_code() OWNER TO postgres;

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
