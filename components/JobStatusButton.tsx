"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { changeJobStatus } from "@/lib/actions/jobs";

export default function JobStatusButton({
  jobCode,
  displayCode,
  description,
  operation,
}: {
  jobCode: string;
  displayCode: string;
  description: string | null;
  operation: "delete" | "restore";
}) {
  const router = useRouter();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();

  function submit() {
    if (
      operation === "delete" &&
      !window.confirm(`Delete ${description || displayCode} (${displayCode})? This marks it inactive and keeps the record.`)
    ) {
      return;
    }
    setError("");
    startTransition(async () => {
      try {
        const result = await changeJobStatus(jobCode, operation);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        router.refresh();
      } catch (requestError) {
        console.error(`Job ${operation} request failed.`, requestError);
        setError(`Could not ${operation} this job. Please try again.`);
      }
    });
  }

  const label = operation === "delete" ? "Delete" : "Restore";
  const pendingLabel = operation === "delete" ? "Deleting…" : "Restoring…";
  return (
    <>
      <button
        className={`customer-status-button ${operation === "delete" ? "hr-action-outline" : "hr-action-primary"}`}
        disabled={pending}
        onClick={submit}
        type="button"
      >
        {pending ? pendingLabel : label}
      </button>
      {error && <span className="customer-error customer-action-error" role="alert">{error}</span>}
    </>
  );
}
