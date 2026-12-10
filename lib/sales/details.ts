import type { SupabaseClient } from "@supabase/supabase-js";

export type SaleDetail = {
  trans_no: string;
  prod_code: string;
  product_description: string | null;
  quantity: number;
  unit_price: number | null;
  line_total: number | null;
  status?: "Active" | "Inactive";
  stamp?: string;
};

export type SaleDetailStatusFilter = "Active" | "Inactive" | "All";

export function saleDetailOptions(
  isManager: boolean,
  params: { status?: string | string[] },
) {
  const status: SaleDetailStatusFilter =
    isManager && (params.status === "Inactive" || params.status === "All")
      ? params.status
      : "Active";
  return { status };
}

export async function loadSaleDetails(
  client: SupabaseClient,
  transactionNumber: string,
  isManager: boolean,
  options: ReturnType<typeof saleDetailOptions>,
) {
  const status = isManager ? options.status : "Active";
  let query = client
    .from("sales_detail_management")
    .select(
      isManager
        ? "trans_no,prod_code,product_description,quantity,unit_price,line_total,status,stamp"
        : "trans_no,prod_code,product_description,quantity,unit_price,line_total",
      { count: "exact" },
    )
    .eq("trans_no", transactionNumber)
    .order("prod_code");
  if (status !== "All") query = query.eq("status", status);

  const [rows, active, inactive] = await Promise.all([
    query.overrideTypes<SaleDetail[], { merge: false }>(),
    isManager
      ? client
          .from("sales_detail_management")
          .select("trans_no", { count: "exact", head: true })
          .eq("trans_no", transactionNumber)
          .eq("status", "Active")
      : Promise.resolve(null),
    isManager
      ? client
          .from("sales_detail_management")
          .select("trans_no", { count: "exact", head: true })
          .eq("trans_no", transactionNumber)
          .eq("status", "Inactive")
      : Promise.resolve(null),
  ]);

  const error = rows.error ?? active?.error ?? inactive?.error;
  if (error || rows.count === null || (isManager && (active?.count == null || inactive?.count == null))) {
    console.error("Unable to load Sale Details.", {
      code: error?.code,
      message: error?.message ?? "Sale Detail count was not returned.",
    });
    throw new Error("Unable to load sale details.");
  }

  const saleTotal = rows.data.reduce((total, line) => {
    return line.line_total === null ? total : total + Number(line.line_total);
  }, 0);

  return {
    lines: rows.data,
    saleTotal,
    total: rows.count,
    counts: isManager
      ? { Active: active!.count!, Inactive: inactive!.count!, All: active!.count! + inactive!.count! }
      : null,
  };
}

export function validateSaleDetailForm(formData: FormData) {
  const transNo = String(formData.get("transNo") ?? "").trim().toUpperCase();
  const productCode = String(formData.get("productCode") ?? "").trim().toUpperCase();
  const quantityText = String(formData.get("quantity") ?? "").trim();
  if (!/^T-[0-9]{1,8}$/.test(transNo)) {
    return { error: "Choose a valid sale transaction." } as const;
  }
  if (!/^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$/.test(productCode)) {
    return { error: "Choose a valid product." } as const;
  }
  if (!/^(?:0*[1-9]\d*)(?:\.\d{1,2})?$/.test(quantityText)) {
    return { error: "Enter a positive quantity with up to two decimal places." } as const;
  }
  const quantity = Number(quantityText);
  if (!Number.isFinite(quantity) || quantity <= 0 || quantity > 99999999.99) {
    return { error: "Enter a positive quantity within the allowed range." } as const;
  }
  return { values: { transNo, productCode, quantity } } as const;
}
