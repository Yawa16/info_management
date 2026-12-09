"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { deleteSaleDetail } from "@/lib/actions/sale-details";

export default function SaleDetailDeleteButton({
  transactionNumber,
  productCode,
}: {
  transactionNumber: string;
  productCode: string;
}) {
  const router = useRouter();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();

  return (
    <>
      <button
        className="customer-delete"
        disabled={pending}
        onClick={() => {
          setError("");
          startTransition(async () => {
            const result = await deleteSaleDetail(transactionNumber, productCode);
            if (result.status === "error") setError(result.message);
            else router.refresh();
          });
        }}
        type="button"
      >
        {pending ? "Deleting…" : "Delete"}
      </button>
      {error && <span className="sales-error" role="alert">{error}</span>}
    </>
  );
}
