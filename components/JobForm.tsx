"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { saveJob } from "@/lib/actions/jobs";
import type { Job } from "@/lib/human-resources/jobs";

export default function JobForm({ job }: { job?: Job }) {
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
        const result = await saveJob(job?.job_code ?? null, formData);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        dialog.current?.close();
        router.refresh();
      } catch (requestError) {
        console.error("Job save request failed.", requestError);
        setError("Could not save this job. Please try again.");
      }
    });
  }

  return (
    <>
      <button className={job ? "customer-edit" : "customer-add"} onClick={open} type="button">
        {job ? "Edit" : "+ Add Job"}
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
            <h2 id={titleId}>{job ? "Edit Job" : "Add Job"}</h2>
            <button aria-label="Close" disabled={pending} onClick={() => dialog.current?.close()} type="button">×</button>
          </header>
          <label>
            Job Code
            <input
              defaultValue={job?.job_code ?? ""}
              maxLength={10}
              name="code"
              readOnly={Boolean(job)}
              required
            />
          </label>
          <label>
            Job Description
            <input
              defaultValue={job?.job_desc ?? ""}
              maxLength={50}
              name="description"
              required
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
