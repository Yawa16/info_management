"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { deleteCustomerProductPrice } from "@/lib/actions/customers";
import type { CustomerProductPrice } from "@/lib/customers/list";

export default function CustomerProductPriceDeleteButton({
  customerNumber,
  customerName,
  price,
}: {
  customerNumber: string;
  customerName: string | null;
  price: CustomerProductPrice;
}) {
  const router = useRouter();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();

  function submit() {
    if (!window.confirm(`Delete the price effective ${price.effectiveDate} for ${customerName || customerNumber} (${customerNumber}), Product ${price.prod_code}?`)) {
      return;
    }
    setError("");
    startTransition(async () => {
      try {
        const result = await deleteCustomerProductPrice(
          customerNumber,
          price.prod_code,
          price.effectiveDate,
        );
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        router.refresh();
      } catch (requestError) {
        console.error("Customer product price delete request failed.", requestError);
        setError("Could not delete this price. Please try again.");
      }
    });
  }

  return (
    <>
      <button className="customer-status-button" disabled={pending} onClick={submit} type="button">
        {pending ? "Deleting…" : "Delete Price"}
      </button>
      {error && <span className="customer-error customer-action-error" role="alert">{error}</span>}
    </>
  );
}
