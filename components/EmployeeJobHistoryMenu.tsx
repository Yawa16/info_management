"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import {
  deleteEmployeeJobHistory,
  loadEmployeeJobHistory,
  saveEmployeeJobHistory,
  type EmployeeJobHistoryEntry,
} from "@/lib/actions/employee-job-history";
import type {
  EmployeeDepartmentOption,
  EmployeeJobOption,
} from "@/lib/human-resources/employees";

type HistoryStatusFilter = EmployeeJobHistoryEntry["status"] | "All";
type EditorState =
  | { operation: "add" }
  | { operation: "edit"; entry: EmployeeJobHistoryEntry }
  | null;

function todayDate() {
  const date = new Date();
  const month = String(date.getMonth() + 1).padStart(2, "0");
  const day = String(date.getDate()).padStart(2, "0");
  return `${date.getFullYear()}-${month}-${day}`;
}

function formatSalary(salary: number | null) {
  return salary === null
    ? "—"
    : new Intl.NumberFormat("en-PH", {
        minimumFractionDigits: 2,
        maximumFractionDigits: 2,
      }).format(salary);
}

export default function EmployeeJobHistoryMenu({
  canAdd,
  canEdit,
  canDelete,
  canView,
  canViewInactive,
  employeeName,
  employeeNo,
  employeeHireDate,
  employeeActive,
  jobs,
  departments,
}: {
  canAdd: boolean;
  canEdit: boolean;
  canDelete: boolean;
  canView: boolean;
  canViewInactive: boolean;
  employeeName: string;
  employeeNo: string;
  employeeHireDate: string | null;
  employeeActive: boolean;
  jobs: EmployeeJobOption[];
  departments: EmployeeDepartmentOption[];
}) {
  const router = useRouter();
  const dialog = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const [rows, setRows] = useState<EmployeeJobHistoryEntry[] | null>(null);
  const [editor, setEditor] = useState<EditorState>(null);
  const [statusFilter, setStatusFilter] = useState<HistoryStatusFilter>(
    canViewInactive ? "All" : "Active",
  );
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);
  const [pending, startTransition] = useTransition();

  async function refreshHistory() {
    setError("");
    setLoading(true);
    try {
      const result = await loadEmployeeJobHistory(employeeNo);
      if (result.status === "error") {
        setRows(null);
        setError(result.message);
      } else {
        setRows(result.rows ?? []);
      }
    } catch (requestError) {
      console.error("Employee Job History request failed.", requestError);
      setRows(null);
      setError("Could not load Job History. Please try again.");
    } finally {
      setLoading(false);
    }
  }

  function openHistory() {
    setEditor(null);
    setRows(null);
    setError("");
    setStatusFilter(canViewInactive ? "All" : "Active");
    dialog.current?.showModal();
    if (canView) {
      void refreshHistory();
    } else {
      setRows([]);
      setEditor(canAdd ? { operation: "add" } : null);
    }
  }

  function submit(formData: FormData) {
    if (!editor) return;
    const editingEntry = editor.operation === "edit" ? editor.entry : null;
    setError("");
    startTransition(async () => {
      try {
        const result = await saveEmployeeJobHistory(
          employeeNo,
          editingEntry?.job_code ?? null,
          editingEntry?.effective_date ?? null,
          formData,
        );
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        setEditor(null);
        if (canView) await refreshHistory();
        else setRows([]);
        router.refresh();
      } catch (requestError) {
        console.error("Employee Job History save failed.", requestError);
        setError("Could not save this Job History record. Please try again.");
      }
    });
  }

  function remove(entry: EmployeeJobHistoryEntry) {
    if (!window.confirm(
      `Delete the Job History record effective ${entry.effective_date}? It will be marked inactive and retained for audit purposes.`,
    )) {
      return;
    }
    setError("");
    startTransition(async () => {
      try {
        const result = await deleteEmployeeJobHistory(
          employeeNo,
          entry.job_code,
          entry.effective_date,
        );
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        await refreshHistory();
        router.refresh();
      } catch (requestError) {
        console.error("Employee Job History delete failed.", requestError);
        setError("Could not delete this Job History record. Please try again.");
      }
    });
  }

  const editorEntry = editor?.operation === "edit" ? editor.entry : null;
  const jobOptions = [...jobs];
  if (editorEntry && !jobOptions.some((job) => job.job_code === editorEntry.job_code)) {
    jobOptions.push({
      job_code: editorEntry.job_code,
      job_desc: editorEntry.job_desc,
      status: "Inactive",
    });
  }
  const departmentOptions = [...departments];
  if (
    editorEntry?.dept_code
    && !departmentOptions.some((department) => department.dept_code === editorEntry.dept_code)
  ) {
    departmentOptions.push({
      dept_code: editorEntry.dept_code,
      dept_name: editorEntry.dept_name,
      status: "Inactive",
    });
  }
  const visibleRows = (rows ?? []).filter(
    (entry) => statusFilter === "All" || entry.status === statusFilter,
  );
  const hasActiveOptions = jobs.length > 0 && departments.length > 0;

  return (
    <>
      <button
        aria-label={`View Job History for employee ${employeeNo}`}
        className="customer-add"
        onClick={openHistory}
        type="button"
      >
        History
      </button>
      <dialog
        aria-labelledby={titleId}
        className="customer-dialog history-dialog"
        onCancel={(event) => {
          if (pending) event.preventDefault();
        }}
        ref={dialog}
      >
        <section className="history-content">
          <header className="customer-dialog-header">
            <div>
              <h2 id={titleId}>Job History — {employeeNo}</h2>
              <p>{employeeName || "Employee"}</p>
            </div>
            <button
              aria-label="Close"
              disabled={pending}
              onClick={() => dialog.current?.close()}
              type="button"
            >
              ×
            </button>
          </header>

          <div className="history-toolbar">
            {canView && (
              <nav aria-label="Filter Job History by status" className="history-status-filter">
                {(canViewInactive
                  ? ["All", "Active", "Inactive"] as HistoryStatusFilter[]
                  : ["Active"] as HistoryStatusFilter[]
                ).map((status) => (
                  <button
                    aria-pressed={statusFilter === status}
                    className={statusFilter === status ? "is-current" : undefined}
                    key={status}
                    onClick={() => setStatusFilter(status)}
                    type="button"
                  >
                    {status}
                  </button>
                ))}
              </nav>
            )}
            {employeeActive && canAdd && hasActiveOptions && !editor && (
              <button
                className="customer-add"
                disabled={pending}
                onClick={() => {
                  setError("");
                  setEditor({ operation: "add" });
                }}
                type="button"
              >
                + Add History
              </button>
            )}
          </div>

          {!canView && !canAdd && (
            <p className="customer-error" role="alert">
              View Job History is required before records can be viewed or changed.
            </p>
          )}

          {employeeActive && canAdd && !hasActiveOptions && (
            <p className="customer-error" role="alert">
              Add Job History requires at least one active Job and Department.
            </p>
          )}

          {editor && (
            <form
              action={submit}
              className="customer-form history-form"
              key={editorEntry
                ? `${editorEntry.job_code}-${editorEntry.effective_date}`
                : "add"}
            >
              <h3>{editorEntry ? "Edit Job History" : "Add Job History"}</h3>
              <label>
                Effective Date
                <input
                  defaultValue={editorEntry?.effective_date ?? todayDate()}
                  min={employeeHireDate ?? undefined}
                  name="effectiveDate"
                  required
                  type="date"
                />
              </label>
              <label>
                Job
                <select defaultValue={editorEntry?.job_code ?? ""} name="jobCode" required>
                  <option disabled value="">Select a job</option>
                  {jobOptions.map((job) => (
                    <option key={job.job_code} value={job.job_code}>
                      {job.job_code} — {job.job_desc ?? "No description"}
                      {job.status === "Inactive" ? " (Inactive)" : ""}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Department
                <select defaultValue={editorEntry?.dept_code ?? ""} name="departmentCode" required>
                  <option disabled value="">Select a department</option>
                  {departmentOptions.map((department) => (
                    <option key={department.dept_code} value={department.dept_code}>
                      {department.dept_code} — {department.dept_name ?? "No name"}
                      {department.status === "Inactive" ? " (Inactive)" : ""}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Salary
                <input
                  defaultValue={editorEntry?.salary?.toFixed(2) ?? ""}
                  min="0"
                  max="99999999.99"
                  name="salary"
                  required
                  step="0.01"
                  type="number"
                />
              </label>
              {error && <p className="customer-error" role="alert">{error}</p>}
              <footer className="customer-dialog-footer">
                <button
                  disabled={pending}
                  onClick={() => {
                    setEditor(null);
                    setError("");
                  }}
                  type="button"
                >
                  Cancel
                </button>
                <button className="customer-add" disabled={pending} type="submit">
                  {pending ? "Saving…" : "Save"}
                </button>
              </footer>
            </form>
          )}

          {!editor && error && <p className="customer-error" role="alert">{error}</p>}
          {loading && <p>Loading Job History…</p>}
          {canView && !loading && rows && (
            <div className="history-table-scroll">
              <table className="user-management-table customer-table history-table">
                <thead>
                  <tr>
                    <th scope="col">Effective Date</th>
                    <th scope="col">Job</th>
                    <th scope="col">Department</th>
                    <th scope="col">Salary</th>
                    {canViewInactive && (
                      <>
                        <th scope="col">Status</th>
                        <th scope="col">Stamp</th>
                      </>
                    )}
                    {(canEdit || canDelete) && <th scope="col">Actions</th>}
                  </tr>
                </thead>
                <tbody>
                  {visibleRows.map((entry) => (
                    <tr
                      className={entry.status === "Inactive" ? "history-row-inactive" : undefined}
                      key={`${entry.job_code}-${entry.effective_date}`}
                    >
                      <td data-label="Effective Date">
                        <time dateTime={entry.effective_date}>{entry.effective_date}</time>
                      </td>
                      <td data-label="Job">
                        {entry.job_code} — {entry.job_desc ?? "No description"}
                        {entry.is_current && <small className="history-current">Current assignment</small>}
                      </td>
                      <td data-label="Department">
                        {entry.dept_code ? `${entry.dept_code} — ${entry.dept_name ?? "No name"}` : "—"}
                      </td>
                      <td data-label="Salary">{formatSalary(entry.salary)}</td>
                      {canViewInactive && (
                        <>
                          <td data-label="Status">
                            <span className={`user-status-badge ${entry.status === "Inactive" ? "customer-status-inactive" : "status-active"}`}>
                              {entry.status}
                            </span>
                          </td>
                          <td data-label="Stamp">{entry.stamp}</td>
                        </>
                      )}
                      {(canEdit || canDelete) && (
                        <td className="history-row-actions" data-label="Actions">
                          {employeeActive && entry.status === "Active" && canEdit && (
                            <button
                              className="customer-edit"
                              disabled={pending}
                              onClick={() => {
                                setError("");
                                setEditor({ operation: "edit", entry });
                              }}
                              type="button"
                            >
                              Edit
                            </button>
                          )}
                          {employeeActive && entry.status === "Active" && canDelete && (
                            <button
                              className="history-delete"
                              disabled={pending}
                              onClick={() => remove(entry)}
                              type="button"
                            >
                              Delete
                            </button>
                          )}
                        </td>
                      )}
                    </tr>
                  ))}
                </tbody>
              </table>
              {visibleRows.length === 0 && <p className="customer-empty">No Job History records found.</p>}
            </div>
          )}
        </section>
      </dialog>
    </>
  );
}
