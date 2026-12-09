-- Run after the Employee Job History migrations on an approved test database.
-- This catalog-only check makes no persistent changes.
BEGIN;

DO $$
DECLARE
  history_rls_enabled boolean;
  history_view_is_invoker boolean;
  assignment_view_is_invoker boolean;
  job_history_right_count integer;
BEGIN
  SELECT relrowsecurity
  INTO history_rls_enabled
  FROM pg_class
  WHERE oid = 'public.jobhistory'::regclass;

  IF history_rls_enabled IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Row Level Security must remain enabled on JobHistory.';
  END IF;

  SELECT 'security_invoker=true' = ANY(coalesce(reloptions, ARRAY[]::text[]))
  INTO history_view_is_invoker
  FROM pg_class
  WHERE oid = 'public.employee_job_history_management'::regclass;

  SELECT 'security_invoker=true' = ANY(coalesce(reloptions, ARRAY[]::text[]))
  INTO assignment_view_is_invoker
  FROM pg_class
  WHERE oid = 'public.employee_form_current_assignments'::regclass;

  IF history_view_is_invoker IS DISTINCT FROM true
    OR assignment_view_is_invoker IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Employee Job History views must preserve underlying RLS.';
  END IF;

  IF has_table_privilege('anon', 'public.jobhistory', 'SELECT')
    OR has_table_privilege('authenticated', 'public.jobhistory', 'SELECT')
    OR has_table_privilege('anon', 'public.employee_job_history_management', 'SELECT')
    OR has_table_privilege('authenticated', 'public.employee_job_history_management', 'SELECT')
    OR has_table_privilege('anon', 'public.employee_form_current_assignments', 'SELECT')
    OR has_table_privilege('authenticated', 'public.employee_form_current_assignments', 'SELECT') THEN
    RAISE EXCEPTION 'Unauthenticated or authenticated API roles must not read Job History or salary views directly.';
  END IF;

  IF NOT has_table_privilege(
    'service_role',
    'public.employee_job_history_management',
    'SELECT'
  ) OR NOT has_table_privilege(
    'service_role',
    'public.employee_form_current_assignments',
    'SELECT'
  ) THEN
    RAISE EXCEPTION 'The guarded server role must retain access to Employee Job History views.';
  END IF;

  IF has_function_privilege(
    'anon',
    'public.manage_employee_job_history(uuid,text,text,text,date,text,text,date,numeric)',
    'EXECUTE'
  ) OR has_function_privilege(
    'authenticated',
    'public.manage_employee_job_history(uuid,text,text,text,date,text,text,date,numeric)',
    'EXECUTE'
  ) OR NOT has_function_privilege(
    'service_role',
    'public.manage_employee_job_history(uuid,text,text,text,date,text,text,date,numeric)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Unexpected Employee Job History RPC privileges.';
  END IF;

  SELECT count(DISTINCT code)
  INTO job_history_right_count
  FROM public.rights
  WHERE code IN (
    'HR_JOB_HISTORY_VIEW',
    'HR_JOB_HISTORY_ADD',
    'HR_JOB_HISTORY_EDIT',
    'HR_JOB_HISTORY_DELETE'
  );

  IF job_history_right_count <> 4 THEN
    RAISE EXCEPTION 'View, Add, Edit, and Delete Job History rights must remain separate.';
  END IF;
END;
$$;

ROLLBACK;
