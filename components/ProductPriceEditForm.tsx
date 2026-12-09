"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { editProductPrice } from "@/lib/actions/products";
import type { ProductPrice } from "@/lib/products/list";
import { formatProductCode } from "@/lib/products/format";

export default function ProductPriceEditForm({
  productCode,
  description,
  price,
}: {
  productCode: string;
  description: string | null;
  price: ProductPrice;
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
        const result = await editProductPrice(productCode, price.effectiveDate, formData);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        dialog.current?.close();
        router.refresh();
      } catch (requestError) {
        console.error("Product price edit request failed.", requestError);
        setError("Could not edit this price. Please try again.");
      }
    });
  }

  return (
    <>
      <button className="customer-edit" onClick={() => { setError(""); dialog.current?.showModal(); }} type="button">
        Edit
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
            <h2 id={titleId}>Edit Product Price</h2>
            <button aria-label="Close" disabled={pending} onClick={() => dialog.current?.close()} type="button">×</button>
          </header>
          <p>{description || "Product"} ({formatProductCode(productCode)})</p>
          <label>
            Effective date
            <input
              defaultValue={price.effectiveDate}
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
