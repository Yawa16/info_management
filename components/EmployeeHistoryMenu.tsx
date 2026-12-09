"use client";

import { useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import {
  deleteEmployeeHistory,
  getEmployeeHistory,
  saveEmployeeHistory,
  type EmployeeHistoryData,
  type EmployeeHistoryRow,
} from "@/lib/actions/employee-history";

type EditorState = {
  originalEffectiveDate: string | null;
  row: EmployeeHistoryRow | null;
};

type HistoryStatusFilter = EmployeeHistoryRow["status"] | "All";

const HISTORY_STATUS_FILTERS: HistoryStatusFilter[] = ["Active", "Inactive", "All"];

function formatSalary(salary: number) {
  return new Intl.NumberFormat("en-US", {
    style: "currency",
    currency: "USD",
    maximumFractionDigits: 2,
  }).format(salary);
}

export default function EmployeeHistoryMenu({
  canAdd,
  canEdit,
  canDelete,
  employeeName,
  employeeNo,
  displayEmployeeNo,
  employeeHireDate,
  employeeActive,
}: {
  canAdd: boolean;
  canEdit: boolean;
  canDelete: boolean;
  employeeName: string;
  employeeNo: string;
  displayEmployeeNo: string;
  employeeHireDate: string | null;
  employeeActive: boolean;
}) {
  const router = useRouter();
  const dialog = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const [data, setData] = useState<EmployeeHistoryData | null>(null);
  const [editor, setEditor] = useState<EditorState | null>(null);
  const [statusFilter, setStatusFilter] = useState<HistoryStatusFilter>("Active");
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);
  const [pending, startTransition] = useTransition();

  async function loadHistory() {
    setError("");
    setLoading(true);
    try {
      const result = await getEmployeeHistory(employeeNo);
      if (result.status === "error") {
        setError(result.message);
        setData(null);
      } else {
        setData(result.data ?? null);
      }
    } catch (requestError) {
      console.error("Employee Job History request failed.", requestError);
      setError("Could not load Job History. Please try again.");
      setData(null);
    } finally {
      setLoading(false);
    }
  }

  function openHistory() {
    setEditor(null);
    setData(null);
    setStatusFilter("Active");
    dialog.current?.showModal();
    void loadHistory();
  }

  function submit(formData: FormData) {
    if (!editor) return;
    setError("");
    startTransition(async () => {
      try {
        const result = await saveEmployeeHistory(
          employeeNo,
          editor.originalEffectiveDate,
          formData,
        );
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        setEditor(null);
        await loadHistory();
        router.refresh();
      } catch (requestError) {
        console.error("Employee Job History save failed.", requestError);
        setError("Could not save this Job History record. Please try again.");
      }
    });
  }

  function remove(row: EmployeeHistoryRow) {
    if (
      !window.confirm(
        `Delete the Job History record for ${employeeName || displayEmployeeNo} effective ${row.effective_date}? This marks the record inactive and keeps it in the audit history.`,
      )
    ) {
      return;
    }
    setError("");
    startTransition(async () => {
      try {
        const result = await deleteEmployeeHistory(employeeNo, row.effective_date);
        if (result.status === "error") {
          setError(result.message);
          return;
        }
        await loadHistory();
        router.refresh();
      } catch (requestError) {
        console.error("Employee Job History delete failed.", requestError);
        setError("Could not delete this Job History record. Please try again.");
      }
    });
  }

  const visibleRows = data?.rows.filter(
    (row) => statusFilter === "All" || row.status === statusFilter,
  ) ?? [];

  return (
    <>
      <button className="hr-action-button hr-action-primary" onClick={openHistory} type="button">History</button>
      <dialog
        aria-labelledby={titleId}
        className="customer-dialog hr-history-dialog"
        onCancel={(event) => {
          if (pending) event.preventDefault();
        }}
        ref={dialog}
      >
        <section className="hr-history-content">
          <header className="customer-dialog-header hr-history-header">
            <div>
              <h2 id={titleId}>Job History — {displayEmployeeNo}</h2>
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

          <div className="hr-history-toolbar">
            <nav aria-label="Filter Job History by status" className="hr-status-tabs hr-history-status-tabs">
              {HISTORY_STATUS_FILTERS.map((status) => (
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
            {employeeActive && canAdd && !editor && (
              <button
                className="customer-add hr-history-add"
                disabled={pending}
                onClick={() => {
                  setError("");
                  setEditor({ originalEffectiveDate: null, row: null });
                }}
                type="button"
              >
                + Add History
              </button>
            )}
          </div>

          {editor && (
            <form action={submit} className="customer-form hr-history-form">
              <h3>{editor.row ? "Edit Job History" : "Add Job History"}</h3>
              <label>
                Effective date
                <input
                  defaultValue={editor.row?.effective_date ?? ""}
                  min={employeeHireDate ?? undefined}
                  name="effectiveDate"
                  required
                  type="date"
                />
              </label>
              <label>
                Job
                <select defaultValue={editor.row?.job_code ?? ""} name="jobCode" required>
                  <option disabled value="">Select a job</option>
                  {(data?.jobs ?? []).map((job) => (
                    <option key={job.job_code} value={job.job_code}>
                      {job.display_code}{job.job_desc ? ` - ${job.job_desc}` : ""}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Department
                <select defaultValue={editor.row?.dept_code ?? ""} name="departmentCode" required>
                  <option disabled value="">Select a department</option>
                  {(data?.departments ?? []).map((department) => (
                    <option key={department.dept_code} value={department.dept_code}>
                      {department.display_code}{department.dept_name ? ` - ${department.dept_name}` : ""}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Salary
                <input
                  defaultValue={editor.row?.salary.toFixed(2) ?? ""}
                  min="0"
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
          {loading && <p className="hr-history-message">Loading Job History…</p>}
          {!loading && data && (
            <>
              <div className="hr-history-table-scroll">
                <table className="user-management-table hr-table">
                  <thead>
                    <tr>
                      <th scope="col">Eff Date</th>
                      <th scope="col">Job</th>
                      <th scope="col">Department</th>
                      <th scope="col">Salary</th>
                      <th scope="col">Status</th>
                      <th scope="col">Stamp</th>
                      {(canEdit || canDelete) && <th scope="col">Actions</th>}
                    </tr>
                  </thead>
                  <tbody>
                    {visibleRows.map((row) => (
                      <tr className={row.status === "Inactive" ? "hr-row-inactive" : undefined} key={`${row.effective_date}-${row.job_code}-${row.dept_code}`}>
                        <td><time dateTime={row.effective_date}>{row.effective_date}</time></td>
                        <td>{row.display_job_code}{row.job_desc ? ` — ${row.job_desc}` : ""}</td>
                        <td>{row.display_dept_code}{row.dept_name ? ` — ${row.dept_name}` : ""}</td>
                        <td><strong>{formatSalary(row.salary)}</strong></td>
                        <td>
                          <span className={`user-status-badge ${row.status === "Active" ? "status-active" : "hr-history-status-inactive"}`}>
                            {row.status}
                          </span>
                        </td>
                        <td className="hr-history-stamp">{row.stamp}</td>
                        {(canEdit || canDelete) && (
                          <td className="hr-history-actions">
                            <div className="hr-history-action-buttons">
                              {employeeActive && row.status === "Active" && canEdit && (
                                <button
                                  className="hr-action-button hr-history-row-action"
                                  disabled={pending}
                                  onClick={() => {
                                    setError("");
                                    setEditor({ originalEffectiveDate: row.effective_date, row });
                                  }}
                                  type="button"
                                >
                                  Edit
                                </button>
                              )}
                              {employeeActive && row.status === "Active" && canDelete && (
                                <button
                                  className="hr-action-button hr-action-outline hr-delete-button hr-history-row-action"
                                  disabled={pending}
                                  onClick={() => remove(row)}
                                  type="button"
                                >
                                  Delete
                                </button>
                              )}
                            </div>
                          </td>
                        )}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              {visibleRows.length === 0 && (
                <p className="hr-history-message">
                  No {statusFilter === "All" ? "" : `${statusFilter.toLowerCase()} `}Job History records found.
                </p>
              )}
            </>
          )}
        </section>
      </dialog>
    </>
  );
}
