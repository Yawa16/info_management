import assert from "node:assert/strict";
import test from "node:test";
import { validateJobForm } from "../lib/human-resources/form.ts";

function form(code, description) {
  const data = new FormData();
  if (code !== undefined) data.set("code", code);
  if (description !== undefined) data.set("description", description);
  return data;
}

test("job code and description are required and normalized", () => {
  assert.match(validateJobForm(form("", "Engineer")).error, /code is required/);
  assert.match(validateJobForm(form("J-001", " ")).error, /description is required/);
  assert.deepEqual(validateJobForm(form(" j-001 ", " Software Engineer ")), {
    values: { code: "J-001", description: "Software Engineer" },
  });
});

test("job fields enforce the database limits and reject invalid codes", () => {
  assert.match(validateJobForm(form("JOB CODE", "Engineer")).error, /valid job code/);
  assert.match(validateJobForm(form("J".repeat(11), "Engineer")).error, /valid job code/);
  assert.match(validateJobForm(form("J-001", "D".repeat(51))).error, /at most 50 characters/);
});
