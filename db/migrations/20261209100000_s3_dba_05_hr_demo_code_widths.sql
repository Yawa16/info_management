DO $$
DECLARE
    requested_column RECORD;
    actual_column TEXT;
    actual_type TEXT;
    actual_length INTEGER;
    has_widening BOOLEAN := FALSE;
    saved_view RECORD;
    view_option_clause TEXT;
    view_owner TEXT;
    grant_record RECORD;
    grant_target TEXT;
    grant_privileges TEXT;
    grant_sql TEXT;
    column_comment RECORD;
BEGIN
    FOR requested_column IN
        SELECT *
        FROM (VALUES
            ('jobhistory', 'deptcode', 'dept_code'),
            ('jobhistory', 'jobcode', 'job_code'),
            ('department', 'deptcode', 'dept_code'),
            ('job', 'jobcode', 'job_code')
        ) AS requested(table_name, legacy_column, canonical_column)
    LOOP
        SELECT column_info.column_name,
               column_info.data_type,
               column_info.character_maximum_length
          INTO actual_column, actual_type, actual_length
          FROM information_schema.columns AS column_info
         WHERE column_info.table_schema = 'public'
           AND column_info.table_name = requested_column.table_name
           AND column_info.column_name IN (
               requested_column.legacy_column,
               requested_column.canonical_column
           )
         ORDER BY CASE column_info.column_name
             WHEN requested_column.legacy_column THEN 1
             ELSE 2
         END
         LIMIT 1;

        IF actual_column IS NULL THEN
            RAISE EXCEPTION
                'S3-DBA-05 requires public.%.% or public.%.%.',
                requested_column.table_name,
                requested_column.legacy_column,
                requested_column.table_name,
                requested_column.canonical_column;
        END IF;

        IF actual_type NOT IN ('character varying', 'character', 'text') THEN
            RAISE EXCEPTION
                'S3-DBA-05 cannot safely widen public.%.% of type %.',
                requested_column.table_name,
                actual_column,
                actual_type;
        END IF;

        has_widening := has_widening
            OR (actual_length IS NOT NULL AND actual_length < 5);
    END LOOP;

    IF has_widening THEN
        IF EXISTS (
            WITH RECURSIVE target_columns AS (
                SELECT 'public.department'::regclass AS relation_id,
                       ARRAY['deptcode', 'dept_code']::TEXT[] AS column_names
                UNION ALL
                SELECT 'public.job'::regclass,
                       ARRAY['jobcode', 'job_code']::TEXT[]
                UNION ALL
                SELECT 'public.jobhistory'::regclass,
                       ARRAY['deptcode', 'dept_code', 'jobcode', 'job_code']::TEXT[]
            ),
            direct_views AS (
                SELECT DISTINCT dependent_view.oid AS view_id,
                       1 AS dependency_depth
                  FROM target_columns AS target
                  JOIN pg_attribute AS attribute
                    ON attribute.attrelid = target.relation_id
                   AND attribute.attname = ANY(target.column_names)
                   AND attribute.attnum > 0
                   AND NOT attribute.attisdropped
                  JOIN pg_depend AS dependency
                    ON dependency.refclassid = 'pg_class'::regclass
                   AND dependency.refobjid = target.relation_id
                   AND dependency.refobjsubid = attribute.attnum
                  JOIN pg_rewrite AS rewrite_rule
                    ON dependency.classid = 'pg_rewrite'::regclass
                   AND dependency.objid = rewrite_rule.oid
                  JOIN pg_class AS dependent_view
                    ON dependent_view.oid = rewrite_rule.ev_class
                   AND dependent_view.relkind = 'v'
            ),
            affected_views AS (
                SELECT view_id, dependency_depth
                  FROM direct_views
                UNION
                SELECT dependent_view.oid,
                       affected_view.dependency_depth + 1
                  FROM affected_views AS affected_view
                  JOIN pg_depend AS dependency
                    ON dependency.refclassid = 'pg_class'::regclass
                   AND dependency.refobjid = affected_view.view_id
                  JOIN pg_rewrite AS rewrite_rule
                    ON dependency.classid = 'pg_rewrite'::regclass
                   AND dependency.objid = rewrite_rule.oid
                  JOIN pg_class AS dependent_view
                    ON dependent_view.oid = rewrite_rule.ev_class
                   AND dependent_view.relkind = 'v'
                   AND dependent_view.oid <> affected_view.view_id
            )
            SELECT 1
              FROM affected_views AS affected_view
              JOIN pg_depend AS dependency
                ON dependency.refclassid = 'pg_class'::regclass
               AND dependency.refobjid = affected_view.view_id
              JOIN pg_rewrite AS rewrite_rule
                ON dependency.classid = 'pg_rewrite'::regclass
               AND dependency.objid = rewrite_rule.oid
              JOIN pg_class AS dependent_object
                ON dependent_object.oid = rewrite_rule.ev_class
               AND dependent_object.relkind <> 'v'
             LIMIT 1
        ) THEN
            RAISE EXCEPTION
                'S3-DBA-05 cannot widen HR code columns because non-view rewrite dependencies exist.';
        END IF;

        DROP TABLE IF EXISTS pg_temp.s3_dba05_saved_views;
        CREATE TEMP TABLE s3_dba05_saved_views ON COMMIT DROP AS
        WITH RECURSIVE target_columns AS (
            SELECT 'public.department'::regclass AS relation_id,
                   ARRAY['deptcode', 'dept_code']::TEXT[] AS column_names
            UNION ALL
            SELECT 'public.job'::regclass,
                   ARRAY['jobcode', 'job_code']::TEXT[]
            UNION ALL
            SELECT 'public.jobhistory'::regclass,
                   ARRAY['deptcode', 'dept_code', 'jobcode', 'job_code']::TEXT[]
        ),
        direct_views AS (
            SELECT DISTINCT dependent_view.oid AS view_id,
                   1 AS dependency_depth
              FROM target_columns AS target
              JOIN pg_attribute AS attribute
                ON attribute.attrelid = target.relation_id
               AND attribute.attname = ANY(target.column_names)
               AND attribute.attnum > 0
               AND NOT attribute.attisdropped
              JOIN pg_depend AS dependency
                ON dependency.refclassid = 'pg_class'::regclass
               AND dependency.refobjid = target.relation_id
               AND dependency.refobjsubid = attribute.attnum
              JOIN pg_rewrite AS rewrite_rule
                ON dependency.classid = 'pg_rewrite'::regclass
               AND dependency.objid = rewrite_rule.oid
              JOIN pg_class AS dependent_view
                ON dependent_view.oid = rewrite_rule.ev_class
               AND dependent_view.relkind = 'v'
        ),
        affected_views AS (
            SELECT view_id, dependency_depth
              FROM direct_views
            UNION
            SELECT dependent_view.oid,
                   affected_view.dependency_depth + 1
              FROM affected_views AS affected_view
              JOIN pg_depend AS dependency
                ON dependency.refclassid = 'pg_class'::regclass
               AND dependency.refobjid = affected_view.view_id
              JOIN pg_rewrite AS rewrite_rule
                ON dependency.classid = 'pg_rewrite'::regclass
               AND dependency.objid = rewrite_rule.oid
              JOIN pg_class AS dependent_view
                ON dependent_view.oid = rewrite_rule.ev_class
               AND dependent_view.relkind = 'v'
               AND dependent_view.oid <> affected_view.view_id
        )
        SELECT relation.oid AS view_oid,
               relation.relname AS view_name,
               MAX(affected_view.dependency_depth) AS dependency_depth,
               relation.relowner AS owner_oid,
               relation.reloptions AS view_options,
               COALESCE(relation.relacl, acldefault('r', relation.relowner)) AS view_acl,
               pg_get_viewdef(relation.oid, TRUE) AS view_definition,
               obj_description(relation.oid, 'pg_class') AS view_comment,
               COALESCE(
                   (
                       SELECT jsonb_agg(
                           jsonb_build_object(
                               'column_name', attribute.attname,
                               'description', description.description
                           )
                           ORDER BY attribute.attnum
                       )
                         FROM pg_attribute AS attribute
                         JOIN pg_description AS description
                           ON description.objoid = relation.oid
                          AND description.classoid = 'pg_class'::regclass
                          AND description.objsubid = attribute.attnum
                        WHERE attribute.attrelid = relation.oid
                          AND attribute.attnum > 0
                          AND NOT attribute.attisdropped
                   ),
                   '[]'::jsonb
               ) AS column_comments
          FROM affected_views AS affected_view
          JOIN pg_class AS relation
            ON relation.oid = affected_view.view_id
         GROUP BY relation.oid,
                  relation.relname,
                  relation.relowner,
                  relation.reloptions,
                  relation.relacl;

        IF EXISTS (
            SELECT 1
              FROM pg_temp.s3_dba05_saved_views AS saved_view_row
              CROSS JOIN LATERAL aclexplode(saved_view_row.view_acl) AS acl_entry
             WHERE acl_entry.grantor <> saved_view_row.owner_oid
        ) THEN
            RAISE EXCEPTION
                'S3-DBA-05 cannot preserve view grants whose grantor is not the view owner.';
        END IF;

        IF EXISTS (
            SELECT 1
              FROM pg_temp.s3_dba05_saved_views AS saved_view_row
             WHERE saved_view_row.owner_oid <> (
                 SELECT role.oid
                   FROM pg_roles AS role
                  WHERE role.rolname = current_user
             )
        ) THEN
            RAISE EXCEPTION
                'S3-DBA-05 must run as the owner of every affected view.';
        END IF;

        FOR saved_view IN
            SELECT view_name
              FROM pg_temp.s3_dba05_saved_views
             ORDER BY dependency_depth DESC, view_name
        LOOP
            EXECUTE format('DROP VIEW public.%I', saved_view.view_name);
        END LOOP;
    END IF;

    FOR requested_column IN
        SELECT *
        FROM (VALUES
            ('jobhistory', 'deptcode', 'dept_code'),
            ('jobhistory', 'jobcode', 'job_code'),
            ('department', 'deptcode', 'dept_code'),
            ('job', 'jobcode', 'job_code')
        ) AS requested(table_name, legacy_column, canonical_column)
    LOOP
        SELECT column_info.column_name,
               column_info.character_maximum_length
          INTO actual_column, actual_length
          FROM information_schema.columns AS column_info
         WHERE column_info.table_schema = 'public'
           AND column_info.table_name = requested_column.table_name
           AND column_info.column_name IN (
               requested_column.legacy_column,
               requested_column.canonical_column
           )
         ORDER BY CASE column_info.column_name
             WHEN requested_column.legacy_column THEN 1
             ELSE 2
         END
         LIMIT 1;

        IF actual_length IS NOT NULL AND actual_length < 5 THEN
            EXECUTE format(
                'ALTER TABLE public.%I ALTER COLUMN %I TYPE VARCHAR(5)',
                requested_column.table_name,
                actual_column
            );
        END IF;
    END LOOP;

    IF has_widening THEN
        FOR saved_view IN
            SELECT *
              FROM pg_temp.s3_dba05_saved_views
             ORDER BY dependency_depth, view_name
        LOOP
            view_option_clause := CASE
                WHEN saved_view.view_options IS NULL
                    OR cardinality(saved_view.view_options) = 0
                    THEN ''
                ELSE format(
                    ' WITH (%s)',
                    array_to_string(saved_view.view_options, ', ')
                )
            END;

            EXECUTE format(
                'CREATE VIEW public.%I%s AS %s',
                saved_view.view_name,
                view_option_clause,
                saved_view.view_definition
            );

            view_owner := pg_get_userbyid(saved_view.owner_oid);
            IF view_owner <> current_user THEN
                EXECUTE format(
                    'ALTER VIEW public.%I OWNER TO %I',
                    saved_view.view_name,
                    view_owner
                );
            END IF;

            FOR grant_record IN
                SELECT DISTINCT acl_entry.grantee
                  FROM pg_class AS recreated_view
                  CROSS JOIN LATERAL aclexplode(recreated_view.relacl) AS acl_entry
                 WHERE recreated_view.oid =
                       format('public.%I', saved_view.view_name)::regclass
                   AND acl_entry.grantee <> saved_view.owner_oid
            LOOP
                IF grant_record.grantee = 0 THEN
                    grant_target := 'PUBLIC';
                ELSE
                    SELECT role.rolname
                      INTO grant_target
                      FROM pg_roles AS role
                     WHERE role.oid = grant_record.grantee;

                    IF grant_target IS NULL THEN
                        RAISE EXCEPTION
                            'S3-DBA-05 cannot reset a grant to missing role OID %.',
                            grant_record.grantee;
                    END IF;

                    grant_target := quote_ident(grant_target);
                END IF;

                EXECUTE format(
                    'REVOKE ALL PRIVILEGES ON TABLE public.%I FROM %s',
                    saved_view.view_name,
                    grant_target
                );
            END LOOP;

            EXECUTE format(
                'REVOKE ALL PRIVILEGES ON TABLE public.%I FROM PUBLIC',
                saved_view.view_name
            );

            IF saved_view.view_comment IS NOT NULL THEN
                EXECUTE format(
                    'COMMENT ON VIEW public.%I IS %L',
                    saved_view.view_name,
                    saved_view.view_comment
                );
            END IF;

            FOR column_comment IN
                SELECT item->>'column_name' AS column_name,
                       item->>'description' AS description
                  FROM jsonb_array_elements(saved_view.column_comments) AS item
            LOOP
                EXECUTE format(
                    'COMMENT ON COLUMN public.%I.%I IS %L',
                    saved_view.view_name,
                    column_comment.column_name,
                    column_comment.description
                );
            END LOOP;

            FOR grant_record IN
                SELECT acl_entry.grantee,
                       acl_entry.is_grantable,
                       array_agg(acl_entry.privilege_type ORDER BY acl_entry.privilege_type)
                           AS privileges
                  FROM aclexplode(saved_view.view_acl) AS acl_entry
                 GROUP BY acl_entry.grantee, acl_entry.is_grantable
            LOOP
                IF grant_record.grantee = 0 THEN
                    grant_target := 'PUBLIC';
                ELSE
                    SELECT role.rolname
                      INTO grant_target
                      FROM pg_roles AS role
                     WHERE role.oid = grant_record.grantee;

                    IF grant_target IS NULL THEN
                        RAISE EXCEPTION
                            'S3-DBA-05 cannot restore a grant to missing role OID %.',
                            grant_record.grantee;
                    END IF;

                    grant_target := quote_ident(grant_target);
                END IF;

                IF cardinality(grant_record.privileges) = 8
                   AND grant_record.privileges @> ARRAY[
                       'DELETE', 'INSERT', 'MAINTAIN', 'REFERENCES',
                       'SELECT', 'TRIGGER', 'TRUNCATE', 'UPDATE'
                   ]::TEXT[] THEN
                    grant_privileges := 'ALL PRIVILEGES';
                ELSE
                    grant_privileges := array_to_string(grant_record.privileges, ', ');
                END IF;

                grant_sql := format(
                    'GRANT %s ON TABLE public.%I TO %s%s',
                    grant_privileges,
                    saved_view.view_name,
                    grant_target,
                    CASE
                        WHEN grant_record.is_grantable THEN ' WITH GRANT OPTION'
                        ELSE ''
                    END
                );
                EXECUTE grant_sql;
            END LOOP;
        END LOOP;
    END IF;
END;
$$;
