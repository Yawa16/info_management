"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { addSaleDetail, editSaleDetail } from "@/lib/actions/sale-details";

type ProductOption = { prod_code: string; description: string | null };

export default function SaleDetailForm({
  transactionNumber,
  products,
  line,
}: {
  transactionNumber: string;
  products: ProductOption[];
  line?: { prod_code: string; quantity: number };
}) {
  const router = useRouter();
  const dialog = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();
  const editing = line !== undefined;

  function submit(formData: FormData) {
    setError("");
    startTransition(async () => {
      try {
        const result = editing
          ? await editSaleDetail(transactionNumber, line.prod_code, formData)
          : await addSaleDetail(formData);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        dialog.current?.close();
        router.refresh();
      } catch (requestError) {
        console.error("Sale Detail request failed.", requestError);
        setError("Could not save this sale detail. Please try again.");
      }
    });
  }

  return (
    <>
      <button className="sales-add" onClick={() => { setError(""); dialog.current?.showModal(); }} type="button">
        {editing ? "Edit" : "+ Add Line"}
      </button>
      <dialog aria-labelledby={titleId} className="sales-dialog" ref={dialog}>
        <form action={submit} className="sales-form">
          <header className="sales-dialog-header">
            <h2 id={titleId}>{editing ? "Edit Sale Detail" : "Add Sale Detail"}</h2>
            <button aria-label="Close" disabled={pending} onClick={() => dialog.current?.close()} type="button">×</button>
          </header>
          <input name="transNo" type="hidden" value={transactionNumber} />
          <label>
            Product
            <select defaultValue={line?.prod_code ?? ""} name="productCode" required>
              <option disabled value="">Select a product</option>
              {products.map((product) => (
                <option key={product.prod_code} value={product.prod_code}>
                  {product.prod_code} — {product.description ?? "Unnamed product"}
                </option>
              ))}
            </select>
          </label>
          <label>
            Quantity
            <input
              defaultValue={line?.quantity ?? ""}
              min="0.01"
              name="quantity"
              required
              step="0.01"
              type="number"
            />
          </label>
          {error && <p className="sales-error" role="alert">{error}</p>}
          <footer className="sales-dialog-footer">
            <button disabled={pending} onClick={() => dialog.current?.close()} type="button">Cancel</button>
            <button className="sales-add" disabled={pending || products.length === 0} type="submit">
              {pending ? "Saving…" : "Save"}
            </button>
          </footer>
        </form>
      </dialog>
    </>
  );
}
