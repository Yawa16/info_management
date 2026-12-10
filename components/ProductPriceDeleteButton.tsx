"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { deleteProductPrice } from "@/lib/actions/products";
import type { ProductPrice } from "@/lib/products/list";
import { formatProductCode } from "@/lib/products/format";

export default function ProductPriceDeleteButton({
  productCode,
  description,
  price,
}: {
  productCode: string;
  description: string | null;
  price: ProductPrice;
}) {
  const router = useRouter();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();

  function submit() {
    if (!window.confirm(`Delete the price effective ${price.effectiveDate} for ${description || productCode} (${formatProductCode(productCode)})?`)) {
      return;
    }
    setError("");
    startTransition(async () => {
      try {
        const result = await deleteProductPrice(productCode, price.effectiveDate);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        router.refresh();
      } catch (requestError) {
        console.error("Product price delete request failed.", requestError);
        setError("Could not delete this price. Please try again.");
      }
    });
  }

  return (
    <>
      <button className="customer-status-button" disabled={pending} onClick={submit} type="button">
        {pending ? "Deleting…" : "Delete"}
      </button>
      {error && <span className="customer-error customer-action-error" role="alert">{error}</span>}
    </>
  );
}
