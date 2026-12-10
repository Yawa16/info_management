INSERT INTO public.rights (
  code,
  module_id,
  action,
  label,
  sort_order,
  stamp
)
SELECT 'HR_JOB_HISTORY_ADD',
       module.id,
       'ADD',
       'Add Job History',
       11,
       'CREATED system 2026-12-09 11:30 AM'
FROM public.module AS module
WHERE module.code = 'HUMAN_RESOURCES'
ON CONFLICT (code) DO NOTHING;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM public.rights AS right_row
    JOIN public.module AS module ON module.id = right_row.module_id
    WHERE right_row.code = 'HR_JOB_HISTORY_ADD'
      AND module.code = 'HUMAN_RESOURCES'
      AND right_row.action = 'ADD'
      AND right_row.label = 'Add Job History'
      AND right_row.sort_order = 11
  ) THEN
    RAISE EXCEPTION 'The Add Job History permission catalog entry is missing or incorrect.';
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
