import { redirect } from "next/navigation";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import WorkspaceNav from "@/components/WorkspaceNav";
import ModuleWorkspace, { type Field } from "@/components/ModuleWorkspace";
export const dynamic="force-dynamic";
const fields:Field[]=[{"name":"dept_code","label":"Department code","required":true},{"name":"dept_name","label":"Department name","required":true}];
export default async function Page(){
 const {user,role}=await requireApprovedUser(); if(!["admin","superadmin"].includes(role)) redirect("/dashboard");
 const db=createSupabaseAdminClient(); const result=await db.from("department").select("*").order("dept_code",{ascending:true}).limit(500);
 return <><WorkspaceNav email={user.email??""} role={role}/><ModuleWorkspace config={{title:"Department Management",description:"Maintain organizational departments.",table:"department",key:["dept_code"],fields,rows:(result.data??[]) as Record<string,unknown>[],error:result.error?.message??null}}/></>;
}