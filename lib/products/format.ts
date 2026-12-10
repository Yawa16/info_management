export function formatProductCode(productCode: string) {
  const normalizedCode = productCode.trim();
  const match = /^P-?(\d+)$/i.exec(normalizedCode);
  if (!match) return normalizedCode;

  const number = Number(match[1]);
  return Number.isSafeInteger(number)
    ? `P-${String(number).padStart(3, "0")}`
    : normalizedCode;
}

export function formatProductPrice(unitPrice: number) {
  return `$${unitPrice.toLocaleString("en-US", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })}`;
}
