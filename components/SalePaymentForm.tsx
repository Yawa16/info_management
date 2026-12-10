"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { recordSalePayment } from "@/lib/actions/payments";

export default function SalePaymentForm({ transactionNumber }: { transactionNumber: string }) {
  const router = useRouter();
  const dialog = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();

  function submit(formData: FormData) {
    setError("");
    startTransition(async () => {
      try {
        const result = await recordSalePayment(formData);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        dialog.current?.close();
        router.refresh();
      } catch (requestError) {
        console.error("Payment request failed.", requestError);
        setError("Could not record this payment. Please try again.");
      }
    });
  }

  return (
    <>
      <button className="sales-add" onClick={() => { setError(""); dialog.current?.showModal(); }} type="button">
        + Record Payment
      </button>
      <dialog
        aria-labelledby={titleId}
        className="sales-dialog"
        onCancel={(event) => {
          if (pending) event.preventDefault();
        }}
        ref={dialog}
      >
        <form action={submit} className="sales-form">
          <header className="sales-dialog-header">
            <h2 id={titleId}>Record Payment — {transactionNumber}</h2>
            <button aria-label="Close" disabled={pending} onClick={() => dialog.current?.close()} type="button">×</button>
          </header>
          <input name="transNo" type="hidden" value={transactionNumber} />
          <label>
            Official Receipt No.
            <input autoComplete="off" maxLength={10} name="receiptNumber" required />
          </label>
          <label>
            Payment Date
            <input defaultValue={new Date().toISOString().slice(0, 10)} name="paymentDate" required type="date" />
          </label>
          <label>
            Amount
            <input min="0.01" name="amount" required step="0.01" type="number" />
          </label>
          {error && <p className="sales-error" role="alert">{error}</p>}
          <footer className="sales-dialog-footer">
            <button disabled={pending} onClick={() => dialog.current?.close()} type="button">Cancel</button>
            <button className="sales-add" disabled={pending} type="submit">
              {pending ? "Saving…" : "Record Payment"}
            </button>
          </footer>
        </form>
      </dialog>
    </>
  );
}
