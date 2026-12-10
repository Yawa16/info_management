import { redirect } from "next/navigation";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import WorkspaceNav from "@/components/WorkspaceNav";
import ModuleWorkspace, { type Field } from "@/components/ModuleWorkspace";
export const dynamic="force-dynamic";
const fields:Field[]=[{"name":"prod_code","label":"Product code","required":true},{"name":"description","label":"Description","required":true},{"name":"unit","label":"Unit","options":["pcs","can","pair","meter"]}];
export default async function Page(){
 const {user,role}=await requireApprovedUser();
 if(!["admin","superadmin"].includes(role)) redirect("/dashboard");
 const db=createSupabaseAdminClient();
 const result=await db.from("product").select("*").order("prod_code",{ascending:true}).limit(500);
 return <><WorkspaceNav email={user.email??""} role={role}/><ModuleWorkspace config={{title:"Product Management",description:"Maintain product catalogue and effective-dated price history.",table:"product",key:["prod_code"],fields,rows:(result.data??[]) as Record<string,unknown>[],error:result.error?.message??null}}/></>;
}