INSERT INTO public.rights (
  code,
  module_id,
  action,
  label,
  sort_order,
  stamp
)
SELECT 'HR_JOB_HISTORY_EDIT',
       module.id,
       'EDIT',
       'Edit Job History',
       12,
       'CREATED system 2026-12-09 11:55 AM'
FROM public.module AS module
WHERE module.code = 'HUMAN_RESOURCES'
ON CONFLICT (code) DO NOTHING;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM public.rights AS right_row
    JOIN public.module AS module ON module.id = right_row.module_id
    WHERE right_row.code = 'HR_JOB_HISTORY_EDIT'
      AND module.code = 'HUMAN_RESOURCES'
      AND right_row.action = 'EDIT'
      AND right_row.label = 'Edit Job History'
      AND right_row.sort_order = 12
  ) THEN
    RAISE EXCEPTION 'The Edit Job History permission catalog entry is missing or incorrect.';
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
