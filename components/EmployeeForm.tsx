"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { saveEmployee } from "@/lib/actions/employees";
import type { EmployeeFormOptions, Employee } from "@/lib/human-resources/employees";

export default function EmployeeForm({
  employee,
  options,
}: {
  employee?: Employee;
  options: EmployeeFormOptions;
}) {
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
        const result = await saveEmployee(employee?.emp_no ?? null, formData);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        dialog.current?.close();
        router.refresh();
      } catch (requestError) {
        console.error("Employee save request failed.", requestError);
        setError("Could not save this employee. Please try again.");
      }
    });
  }

  return (
    <>
      <button className={employee ? "customer-edit" : "customer-add"} onClick={open} type="button">
        {employee ? "Edit" : "+ Add Employee"}
      </button>
      <dialog
        aria-labelledby={titleId}
        className="customer-dialog hr-form-dialog hr-employee-dialog"
        onCancel={(event) => {
          if (pending) event.preventDefault();
        }}
        ref={dialog}
      >
        <form action={submit} className="customer-form hr-form hr-employee-form">
          <header className="customer-dialog-header hr-form-header">
            <h2 id={titleId}>{employee ? "Edit Employee" : "Add Employee"}</h2>
            <button aria-label="Close" disabled={pending} onClick={() => dialog.current?.close()} type="button">×</button>
            <p className="hr-form-subtitle">Enter employee details</p>
          </header>
          <label>
            Employee No.
            {employee ? (
              <>
                <input readOnly value={employee.display_code} />
                <input name="employeeNo" type="hidden" value={employee.emp_no} />
              </>
            ) : (
              <input
                maxLength={options.employeeNoMaxLength}
                name="employeeNo"
                placeholder="E-001"
                required
              />
            )}
          </label>
          <label>
            Gender
            <select defaultValue={employee?.gender ?? "M"} name="gender" required>
              <option value="F">Female</option>
              <option value="M">Male</option>
            </select>
          </label>
          <label>
            First Name
            <input defaultValue={employee?.first_name ?? ""} maxLength={options.firstNameMaxLength} name="firstName" required />
          </label>
          <label>
            Last Name
            <input defaultValue={employee?.last_name ?? ""} maxLength={options.lastNameMaxLength} name="lastName" required />
          </label>
          <label>
            Birth Date
            <input defaultValue={employee?.birth_date ?? ""} max={new Date().toISOString().slice(0, 10)} name="birthDate" type="date" />
          </label>
          <label>
            Hire Date
            <input defaultValue={employee?.hire_date ?? ""} name="hireDate" required type="date" />
          </label>
          <label className="hr-employee-separation">
            Separation Date (optional)
            <input defaultValue={employee?.sep_date ?? ""} name="separationDate" type="date" />
          </label>
          {error && <p className="customer-error" role="alert">{error}</p>}
          <footer className="customer-dialog-footer hr-form-footer">
            <button className="customer-add" disabled={pending} type="submit">
              {pending ? "Saving…" : "Save Employee"}
            </button>
            <button disabled={pending} onClick={() => dialog.current?.close()} type="button">Cancel</button>
          </footer>
        </form>
      </dialog>
    </>
  );
}
