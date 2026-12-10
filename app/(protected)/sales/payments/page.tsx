import { redirect } from "next/navigation";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import WorkspaceNav from "@/components/WorkspaceNav";
import ModuleWorkspace, { type Field } from "@/components/ModuleWorkspace";
export const dynamic="force-dynamic";
const fields:Field[]=[{"name":"or_no","label":"Official receipt number","required":true},{"name":"pay_date","label":"Payment date","type":"date","required":true},{"name":"amount","label":"Amount","type":"number","required":true},{"name":"trans_no","label":"Transaction number"}];
export default async function Page(){
 const {user,role}=await requireApprovedUser(); if(!["admin","superadmin"].includes(role)) redirect("/dashboard");
 const db=createSupabaseAdminClient(); const result=await db.from("payment").select("*").order("or_no",{ascending:true}).limit(500);
 return <><WorkspaceNav email={user.email??""} role={role}/><ModuleWorkspace config={{title:"Payments",description:"Maintain receipts and payment amounts linked to sales transactions.",table:"payment",key:["or_no"],fields,rows:(result.data??[]) as Record<string,unknown>[],error:result.error?.message??null}}/></>;
}