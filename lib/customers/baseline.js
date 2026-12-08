export const BASELINE_CUSTOMER_IDS = Array.from(
  { length: 82 },
  (_, index) => `C${String(index + 1).padStart(4, "0")}`,
);
