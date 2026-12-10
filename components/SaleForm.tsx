"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { createSale } from "@/lib/actions/sales";

type SaleCustomerOption = { cust_no: string; cust_name: string | null };
type SaleEmployeeOption = { emp_no: string; first_name: string | null; last_name: string | null };

export default function SaleForm({
  customers,
  employees,
}: {
  customers: SaleCustomerOption[];
  employees: SaleEmployeeOption[];
}) {
  const router = useRouter();
  const dialog = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const [error, setError] = useState("");
  const [createdNumber, setCreatedNumber] = useState("");
  const [pending, startTransition] = useTransition();
  const defaultSaleDate = new Date().toISOString().slice(0, 10);

  function open() {
    setError("");
    dialog.current?.showModal();
  }

  function submit(formData: FormData) {
    setError("");
    startTransition(async () => {
      try {
        const result = await createSale(formData);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        setCreatedNumber(`Sale ${result.transactionNumber} created.`);
        dialog.current?.close();
        router.refresh();
      } catch (error) {
        console.error("Sale creation request failed.", error);
        setError("Could not create this sale. Please try again.");
      }
    });
  }

  return (
    <>
      <button className="sales-add" onClick={open} type="button">+ New Sale</button>
      {createdNumber && <p className="sales-success" role="status">{createdNumber}</p>}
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
            <h2 id={titleId}>New Sale</h2>
            <button aria-label="Close" disabled={pending} onClick={() => dialog.current?.close()} type="button">×</button>
          </header>
          <label>
            Transaction Number
            <input readOnly value="Generated when saved" />
          </label>
          <label>
            Sale Date
            <input defaultValue={defaultSaleDate} name="saleDate" required type="date" />
          </label>
          <label>
            Customer
            <select defaultValue="" name="customerNumber" required>
              <option disabled value="">Select a customer</option>
              {customers.map((customer) => (
                <option key={customer.cust_no} value={customer.cust_no}>
                  {customer.cust_no} — {customer.cust_name ?? "Unnamed customer"}
                </option>
              ))}
            </select>
          </label>
          <label>
            Employee
            <select defaultValue="" name="employeeNumber" required>
              <option disabled value="">Select an employee</option>
              {employees.map((employee) => (
                <option key={employee.emp_no} value={employee.emp_no}>
                  {employee.emp_no} — {[employee.first_name, employee.last_name].filter(Boolean).join(" ") || "Unnamed employee"}
                </option>
              ))}
            </select>
          </label>
          {!customers.length && <p className="sales-error" role="status">No active customers are available.</p>}
          {!employees.length && <p className="sales-error" role="status">No active employees are available.</p>}
          {error && <p className="sales-error" role="alert">{error}</p>}
          <footer className="sales-dialog-footer">
            <button disabled={pending} onClick={() => dialog.current?.close()} type="button">Cancel</button>
            <button className="sales-add" disabled={pending || !customers.length || !employees.length} type="submit">
              {pending ? "Saving…" : "Create Sale"}
            </button>
          </footer>
        </form>
      </dialog>
    </>
  );
}
