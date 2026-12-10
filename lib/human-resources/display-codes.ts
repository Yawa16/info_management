import type { SupabaseClient } from "@supabase/supabase-js";

export type HrCodeEntity = "employee" | "job" | "department";

type HrDisplayCodeRow = {
  source_code: string;
  display_code: string;
};

export async function loadHrDisplayCodes(
  client: SupabaseClient,
  entity: HrCodeEntity,
  sourceCodes: string[],
) {
  const uniqueCodes = Array.from(new Set(sourceCodes));
  if (uniqueCodes.length === 0) return new Map<string, string>();

  const { data, error } = await client
    .from("hr_display_codes")
    .select("source_code,display_code")
    .eq("entity", entity)
    .in("source_code", uniqueCodes)
    .overrideTypes<HrDisplayCodeRow[], { merge: false }>();

  if (error || !data) {
    console.error(`Unable to load ${entity} display codes.`, {
      code: error?.code,
      message: error?.message ?? "Display-code mapping rows were not returned.",
    });
    throw new Error(`Unable to load ${entity} display codes.`);
  }

  const displayCodes = new Map(data.map(({ source_code, display_code }) => [source_code, display_code]));
  const missingCodes = uniqueCodes.filter((sourceCode) => !displayCodes.has(sourceCode));
  if (missingCodes.length > 0) {
    console.error(`Missing ${entity} display-code mappings.`, { count: missingCodes.length });
    throw new Error(`Some ${entity} display codes are not configured.`);
  }
  return displayCodes;
}
