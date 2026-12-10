import "server-only";

import { redirect } from "next/navigation";
import { requireApprovedUser } from "@/lib/auth/access";
import { MODULES, type ModuleKey } from "@/lib/auth/modules";
import {
  canAccessModule,
  isManagerRole,
  loadAccessSnapshot,
  type AccessSnapshot,
} from "@/lib/auth/rights-check";
import { countCustomersByStatus } from "@/lib/customers/list";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

export const NO_ACCESS_PATH = "/no-access";

export async function getAccessSnapshot(userId: string) {
  return loadAccessSnapshot(createSupabaseAdminClient(), userId);
}

// Page / server action guard: signed-in, active and holding the right, else
// redirect to the "No access" page. Call it first in every module page.
export async function requireRight(moduleKey: ModuleKey, action?: string) {
  const { user } = await requireApprovedUser();
  const snapshot = await getAccessSnapshot(user.id);

  if (!snapshot || !canAccessModule(snapshot, moduleKey, action)) {
    redirect(NO_ACCESS_PATH);
  }
  return { user, snapshot };
}

export async function requireManager(superadminOnly = false) {
  const { user } = await requireApprovedUser();
  const snapshot = await getAccessSnapshot(user.id);

  if (
    !snapshot ||
    (superadminOnly ? snapshot.role !== "superadmin" : !isManagerRole(snapshot.role))
  ) {
    redirect(NO_ACCESS_PATH);
  }
  return { user, snapshot };
}

// Non-redirecting variant for route handlers, which must answer with a status.
export async function hasRight(
  userId: string,
  moduleKey: ModuleKey,
  action?: string,
) {
  const snapshot = await getAccessSnapshot(userId);
  return Boolean(snapshot && canAccessModule(snapshot, moduleKey, action));
}

export type ModuleStat = {
  value: number | null;
  caption: string;
  inactive?: number | null;
};

async function countByStatus(
  table: string,
  status: "Active" | "Inactive",
): Promise<number | null> {
  const { count, error } = await createSupabaseAdminClient()
    .from(table)
    .select("*", { count: "exact", head: true })
    .eq("status", status);

  if (error) {
    console.error("Unable to load dashboard statistic.", {
      table,
      code: error.code,
      message: error.message,
    });
    return null;
  }
  return count ?? 0;
}

async function countPaymentsThisMonth(): Promise<number | null> {
  const now = new Date();
  const monthStart = new Date(
    Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1),
  )
    .toISOString()
    .slice(0, 10);
  const nextMonthStart = new Date(
    Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + 1, 1),
  )
    .toISOString()
    .slice(0, 10);
  const pageSize = 1000;
  let total = 0;
  const client = createSupabaseAdminClient();

  for (let from = 0; ; from += pageSize) {
    const { data, error } = await client
      .from("payment")
      .select("amount")
      .eq("is_deleted", false)
      .gte("paydate", monthStart)
      .lt("paydate", nextMonthStart)
      .order("orno")
      .range(from, from + pageSize - 1);

    if (error) {
      console.error("Unable to load monthly payment statistic.", {
        code: error.code,
        message: error.message,
      });
      return null;
    }

    for (const payment of data ?? []) {
      const amount = Number(payment.amount);
      if (!Number.isFinite(amount)) {
        console.error("Monthly payment statistic contains an invalid amount.", {
          amount: payment.amount,
        });
        return null;
      }
      total += amount;
    }

    if (!data || data.length < pageSize) break;
  }

  return total;
}

async function countActiveSales(): Promise<number | null> {
  const { count, error } = await createSupabaseAdminClient()
    .from("sales_active")
    .select("transno", { count: "exact", head: true });

  if (error) {
    console.error("Unable to load active sales statistic.", {
      code: error.code,
      message: error.message,
    });
    return null;
  }
  return count ?? 0;
}

async function countActiveEmployees(): Promise<number | null> {
  const { count, error } = await createSupabaseAdminClient()
    .from("employee")
    .select("*", { count: "exact", head: true })
    .eq("is_deleted", false);

  if (error) {
    console.error("Unable to load employee dashboard statistic.", {
      code: error.code,
      message: error.message,
    });
    return null;
  }
  return count ?? 0;
}

// Real counts, fetched only for modules the user can open.
export async function getDashboardStats(snapshot: AccessSnapshot) {
  const allowed = (key: ModuleKey) => canAccessModule(snapshot, key);
  const [customers, products, employees, sales, payments] =
    await Promise.all([
      allowed("customers")
        ? countCustomersByStatus(createSupabaseAdminClient())
        : null,
      allowed("products")
        ? Promise.all([
            countByStatus("product", "Active"),
            countByStatus("product", "Inactive"),
          ])
        : null,
      allowed("human-resources") ? countActiveEmployees() : null,
      allowed("sales") ? countActiveSales() : null,
      allowed("sales") ? countPaymentsThisMonth() : null,
    ]);

  const stats: Record<string, ModuleStat> = {
    customers: {
      value: customers?.Active ?? null,
      caption: "Active customers",
      inactive: customers?.Inactive ?? null,
    },
    products: {
      value:
        products?.[0] == null || products[1] == null
          ? null
          : products[0] + products[1],
      caption:
        products?.[0] == null || products[1] == null
          ? "Product counts unavailable"
          : `${products[0]} active · ${products[1]} inactive`,
      inactive: products?.[1] ?? null,
    },
    employees: { value: employees, caption: "Active employees" },
    sales: { value: sales, caption: "Active sales transactions" },
    payments: { value: payments, caption: "Payments received this month" },
  };
  return stats;
}

export function getAllowedModuleKeys(snapshot: AccessSnapshot) {
  return MODULES.filter((module) => canAccessModule(snapshot, module.key)).map(
    (module) => module.key,
  );
}
