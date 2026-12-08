const readline = require("node:readline/promises");
const {
  createClient,
  databaseUrl,
  hostIsAllowedForReset,
} = require("./lib");

const RESET_DEMO_SQL = `
DO $reset$
DECLARE
    customer_code_column TEXT;
    customer_status_column TEXT;
    customer_deleted_column TEXT;
    customer_stamp_column TEXT;
    product_code_column TEXT;
    product_status_column TEXT;
    product_deleted_column TEXT;
    product_stamp_column TEXT;
    price_code_column TEXT;
    price_date_column TEXT;
    price_status_column TEXT;
    price_deleted_column TEXT;
    price_stamp_column TEXT;
    sales_customer_column TEXT;
    sales_status_column TEXT;
    sales_deleted_column TEXT;
    detail_product_column TEXT;
    detail_status_column TEXT;
    detail_deleted_column TEXT;
    sales_active_predicate TEXT;
    detail_active_predicate TEXT;
    customer_set_clause TEXT;
    product_set_clause TEXT;
    price_set_clause TEXT;
    active_customer_sales BIGINT;
    active_product_lines BIGINT;
BEGIN
    IF to_regclass('public.s2_dba05_demo_seed_registry') IS NULL THEN
        RAISE EXCEPTION
            'Refusing demo reset: the S2-DBA-05 demo registry does not exist.';
    END IF;

    LOCK TABLE public.customer, public.product, public.pricehist,
               public.sales, public.salesdetail,
               public.s2_dba05_demo_seed_registry
      IN SHARE ROW EXCLUSIVE MODE;

    SELECT column_name INTO customer_code_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'customer'
       AND column_name IN ('cust_no', 'custno', 'custNo')
     ORDER BY CASE column_name
         WHEN 'cust_no' THEN 1 WHEN 'custno' THEN 2 ELSE 3 END
     LIMIT 1;
    SELECT column_name INTO customer_status_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'customer'
       AND column_name = 'status';
    SELECT column_name INTO customer_deleted_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'customer'
       AND column_name = 'is_deleted';
    SELECT column_name INTO customer_stamp_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'customer'
       AND column_name = 'stamp';

    SELECT column_name INTO product_code_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'product'
       AND column_name IN ('prod_code', 'prodcode', 'prodCode')
     ORDER BY CASE column_name
         WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
     LIMIT 1;
    SELECT column_name INTO product_status_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'product'
       AND column_name = 'status';
    SELECT column_name INTO product_deleted_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'product'
       AND column_name = 'is_deleted';
    SELECT column_name INTO product_stamp_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'product'
       AND column_name = 'stamp';

    SELECT column_name INTO price_code_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'pricehist'
       AND column_name IN ('prod_code', 'prodcode', 'prodCode')
     ORDER BY CASE column_name
         WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
     LIMIT 1;
    SELECT column_name INTO price_date_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'pricehist'
       AND column_name IN ('eff_date', 'effdate', 'effDate')
     ORDER BY CASE column_name
         WHEN 'eff_date' THEN 1 WHEN 'effdate' THEN 2 ELSE 3 END
     LIMIT 1;
    SELECT column_name INTO price_status_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'pricehist'
       AND column_name = 'status';
    SELECT column_name INTO price_deleted_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'pricehist'
       AND column_name = 'is_deleted';
    SELECT column_name INTO price_stamp_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'pricehist'
       AND column_name = 'stamp';

    SELECT column_name INTO sales_customer_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'sales'
       AND column_name IN ('cust_no', 'custno', 'custNo')
     ORDER BY CASE column_name
         WHEN 'cust_no' THEN 1 WHEN 'custno' THEN 2 ELSE 3 END
     LIMIT 1;
    SELECT column_name INTO sales_status_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'sales'
       AND column_name = 'status';
    SELECT column_name INTO sales_deleted_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'sales'
       AND column_name = 'is_deleted';

    SELECT column_name INTO detail_product_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'salesdetail'
       AND column_name IN ('prod_code', 'prodcode', 'prodCode')
     ORDER BY CASE column_name
         WHEN 'prod_code' THEN 1 WHEN 'prodcode' THEN 2 ELSE 3 END
     LIMIT 1;
    SELECT column_name INTO detail_status_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'salesdetail'
       AND column_name = 'status';
    SELECT column_name INTO detail_deleted_column
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'salesdetail'
       AND column_name = 'is_deleted';

    IF customer_code_column IS NULL OR customer_status_column IS NULL
       OR product_code_column IS NULL OR product_status_column IS NULL
       OR price_code_column IS NULL OR price_date_column IS NULL
       OR price_status_column IS NULL OR sales_customer_column IS NULL
       OR detail_product_column IS NULL
       OR (sales_status_column IS NULL AND sales_deleted_column IS NULL)
       OR (detail_status_column IS NULL AND detail_deleted_column IS NULL) THEN
        RAISE EXCEPTION
            'Refusing demo reset: required customer, product, price, sales, or sales-detail columns are missing.';
    END IF;

    sales_active_predicate := CASE
        WHEN sales_status_column IS NOT NULL
            THEN format('s.%I = ''Active''', sales_status_column)
        ELSE format('NOT COALESCE(s.%I, FALSE)', sales_deleted_column)
    END;
    detail_active_predicate := CASE
        WHEN detail_status_column IS NOT NULL
            THEN format('d.%I = ''Active''', detail_status_column)
        ELSE format('NOT COALESCE(d.%I, FALSE)', detail_deleted_column)
    END;

    EXECUTE format(
        'SELECT count(*)
           FROM public.sales AS s
           JOIN public.s2_dba05_demo_seed_registry AS r
             ON r.entity = ''customer''
            AND r.record_key = s.%I::TEXT
          WHERE r.record_key BETWEEN ''C-006'' AND ''C-025''
            AND %s',
        sales_customer_column,
        sales_active_predicate
    )
    INTO active_customer_sales;

    EXECUTE format(
        'SELECT count(*)
           FROM public.salesdetail AS d
           JOIN public.s2_dba05_demo_seed_registry AS r
             ON r.entity = ''product''
            AND r.record_key = d.%I::TEXT
          WHERE r.record_key BETWEEN ''P-008'' AND ''P-027''
            AND %s',
        detail_product_column,
        detail_active_predicate
    )
    INTO active_product_lines;

    IF active_customer_sales > 0 THEN
        RAISE EXCEPTION
            'Refusing demo reset: % active sales reference registered demo customers.',
            active_customer_sales;
    END IF;
    IF active_product_lines > 0 THEN
        RAISE EXCEPTION
            'Refusing demo reset: % active sales-detail lines reference registered demo products.',
            active_product_lines;
    END IF;

    customer_set_clause := format('%I = ''Inactive''', customer_status_column);
    IF customer_deleted_column IS NOT NULL THEN
        customer_set_clause := customer_set_clause
            || format(', %I = TRUE', customer_deleted_column);
    END IF;
    IF customer_stamp_column IS NOT NULL THEN
        customer_set_clause := customer_set_clause
            || format(', %I = %L', customer_stamp_column,
                      'DELETED user2 2026-10-13 1:01 PM');
    END IF;

    EXECUTE format(
        'UPDATE public.customer AS c
            SET %s
          WHERE c.%I BETWEEN ''C-006'' AND ''C-025''
            AND EXISTS (
                SELECT 1
                  FROM public.s2_dba05_demo_seed_registry AS r
                 WHERE r.entity = ''customer''
                   AND r.record_key = c.%I::TEXT
            )',
        customer_set_clause,
        customer_code_column,
        customer_code_column
    );

    product_set_clause := format('%I = ''Inactive''', product_status_column);
    IF product_deleted_column IS NOT NULL THEN
        product_set_clause := product_set_clause
            || format(', %I = TRUE', product_deleted_column);
    END IF;
    IF product_stamp_column IS NOT NULL THEN
        product_set_clause := product_set_clause
            || format(', %I = %L', product_stamp_column,
                      'DELETED user2 2026-10-13 1:01 PM');
    END IF;

    EXECUTE format(
        'UPDATE public.product AS p
            SET %s
          WHERE p.%I BETWEEN ''P-008'' AND ''P-027''
            AND EXISTS (
                SELECT 1
                  FROM public.s2_dba05_demo_seed_registry AS r
                 WHERE r.entity = ''product''
                   AND r.record_key = p.%I::TEXT
            )',
        product_set_clause,
        product_code_column,
        product_code_column
    );

    price_set_clause := format('%I = ''Inactive''', price_status_column);
    IF price_deleted_column IS NOT NULL THEN
        price_set_clause := price_set_clause
            || format(', %I = TRUE', price_deleted_column);
    END IF;
    IF price_stamp_column IS NOT NULL THEN
        price_set_clause := price_set_clause
            || format(', %I = %L', price_stamp_column,
                      'DELETED user2 2026-10-13 1:01 PM');
    END IF;

    EXECUTE format(
        'UPDATE public.pricehist AS p
            SET %s
          WHERE p.%I::TEXT BETWEEN ''P-008'' AND ''P-027''
            AND EXISTS (
                SELECT 1
                  FROM public.s2_dba05_demo_seed_registry AS r
                 WHERE r.entity = ''pricehist''
                   AND r.record_key =
                       p.%I::TEXT || ''|'' ||
                       to_char(p.%I::DATE, ''YYYY-MM-DD'')
            )',
        price_set_clause,
        price_code_column,
        price_code_column,
        price_date_column
    );
END;
$reset$;
`;

function assertDevelopmentTarget() {
  if (process.env.NODE_ENV === "production"
      || process.env.ALLOW_DEMO_SEED !== "true") {
    throw new Error(
      "Refusing demo reset: set ALLOW_DEMO_SEED=true only for a development database.",
    );
  }

  const target = databaseUrl();
  const expectedName = process.env.DEV_DATABASE_NAME;
  if (!expectedName || target.database !== expectedName) {
    throw new Error(
      "Refusing demo reset: database name must exactly match DEV_DATABASE_NAME.",
    );
  }
  if (!hostIsAllowedForReset(target.host)) {
    throw new Error(
      "Refusing demo reset: host must be localhost or an exact DEV_ALLOWED_HOSTS entry.",
    );
  }
}

function resetActor(env = process.env) {
  const actor = env.DEMO_RESET_ACTOR?.trim();
  if (!actor) {
    throw new Error(
      "DEMO_RESET_ACTOR must be set to an active, approved application user's email.",
    );
  }
  return actor;
}

async function authorizeResetActor(client, actor) {
  await client.query("SELECT set_config('app.current_user', $1, TRUE)", [actor]);
  const result = await client.query(`
    SELECT public.current_app_has_right('CUSTOMER_DELETE') AS customer_delete,
           public.current_app_has_right('PRODUCT_DELETE') AS product_delete,
           public.current_app_has_right('PRODUCT_PRICE_DELETE') AS price_delete
  `);
  const rights = result.rows[0];
  if (!rights || !rights.customer_delete || !rights.product_delete || !rights.price_delete) {
    throw new Error(
      "DEMO_RESET_ACTOR must be active, approved, and allowed to delete Customers, Products, and Product Prices.",
    );
  }
}

async function main() {
  assertDevelopmentTarget();
  const actor = resetActor();
  if (!process.stdin.isTTY || !process.stdout.isTTY) {
    throw new Error("Demo reset requires an interactive terminal.");
  }

  const target = databaseUrl();
  const prompt = readline.createInterface({
    input: process.stdin,
    output: process.stdout,
  });
  let answer;
  try {
    answer = await prompt.question(
      `This soft-deletes only registered S2-DBA-05 demo rows in "${target.database}" using DEMO_RESET_ACTOR. The reset aborts if active sales reference demo customers or active sales-detail lines reference demo products. Type RESET-DEMO ${target.database} to continue: `,
    );
  } finally {
    prompt.close();
  }
  if (answer !== `RESET-DEMO ${target.database}`) {
    throw new Error("Demo reset cancelled: confirmation did not match.");
  }

  const client = createClient();
  await client.connect();
  try {
    await client.query("BEGIN");
    await authorizeResetActor(client, actor);
    await client.query(RESET_DEMO_SQL);
    await client.query("COMMIT");
    console.log("Registered S2-DBA-05 demo rows were soft-deleted.");
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    await client.end();
  }
}

if (require.main === module) {
  main().catch((error) => {
    console.error(`Demo reset failed: ${error.message}`);
    process.exitCode = 1;
  });
}

module.exports = { RESET_DEMO_SQL, authorizeResetActor, resetActor };
