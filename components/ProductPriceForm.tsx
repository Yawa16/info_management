"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { addProductPrice } from "@/lib/actions/products";
import { formatProductCode } from "@/lib/products/format";

export default function ProductPriceForm({
  productCode,
  description,
}: {
  productCode: string;
  description: string | null;
}) {
  const router = useRouter();
  const dialog = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();

  function open() {
    setError("");
    dialog.current?.showModal();
  }

  function submit(formData: FormData) {
    setError("");
    startTransition(async () => {
      try {
        const result = await addProductPrice(productCode, formData);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        dialog.current?.close();
        router.refresh();
      } catch (requestError) {
        console.error("Product price request failed.", requestError);
        setError("Could not add this price. Please try again.");
      }
    });
  }

  return (
    <>
      <button className="customer-edit" onClick={open} type="button">+ Add Price</button>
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
            <h2 id={titleId}>Add Product Price</h2>
            <button aria-label="Close" disabled={pending} onClick={() => dialog.current?.close()} type="button">×</button>
          </header>
          <p>{description || "Product"} ({formatProductCode(productCode)})</p>
          <label>
            Effective date
            <input
              name="effectiveDate"
              required
              type="date"
            />
          </label>
          <label>
            Unit price
            <input min="0.01" name="unitPrice" required step="0.01" type="number" />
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
