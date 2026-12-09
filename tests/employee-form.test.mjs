import assert from "node:assert/strict";
import test from "node:test";
import { validateEmployeeForm } from "../lib/human-resources/employee-form.ts";

function form(overrides = {}) {
  const data = new FormData();
  for (const [key, value] of Object.entries({
    employeeNo: "e1234",
    firstName: "Ada",
    lastName: "Lovelace",
    gender: "F",
    birthDate: "1990-01-01",
    hireDate: "2020-01-01",
    separationDate: "",
    ...overrides,
  })) {
    data.set(key, value);
  }
  return data;
}

test("employee fields and dates are normalized and valid", () => {
  assert.deepEqual(validateEmployeeForm(form()), {
    values: {
      employeeNo: "E1234",
      firstName: "Ada",
      lastName: "Lovelace",
      gender: "F",
      birthDate: "1990-01-01",
      hireDate: "2020-01-01",
      separationDate: null,
    },
  });
});

test("required identity fields and schema-specific field limits are enforced", () => {
  assert.match(validateEmployeeForm(form({ employeeNo: "" })).error, /Employee number is required/);
  assert.match(validateEmployeeForm(form({ firstName: " ".repeat(1) })).error, /First name is required/);
  assert.match(
    validateEmployeeForm(form({ employeeNo: "E12345" }), { employeeNo: 5, firstName: 15, lastName: 15 }).error,
    /up to 5/,
  );
  assert.match(
    validateEmployeeForm(form({ firstName: "A".repeat(16) }), { employeeNo: 5, firstName: 15, lastName: 15 }).error,
    /at most 15/,
  );
  assert.match(validateEmployeeForm(form({ gender: "X" })).error, /valid gender/);
});

test("invalid calendar dates and separation before hire are rejected", () => {
  assert.match(validateEmployeeForm(form({ birthDate: "2023-02-29" })).error, /valid birth date/);
  assert.match(validateEmployeeForm(form({ separationDate: "2019-12-31" })).error, /cannot be earlier/);
  assert.match(validateEmployeeForm(form({ separationDate: "2021-02-30" })).error, /valid separation date/);
  assert.match(validateEmployeeForm(form({ birthDate: "2020-01-02" })).error, /on or before the hire date/);
});

test("basic Employee form does not require Job History assignment fields", () => {
  const result = validateEmployeeForm(form());
  assert.equal(result.error, undefined);
  assert.equal("jobCode" in result.values, false);
  assert.equal("departmentCode" in result.values, false);
});
