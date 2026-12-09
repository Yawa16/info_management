"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { changeDepartmentStatus } from "@/lib/actions/human-resources";

export default function DepartmentStatusButton({
  departmentCode,
  displayCode,
  departmentName,
  operation,
}: {
  departmentCode: string;
  displayCode: string;
  departmentName: string | null;
  operation: "delete" | "restore";
}) {
  const router = useRouter();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();

  function submit() {
    if (
      operation === "delete" &&
      !window.confirm(
        `Delete ${departmentName || displayCode} (${displayCode})? An Admin can restore this department later.`,
      )
    ) {
      return;
    }
    setError("");
    startTransition(async () => {
      try {
        const result = await changeDepartmentStatus(departmentCode, operation);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        router.refresh();
      } catch (requestError) {
        console.error("Department status request failed.", requestError);
        setError("Could not update this department. Please try again.");
      }
    });
  }

  return (
    <>
      <button
        className={`department-status-button ${operation === "delete" ? "hr-action-outline" : "hr-action-primary"}`}
        disabled={pending}
        onClick={submit}
        type="button"
      >
        {pending ? "Saving…" : operation === "delete" ? "Delete" : "Restore"}
      </button>
      {error && <span className="department-error department-action-error" role="alert">{error}</span>}
    </>
  );
}
