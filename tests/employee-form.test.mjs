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
    jobCode: "J001",
    departmentCode: "D01",
    effectiveDate: "2020-01-01",
    salary: "45000.50",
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
      jobCode: "J001",
      departmentCode: "D01",
      effectiveDate: "2020-01-01",
      salary: 45000.5,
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

test("JobHistory assignment data must be valid and salary is required on creation", () => {
  assert.match(validateEmployeeForm(form({ jobCode: "" })).error, /valid job/);
  assert.match(validateEmployeeForm(form({ departmentCode: "" })).error, /valid department/);
  assert.match(validateEmployeeForm(form({ effectiveDate: "2019-12-31" })).error, /on or after the hire date/);
  assert.match(validateEmployeeForm(form({ salary: "" })).error, /Salary is required/);
  assert.match(validateEmployeeForm(form({ salary: "100.999" })).error, /salary from 0/);
  assert.equal(validateEmployeeForm(form({ salary: "" }), undefined, true).values.salary, null);
});
