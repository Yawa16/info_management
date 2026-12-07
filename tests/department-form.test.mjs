import assert from "node:assert/strict";
import test from "node:test";
import { validateDepartmentForm } from "../lib/human-resources/form.ts";

function form(code, name) {
  const values = new FormData();
  values.set("code", code);
  values.set("name", name);
  return values;
}

test("department form trims and normalizes a valid code", () => {
  assert.deepEqual(validateDepartmentForm(form(" d05 ", "  Ops ")), {
    values: { code: "D05", name: "Ops" },
  });
});

test("department form requires a valid code and non-empty name within schema limits", () => {
  assert.equal(validateDepartmentForm(form("", "Operations")).error, "Department code is required.");
  assert.match(validateDepartmentForm(form("D01", " ")).error, /name is required/);
  assert.match(validateDepartmentForm(form("D_001", "Operations")).error, /valid department code/);
  assert.match(validateDepartmentForm(form("D01", "x".repeat(21))).error, /at most 20/);
  assert.match(validateDepartmentForm(form("D-1", "Operations")).error, /valid department code/);
});
