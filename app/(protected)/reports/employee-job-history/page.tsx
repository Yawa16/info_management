import Link from "next/link";
import { requireRight, hasRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

type JobHistoryRow = {
  emp_no: string;
  effective_date: string;
  job_code: string | null;
  job_desc: string | null;
  dept_code: string | null;
  dept_name: string | null;
  salary?: number | null;
  status?: string;
  stamp?: string;
  is_current: boolean;
};

export default async function EmployeeJobHistoryReport() {
  const { user, snapshot } = await requireRight("reports", "employee_job_history");
  const isManager = isManagerRole(snapshot.role);
  const canViewSalary = isManager || await hasRight(user.id, "human-resources", "job_history_view");

  try {
    const client = createSupabaseAdminClient();
    const today = new Date().toISOString().slice(0, 10);
    const employeeResult = await client
      .from("employee_management")
      .select("emp_no")
      .eq("status", "Active")
      .or(`sep_date.is.null,sep_date.gte.${today}`)
      .order("emp_no")
      .overrideTypes<Array<{ emp_no: string }>, { merge: false }>();
    if (employeeResult.error) {
      throw new Error("Unable to load active employees for job history.");
    }

    const activeEmployeeNumbers = employeeResult.data.map((employee) => employee.emp_no);
    const query = client
      .from("employee_job_history_management")
      .select(
        canViewSalary
          ? "emp_no,effective_date,job_code,job_desc,dept_code,dept_name,salary,status,stamp,is_current"
          : "emp_no,effective_date,job_code,job_desc,dept_code,dept_name,status,stamp,is_current",
      )
      .eq("status", "Active")
      .in("emp_no", activeEmployeeNumbers)
      .order("emp_no")
      .order("effective_date", { ascending: false });
    const result = activeEmployeeNumbers.length
      ? await query.overrideTypes<JobHistoryRow[], { merge: false }>()
      : { data: [] as JobHistoryRow[], error: null };
    if (result.error) {
      console.error("Employee Job History report failed to load.", {
        code: result.error.code,
        message: result.error.message,
      });
      throw new Error("Unable to load employee job history.");
    }

    const currency = new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" });
    return (
      <main className="reports-page">
        <header className="reports-heading">
          <div>
            <p><Link className="reports-back" href="/reports">Back to Reports</Link></p>
            <h1>Employee Job History</h1>
            <p>Review employee assignments by effective date. Salary is shown only when your HR permission allows it.</p>
          </div>
        </header>
        <section className="reports-panel" aria-label="Employee Job History report">
          <div className="reports-table-scroll">
            <table className="reports-table">
              <thead>
                <tr>
                  <th scope="col">Employee No.</th>
                  <th scope="col">Effective Date</th>
                  <th scope="col">Department</th>
                  <th scope="col">Job</th>
                  {canViewSalary && <th scope="col">Salary</th>}
                  <th scope="col">Current</th>
                  {isManager && <><th scope="col">Status</th><th scope="col">Stamp</th></>}
                </tr>
              </thead>
              <tbody>
                {result.data.map((row, index) => (
                  <tr key={row.emp_no + ":" + row.effective_date + ":" + index}>
                    <td>{row.emp_no}</td>
                    <td>{row.effective_date}</td>
                    <td>{[row.dept_code, row.dept_name].filter(Boolean).join(" — ") || "—"}</td>
                    <td>{[row.job_code, row.job_desc].filter(Boolean).join(" — ") || "—"}</td>
                    {canViewSalary && <td>{row.salary == null ? "—" : currency.format(Number(row.salary))}</td>}
                    <td>{row.is_current ? "Yes" : "No"}</td>
                    {isManager && <><td>{row.status ?? "—"}</td><td>{row.stamp ?? "—"}</td></>}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {result.data.length === 0 && <p className="reports-empty">No employee job history found.</p>}
        </section>
      </main>
    );
  } catch (error) {
    console.error("Employee Job History report page failed.", error);
    return (
      <main className="reports-page">
        <h1>Employee Job History</h1>
        <p className="reports-error" role="alert">We could not load this report. Please try again or contact support.</p>
      </main>
    );
  }
}
