const IDENTIFIER = /^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$/;

export type SaleFormValues = {
  saleDate: string;
  customerNumber: string;
  employeeNumber: string;
};

function isValidIsoDate(value: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(`${value}T00:00:00.000Z`);
  return !Number.isNaN(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

export function validateSaleForm(formData: FormData) {
  const saleDate = formData.get("saleDate");
  const customerNumber = formData.get("customerNumber");
  const employeeNumber = formData.get("employeeNumber");
  if (
    typeof saleDate !== "string"
    || typeof customerNumber !== "string"
    || typeof employeeNumber !== "string"
  ) {
    return { error: "Please fill in the sale form." } as const;
  }

  const values = {
    saleDate: saleDate.trim(),
    customerNumber: customerNumber.trim(),
    employeeNumber: employeeNumber.trim(),
  };
  if (!isValidIsoDate(values.saleDate)) {
    return { error: "Enter a valid sale date." } as const;
  }
  if (!IDENTIFIER.test(values.customerNumber)) {
    return { error: "Choose a valid customer." } as const;
  }
  if (!IDENTIFIER.test(values.employeeNumber)) {
    return { error: "Choose a valid employee." } as const;
  }
  return { values } as const;
}
