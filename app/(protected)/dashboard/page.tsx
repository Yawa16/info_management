import Link from "next/link";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import WorkspaceNav from "@/components/WorkspaceNav";
export const dynamic="force-dynamic";
export default async function DashboardPage(){
 const {user,role}=await requireApprovedUser(); const db=createSupabaseAdminClient();
 const tables=["customer","product","employee","sales","payment"] as const;
 const results=await Promise.all(tables.map(t=>db.from(t).select("*",{count:"exact",head:true}).eq("status","Active")));
 const labels=["Active customers","Active products","Employees","Sales transactions","Active payments"];
 const month=new Date(); month.setDate(1);
 const payments=await db.from("payment").select("amount").eq("status","Active").gte("pay_date",month.toISOString().slice(0,10));
 const paymentTotal=(payments.data??[]).reduce((n,r)=>n+Number(r.amount??0),0);
 const cards=labels.map((label,i)=>({label,value:i===4?paymentTotal.toLocaleString("en-PH",{style:"currency",currency:"PHP"}):(results[i].count??0).toLocaleString("en-PH"),error:i===4?payments.error?.message:results[i].error?.message}));
 const modules=[["Customers","/customer","Customer records, payment terms and active or inactive status."],["Products","/products","Product catalogue and effective-dated price history."],["Human Resources","/human-resources","Employees, jobs, departments and job history."],["Sales","/sales","Transactions, sale details and payments."],["Reports","/reports","Operational summaries and printable reports."],["User Management","/users","Approvals, account status and role administration."]];
 return <><WorkspaceNav email={user.email??""} role={role}/><main className="container" style={{paddingBlock:"40px 70px"}}>
 <p className="eyebrow">YOUR WORKSPACE</p><h1 style={{fontSize:38,margin:"8px 0"}}>Good work, in sync.</h1><p style={{color:"var(--muted)"}}>Welcome back{user.email?", "+user.email:""}. Here is your business overview.</p>
 <div style={{display:"grid",gridTemplateColumns:"repeat(auto-fit,minmax(190px,1fr))",gap:14,marginTop:26}}>{cards.map(c=><article key={c.label} style={{background:"#fff",border:"1px solid var(--line)",borderRadius:9,padding:20}}><p style={{color:"var(--muted)",fontSize:13,margin:0}}>{c.label}</p><strong style={{display:"block",fontSize:28,marginTop:12}}>{c.error?"Unavailable":c.value}</strong>{c.error?<small style={{color:"#a63232"}}>Could not load metric.</small>:null}</article>)}</div>
 <h2 style={{fontSize:22,marginTop:38}}>Workspace modules</h2><div style={{display:"grid",gridTemplateColumns:"repeat(auto-fit,minmax(260px,1fr))",gap:14}}>{modules.filter(([title])=>title!=="User Management"||["admin","superadmin"].includes(role)).map(([title,href,desc])=><Link href={href} key={href} style={{background:"#fff",border:"1px solid var(--line)",borderRadius:9,padding:21}}><h3 style={{margin:"0 0 8px",fontSize:17}}>{title} <span style={{color:"#397e68"}}>↗</span></h3><p style={{color:"var(--muted)",fontSize:13,lineHeight:1.6,margin:0}}>{desc}</p></Link>)}</div>
 </main></>;
}