import { redirect } from "next/navigation";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import WorkspaceNav from "@/components/WorkspaceNav";
import ModuleWorkspace, { type Field } from "@/components/ModuleWorkspace";
export const dynamic="force-dynamic";
const fields:Field[]=[{"name":"emp_no","label":"Employee number","required":true},{"name":"job_code","label":"Job code","required":true},{"name":"eff_date","label":"Effective date","type":"date","required":true},{"name":"salary","label":"Salary","type":"number","required":true},{"name":"dept_code","label":"Department code"}];
export default async function Page(){
 const {user,role}=await requireApprovedUser(); if(!["admin","superadmin"].includes(role)) redirect("/dashboard");
 const db=createSupabaseAdminClient(); const result=await db.from("jobhistory").select("*").order("emp_no",{ascending:true}).limit(500);
 return <><WorkspaceNav email={user.email??""} role={role}/><ModuleWorkspace config={{title:"Employee Job History",description:"Maintain effective-dated employee job, department and salary history.",table:"jobhistory",key:["emp_no","job_code","eff_date"],fields,rows:(result.data??[]) as Record<string,unknown>[],error:result.error?.message??null}}/></>;
}