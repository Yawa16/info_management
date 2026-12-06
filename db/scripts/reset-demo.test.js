const assert = require("node:assert/strict");
const { test } = require("node:test");
const { RESET_DEMO_SQL } = require("./reset-demo");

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
