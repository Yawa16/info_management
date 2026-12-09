"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { editCustomerProductPrice } from "@/lib/actions/customers";
import type { CustomerProductPrice } from "@/lib/customers/list";

export default function CustomerProductPriceEditForm({
  customerNumber,
  customerName,
  price,
}: {
  customerNumber: string;
  customerName: string | null;
  price: CustomerProductPrice;
}) {
  const router = useRouter();
  const dialog = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();

  function submit(formData: FormData) {
    setError("");
    startTransition(async () => {
      try {
        const result = await editCustomerProductPrice(
          customerNumber,
          price.prod_code,
          price.effectiveDate,
          formData,
        );
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        dialog.current?.close();
        router.refresh();
      } catch (requestError) {
        console.error("Customer product price edit request failed.", requestError);
        setError("Could not edit this price. Please try again.");
      }
    });
  }

  return (
    <>
      <button
        className="customer-edit"
        onClick={() => { setError(""); dialog.current?.showModal(); }}
        type="button"
      >
        Edit Price
      </button>
      <dialog
        aria-labelledby={titleId}
        className="customer-dialog"
        onCancel={(event) => {
          if (pending) event.preventDefault();
        }}
        ref={dialog}
      >
        <form action={submit} className="customer-form">
          <header className="customer-dialog-header">
            <h2 id={titleId}>Edit Customer Price</h2>
            <button aria-label="Close" disabled={pending} onClick={() => dialog.current?.close()} type="button">×</button>
          </header>
          <p>{customerName || "Customer"} ({customerNumber}) — {price.prod_code}</p>
          <input name="productCode" type="hidden" value={price.prod_code} />
          <label>
            Effective date
            <input
              defaultValue={price.effectiveDate}
              max={new Date().toISOString().slice(0, 10)}
              name="effectiveDate"
              required
              type="date"
            />
          </label>
          <label>
            Unit price
            <input
              defaultValue={price.unitPrice.toFixed(2)}
              min="0.01"
              name="unitPrice"
              required
              step="0.01"
              type="number"
            />
          </label>
          {error && <p className="customer-error" role="alert">{error}</p>}
          <footer className="customer-dialog-footer">
            <button disabled={pending} onClick={() => dialog.current?.close()} type="button">Cancel</button>
            <button className="customer-add" disabled={pending} type="submit">{pending ? "Saving…" : "Save"}</button>
          </footer>
        </form>
      </dialog>
    </>
  );
}
