"use server";

import { revalidatePath } from "next/cache";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import { createSupabaseServerClient } from "@/lib/supabase/server";

const TABLES = {
  customer: { key: ["cust_no"], fields: ["cust_no","cust_name","address","pay_terms"], statusField: "status" },
  product: { key: ["prod_code"], fields: ["prod_code","description","unit"], statusField: "status" },
  pricehist: { key: ["prodcode","effdate"], fields: ["prodcode","effdate","unitprice"], statusField: "status" },
  employee: { key: ["empno"], fields: ["empno","firstname","lastname","gender","birthdate","hiredate","sepdate"], statusField: "is_deleted" },
  job: { key: ["jobcode"], fields: ["jobcode","jobdesc"], statusField: "is_deleted" },
  department: { key: ["deptcode"], fields: ["deptcode","deptname"], statusField: "is_deleted" },
  jobhistory: { key: ["empno","jobcode","effdate"], fields: ["empno","jobcode","effdate","salary","deptcode"], statusField: "is_deleted" },
  sales: { key: ["transno"], fields: ["transno","salesdate","custno","empno"], statusField: "is_deleted" },
  salesdetail: { key: ["transno","prodcode"], fields: ["transno","prodcode","quantity"], statusField: "is_deleted" },
  payment: { key: ["orno"], fields: ["orno","paydate","amount","transno"], statusField: "is_deleted" },
} as const;

type TableName = keyof typeof TABLES;
type MutationResult = { error: { message: string } | null };
type QueryBuilder = PromiseLike<MutationResult> & {
  eq(column: string, value: string): QueryBuilder;
};
type DynamicTable = {
  update(values: Record<string, unknown>): QueryBuilder;
  insert(values: Record<string, unknown>): Promise<MutationResult>;
};
type DynamicDb = { from(table: string): DynamicTable };

async function getAuthorizedActor() {
  const supabase = await createSupabaseServerClient();
  const { data: { user }, error } = await supabase.auth.getUser();
  if (error || !user) return null;
  const admin = createSupabaseAdminClient();
  const { data: profile, error: profileError } = await admin
    .from("profiles")
    .select("role, approval_status, is_blocked")
    .eq("id", user.id)
    .maybeSingle();
  if (profileError || !profile || profile.approval_status !== "approved" || profile.is_blocked) return null;
  if (!["admin", "superadmin"].includes(profile.role)) return null;
  return { user, admin };
}

function actorStamp(action: string, email: string) {
  const now = new Date();
  const date = now.toLocaleString("en-US", { timeZone: "Asia/Manila", year: "numeric", month: "2-digit", day: "2-digit", hour: "numeric", minute: "2-digit", hour12: true });
  return `${action} ${email.slice(0, 32)} ${date}`;
}

export async function saveErpRecord(formData: FormData) {
  const actor = await getAuthorizedActor();
  if (!actor) throw new Error("Only approved Admins and Superadmins can manage ERP records.");
  const table = String(formData.get("table") ?? "") as TableName;
  const config = TABLES[table];
  if (!config) throw new Error("Unsupported ERP table.");
  const mode = String(formData.get("mode") ?? "create");
  const payload: Record<string, unknown> = {};
  for (const field of config.fields) {
    const raw = formData.get(field);
    const value = typeof raw === "string" ? raw.trim() : "";
    if (value !== "") {
      if (["unit_price","salary","quantity","amount"].includes(field)) {
        const number = Number(value);
        if (!Number.isFinite(number) || number < 0) throw new Error(`Invalid value for ${field}.`);
        payload[field] = number;
      } else {
        payload[field] = value;
      }
    } else if (["address","pay_terms","gender","birth_date","sep_date","dept_code"].includes(field)) {
      payload[field] = null;
    }
  }
  for (const key of config.key) {
    if (!payload[key] && mode === "create") throw new Error(`Missing required field: ${key}`);
  }
  if (mode === "create") payload[config.statusField] = config.statusField === "status" ? "Active" : false;
  payload.stamp = actorStamp(mode === "edit" ? "UPDATED" : "CREATED", actor.user.email ?? "admin");
  const db = actor.admin as unknown as DynamicDb;
  if (mode === "edit") {
    let query = db.from(table).update(payload);
    for (const key of config.key) {
      const original = String(formData.get(`original_${key}`) ?? "");
      if (!original) throw new Error("Missing record key.");
      query = query.eq(key, original);
    }
    const { error } = await query;
    if (error) throw new Error(error.message);
  } else {
    const { error } = await db.from(table).insert(payload);
    if (error) throw new Error(error.message);
  }
  revalidatePath("/dashboard");
  revalidatePath("/customer");
  revalidatePath("/products");
  revalidatePath("/human-resources");
  revalidatePath("/sales");
  revalidatePath("/reports");
}

export async function setErpRecordStatus(formData: FormData) {
  const actor = await getAuthorizedActor();
  if (!actor) throw new Error("Only approved Admins and Superadmins can manage ERP records.");
  const table = String(formData.get("table") ?? "") as TableName;
  const config = TABLES[table];
  if (!config) throw new Error("Unsupported ERP table.");
  const status = String(formData.get("status") ?? "");
  if (status !== "Active" && status !== "Inactive") throw new Error("Invalid status.");
  const db = actor.admin as unknown as DynamicDb;
  const storedStatus = config.statusField === "status" ? status : status === "Inactive";
  let query = db.from(table).update({ [config.statusField]: storedStatus, stamp: actorStamp(status === "Inactive" ? "DELETED" : "RESTORED", actor.user.email ?? "admin") });
  for (const key of config.key) {
    const value = String(formData.get(`key_${key}`) ?? "");
    if (!value) throw new Error("Missing record key.");
    query = query.eq(key, value);
  }
  const { error } = await query;
  if (error) throw new Error(error.message);
  revalidatePath("/dashboard");
  revalidatePath("/customer");
  revalidatePath("/products");
  revalidatePath("/human-resources");
  revalidatePath("/sales");
  revalidatePath("/reports");
}
