import type { SupabaseClient } from "@supabase/supabase-js";

function stampActor(stamp: string | undefined) {
  return stamp?.match(/^\S+\s+(\S+)\s+/)?.[1] ?? null;
}

function escapePostgrestValue(value: string) {
  return value
    .replace(/\\/g, "\\\\")
    .replace(/"/g, '\\"')
    .replace(/[%_*]/g, "\\$&");
}

export async function loadStampActorNames(
  client: SupabaseClient,
  stamps: Array<string | undefined>,
  entity: string,
) {
  const actors = [
    ...new Set(
      stamps
        .map(stampActor)
        .filter((actor): actor is string => actor !== null && actor.toLowerCase() !== "system"),
    ),
  ];
  if (actors.length === 0) return new Map<string, string>();

  const filters = actors.map((actor) => {
    if (/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(actor)) {
      return `id.eq.${actor}`;
    }
    const email = escapePostgrestValue(actor);
    return actor.includes("@")
      ? `email.eq."${email}"`
      : `email.ilike."${email}@%"`;
  });
  const { data, error } = await client
    .from("profiles")
    .select("id,first_name,email")
    .or(filters.join(","))
    .overrideTypes<Array<{ id: string; first_name: string | null; email: string | null }>, { merge: false }>();

  if (error) {
    console.error(`Unable to load ${entity} stamp actors.`, {
      code: error.code,
      message: error.message,
    });
    throw new Error(`Unable to load ${entity.toLowerCase()} stamp actors.`);
  }

  const names = new Map<string, string>();
  for (const profile of data ?? []) {
    const firstName = profile.first_name?.trim();
    if (!firstName) continue;
    names.set(profile.id.toLowerCase(), firstName);
    if (profile.email) {
      names.set(profile.email.toLowerCase(), firstName);
      names.set(profile.email.split("@")[0].toLowerCase(), firstName);
    }
  }
  return names;
}

export function formatAuditStamp(
  stamp: string | undefined,
  actorNames: ReadonlyMap<string, string>,
) {
  if (!stamp) return "—";
  const match = /^(\S+)\s+(\S+)\s+(.+)$/.exec(stamp);
  if (!match) return stamp;

  const [, action, actor, timestamp] = match;
  const displayName =
    actor.toLowerCase() === "system"
      ? "System"
      : actorNames.get(actor.toLowerCase()) ?? "Unknown account";
  return `${action} ${displayName} ${timestamp}`;
}
