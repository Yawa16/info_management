import { redirect } from "next/navigation";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import WorkspaceNav from "@/components/WorkspaceNav";
import ModuleWorkspace, { type Field } from "@/components/ModuleWorkspace";
export const dynamic="force-dynamic";
const fields:Field[]=[{"name":"empno","label":"Employee number","required":true},{"name":"firstname","label":"First name","required":true},{"name":"lastname","label":"Last name","required":true},{"name":"gender","label":"Gender","options":["M","F"]},{"name":"birthdate","label":"Birth date","type":"date"},{"name":"hiredate","label":"Hire date","type":"date"},{"name":"sepdate","label":"Separation date","type":"date"}];
export default async function Page(){
 const {user,role}=await requireApprovedUser();
 if(!["admin","superadmin"].includes(role)) redirect("/dashboard");
 const db=createSupabaseAdminClient();
 const result=await db.from("employee").select("*").order("empno",{ascending:true}).limit(500);
 return <><WorkspaceNav email={user.email??""} role={role}/><ModuleWorkspace config={{title:"Human Resources",description:"Manage employees, job titles, departments and effective-dated job history.",table:"employee",key:["empno"],fields,rows:(result.data??[]) as Record<string,unknown>[],error:result.error?.message??null}}/></>;
}