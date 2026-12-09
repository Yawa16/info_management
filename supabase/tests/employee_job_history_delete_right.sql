BEGIN;

DO $$
DECLARE
  right_count bigint;
  right_module text;
  right_action text;
  right_label text;
  right_sort_order smallint;
BEGIN
  SELECT count(*), max(module.code), max(right_row.action), max(right_row.label),
         max(right_row.sort_order)
  INTO right_count, right_module, right_action, right_label, right_sort_order
  FROM public.rights AS right_row
  JOIN public.module AS module ON module.id = right_row.module_id
  WHERE right_row.code = 'HR_JOB_HISTORY_DELETE';

  IF right_count <> 1
    OR right_module <> 'HUMAN_RESOURCES'
    OR right_action <> 'DELETE'
    OR right_label <> 'Delete Job History'
    OR right_sort_order <> 13 THEN
    RAISE EXCEPTION 'Delete Job History permission catalog entry is missing or incorrect.';
  END IF;
END;
$$;

ROLLBACK;
