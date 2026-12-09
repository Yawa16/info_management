DO $$
BEGIN
  IF to_regclass('public.jobhistory') IS NULL
    OR to_regclass('public.employee_job_history_management') IS NULL
    OR to_regclass('public.employee_form_current_assignments') IS NULL THEN
    RAISE EXCEPTION
      'JobHistory and Employee assignment views are required before restricting Job History access.';
  END IF;
END;
$$;

ALTER TABLE public.jobhistory ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.jobhistory FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.employee_job_history_management FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.employee_job_history_management TO service_role;
REVOKE ALL ON TABLE public.employee_form_current_assignments FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.employee_form_current_assignments TO service_role;

NOTIFY pgrst, 'reload schema';
