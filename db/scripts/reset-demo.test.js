const assert = require("node:assert/strict");
const { test } = require("node:test");
const {
  RESET_DEMO_SQL,
  authorizeResetActor,
  resetActor,
} = require("./reset-demo");

test("reset requires an explicit application actor", () => {
  assert.throws(() => resetActor({}), /DEMO_RESET_ACTOR/);
  assert.equal(
    resetActor({ DEMO_RESET_ACTOR: "  admin@example.test  " }),
    "admin@example.test",
  );
});

test("reset actor must have every required delete permission", async () => {
  const queries = [];
  const client = {
    async query(sql, values) {
      queries.push({ sql, values });
      if (sql.includes("current_app_has_right")) {
        return {
          rows: [{
            customer_delete: true,
            product_delete: true,
            price_delete: false,
          }],
        };
      }
      return { rows: [] };
    },
  };

  await assert.rejects(
    authorizeResetActor(client, "admin@example.test"),
    /Customers, Products, and Product Prices/,
  );
  assert.equal(queries.length, 2);
  assert.match(queries[0].sql, /set_config\('app\.current_user'/);
  assert.deepEqual(queries[0].values, ["admin@example.test"]);
});

test("reset actor authorization requires all three catalog delete rights", async () => {
  const client = {
    async query(sql) {
      if (sql.includes("current_app_has_right")) {
        return {
          rows: [{
            customer_delete: true,
            product_delete: true,
            price_delete: true,
          }],
        };
      }
      return { rows: [] };
    },
  };

  await assert.doesNotReject(authorizeResetActor(client, "admin@example.test"));
});

test("reset requires and locks the demo registry and affected tables", () => {
  assert.match(RESET_DEMO_SQL, /to_regclass\('public\.s2_dba05_demo_seed_registry'\)/);
  assert.match(
    RESET_DEMO_SQL,
    /LOCK TABLE public\.customer, public\.product, public\.pricehist,\s+public\.sales, public\.salesdetail,\s+public\.s2_dba05_demo_seed_registry/,
  );
});

test("reset checks active sales and sales-detail references before updates", () => {
  assert.match(RESET_DEMO_SQL, /INTO active_customer_sales/);
  assert.match(RESET_DEMO_SQL, /INTO active_product_lines/);
  assert.match(
    RESET_DEMO_SQL,
    /IF active_customer_sales > 0 THEN\s+RAISE EXCEPTION/,
  );
  assert.match(
    RESET_DEMO_SQL,
    /IF active_product_lines > 0 THEN\s+RAISE EXCEPTION/,
  );
});

test("customer, product, and price updates require registered keys in demo ranges", () => {
  const registeredEntities = ["customer", "product", "pricehist"];

  for (const entity of registeredEntities) {
    assert.match(
      RESET_DEMO_SQL,
      new RegExp(`r\\.entity = ''${entity}''`),
    );
  }
  assert.match(RESET_DEMO_SQL, /C-006'' AND ''C-025/);
  assert.match(RESET_DEMO_SQL, /P-008'' AND ''P-027/);
  assert.match(RESET_DEMO_SQL, /p\\.%I::TEXT \\|\\| ''\\|'' \\|\\|/);
});

test("reset leaves user triggers enabled and preserves registry records", () => {
  assert.doesNotMatch(RESET_DEMO_SQL, /DISABLE TRIGGER|ENABLE TRIGGER/);
  assert.doesNotMatch(RESET_DEMO_SQL, /DELETE FROM public\.s2_dba05_demo_seed_registry/);
});
