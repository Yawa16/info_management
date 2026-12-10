import { redirect } from "next/navigation";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import WorkspaceNav from "@/components/WorkspaceNav";
import ModuleWorkspace, { type Field } from "@/components/ModuleWorkspace";
export const dynamic="force-dynamic";
const fields:Field[]=[{"name":"transno","label":"Transaction number","required":true},{"name":"salesdate","label":"Sales date","type":"date","required":true},{"name":"custno","label":"Customer number"},{"name":"empno","label":"Employee number"}];
export default async function Page(){
 const {user,role}=await requireApprovedUser();
 if(!["admin","superadmin"].includes(role)) redirect("/dashboard");
 const db=createSupabaseAdminClient();
 const result=await db.from("sales").select("*").order("transno",{ascending:true}).limit(500);
 return <><WorkspaceNav email={user.email??""} role={role}/><ModuleWorkspace config={{title:"Sales Management",description:"Manage sales transactions, customer and employee assignments, details and payments.",table:"sales",key:["transno"],fields,rows:(result.data??[]) as Record<string,unknown>[],error:result.error?.message??null}}/></>;
}