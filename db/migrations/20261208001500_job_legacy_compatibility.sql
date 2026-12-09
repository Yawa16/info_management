DO $$
DECLARE
  has_legacy_columns boolean;
  has_modern_columns boolean;
BEGIN
  SELECT
    EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'jobcode'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'jobdesc'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'is_deleted'
    ),
    EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'job_code'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'job_desc'
    ) AND EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'status'
    )
  INTO has_legacy_columns, has_modern_columns;

  IF has_legacy_columns THEN
    EXECUTE 'CREATE OR REPLACE VIEW public.job_management WITH (security_invoker = true) AS
      SELECT jobcode AS job_code, jobdesc AS job_desc,
             CASE WHEN is_deleted THEN ''Inactive'' ELSE ''Active'' END AS status,
             stamp
      FROM public.job';
  ELSIF has_modern_columns THEN
    EXECUTE 'CREATE OR REPLACE VIEW public.job_management WITH (security_invoker = true) AS
      SELECT job_code, job_desc, status, stamp FROM public.job';
  ELSE
    RAISE EXCEPTION 'Unsupported public.job schema; expected legacy or normalized Job columns.';
  END IF;
END;
$$;

ALTER VIEW public.job_management OWNER TO postgres;
REVOKE ALL ON public.job_management FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.job_management TO service_role;

CREATE OR REPLACE FUNCTION public.save_job_form(
  p_actor_id uuid,
  p_job_code text,
  p_job_desc text,
  p_is_edit boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  job_code_value text;
  required_right text;
  has_legacy_columns boolean;
BEGIN
  SELECT role INTO actor_role FROM public.profiles
  WHERE id = p_actor_id AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid job action actor.';
  END IF;
  IF p_is_edit IS NULL THEN
    RAISE EXCEPTION 'Invalid job action.';
  END IF;

  job_code_value := upper(btrim(coalesce(p_job_code, '')));
  IF length(job_code_value) NOT BETWEEN 1 AND 10
    OR job_code_value !~ '^[A-Z0-9][A-Z0-9_-]*$'
    OR p_job_desc IS NULL OR length(btrim(p_job_desc)) NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'Invalid job fields.';
  END IF;

  required_right := CASE WHEN p_is_edit THEN 'HR_JOB_EDIT' ELSE 'HR_JOB_ADD' END;
  IF actor_role = 'user' AND NOT EXISTS (
    SELECT 1 FROM public.user_rights user_right
    JOIN public.rights right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id AND right_row.code = required_right
  ) THEN
    RAISE EXCEPTION 'Job permission required.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'jobcode'
  ) INTO has_legacy_columns;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF has_legacy_columns THEN
    IF p_is_edit THEN
      UPDATE public.job SET jobdesc = btrim(p_job_desc)
      WHERE jobcode = job_code_value AND NOT is_deleted;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Job not found or inactive.';
      END IF;
    ELSE
      INSERT INTO public.job (jobcode, jobdesc, is_deleted)
      VALUES (job_code_value, btrim(p_job_desc), false);
    END IF;
  ELSIF p_is_edit THEN
    UPDATE public.job SET job_desc = btrim(p_job_desc)
    WHERE job_code = job_code_value AND status = 'Active';
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Job not found or inactive.';
    END IF;
  ELSE
    INSERT INTO public.job (job_code, job_desc, status)
    VALUES (job_code_value, btrim(p_job_desc), 'Active');
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.change_job_status(
  p_actor_id uuid,
  p_job_code text,
  p_operation text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  actor_role text;
  has_legacy_columns boolean;
BEGIN
  SELECT role INTO actor_role FROM public.profiles
  WHERE id = p_actor_id AND NOT is_blocked
    AND approval_status IN ('active', 'approved');
  IF actor_role IS NULL OR actor_role NOT IN ('user', 'admin', 'superadmin') THEN
    RAISE EXCEPTION 'Invalid job action actor.';
  END IF;
  IF p_job_code IS NULL OR length(btrim(p_job_code)) NOT BETWEEN 1 AND 10
    OR upper(btrim(p_job_code)) !~ '^[A-Z0-9][A-Z0-9_-]*$'
    OR p_operation IS NULL OR p_operation NOT IN ('delete', 'restore') THEN
    RAISE EXCEPTION 'Invalid job status action.';
  END IF;
  IF p_operation = 'restore' AND actor_role NOT IN ('admin', 'superadmin') THEN
    RAISE EXCEPTION 'Only managers can restore jobs.';
  END IF;
  IF p_operation = 'delete' AND actor_role = 'user' AND NOT EXISTS (
    SELECT 1 FROM public.user_rights user_right
    JOIN public.rights right_row ON right_row.id = user_right.right_id
    WHERE user_right.user_id = p_actor_id AND right_row.code = 'HR_JOB_DELETE'
  ) THEN
    RAISE EXCEPTION 'Job delete permission required.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'job' AND column_name = 'jobcode'
  ) INTO has_legacy_columns;

  PERFORM set_config('app.current_user', p_actor_id::text, true);
  IF has_legacy_columns THEN
    UPDATE public.job
    SET is_deleted = (p_operation = 'delete')
    WHERE jobcode = upper(btrim(p_job_code))
      AND is_deleted = (p_operation = 'restore');
  ELSE
    UPDATE public.job
    SET status = CASE WHEN p_operation = 'delete' THEN 'Inactive' ELSE 'Active' END
    WHERE job_code = upper(btrim(p_job_code))
      AND status = CASE WHEN p_operation = 'delete' THEN 'Active' ELSE 'Inactive' END;
  END IF;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Job not found or status already changed.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.save_job_form(uuid, text, text, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_job_form(uuid, text, text, boolean) TO service_role;
REVOKE ALL ON FUNCTION public.change_job_status(uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.change_job_status(uuid, text, text) TO service_role;

NOTIFY pgrst, 'reload schema';
