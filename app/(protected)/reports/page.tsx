import Link from "next/link";
import { redirect } from "next/navigation";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import WorkspaceNav from "@/components/WorkspaceNav";
import PrintButton from "@/components/PrintButton";
export const dynamic="force-dynamic";
export default async function ReportsPage(){
 const {user,role}=await requireApprovedUser(); if(!["admin","superadmin"].includes(role)) redirect("/dashboard");
 const db=createSupabaseAdminClient();
 const [customers,products,employees,sales,details]=await Promise.all([
  db.from("customer").select("cust_no,cust_name,status").eq("status","Active"),
  db.from("product").select("prod_code,description,unit,status").eq("status","Active"),
  db.from("employee").select("emp_no,first_name,last_name,hire_date,sep_date,status"),
  db.from("sales").select("trans_no,sales_date,cust_no,emp_no,status").eq("status","Active"),
  db.from("salesdetail").select("trans_no,prod_code,quantity,status").eq("status","Active")
 ]);
 const errs=[customers,products,employees,sales,details].filter(r=>r.error).map(r=>r.error!.message);
 const custMap=new Map((customers.data??[]).map(r=>[r.cust_no,r.cust_name]));
 const prodMap=new Map((products.data??[]).map(r=>[r.prod_code,r.description]));
 const saleMap=new Map((sales.data??[]).map(r=>[r.trans_no,r]));
 const custTotals=new Map<string,number>(); const prodTotals=new Map<string,number>(); const saleTotals=new Map<string,number>();
 for(const d of details.data??[]){const sale=saleMap.get(d.trans_no);if(!sale||!sale.cust_no)continue;custTotals.set(sale.cust_no,(custTotals.get(sale.cust_no)??0)+Number(d.quantity));prodTotals.set(d.prod_code,(prodTotals.get(d.prod_code)??0)+Number(d.quantity));saleTotals.set(d.trans_no,(saleTotals.get(d.trans_no)??0)+Number(d.quantity));}
 const topCustomers=[...custTotals].sort((a,b)=>b[1]-a[1]).slice(0,10);
 const topProducts=[...prodTotals].sort((a,b)=>b[1]-a[1]).slice(0,10);
 const topSales=[...saleTotals].sort((a,b)=>b[1]-a[1]).slice(0,10);
 const activeEmployees=(employees.data??[]).filter(e=>e.status==="Active"&&!e.sep_date);
 const allEmployees=employees.data??[];
 return <><WorkspaceNav email={user.email??""} role={role}/><main className="container" style={{paddingBlock:"38px 70px"}}><div style={{display:"flex",justifyContent:"space-between",gap:16,alignItems:"center",flexWrap:"wrap"}}><div><p className="eyebrow">INSIGHTS</p><h1 style={{fontSize:34,margin:"8px 0"}}>Reports</h1><p style={{color:"var(--muted)"}}>Operational reports based on active ERP records.</p></div><PrintButton/></div>
 {errs.length?<p role="alert" style={{color:"#a63232"}}>Some report data could not be loaded: {errs.join("; ")}</p>:null}
 <section style={panel}><h2>Top Customers</h2><SimpleTable headers={["Customer","Quantity sold"]} rows={topCustomers.map(([id,n])=>[custMap.get(id)??id,n.toLocaleString()])}/></section>
 <section style={panel}><h2>Product Master List</h2><SimpleTable headers={["Product code","Description","Unit"]} rows={(products.data??[]).map(p=>[p.prod_code,p.description,p.unit])}/></section>
 <section style={panel}><h2>Top Products</h2><SimpleTable headers={["Product","Quantity sold"]} rows={topProducts.map(([id,n])=>[prodMap.get(id)??id,n.toLocaleString()])}/></section>
 <section style={panel}><h2>Active Employees</h2><SimpleTable headers={["Employee no.","Name","Hire date"]} rows={activeEmployees.map(e=>[e.emp_no,[e.first_name,e.last_name].filter(Boolean).join(" "),e.hire_date])}/></section>
 <section style={panel}><h2>All Employees</h2><SimpleTable headers={["Employee no.","Name","Hire date","Separation date","Status"]} rows={allEmployees.map(e=>[e.emp_no,[e.first_name,e.last_name].filter(Boolean).join(" "),e.hire_date,e.sep_date,e.status])}/></section>
 <section style={panel}><h2>Employee Job History</h2><p style={{color:"var(--muted)"}}>Open the effective-dated employee history register to review salary and department assignments.</p><Link href="/human-resources/job-history" className="button button-secondary">Open job history</Link></section>
 <section style={panel}><h2>Top Sales</h2><SimpleTable headers={["Transaction","Customer","Sales date","Quantity"]} rows={topSales.map(([id,n])=>{const sale=saleMap.get(id);return [id,custMap.get(sale?.cust_no??"")??sale?.cust_no??"",sale?.sales_date??"",n.toLocaleString()]})}/></section>
 </main></>;
}
function SimpleTable({headers,rows}:{headers:string[];rows:(string|number|null)[][]}){
 return <div style={{overflowX:"auto"}}><table style={{width:"100%",borderCollapse:"collapse",fontSize:13}}><thead><tr>{headers.map(h=><th key={h} style={th}>{h}</th>)}</tr></thead><tbody>{rows.map((row,i)=><tr key={i}>{row.map((v,j)=><td key={j} style={td}>{v??"—"}</td>)}</tr>)}</tbody></table>{!rows.length?<p style={{color:"var(--muted)"}}>No records available.</p>:null}</div>;
}
const panel={background:"#fff",border:"1px solid var(--line)",borderRadius:10,padding:22,marginTop:18} as const;
const th={textAlign:"left",padding:"10px",borderBottom:"1px solid var(--line)",color:"var(--muted)"} as const;
const td={padding:"10px",borderBottom:"1px solid #eef0eb"} as const;
