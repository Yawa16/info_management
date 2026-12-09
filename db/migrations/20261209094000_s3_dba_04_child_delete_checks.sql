ALTER TABLE public.employee ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.department ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.job ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.jobhistory ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.s3_dba04_effective_status(p_row JSONB)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
PARALLEL SAFE
SET search_path = pg_catalog
AS $$
    SELECT upper(COALESCE(
        NULLIF(p_row ->> 'status', ''),
        CASE
            WHEN COALESCE((p_row ->> 'is_deleted')::BOOLEAN, FALSE)
                THEN 'INACTIVE'
            ELSE 'ACTIVE'
        END
    ));
$$;

CREATE OR REPLACE FUNCTION public.s3_dba04_guard_active_jobhistory()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    old_row JSONB := to_jsonb(OLD);
    new_row JSONB := to_jsonb(NEW);
    parent_key TEXT;
    active_count BIGINT;
BEGIN
    IF public.s3_dba04_effective_status(old_row) <> 'ACTIVE'
       OR public.s3_dba04_effective_status(new_row) <> 'INACTIVE' THEN
        RETURN NEW;
    END IF;

    IF TG_TABLE_NAME = 'department' THEN
        parent_key := COALESCE(old_row ->> 'deptcode', old_row ->> 'dept_code', old_row ->> 'deptCode');

        SELECT COUNT(*)
          INTO active_count
          FROM public.jobhistory AS history
         WHERE COALESCE(
                   to_jsonb(history) ->> 'deptcode',
                   to_jsonb(history) ->> 'dept_code',
                   to_jsonb(history) ->> 'deptCode'
               ) = parent_key
           AND public.s3_dba04_effective_status(to_jsonb(history)) = 'ACTIVE';
    ELSIF TG_TABLE_NAME = 'job' THEN
        parent_key := COALESCE(old_row ->> 'jobcode', old_row ->> 'job_code', old_row ->> 'jobCode');

        SELECT COUNT(*)
          INTO active_count
          FROM public.jobhistory AS history
         WHERE COALESCE(
                   to_jsonb(history) ->> 'jobcode',
                   to_jsonb(history) ->> 'job_code',
                   to_jsonb(history) ->> 'jobCode'
               ) = parent_key
           AND public.s3_dba04_effective_status(to_jsonb(history)) = 'ACTIVE';
    ELSE
        RAISE EXCEPTION 'Unsupported parent table for S3-DBA-04: %.', TG_TABLE_NAME;
    END IF;

    IF active_count > 0 THEN
        RAISE EXCEPTION USING
            ERRCODE = 'P0001',
            MESSAGE = format(
                'Cannot delete %s row: %s active related record(s) still exist.',
                TG_TABLE_NAME,
                active_count
            );
    END IF;

    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.s3_dba04_block_parent_physical_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
BEGIN
    RAISE EXCEPTION USING
        ERRCODE = 'P0001',
        MESSAGE = format(
            'Hard delete/truncate not allowed on %s. Use UPDATE ... SET is_deleted = true.',
            TG_TABLE_NAME
        );
END;
$$;

DROP TRIGGER IF EXISTS department_bu_check ON public.department;
CREATE TRIGGER department_bu_check
    BEFORE UPDATE ON public.department
    FOR EACH ROW EXECUTE FUNCTION public.s3_dba04_guard_active_jobhistory();

DROP TRIGGER IF EXISTS job_bu_check ON public.job;
CREATE TRIGGER job_bu_check
    BEFORE UPDATE ON public.job
    FOR EACH ROW EXECUTE FUNCTION public.s3_dba04_guard_active_jobhistory();

DROP TRIGGER IF EXISTS employee_bd_block ON public.employee;
CREATE TRIGGER employee_bd_block
    BEFORE DELETE ON public.employee
    FOR EACH ROW EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();
DROP TRIGGER IF EXISTS employee_bt_block ON public.employee;
CREATE TRIGGER employee_bt_block
    BEFORE TRUNCATE ON public.employee
    FOR EACH STATEMENT EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();

DROP TRIGGER IF EXISTS department_bd_block ON public.department;
CREATE TRIGGER department_bd_block
    BEFORE DELETE ON public.department
    FOR EACH ROW EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();
DROP TRIGGER IF EXISTS department_bt_block ON public.department;
CREATE TRIGGER department_bt_block
    BEFORE TRUNCATE ON public.department
    FOR EACH STATEMENT EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();

DROP TRIGGER IF EXISTS job_bd_block ON public.job;
CREATE TRIGGER job_bd_block
    BEFORE DELETE ON public.job
    FOR EACH ROW EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();
DROP TRIGGER IF EXISTS job_bt_block ON public.job;
CREATE TRIGGER job_bt_block
    BEFORE TRUNCATE ON public.job
    FOR EACH STATEMENT EXECUTE FUNCTION public.s3_dba04_block_parent_physical_delete();

REVOKE ALL ON FUNCTION public.s3_dba04_effective_status(JSONB) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.s3_dba04_guard_active_jobhistory() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.s3_dba04_block_parent_physical_delete() FROM PUBLIC;
