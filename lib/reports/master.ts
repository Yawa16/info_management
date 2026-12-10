import type { SupabaseClient } from "@supabase/supabase-js";
import { getCurrentProductPrices, type CurrentProductPrice } from "../products/list";

export type ReportStatusFilter = "Active" | "Inactive" | "All";

export type ProductMasterRow = {
  prod_code: string;
  description: string | null;
  unit: string | null;
  status?: "Active" | "Inactive";
  stamp?: string;
};

export type EmployeeReportRow = {
  emp_no: string;
  last_name: string | null;
  first_name: string | null;
  gender: string | null;
  birth_date: string | null;
  hire_date: string | null;
  sep_date: string | null;
  status?: "Active" | "Inactive";
  stamp?: string;
};

const PAGE_SIZE = 1000;
const PRODUCT_BATCH_SIZE = 100;

export function reportStatusOptions(isManager: boolean, params: { status?: string | string[] }) {
  const status: ReportStatusFilter =
    isManager && (params.status === "Inactive" || params.status === "All")
      ? params.status
      : "Active";
  return { status };
}

export async function loadProductMasterList(
  client: SupabaseClient,
  isManager: boolean,
  status: ReportStatusFilter,
  asOfDate = new Date().toISOString().slice(0, 10),
) {
  const products: ProductMasterRow[] = [];
  for (let from = 0; ; from += PAGE_SIZE) {
    const to = from + PAGE_SIZE - 1;
    let typedResult;
    if (isManager) {
      let query = client
        .from("product")
        .select("prod_code,description,unit,status,stamp")
        .order("prod_code")
        .range(from, to);
      if (status !== "All") query = query.eq("status", status);
      typedResult = await query.overrideTypes<ProductMasterRow[], { merge: false }>();
    } else {
      typedResult = await client
        .from("product")
        .select("prod_code,description,unit")
        .eq("status", "Active")
        .order("prod_code")
        .range(from, to)
        .overrideTypes<ProductMasterRow[], { merge: false }>();
    }
    if (typedResult.error) {
      console.error("Unable to load Product Master List.", {
        code: typedResult.error.code,
        message: typedResult.error.message,
      });
      throw new Error("Unable to load Product Master List.");
    }
    products.push(...typedResult.data);
    if (typedResult.data.length < PAGE_SIZE) break;
  }

  const priceRows: Record<string, unknown>[] = [];
  const productCodes = products.map((product) => product.prod_code);
  for (let offset = 0; offset < productCodes.length; offset += PRODUCT_BATCH_SIZE) {
    const batch = productCodes.slice(offset, offset + PRODUCT_BATCH_SIZE);
    for (let from = 0; ; from += PAGE_SIZE) {
      const result = await client
        .from("pricehist")
        .select("prodcode,effdate,unitprice,status,is_deleted,stamp")
        .in("prodcode", batch)
        .eq("status", "Active")
        .lte("effdate", asOfDate)
        .order("effdate", { ascending: false })
        .range(from, from + PAGE_SIZE - 1)
        .overrideTypes<Record<string, unknown>[], { merge: false }>();
      if (result.error) {
        console.error("Unable to load Product Master List prices.", {
          code: result.error.code,
          message: result.error.message,
        });
        throw new Error("Unable to load Product Master List prices.");
      }
      priceRows.push(...result.data);
      if (result.data.length < PAGE_SIZE) break;
    }
  }

  const prices: Record<string, CurrentProductPrice> = getCurrentProductPrices(
    priceRows,
    productCodes,
    asOfDate,
  );
  return { products, prices };
}

export async function loadEmployeeReport(
  client: SupabaseClient,
  isManager: boolean,
  status: ReportStatusFilter,
  includeSeparated: boolean,
  asOfDate = new Date().toISOString().slice(0, 10),
) {
  const employees: EmployeeReportRow[] = [];
  for (let from = 0; ; from += PAGE_SIZE) {
    const to = from + PAGE_SIZE - 1;
    let typedResult;
    if (isManager) {
      let query = client
        .from("employee_management")
        .select("emp_no,last_name,first_name,gender,birth_date,hire_date,sep_date,status,stamp")
        .order("emp_no")
        .range(from, to);
      if (status !== "All") query = query.eq("status", status);
      if (!includeSeparated) query = query.or(`sep_date.is.null,sep_date.gte.${asOfDate}`);
      typedResult = await query.overrideTypes<EmployeeReportRow[], { merge: false }>();
    } else {
      let query = client
        .from("employee_management")
        .select("emp_no,last_name,first_name,gender,birth_date,hire_date,sep_date")
        .eq("status", "Active")
        .order("emp_no")
        .range(from, to);
      if (!includeSeparated) query = query.or(`sep_date.is.null,sep_date.gte.${asOfDate}`);
      typedResult = await query.overrideTypes<EmployeeReportRow[], { merge: false }>();
    }
    if (typedResult.error) {
      console.error("Unable to load employee report.", {
        code: typedResult.error.code,
        message: typedResult.error.message,
      });
      throw new Error("Unable to load employee report.");
    }
    employees.push(...typedResult.data);
    if (typedResult.data.length < PAGE_SIZE) break;
  }
  return employees;
}
