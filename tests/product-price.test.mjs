import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";

function form(effectiveDate, unitPrice) {
  const data = new FormData();
  data.set("effectiveDate", effectiveDate);
  data.set("unitPrice", unitPrice);
  return data;
}

function loadAction(deps) {
  const source = fs.readFileSync(new URL("../lib/actions/products.ts", import.meta.url), "utf8");
  const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS } }).outputText;
  const exports = {};
  vm.runInNewContext(js, {
    exports,
    require: (name) => {
      if (!(name in deps)) throw new Error(`Unexpected dependency: ${name}`);
      return deps[name];
    },
    console,
  });
  return exports;
}

test("server refuses add price without PRODUCT_PRICE_ADD", async () => {
  const calls = [];
  const exports = loadAction({
    "next/cache": { revalidatePath: (path) => calls.push(path) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": { hasRight: async () => false },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/products/form": { validateProductForm: () => ({}) },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({ rpc: async () => ({ error: null }) }) },
  });

  const result = await exports.addProductPrice("P-001", form("2026-11-29", "125.50"));
  assert.equal(result.status, "error");
  assert.match(result.message, /permission/);
  assert.equal(calls.length, 0);
});

test("authorized add price passes validated fields to add_product_price", async () => {
  const calls = [];
  const exports = loadAction({
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": { hasRight: async () => true },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/products/form": { validateProductForm: () => ({}) },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({
      rpc: async (name, args) => {
        calls.push({ name, args });
        return { error: null };
      },
    }) },
  });

  const result = await exports.addProductPrice("P-001", form("2026-11-29", "125.50"));
  assert.equal(result.status, "success");
  assert.equal(calls[0].name, "add_product_price");
  assert.equal(calls[0].args.p_actor_id, "actor-id");
  assert.equal(calls[0].args.p_prod_code, "P-001");
  assert.equal(calls[0].args.p_eff_date, "2026-11-29");
  assert.equal(calls[0].args.p_unit_price, 125.5);
  assert.deepEqual(calls.at(-1), { revalidate: "/products" });
});

test("invalid effective dates and prices are rejected", async () => {
  const exports = loadAction({
    "next/cache": { revalidatePath: () => {} },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": { hasRight: async () => true },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/products/form": { validateProductForm: () => ({}) },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({ rpc: async () => ({ error: null }) }) },
  });

  assert.match((await exports.addProductPrice("P-001", form("2026-02-30", "10"))).message, /effective date/i);
  assert.match((await exports.addProductPrice("P-001", form("2026-11-29", "-1"))).message, /unit price/i);
  assert.match((await exports.addProductPrice("P-001", form("2026-11-29", "0"))).message, /greater than 0/i);
  assert.match((await exports.addProductPrice("P-001", form("2026-11-29", "10.123"))).message, /decimal/i);
});

test("price inputs allow scheduled dates and still prevent zero prices", () => {
  for (const component of ["ProductPriceForm.tsx", "ProductPriceEditForm.tsx"]) {
    const source = fs.readFileSync(new URL(`../components/${component}`, import.meta.url), "utf8");
    assert.match(source, /min="0\.01"/);
    assert.doesNotMatch(source, /\bmax=/);
  }
});

test("environment example keeps Supabase credentials as placeholders", () => {
  const source = fs.readFileSync(new URL("../.env.example", import.meta.url), "utf8");
  assert.match(source, /NEXT_PUBLIC_SUPABASE_URL=https:\/\/your-project-ref\.supabase\.co/);
  assert.match(source, /NEXT_PUBLIC_SUPABASE_ANON_KEY=your-supabase-anon-or-publishable-key/);
  assert.doesNotMatch(source, /https:\/\/[a-z0-9]+\.supabase\.co/);
});

test("server refuses edit price without PRODUCT_PRICE_EDIT", async () => {
  const calls = [];
  const exports = loadAction({
    "next/cache": { revalidatePath: (path) => calls.push(path) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": { hasRight: async () => false },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/products/form": { validateProductForm: () => ({}) },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({ rpc: async () => ({ error: null }) }) },
  });

  const result = await exports.editProductPrice("P-001", "2026-11-29", form("2026-11-29", "130.25"));
  assert.equal(result.status, "error");
  assert.match(result.message, /permission/);
  assert.equal(calls.length, 0);
});

test("authorized edit passes original date, new date and price to edit_product_price", async () => {
  const calls = [];
  const exports = loadAction({
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": { hasRight: async () => true },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/products/form": { validateProductForm: () => ({}) },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({
      rpc: async (name, args) => {
        calls.push({ name, args });
        return { error: null };
      },
    }) },
  });

  const result = await exports.editProductPrice("P-001", "2026-11-20", form("2026-11-29", "130.25"));
  assert.equal(result.status, "success");
  assert.equal(calls[0].name, "edit_product_price");
  assert.equal(calls[0].args.p_actor_id, "actor-id");
  assert.equal(calls[0].args.p_prod_code, "P-001");
  assert.equal(calls[0].args.p_original_eff_date, "2026-11-20");
  assert.equal(calls[0].args.p_eff_date, "2026-11-29");
  assert.equal(calls[0].args.p_unit_price, 130.25);
  assert.deepEqual(calls.at(-1), { revalidate: "/products" });
});

test("server refuses delete price without PRODUCT_PRICE_DELETE", async () => {
  const calls = [];
  const exports = loadAction({
    "next/cache": { revalidatePath: (path) => calls.push(path) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": { hasRight: async () => false },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/products/form": { validateProductForm: () => ({}) },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({ rpc: async () => ({ error: null }) }) },
  });

  const result = await exports.deleteProductPrice("P-001", "2026-11-29");
  assert.equal(result.status, "error");
  assert.match(result.message, /permission/);
  assert.equal(calls.length, 0);
});

test("authorized delete passes the product and effective date to delete_product_price", async () => {
  const calls = [];
  const exports = loadAction({
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": { hasRight: async () => true },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/products/form": { validateProductForm: () => ({}) },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({
      rpc: async (name, args) => {
        calls.push({ name, args });
        return { error: null };
      },
    }) },
  });

  const result = await exports.deleteProductPrice("P-001", "2026-11-29");
  assert.equal(result.status, "success");
  assert.equal(calls[0].name, "delete_product_price");
  assert.equal(calls[0].args.p_actor_id, "actor-id");
  assert.equal(calls[0].args.p_prod_code, "P-001");
  assert.equal(calls[0].args.p_eff_date, "2026-11-29");
  assert.deepEqual(calls.at(-1), { revalidate: "/products" });
});

test("future-effective product prices can be added, edited, and deleted", async () => {
  const calls = [];
  const futureDate = new Date(Date.now() + 86400000).toISOString().slice(0, 10);
  const exports = loadAction({
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": { hasRight: async () => true },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/products/form": { validateProductForm: () => ({}) },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({
      rpc: async (name, args) => {
        calls.push({ name, args });
        return { error: null };
      },
    }) },
  });

  assert.equal((await exports.addProductPrice("P-001", form(futureDate, "100"))).status, "success");
  assert.equal((await exports.editProductPrice("P-001", futureDate, form(futureDate, "110"))).status, "success");
  assert.equal((await exports.deleteProductPrice("P-001", futureDate)).status, "success");
  assert.deepEqual(calls.filter((call) => call.name).map((call) => call.name), [
    "add_product_price",
    "edit_product_price",
    "delete_product_price",
  ]);
});

test("Add, Edit, and Delete Price map to their exact Product right codes", () => {
  const source = fs.readFileSync(new URL("../lib/auth/rights-check.ts", import.meta.url), "utf8");
  const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS } }).outputText;
  const exports = {};
  vm.runInNewContext(js, {
    exports,
    require: (name) => {
      if (name === "./modules") {
        return {
          getModule: (key) => key === "products"
            ? { key: "products", rightPrefix: "PRODUCT", rightsModule: "PRODUCT" }
            : undefined,
        };
      }
      throw new Error(`Unexpected dependency: ${name}`);
    },
  });
  const { canAccessModule } = exports;
  const user = {
    role: "user",
    rightCodes: [
      "PRODUCT_PRICE_ADD",
      "PRODUCT_PRICE_EDIT",
      "PRODUCT_PRICE_DELETE",
    ],
    moduleCodes: ["PRODUCT"],
  };

  assert.equal(canAccessModule(user, "products", "price_add"), true);
  assert.equal(canAccessModule(user, "products", "price_edit"), true);
  assert.equal(canAccessModule(user, "products", "price_delete"), true);
  assert.equal(
    canAccessModule({ ...user, rightCodes: [] }, "products", "price_add"),
    false,
  );
  assert.equal(
    canAccessModule({ ...user, rightCodes: ["PRODUCT_PRICE_ADD"] }, "products", "price_edit"),
    false,
  );
  assert.equal(
    canAccessModule({ ...user, rightCodes: ["PRODUCT_PRICE_ADD", "PRODUCT_PRICE_EDIT"] }, "products", "price_delete"),
    false,
  );
  assert.equal(canAccessModule(
    { role: "admin", rightCodes: [], moduleCodes: [] },
    "products",
    "price_delete",
  ), true);
});

test("edit price rejects zero in the server action and browser form", async () => {
  const calls = [];
  const exports = loadAction({
    "next/cache": { revalidatePath: (path) => calls.push(path) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": { hasRight: async () => true },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/products/form": { validateProductForm: () => ({}) },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({
      rpc: async () => {
        calls.push("rpc");
        return { error: null };
      },
    }) },
  });

  const result = await exports.editProductPrice("P-001", "2026-11-29", form("2026-11-29", "0"));
  assert.equal(result.status, "error");
  assert.match(result.message, /greater than 0/i);
  assert.deepEqual(calls, []);
  const source = fs.readFileSync(new URL("../components/ProductPriceEditForm.tsx", import.meta.url), "utf8");
  assert.match(source, /min="0\.01"/);
});

test("legacy and Sprint 2 product codes are accepted for Price actions", async () => {
  const calls = [];
  const exports = loadAction({
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": { hasRight: async () => true },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/products/form": { validateProductForm: () => ({}) },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({
      rpc: async (name, args) => {
        calls.push({ name, args });
        return { error: null };
      },
    }) },
  });

  assert.equal((await exports.addProductPrice("AD0001", form("2026-11-28", "123.45"))).status, "success");
  assert.equal((await exports.editProductPrice("AD0001", "2026-11-28", form("2026-11-28", "123.46"))).status, "success");
  assert.equal((await exports.deleteProductPrice("AD0001", "2026-11-28")).status, "success");
  assert.equal((await exports.addProductPrice("P-007", form("2026-11-28", "123.45"))).status, "success");
});

test("Product Price rights migration does not reactivate an existing disabled right", () => {
  const source = fs.readFileSync(
    new URL("../db/migrations/20261129230000_product_price_rights.sql", import.meta.url),
    "utf8",
  );
  const conflictUpdate = source.slice(source.indexOf("ON CONFLICT (code) DO UPDATE"));
  assert.match(conflictUpdate, /DO UPDATE\s+SET/);
  assert.doesNotMatch(conflictUpdate, /status\s*=\s*'Active'/i);
});

test("add and edit price reject zero in the server action and forms", async () => {
  const calls = [];
  const exports = loadAction({
    "next/cache": { revalidatePath: (path) => calls.push(path) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": { hasRight: async () => true },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/products/form": { validateProductForm: () => ({}) },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({
      rpc: async () => {
        calls.push("rpc");
        return { error: null };
      },
    }) },
  });

  assert.match((await exports.addProductPrice("AD0001", form("2026-11-28", "0"))).message, /greater than 0/i);
  assert.match((await exports.editProductPrice("AD0001", "2026-11-28", form("2026-11-28", "0"))).message, /greater than 0/i);
  assert.deepEqual(calls, []);
  for (const component of ["ProductPriceForm.tsx", "ProductPriceEditForm.tsx"]) {
    const source = fs.readFileSync(new URL(`../components/${component}`, import.meta.url), "utf8");
    assert.match(source, /min="0\.01"/);
  }
});
