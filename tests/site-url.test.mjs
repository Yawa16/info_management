import assert from "node:assert/strict";
import test from "node:test";
import { resolveSiteUrl } from "../lib/site-url-config.ts";

test("uses the deployment hostname for Vercel Preview callbacks", () => {
  assert.equal(
    resolveSiteUrl({
      vercelEnvironment: "preview",
      vercelUrl: "preview-example.vercel.app",
      nodeEnvironment: "production",
    }),
    "https://preview-example.vercel.app",
  );
});

test("prefers an explicitly configured site URL", () => {
  assert.equal(
    resolveSiteUrl({
      siteUrl: "https://erp.example.com",
      vercelEnvironment: "preview",
      vercelUrl: "preview-example.vercel.app",
      nodeEnvironment: "production",
    }),
    "https://erp.example.com",
  );
});

test("requires an explicit URL outside Vercel Preview", () => {
  assert.throws(
    () =>
      resolveSiteUrl({
        vercelEnvironment: "production",
        vercelUrl: "erp-production.vercel.app",
        nodeEnvironment: "production",
      }),
    /NEXT_PUBLIC_SITE_URL/,
  );
});

test("requires HTTPS in production", () => {
  assert.throws(
    () =>
      resolveSiteUrl({
        siteUrl: "http://localhost:3000",
        nodeEnvironment: "production",
      }),
    /must use HTTPS/,
  );
});
