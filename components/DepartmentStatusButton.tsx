"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { changeDepartmentStatus } from "@/lib/actions/human-resources";

export default function DepartmentStatusButton({
  departmentCode,
  departmentName,
  operation,
}: {
  departmentCode: string;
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
        `Delete ${departmentName || departmentCode} (${departmentCode})? An Admin can restore this department later.`,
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
      <button className="department-status-button" disabled={pending} onClick={submit} type="button">
        {pending ? "Saving…" : operation === "delete" ? "Delete" : "Restore"}
      </button>
      {error && <span className="department-error department-action-error" role="alert">{error}</span>}
    </>
  );
}
