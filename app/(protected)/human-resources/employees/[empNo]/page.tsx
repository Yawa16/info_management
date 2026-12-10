import Link from "next/link";
import { notFound } from "next/navigation";
import { loadEmployeeJobHistory } from "@/lib/actions/employee-job-history";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule, isManagerRole } from "@/lib/auth/rights-check";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import "../../../customers/customers.css";

type EmployeeProfile = {
  emp_no: string;
  first_name: string | null;
  last_name: string | null;
  gender: string | null;
  birth_date: string | null;
  hire_date: string | null;
  sep_date: string | null;
  status: "Active" | "Inactive";
  stamp?: string;
};

function displayDate(value: string | null) {
  return value ? <time dateTime={value}>{value}</time> : "—";
}

function formatSalary(value: number | null) {
  return value === null
    ? "—"
    : new Intl.NumberFormat("en-PH", {
        style: "currency",
        currency: "PHP",
      }).format(value);
}

export default async function EmployeeProfilePage({
  params,
}: {
  params: Promise<{ empNo: string }>;
}) {
  const { snapshot } = await requireRight("human-resources", "employee_read");
  const isManager = isManagerRole(snapshot.role);
  const canViewHistory = canAccessModule(snapshot, "human-resources", "job_history_view");
  const { empNo } = await params;
  const client = createSupabaseAdminClient();
  const employeeResult = await client
    .from("employee_management")
    .select(isManager
      ? "emp_no,first_name,last_name,gender,birth_date,hire_date,sep_date,status,stamp"
      : "emp_no,first_name,last_name,gender,birth_date,hire_date,sep_date,status")
    .eq("emp_no", empNo)
    .maybeSingle()
    .overrideTypes<EmployeeProfile, { merge: false }>();

  if (employeeResult.error) {
    console.error("Employee profile failed to load.", {
      code: employeeResult.error.code,
      message: employeeResult.error.message,
    });
    throw new Error("Unable to load Employee profile.");
  }
  const employee = employeeResult.data;
  if (!employee || (employee.status !== "Active" && !isManager)) notFound();

  const historyResult = canViewHistory
    ? await loadEmployeeJobHistory(employee.emp_no)
    : null;
  const employeeName = [employee.first_name, employee.last_name].filter(Boolean).join(" ");

  return (
    <main className="container customer-page">
      <header className="customer-heading">
        <div>
          <Link href="/human-resources/employees">Employee Management</Link>
          <h1>{employeeName || "Employee"} — {employee.emp_no}</h1>
          <p>Employee profile and effective-dated job timeline.</p>
        </div>
      </header>

      <section className="customer-panel employee-profile" aria-label="Employee details">
        <h2>Employee details</h2>
        <dl className="employee-profile-details">
          <div><dt>Employee No</dt><dd>{employee.emp_no}</dd></div>
          <div><dt>Gender</dt><dd>{employee.gender ?? "—"}</dd></div>
          <div><dt>Birth Date</dt><dd>{displayDate(employee.birth_date)}</dd></div>
          <div><dt>Hire Date</dt><dd>{displayDate(employee.hire_date)}</dd></div>
          <div><dt>Separation Date</dt><dd>{displayDate(employee.sep_date)}</dd></div>
          {isManager && (
            <>
              <div><dt>Record Status</dt><dd>{employee.status}</dd></div>
              <div><dt>Stamp</dt><dd>{employee.stamp ?? "—"}</dd></div>
            </>
          )}
        </dl>
      </section>

      <section className="customer-panel employee-timeline" aria-label="Employee job timeline">
        <h2>Job timeline</h2>
        {!canViewHistory && (
          <p>Job History is available to viewers with the View Job History right.</p>
        )}
        {canViewHistory && historyResult?.status === "error" && (
          <p className="customer-error" role="alert">
            We could not load this employee&apos;s job timeline. Please try again or contact support.
          </p>
        )}
        {canViewHistory && historyResult?.status === "success" && (
          <>
            <div className="history-table-scroll">
              <table className="user-management-table customer-table history-table">
                <thead>
                  <tr>
                    <th scope="col">Effective Date</th>
                    <th scope="col">Job</th>
                    <th scope="col">Department</th>
                    <th scope="col">Salary</th>
                    {isManager && <th scope="col">Record Status</th>}
                  </tr>
                </thead>
                <tbody>
                  {(historyResult.rows ?? []).map((entry) => (
                    <tr
                      className={entry.status === "Inactive" ? "history-row-inactive" : undefined}
                      key={`${entry.effective_date}-${entry.job_code}`}
                    >
                      <td>
                        <time dateTime={entry.effective_date}>{entry.effective_date}</time>
                      </td>
                      <td>
                        {entry.job_code} — {entry.job_desc ?? "No description"}
                        {entry.is_current && (
                          <small className="history-current">Current assignment</small>
                        )}
                      </td>
                      <td>
                        {entry.dept_code
                          ? `${entry.dept_code} — ${entry.dept_name ?? "No name"}`
                          : "—"}
                      </td>
                      <td>{formatSalary(entry.salary)}</td>
                      {isManager && <td>{entry.status}</td>}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            {historyResult.rows?.length === 0 && (
              <p className="customer-empty">No Job History records found.</p>
            )}
          </>
        )}
      </section>
    </main>
  );
}
