"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { addCustomerProductPrice } from "@/lib/actions/customers";

type ProductOption = { prod_code: string; description: string | null };

export default function CustomerProductPriceForm({
  customerNumber,
  customerName,
  products,
}: {
  customerNumber: string;
  customerName: string | null;
  products: ProductOption[];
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
        const result = await addCustomerProductPrice(customerNumber, formData);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        dialog.current?.close();
        router.refresh();
      } catch (requestError) {
        console.error("Customer product price request failed.", requestError);
        setError("Could not add this price. Please try again.");
      }
    });
  }

  return (
    <>
      <button className="customer-edit" onClick={open} type="button">Add Price</button>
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
            <h2 id={titleId}>Add Customer Price</h2>
            <button aria-label="Close" disabled={pending} onClick={() => dialog.current?.close()} type="button">×</button>
          </header>
          <p>{customerName || "Customer"} ({customerNumber})</p>
          {products.length > 0 ? (
            <label>
              Product
              <select defaultValue="" name="productCode" required>
                <option disabled value="">Choose a product</option>
                {products.map((product) => (
                  <option key={product.prod_code} value={product.prod_code}>
                    {product.prod_code}{product.description ? ` — ${product.description}` : ""}
                  </option>
                ))}
              </select>
            </label>
          ) : (
            <p className="customer-error" role="status">No active products are available to price.</p>
          )}
          <label>
            Effective date
            <input max={new Date().toISOString().slice(0, 10)} name="effectiveDate" required type="date" />
          </label>
          <label>
            Unit price
            <input min="0.01" name="unitPrice" required step="0.01" type="number" />
          </label>
          {error && <p className="customer-error" role="alert">{error}</p>}
          <footer className="customer-dialog-footer">
            <button disabled={pending} onClick={() => dialog.current?.close()} type="button">Cancel</button>
            <button className="customer-add" disabled={pending || products.length === 0} type="submit">
              {pending ? "Saving…" : "Save"}
            </button>
          </footer>
        </form>
      </dialog>
    </>
  );
}
