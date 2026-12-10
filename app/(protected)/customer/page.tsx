import { redirect } from "next/navigation";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import WorkspaceNav from "@/components/WorkspaceNav";
import ModuleWorkspace, { type Field } from "@/components/ModuleWorkspace";
export const dynamic="force-dynamic";
const fields:Field[]=[{"name":"cust_no","label":"Customer number","required":true},{"name":"cust_name","label":"Customer name","required":true},{"name":"address","label":"Address"},{"name":"pay_terms","label":"Payment terms","options":["Net 15","Net 30","Net 45","COD","Prepaid"]}];
export default async function Page(){
 const {user,role}=await requireApprovedUser();
 if(!["admin","superadmin"].includes(role)) redirect("/dashboard");
 const db=createSupabaseAdminClient();
 const result=await db.from("customer").select("*").order("cust_no",{ascending:true}).limit(500);
 return <><WorkspaceNav email={user.email??""} role={role}/><ModuleWorkspace config={{title:"Customer Management",description:"Maintain customer details, payment terms, and active or inactive records.",table:"customer",key:["cust_no"],fields,rows:(result.data??[]) as Record<string,unknown>[],error:result.error?.message??null}}/></>;
}