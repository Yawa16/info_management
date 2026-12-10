"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { saveEmployee } from "@/lib/actions/employees";
import type {
  EmployeeDepartmentOption,
  EmployeeFormOptions,
  EmployeeJobOption,
  EmployeeWithAssignment,
} from "@/lib/human-resources/employees";

export default function EmployeeForm({
  employee,
  options,
}: {
  employee?: EmployeeWithAssignment;
  options: EmployeeFormOptions;
}) {
  const router = useRouter();
  const dialog = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const [error, setError] = useState("");
  const [pending, startTransition] = useTransition();
  const assignment = employee?.assignment;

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

  function jobLabel(job: EmployeeJobOption) {
    return `${job.job_code} — ${job.job_desc ?? "No description"}`;
  }
  function departmentLabel(department: EmployeeDepartmentOption) {
    return `${department.dept_code} — ${department.dept_name ?? "No name"}`;
  }

  return (
    <>
      <button className={employee ? "customer-edit" : "customer-add"} onClick={open} type="button">
        {employee ? "Edit" : "+ Add Employee"}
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
            <h2 id={titleId}>{employee ? "Edit Employee" : "Add Employee"}</h2>
            <button aria-label="Close" disabled={pending} onClick={() => dialog.current?.close()} type="button">×</button>
          </header>
          <label>
            Employee No
            <input
              defaultValue={employee?.emp_no ?? ""}
              maxLength={options.employeeNoMaxLength}
              name="employeeNo"
              readOnly={Boolean(employee)}
              required
            />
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
            Gender
            <select defaultValue={employee?.gender ?? ""} name="gender" required>
              <option disabled value="">Select gender</option>
              <option value="F">Female</option>
              <option value="M">Male</option>
            </select>
          </label>
          <label>
            Birth Date
            <input defaultValue={employee?.birth_date ?? ""} max={new Date().toISOString().slice(0, 10)} name="birthDate" type="date" />
          </label>
          <label>
            Hire Date
            <input defaultValue={employee?.hire_date ?? ""} name="hireDate" required type="date" />
          </label>
          <label>
            Separation Date
            <input defaultValue={employee?.sep_date ?? ""} name="separationDate" type="date" />
          </label>
          <label>
            Job
            <select defaultValue={assignment?.job_code ?? ""} name="jobCode" required>
              <option disabled value="">Select an active job</option>
              {options.jobs.map((job) => (
                <option key={job.job_code} value={job.job_code}>{jobLabel(job)}</option>
              ))}
            </select>
          </label>
          <label>
            Department
            <select defaultValue={assignment?.dept_code ?? ""} name="departmentCode" required>
              <option disabled value="">Select an active department</option>
              {options.departments.map((department) => (
                <option key={department.dept_code} value={department.dept_code}>
                  {departmentLabel(department)}
                </option>
              ))}
            </select>
          </label>
          <label>
            Assignment Effective Date
            <input defaultValue={assignment?.eff_date ?? employee?.hire_date ?? ""} name="effectiveDate" required type="date" />
          </label>
          <label>
            Salary
            <input
              defaultValue={assignment?.salary ?? ""}
              min="0"
              max="99999999.99"
              name="salary"
              required={!employee || !assignment || assignment.salary !== null}
              step="0.01"
              type="number"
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
