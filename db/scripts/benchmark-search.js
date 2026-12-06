const { performance } = require("node:perf_hooks");
const {
  createClient,
  databaseUrl,
  hostIsAllowedForReset,
  quoteIdentifier,
} = require("./lib");

const schema = "s2_dba_06_bench";
const rowCount = 50000;
const writeBatchSize = 1000;
const pageSize = 20;
const searchPattern = "%NeEdLe%";

function assertDevelopmentTarget() {
  const target = databaseUrl();
  const developmentDatabase = process.env.DEV_DATABASE_NAME;

  if (process.env.NODE_ENV !== "development") {
    throw new Error("Search benchmarking requires NODE_ENV=development.");
  }
  if (process.env.ALLOW_SEARCH_BENCHMARK !== "true") {
    throw new Error("Set ALLOW_SEARCH_BENCHMARK=true to explicitly enable this benchmark.");
  }
  if (!developmentDatabase || target.database !== developmentDatabase) {
    throw new Error(
      "The DATABASE_URL database must exactly match DEV_DATABASE_NAME.",
    );
  }
  if (!hostIsAllowedForReset(target.host)) {
    throw new Error(
      `Refusing to benchmark non-development host "${target.host}". Add the exact host to DEV_ALLOWED_HOSTS only for a development database.`,
    );
  }

  return target;
}

function qualified(schemaName, objectName) {
  return `${quoteIdentifier(schemaName)}.${quoteIdentifier(objectName)}`;
}

function elapsed(start) {
  return Number((performance.now() - start).toFixed(2));
}

async function insertCustomers(client, firstId, lastId) {
  const start = performance.now();
  await client.query(
    `INSERT INTO ${qualified(schema, "customer")} (cust_no, cust_name, address, status)
     SELECT 'C' || lpad(id::text, 6, '0'),
            CASE WHEN id % 5000 = 0
                 THEN 'Demo NeEdLe Customer ' || id
                 ELSE 'Demo Customer ' || id
            END,
            'Address ' || id || ', San Isidro, Philippines',
            CASE WHEN id % 97 = 0 THEN 'Inactive' ELSE 'Active' END
     FROM generate_series($1::integer, $2::integer) AS rows(id)`,
    [firstId, lastId],
  );
  return elapsed(start);
}

async function insertProducts(client, firstId, lastId) {
  const start = performance.now();
  await client.query(
    `INSERT INTO ${qualified(schema, "product")} (prod_code, description, unit, status)
     SELECT 'P' || lpad(id::text, 6, '0'),
            CASE WHEN id % 5000 = 0
                 THEN 'Demo NeEdLe Product ' || id
                 ELSE 'Demo Product ' || id
            END,
            'pcs',
            CASE WHEN id % 97 = 0 THEN 'Inactive' ELSE 'Active' END
     FROM generate_series($1::integer, $2::integer) AS rows(id)`,
    [firstId, lastId],
  );
  await client.query(
    `INSERT INTO ${qualified(schema, "pricehist")} (prod_code, eff_date, unit_price, status)
     SELECT 'P' || lpad(id::text, 6, '0'),
            CURRENT_DATE - 365,
            (id % 25000)::numeric / 100 + 1,
            'Active'
     FROM generate_series($1::integer, $2::integer) AS rows(id)`,
    [firstId, lastId],
  );
  await client.query(
    `INSERT INTO ${qualified(schema, "pricehist")} (prod_code, eff_date, unit_price, status)
     SELECT 'P' || lpad(id::text, 6, '0'),
            CURRENT_DATE + 30,
            (id % 25000)::numeric / 100 + 2,
            'Active'
     FROM generate_series($1::integer, $2::integer) AS rows(id)
     WHERE id % 100 = 0`,
    [firstId, lastId],
  );
  return elapsed(start);
}

function collectPlanNodes(plan, nodes = []) {
  nodes.push(plan);
  for (const child of plan.Plans || []) {
    collectPlanNodes(child, nodes);
  }
  return nodes;
}

async function explain(client, phase, label, statement, values) {
  const result = await client.query({
    text: `EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ${statement}`,
    values,
  });
  const explanation = result.rows[0]["QUERY PLAN"][0];
  const nodes = collectPlanNodes(explanation.Plan);
  const planTypes = [...new Set(nodes.map((node) => node["Node Type"]))];
  const indexes = [...new Set(nodes.map((node) => node["Index Name"]).filter(Boolean))];

  return {
    phase,
    query: label,
    plan: planTypes.join(" → "),
    rows: explanation.Plan["Actual Rows"],
    ms: Number(explanation["Execution Time"].toFixed(2)),
    buffers: explanation.Plan["Shared Hit Blocks"] + explanation.Plan["Shared Read Blocks"],
    indexes: indexes.join(", ") || "none",
  };
}

const customerQuery = `
  SELECT cust_no, cust_name, address, status
  FROM ${qualified(schema, "customer")}
  WHERE status = 'Active'
    AND (
      cust_no ILIKE $1
      OR cust_name ILIKE $1
      OR address ILIKE $1
    )
    AND cust_no > $2
  ORDER BY cust_no
  LIMIT $3
`;

const productQuery = `
  SELECT product.prod_code, product.description, product.unit,
         product.status, current_price.unit_price AS current_price
  FROM ${qualified(schema, "product")} AS product
  LEFT JOIN LATERAL (
    SELECT pricehist.unit_price
    FROM ${qualified(schema, "pricehist")} AS pricehist
    WHERE pricehist.prod_code = product.prod_code
      AND pricehist.eff_date <= CURRENT_DATE
      AND pricehist.status = 'Active'
    ORDER BY pricehist.eff_date DESC
    LIMIT 1
  ) AS current_price ON TRUE
  WHERE product.status = 'Active'
    AND (
      product.prod_code ILIKE $1
      OR product.description ILIKE $1
    )
    AND product.prod_code > $2
  ORDER BY product.prod_code
  LIMIT $3
`;

async function measurePhase(client, phase) {
  const parameters = [searchPattern, "", pageSize];
  const results = await Promise.all([
    explain(client, phase, "Customer search", customerQuery, parameters),
    explain(client, phase, "Product search + current price", productQuery, parameters),
  ]);
  if (results.some((result) => result.rows !== 10)) {
    throw new Error(
      `${phase} returned an unexpected number of matching rows; expected 10 for each search query.`,
    );
  }
  return results;
}

async function indexSize(client, indexName) {
  const result = await client.query(
    "SELECT pg_relation_size($1::regclass)::bigint AS bytes",
    [`${schema}.${indexName}`],
  );
  return Number(result.rows[0].bytes);
}

async function main() {
  const target = assertDevelopmentTarget();
  const client = createClient();
  let transactionOpen = false;
  const measurements = [];
  const writeCosts = [];
  let trgmAvailable = false;
  let trgmInstalledBefore = false;
  let trgmSchema = null;
  const priceLookupPlans = [];

  try {
    await client.connect();
    const identity = await client.query(
      `SELECT current_database() AS database,
              current_setting('server_version') AS version,
              EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_trgm') AS trgm_available,
              EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_trgm') AS trgm_installed`,
    );
    if (identity.rows[0].database !== target.database) {
      throw new Error("Connected database does not match the guarded DATABASE_URL target.");
    }

    trgmAvailable = identity.rows[0].trgm_available;
    trgmInstalledBefore = identity.rows[0].trgm_installed;
    if (!trgmAvailable) {
      console.warn("pg_trgm is unavailable on this host; the benchmark will report baseline plans only.");
    }

    const existingSchema = await client.query(
      "SELECT to_regnamespace($1) IS NOT NULL AS schema_exists",
      [schema],
    );
    if (existingSchema.rows[0].schema_exists) {
      throw new Error(
        `Refusing to overwrite existing schema ${schema}; inspect and remove it manually only if it is a leftover benchmark schema.`,
      );
    }

    await client.query("BEGIN");
    transactionOpen = true;
    await client.query(`CREATE SCHEMA ${quoteIdentifier(schema)}`);

    await client.query(`
      CREATE TABLE ${qualified(schema, "customer")} (
        cust_no varchar(10) PRIMARY KEY,
        cust_name varchar(100) NOT NULL,
        address varchar(200) NOT NULL,
        status varchar(8) NOT NULL CHECK (status IN ('Active', 'Inactive'))
      );
      CREATE INDEX customer_active_partial_idx
        ON ${qualified(schema, "customer")} (cust_no)
        WHERE status = 'Active';
      ALTER TABLE ${qualified(schema, "customer")} ENABLE ROW LEVEL SECURITY;

      CREATE TABLE ${qualified(schema, "product")} (
        prod_code varchar(10) PRIMARY KEY,
        description varchar(100) NOT NULL,
        unit varchar(10) NOT NULL,
        status varchar(8) NOT NULL CHECK (status IN ('Active', 'Inactive'))
      );
      CREATE INDEX product_active_partial_idx
        ON ${qualified(schema, "product")} (prod_code)
        WHERE status = 'Active';
      ALTER TABLE ${qualified(schema, "product")} ENABLE ROW LEVEL SECURITY;

      CREATE TABLE ${qualified(schema, "pricehist")} (
        prod_code varchar(10) NOT NULL,
        eff_date date NOT NULL,
        unit_price numeric(10, 2) NOT NULL,
        status varchar(8) NOT NULL CHECK (status IN ('Active', 'Inactive')),
        PRIMARY KEY (prod_code, eff_date)
      );
      CREATE INDEX pricehist_active_product_effdate_desc_idx
        ON ${qualified(schema, "pricehist")} (prod_code, eff_date DESC)
        WHERE status = 'Active';
      ALTER TABLE ${qualified(schema, "pricehist")} ENABLE ROW LEVEL SECURITY;
    `);

    const loadStart = performance.now();
    await Promise.all([
      insertCustomers(client, 1, rowCount),
      insertProducts(client, 1, rowCount),
    ]);
    const loadTimeMs = elapsed(loadStart);

    await client.query(`
      ANALYZE ${qualified(schema, "customer")};
      ANALYZE ${qualified(schema, "product")};
      ANALYZE ${qualified(schema, "pricehist")};
    `);

    measurements.push(...await measurePhase(client, "Baseline (50k rows)"));
    priceLookupPlans.push(await explain(
      client,
      "Baseline (50k rows)",
      "Current-price lookup",
      `SELECT pricehist.eff_date, pricehist.unit_price
       FROM ${qualified(schema, "pricehist")} AS pricehist
       WHERE pricehist.prod_code = $1
         AND pricehist.eff_date <= CURRENT_DATE
         AND pricehist.status = 'Active'
       ORDER BY pricehist.eff_date DESC
       LIMIT 1`,
      ["P005000"],
    ));
    if (!priceLookupPlans[0].indexes.includes("pricehist_active_product_effdate_desc_idx")) {
      throw new Error("The current-price lookup plan did not use pricehist_active_product_effdate_desc_idx.");
    }

    const futurePriceCheck = await client.query(
      `SELECT
         (SELECT pricehist.unit_price
          FROM ${qualified(schema, "pricehist")} AS pricehist
          WHERE pricehist.prod_code = product.prod_code
            AND pricehist.eff_date <= CURRENT_DATE
            AND pricehist.status = 'Active'
          ORDER BY pricehist.eff_date DESC
          LIMIT 1) AS current_price,
         (SELECT pricehist.unit_price
          FROM ${qualified(schema, "pricehist")} AS pricehist
          WHERE pricehist.prod_code = product.prod_code
            AND pricehist.eff_date > CURRENT_DATE
            AND pricehist.status = 'Active'
          ORDER BY pricehist.eff_date
          LIMIT 1) AS future_price
       FROM ${qualified(schema, "product")} AS product
       WHERE product.prod_code = $1`,
      ["P005000"],
    );
    const futurePriceRow = futurePriceCheck.rows[0];
    if (
      !futurePriceRow
      || futurePriceRow.current_price === null
      || futurePriceRow.future_price === null
      || Number(futurePriceRow.current_price) >= Number(futurePriceRow.future_price)
    ) {
      throw new Error("The future-price fixture did not preserve the older current price.");
    }

    const customerBaselineWrite = await insertCustomers(
      client,
      rowCount + 1,
      rowCount + writeBatchSize,
    );
    const productBaselineWrite = await insertProducts(
      client,
      rowCount + 1,
      rowCount + writeBatchSize,
    );
    writeCosts.push({
      table: "customer",
      baselineMs: customerBaselineWrite,
    });
    writeCosts.push({
      table: "product + pricehist",
      baselineMs: productBaselineWrite,
    });

    if (trgmAvailable) {
      if (!trgmInstalledBefore) {
        await client.query("CREATE EXTENSION IF NOT EXISTS pg_trgm");
      }
      const extension = await client.query(
        `SELECT namespace.nspname
         FROM pg_extension AS extension
         JOIN pg_namespace AS namespace ON namespace.oid = extension.extnamespace
         WHERE extension.extname = 'pg_trgm'`,
      );
      trgmSchema = extension.rows[0] && extension.rows[0].nspname;
      if (!trgmSchema) {
        throw new Error("pg_trgm is installed but its schema could not be determined.");
      }
      const opclass = `${quoteIdentifier(trgmSchema)}.${quoteIdentifier("gin_trgm_ops")}`;

      let start = performance.now();
      await client.query(
        `CREATE INDEX customer_search_trgm_gin_idx
         ON ${qualified(schema, "customer")} USING GIN (
           cust_no ${opclass},
           cust_name ${opclass},
           address ${opclass}
         )`,
      );
      const customerIndexBuildMs = elapsed(start);
      await client.query(`ANALYZE ${qualified(schema, "customer")}`);
      measurements.push(...await measurePhase(client, "After Customer GIN"));
      const customerIndexedWrite = await insertCustomers(
        client,
        rowCount + writeBatchSize + 1,
        rowCount + 2 * writeBatchSize,
      );
      writeCosts[0].indexedMs = customerIndexedWrite;
      writeCosts[0].indexBuildMs = customerIndexBuildMs;
      writeCosts[0].indexBytes = await indexSize(
        client,
        "customer_search_trgm_gin_idx",
      );

      start = performance.now();
      await client.query(
        `CREATE INDEX product_search_trgm_gin_idx
         ON ${qualified(schema, "product")} USING GIN (
           prod_code ${opclass},
           description ${opclass}
         )`,
      );
      const productIndexBuildMs = elapsed(start);
      await client.query(`ANALYZE ${qualified(schema, "product")}`);
      measurements.push(...await measurePhase(client, "After Product GIN"));
      const productIndexedWrite = await insertProducts(
        client,
        rowCount + writeBatchSize + 1,
        rowCount + 2 * writeBatchSize,
      );
      writeCosts[1].indexedMs = productIndexedWrite;
      writeCosts[1].indexBuildMs = productIndexBuildMs;
      writeCosts[1].indexBytes = await indexSize(
        client,
        "product_search_trgm_gin_idx",
      );
      priceLookupPlans.push(await explain(
        client,
        "After Product GIN",
        "Current-price lookup",
        `SELECT pricehist.eff_date, pricehist.unit_price
         FROM ${qualified(schema, "pricehist")} AS pricehist
         WHERE pricehist.prod_code = $1
           AND pricehist.eff_date <= CURRENT_DATE
           AND pricehist.status = 'Active'
         ORDER BY pricehist.eff_date DESC
         LIMIT 1`,
        ["P005000"],
      ));
    }

    console.log(`Development target: ${identity.rows[0].database} (${identity.rows[0].version})`);
    console.log(`Generated ${rowCount.toLocaleString()} customers and products; load ${loadTimeMs.toFixed(2)} ms.`);
    console.log(`pg_trgm available: ${trgmAvailable}; installed before run: ${trgmInstalledBefore}; installed schema: ${trgmSchema || "not installed"}`);
    console.log(`Future-price check: P005000 current ${futurePriceRow.current_price}; future ${futurePriceRow.future_price}.`);
    console.log("\nEXPLAIN (ANALYZE, BUFFERS) results");
    console.table(measurements);
    console.log("\nPrice-history lookup");
    console.table(priceLookupPlans);
    console.log("\n1,000-row insert comparison (timings are directional, not a production SLA)");
    console.table(writeCosts);
    console.log("\nCleanup: all benchmark tables, indexes, data, and any transaction-local pg_trgm installation will be rolled back.");
  } finally {
    try {
      if (transactionOpen) {
        await client.query("ROLLBACK");
      }
    } finally {
      await client.end();
    }
  }
}

main().catch((error) => {
  console.error(`Search benchmark failed: ${error.message}`);
  process.exitCode = 1;
});
