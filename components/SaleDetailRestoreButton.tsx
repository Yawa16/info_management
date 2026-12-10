"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { restoreSaleDetail } from "@/lib/actions/sale-details";

export default function SaleDetailRestoreButton({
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
        className="customer-status-button"
        disabled={pending}
        onClick={() => {
          setError("");
          startTransition(async () => {
            try {
              const result = await restoreSaleDetail(transactionNumber, productCode);
              if (result.status === "error") setError(result.message);
              else router.refresh();
            } catch (requestError) {
              console.error("Sale detail restore request failed.", requestError);
              setError("Could not restore this sale detail. Please try again.");
            }
          });
        }}
        type="button"
      >
        {pending ? "Restoring…" : "Restore"}
      </button>
      {error && <span className="sales-error" role="alert">{error}</span>}
    </>
  );
}
