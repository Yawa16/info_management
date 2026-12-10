"use server";

import { revalidatePath } from "next/cache";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import { createSupabaseServerClient } from "@/lib/supabase/server";

const TABLES = {
  customer: { key: ["cust_no"], fields: ["cust_no","cust_name","address","pay_terms"] },
  product: { key: ["prod_code"], fields: ["prod_code","description","unit"] },
  pricehist: { key: ["prod_code","eff_date"], fields: ["prod_code","eff_date","unit_price"] },
  employee: { key: ["emp_no"], fields: ["emp_no","first_name","last_name","gender","birth_date","hire_date","sep_date"] },
  job: { key: ["job_code"], fields: ["job_code","job_desc"] },
  department: { key: ["dept_code"], fields: ["dept_code","dept_name"] },
  jobhistory: { key: ["emp_no","job_code","eff_date"], fields: ["emp_no","job_code","eff_date","salary","dept_code"] },
  sales: { key: ["trans_no"], fields: ["trans_no","sales_date","cust_no","emp_no"] },
  salesdetail: { key: ["trans_no","prod_code"], fields: ["trans_no","prod_code","quantity"] },
  payment: { key: ["or_no"], fields: ["or_no","pay_date","amount","trans_no"] },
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
  if (mode === "create") payload.status = "Active";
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
  let query = db.from(table).update({ status, stamp: actorStamp(status === "Inactive" ? "DELETED" : "RESTORED", actor.user.email ?? "admin") });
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
