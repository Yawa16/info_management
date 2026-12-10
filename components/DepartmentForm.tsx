"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { saveDepartment } from "@/lib/actions/human-resources";
import type { Department } from "@/lib/human-resources/departments";

export default function DepartmentForm({ department }: { department?: Department }) {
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
        const result = await saveDepartment(department?.dept_code ?? null, formData);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        dialog.current?.close();
        router.refresh();
      } catch (requestError) {
        console.error("Department save request failed.", requestError);
        setError("Could not save this department. Please try again.");
      }
    });
  }

  return (
    <>
      <button className={department ? "department-edit" : "department-add"} onClick={open} type="button">
        {department ? "Edit" : "+ Add Department"}
      </button>
      <dialog
        aria-labelledby={titleId}
        className="department-dialog hr-form-dialog hr-basic-dialog"
        onCancel={(event) => {
          if (pending) event.preventDefault();
        }}
        ref={dialog}
      >
        <form action={submit} className="department-form hr-form">
          <header className="department-dialog-header hr-form-header">
            <h2 id={titleId}>{department ? "Edit Department" : "Add Department"}</h2>
            <button
              aria-label="Close"
              disabled={pending}
              onClick={() => dialog.current?.close()}
              type="button"
            >
              ×
            </button>
            <p className="hr-form-subtitle">Department code and name</p>
          </header>
          <label>
            Department Code
            {department ? (
              <>
                <input readOnly value={department.display_code} />
                <input name="code" type="hidden" value={department.dept_code} />
              </>
            ) : (
              <input maxLength={3} name="code" pattern="[A-Za-z0-9]+" placeholder="D-001" required />
            )}
          </label>
          <label>
            Department Name
            <input
              defaultValue={department?.dept_name ?? ""}
              maxLength={20}
              name="name"
              required
            />
          </label>
          {error && <p className="department-error" role="alert">{error}</p>}
          <footer className="department-dialog-footer hr-form-footer">
            <button className="department-add" disabled={pending} type="submit">
              {pending ? "Saving…" : "Save Department"}
            </button>
            <button disabled={pending} onClick={() => dialog.current?.close()} type="button">
              Cancel
            </button>
          </footer>
        </form>
      </dialog>
    </>
  );
}
