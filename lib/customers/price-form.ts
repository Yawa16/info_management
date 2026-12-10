export type CustomerProductPriceFormValues = {
  productCode: string;
  effectiveDate: string;
  unitPrice: number;
};

export function isValidCustomerPriceDate(date: unknown): date is string {
  if (typeof date !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(date)) return false;
  const parsed = new Date(`${date}T00:00:00Z`);
  return !Number.isNaN(parsed.getTime()) && parsed.toISOString().slice(0, 10) === date;
}

export function validateCustomerProductPriceForm(formData: FormData) {
  const productCode = String(formData.get("productCode") ?? "").trim().toUpperCase();
  const effectiveDate = String(formData.get("effectiveDate") ?? "").trim();
  const unitPriceText = String(formData.get("unitPrice") ?? "").trim();
  if (!/^(?:P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$/.test(productCode)) {
    return { error: "Invalid product code." } as const;
  }
  if (!isValidCustomerPriceDate(effectiveDate)) {
    return { error: "A valid effective date is required." } as const;
  }
  if (!/^(?:0|[1-9]\d*)(?:\.\d{1,2})?$/.test(unitPriceText)) {
    return { error: "Enter a valid unit price with up to two decimal places." } as const;
  }
  const unitPrice = Number(unitPriceText);
  if (!Number.isFinite(unitPrice) || unitPrice <= 0 || unitPrice > 99999999.99) {
    return { error: "Unit price must be greater than 0 and no more than 99,999,999.99." } as const;
  }
  return { values: { productCode, effectiveDate, unitPrice } } as const;
}
