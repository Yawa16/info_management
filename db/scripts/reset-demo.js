const readline = require("node:readline/promises");
const {
  createClient,
  databaseUrl,
  hostIsAllowedForReset,
} = require("./lib");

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

async function main() {
  assertDevelopmentTarget();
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
      `This soft-deletes only S2-DBA-05 demo customers, products, and prices in "${target.database}". Type RESET-DEMO ${target.database} to continue: `,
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
    await client.query(`
      ALTER TABLE public.customer DISABLE TRIGGER USER;
      ALTER TABLE public.product DISABLE TRIGGER USER;
      ALTER TABLE public.pricehist DISABLE TRIGGER USER;

      UPDATE public.customer
         SET status = 'Inactive', is_deleted = TRUE,
             stamp = 'DELETED user2 2026-10-13 1:01 PM'
       WHERE cust_no BETWEEN 'C-006' AND 'C-025';

      UPDATE public.product
         SET status = 'Inactive', is_deleted = TRUE,
             stamp = 'DELETED user2 2026-10-13 1:01 PM'
       WHERE prod_code BETWEEN 'P-008' AND 'P-027';

      DO $reset_price$
      DECLARE
          price_code_column TEXT;
      BEGIN
          SELECT column_name INTO price_code_column
            FROM information_schema.columns
           WHERE table_schema = 'public'
             AND table_name = 'pricehist'
             AND column_name IN ('prod_code', 'prodcode')
           ORDER BY CASE column_name WHEN 'prod_code' THEN 1 ELSE 2 END
           LIMIT 1;

          EXECUTE format(
              'UPDATE public.pricehist
                  SET status = ''Inactive'', is_deleted = TRUE,
                      stamp = ''DELETED user2 2026-10-13 1:01 PM''
                WHERE %I BETWEEN ''P-008'' AND ''P-027''',
              price_code_column
          );
      END;
      $reset_price$;

      ALTER TABLE public.customer ENABLE TRIGGER USER;
      ALTER TABLE public.product ENABLE TRIGGER USER;
      ALTER TABLE public.pricehist ENABLE TRIGGER USER;

      DELETE FROM public.s2_dba05_demo_seed_registry
       WHERE entity IN ('customer', 'product', 'pricehist');
    `);
    await client.query("COMMIT");
    console.log("S2-DBA-05 demo rows were soft-deleted.");
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    await client.end();
  }
}

main().catch((error) => {
  console.error(`Demo reset failed: ${error.message}`);
  process.exitCode = 1;
});
