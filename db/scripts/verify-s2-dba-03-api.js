const path = require("node:path");
const dotenv = require("dotenv");

const repoRoot = path.resolve(__dirname, "../..");
dotenv.config({ path: path.join(repoRoot, ".env.local") });
dotenv.config({ path: path.join(repoRoot, ".env") });

function requiredEnv(name) {
  const value = process.env[name];
  if (!value) {
    throw new Error(`${name} is required for authenticated API verification.`);
  }
  return value;
}

function assertAuthenticatedToken(accessToken) {
  const tokenParts = accessToken.split(".");
  if (tokenParts.length !== 3) {
    throw new Error("SUPABASE_TEST_ACCESS_TOKEN must be a Supabase user access token.");
  }

  let claims;
  try {
    claims = JSON.parse(Buffer.from(tokenParts[1], "base64url").toString("utf8"));
  } catch {
    throw new Error("SUPABASE_TEST_ACCESS_TOKEN has an invalid JWT payload.");
  }
  if (claims.role !== "authenticated") {
    throw new Error("SUPABASE_TEST_ACCESS_TOKEN must have the authenticated role.");
  }
  if (claims.exp && claims.exp <= Math.floor(Date.now() / 1000)) {
    throw new Error("SUPABASE_TEST_ACCESS_TOKEN has expired.");
  }
}

async function fetchActiveCodes(apiUrl, headers, table) {
  const url = new URL(`/rest/v1/${table}`, apiUrl);
  url.searchParams.set("select", "code,sort_order");
  url.searchParams.set("status", "eq.Active");
  url.searchParams.set("order", "sort_order.asc");

  const response = await fetch(url, { headers });
  const text = await response.text();
  let result;
  try {
    result = JSON.parse(text);
  } catch {
    throw new Error(`${table} API returned a non-JSON response (HTTP ${response.status}).`);
  }

  if (!response.ok) {
    const detail = result.message || result.code || response.statusText;
    throw new Error(`${table} API request failed (HTTP ${response.status}): ${detail}`);
  }
  if (!Array.isArray(result)) {
    throw new Error(`${table} API returned an unexpected response shape.`);
  }
  return result.map((row) => row.code);
}

async function verifyLookup(apiUrl, headers, table, expectedCodes) {
  const actualCodes = await fetchActiveCodes(apiUrl, headers, table);
  if (JSON.stringify(actualCodes) !== JSON.stringify(expectedCodes)) {
    throw new Error(
      `${table} active values differ from the expected ordered list: ${actualCodes.join(", ")}`,
    );
  }
  console.log(`PASS: authenticated ${table} API returned ${actualCodes.length} active values.`);
}

async function main() {
  const apiUrl = requiredEnv("DEV_SUPABASE_URL").replace(/\/+$/, "");
  const anonKey = requiredEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY");
  const accessToken = requiredEnv("SUPABASE_TEST_ACCESS_TOKEN");
  assertAuthenticatedToken(accessToken);

  const parsedApiUrl = new URL(apiUrl);
  const localHosts = new Set(["localhost", "127.0.0.1", "::1"]);
  if (
    parsedApiUrl.protocol !== "https:"
    && !(parsedApiUrl.protocol === "http:" && localHosts.has(parsedApiUrl.hostname))
  ) {
    throw new Error("DEV_SUPABASE_URL must use HTTPS, except for local development.");
  }

  const configuredAppUrl = process.env.NEXT_PUBLIC_SUPABASE_URL;
  if (
    configuredAppUrl
    && new URL(configuredAppUrl).origin !== parsedApiUrl.origin
  ) {
    throw new Error("DEV_SUPABASE_URL must match NEXT_PUBLIC_SUPABASE_URL.");
  }

  const headers = {
    apikey: anonKey,
    Authorization: `Bearer ${accessToken}`,
    Accept: "application/json",
  };

  await verifyLookup(apiUrl, headers, "pay_terms", [
    "Net 15",
    "Net 30",
    "Net 45",
    "COD",
    "Prepaid",
  ]);
  await verifyLookup(apiUrl, headers, "unit_of_measure", [
    "pcs",
    "can",
    "pair",
    "meter",
    "box",
    "kg",
    "liter",
  ]);
  console.log("Authenticated lookup API verification passed; no data was changed.");
}

main().catch((error) => {
  console.error(`S2-DBA-03 API verification failed: ${error.message}`);
  process.exitCode = 1;
});
