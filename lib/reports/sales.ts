import type { SupabaseClient } from "@supabase/supabase-js";
import type { ReportStatusFilter } from "./master";

export type SalesReportFilters = {
  startDate: string;
  endDate: string;
  topN: number;
  status: ReportStatusFilter;
};

export type SalesReportFormValues = {
  startDate: string;
  endDate: string;
  topN: string;
  status: ReportStatusFilter;
};

export type SalesReportSale = {
  trans_no: string;
  sales_date: string;
  cust_no: string | null;
  customer_name: string | null;
  emp_no: string | null;
  employee_name: string | null;
  status?: "Active" | "Inactive";
  stamp?: string;
};

export type SalesReportLine = {
  trans_no: string;
  prod_code: string;
  product_description: string | null;
  quantity: number;
  line_total: number | null;
};

export type SalesReportData = { sales: SalesReportSale[]; lines: SalesReportLine[] };

export type TopCustomer = {
  cust_no: string;
  customer_name: string | null;
  sales_amount: number;
};

export type TopProduct = {
  prod_code: string;
  product_description: string | null;
  quantity_sold: number;
  sales_amount: number;
};

export type TopSale = SalesReportSale & { sales_amount: number };

const PAGE_SIZE = 1000;
const TRANSACTION_BATCH_SIZE = 100;

function isValidDate(value: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

export function parseSalesReportFilters(
  isManager: boolean,
  params: { startDate?: string | string[]; endDate?: string | string[]; topN?: string | string[]; status?: string | string[] },
  today = new Date().toISOString().slice(0, 10),
) {
  const defaults = {
    startDate: `${today.slice(0, 4)}-01-01`,
    endDate: today,
    topN: "10",
  };
  const startDate = params.startDate === undefined ? defaults.startDate : params.startDate;
  const endDate = params.endDate === undefined ? defaults.endDate : params.endDate;
  const topNText = params.topN === undefined ? defaults.topN : params.topN;
  const status: ReportStatusFilter =
    isManager && (params.status === "Inactive" || params.status === "All")
      ? params.status
      : "Active";
  const formValues: SalesReportFormValues = {
    startDate: typeof startDate === "string" ? startDate : "",
    endDate: typeof endDate === "string" ? endDate : "",
    topN: typeof topNText === "string" ? topNText : "",
    status,
  };

  if (typeof startDate !== "string" || !isValidDate(startDate)) {
    return { formValues, error: "Enter a valid start date." } as const;
  }
  if (typeof endDate !== "string" || !isValidDate(endDate)) {
    return { formValues, error: "Enter a valid end date." } as const;
  }
  if (startDate > endDate) {
    return { formValues, error: "Start date must be on or before end date." } as const;
  }
  if (typeof topNText !== "string" || !/^[1-9]\d*$/.test(topNText)) {
    return { formValues, error: "Top N must be a whole number from 1 to 100." } as const;
  }
  const topN = Number(topNText);
  if (!Number.isSafeInteger(topN) || topN > 100) {
    return { formValues, error: "Top N must be a whole number from 1 to 100." } as const;
  }

  return {
    formValues,
    filters: { startDate, endDate, topN, status },
  } as const;
}

export async function loadSalesReportData(
  client: SupabaseClient,
  isManager: boolean,
  filters: SalesReportFilters,
): Promise<SalesReportData> {
  const sales: SalesReportSale[] = [];
  for (let from = 0; ; from += PAGE_SIZE) {
    let rowsQuery;
    if (isManager) {
      rowsQuery = client
        .from("sales_management")
        .select("trans_no,sales_date,cust_no,customer_name,emp_no,employee_name,status,stamp")
        .gte("sales_date", filters.startDate)
        .lte("sales_date", filters.endDate)
        .order("sales_date", { ascending: false })
        .order("trans_no", { ascending: false })
        .range(from, from + PAGE_SIZE - 1);
      if (filters.status !== "All") rowsQuery = rowsQuery.eq("status", filters.status);
    } else {
      rowsQuery = client
        .from("sales_management")
        .select("trans_no,sales_date,cust_no,customer_name,emp_no,employee_name")
        .eq("status", "Active")
        .gte("sales_date", filters.startDate)
        .lte("sales_date", filters.endDate)
        .order("sales_date", { ascending: false })
        .order("trans_no", { ascending: false })
        .range(from, from + PAGE_SIZE - 1);
    }

    const result = await rowsQuery.overrideTypes<SalesReportSale[], { merge: false }>();
    if (result.error) {
      console.error("Unable to load sales report transactions.", {
        code: result.error.code,
        message: result.error.message,
      });
      throw new Error("Unable to load sales report transactions.");
    }
    sales.push(...result.data);
    if (result.data.length < PAGE_SIZE) break;
  }

  const lines: SalesReportLine[] = [];
  const transactionNumbers = sales.map((sale) => sale.trans_no).filter(Boolean);
  for (let offset = 0; offset < transactionNumbers.length; offset += TRANSACTION_BATCH_SIZE) {
    const batch = transactionNumbers.slice(offset, offset + TRANSACTION_BATCH_SIZE);
    for (let from = 0; ; from += PAGE_SIZE) {
      const result = await client
        .from("sales_detail_management")
        .select("trans_no,prod_code,product_description,quantity,line_total")
        .in("trans_no", batch)
        .eq("status", "Active")
        .order("trans_no")
        .order("prod_code")
        .range(from, from + PAGE_SIZE - 1)
        .overrideTypes<SalesReportLine[], { merge: false }>();
      if (result.error) {
        console.error("Unable to load active sale details for report.", {
          code: result.error.code,
          message: result.error.message,
        });
        throw new Error("Unable to load active sale details for report.");
      }
      lines.push(...result.data);
      if (result.data.length < PAGE_SIZE) break;
    }
  }

  return { sales, lines };
}

function toScaledNumber(value: number, scale: number) {
  return Number.isFinite(value) ? Math.round(value * scale) : 0;
}

export function rankTopCustomers(data: SalesReportData, topN: number): TopCustomer[] {
  const salesByTransaction = new Map(data.sales.map((sale) => [sale.trans_no, sale]));
  const incompleteTransactions = new Set(
    data.lines.filter((line) => line.line_total === null).map((line) => line.trans_no),
  );
  const totals = new Map<string, TopCustomer & { scaledAmount: number }>();
  for (const line of data.lines) {
    if (line.line_total === null || incompleteTransactions.has(line.trans_no)) continue;
    const sale = salesByTransaction.get(line.trans_no);
    if (!sale?.cust_no) continue;
    const row = totals.get(sale.cust_no) ?? {
      cust_no: sale.cust_no,
      customer_name: sale.customer_name,
      scaledAmount: 0,
      sales_amount: 0,
    };
    row.scaledAmount += toScaledNumber(Number(line.line_total), 10000);
    row.sales_amount = row.scaledAmount / 10000;
    totals.set(sale.cust_no, row);
  }
  return [...totals.values()]
    .sort((a, b) => b.scaledAmount - a.scaledAmount || a.cust_no.localeCompare(b.cust_no))
    .slice(0, topN)
    .map((row) => ({
      cust_no: row.cust_no,
      customer_name: row.customer_name,
      sales_amount: row.sales_amount,
    }));
}

export function rankTopProducts(data: SalesReportData, topN: number): TopProduct[] {
  const totals = new Map<string, TopProduct & { scaledQuantity: number; scaledAmount: number }>();
  for (const line of data.lines) {
    const row = totals.get(line.prod_code) ?? {
      prod_code: line.prod_code,
      product_description: line.product_description,
      scaledQuantity: 0,
      scaledAmount: 0,
      quantity_sold: 0,
      sales_amount: 0,
    };
    row.scaledQuantity += toScaledNumber(Number(line.quantity), 100);
    if (line.line_total !== null) row.scaledAmount += toScaledNumber(Number(line.line_total), 10000);
    row.quantity_sold = row.scaledQuantity / 100;
    row.sales_amount = row.scaledAmount / 10000;
    totals.set(line.prod_code, row);
  }
  return [...totals.values()]
    .sort((a, b) => b.scaledQuantity - a.scaledQuantity || a.prod_code.localeCompare(b.prod_code))
    .slice(0, topN)
    .map((row) => ({
      prod_code: row.prod_code,
      product_description: row.product_description,
      quantity_sold: row.quantity_sold,
      sales_amount: row.sales_amount,
    }));
}

export function rankTopSales(data: SalesReportData, topN: number): TopSale[] {
  const incompleteTransactions = new Set(
    data.lines.filter((line) => line.line_total === null).map((line) => line.trans_no),
  );
  const totals = new Map<string, number>();
  for (const line of data.lines) {
    if (line.line_total === null || incompleteTransactions.has(line.trans_no)) continue;
    totals.set(
      line.trans_no,
      (totals.get(line.trans_no) ?? 0) + toScaledNumber(Number(line.line_total), 10000),
    );
  }
  return data.sales
    .filter((sale) => !incompleteTransactions.has(sale.trans_no))
    .map((sale) => ({ ...sale, sales_amount: (totals.get(sale.trans_no) ?? 0) / 10000 }))
    .sort((a, b) => b.sales_amount - a.sales_amount || a.trans_no.localeCompare(b.trans_no))
    .slice(0, topN);
}
