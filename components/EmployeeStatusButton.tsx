"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { deleteEmployee, restoreEmployee } from "@/lib/actions/employees";

export default function EmployeeStatusButton({
  employeeNo,
  displayEmployeeNo,
  employeeName,
  operation,
}: {
  employeeNo: string;
  displayEmployeeNo: string;
  employeeName: string | null;
  operation: "delete" | "restore";
}) {
  const router = useRouter();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();

  function submit() {
    if (
      operation === "delete"
      && !window.confirm(
        `Delete ${employeeName || displayEmployeeNo} (${displayEmployeeNo})? This marks the employee inactive and keeps the employee and JobHistory records. An Admin or Superadmin can restore the employee.`,
      )
    ) {
      return;
    }
    setError("");
    startTransition(async () => {
      try {
        const result = operation === "delete"
          ? await deleteEmployee(employeeNo)
          : await restoreEmployee(employeeNo);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        router.refresh();
      } catch (requestError) {
        console.error("Employee status request failed.", requestError);
        setError(`Could not ${operation} this employee. Please try again.`);
      }
    });
  }

  return (
    <>
      <button
        className={`customer-status-button ${operation === "delete" ? "hr-action-outline" : "hr-action-primary"}`}
        disabled={pending}
        onClick={submit}
        type="button"
      >
        {pending ? (operation === "delete" ? "Deleting…" : "Restoring…") : operation === "delete" ? "Delete" : "Restore"}
      </button>
      {error && <span className="customer-error customer-action-error" role="alert">{error}</span>}
    </>
  );
}
