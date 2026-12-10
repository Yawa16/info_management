"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { changeSaleStatus } from "@/lib/actions/sales";

export default function SaleStatusButton({
  transactionNumber,
  operation,
}: {
  transactionNumber: string;
  operation: "delete" | "restore";
}) {
  const router = useRouter();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();

  function submit() {
    if (operation === "delete" &&
      !window.confirm(`Delete sale ${transactionNumber}? This marks only the sale header inactive; detail lines and payments are retained.`)) {
      return;
    }
    setError("");
    startTransition(async () => {
      try {
        const result = await changeSaleStatus(transactionNumber, operation);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        router.refresh();
      } catch (requestError) {
        console.error("Sale status request failed.", requestError);
        setError("Could not update this sale. Please try again.");
      }
    });
  }

  return (
    <>
      <button className="customer-status-button" disabled={pending} onClick={submit} type="button">
        {pending ? "Saving…" : operation === "delete" ? "Delete" : "Restore"}
      </button>
      {error && <span className="sales-error" role="alert">{error}</span>}
    </>
  );
}
