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
        className="customer-dialog hr-form-dialog hr-basic-dialog"
        onCancel={(event) => {
          if (pending) event.preventDefault();
        }}
        ref={dialog}
      >
        <form action={submit} className="customer-form hr-form">
          <header className="customer-dialog-header hr-form-header">
            <h2 id={titleId}>{job ? "Edit Job" : "Add Job"}</h2>
            <button aria-label="Close" disabled={pending} onClick={() => dialog.current?.close()} type="button">×</button>
            <p className="hr-form-subtitle">Job code and description</p>
          </header>
          <label>
            Job Code
            {job ? (
              <>
                <input readOnly value={job.display_code} />
                <input name="code" type="hidden" value={job.job_code} />
              </>
            ) : (
              <input maxLength={4} name="code" placeholder="J-001" required />
            )}
          </label>
          <label>
            Job Description
            <input
              defaultValue={job?.job_desc ?? ""}
              maxLength={20}
              name="description"
              required
            />
          </label>
          {error && <p className="customer-error" role="alert">{error}</p>}
          <footer className="customer-dialog-footer hr-form-footer">
            <button className="customer-add" disabled={pending} type="submit">
              {pending ? "Saving…" : "Save Job"}
            </button>
            <button disabled={pending} onClick={() => dialog.current?.close()} type="button">Cancel</button>
          </footer>
        </form>
      </dialog>
    </>
  );
}
