import { redirect } from "next/navigation";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import WorkspaceNav from "@/components/WorkspaceNav";
import ModuleWorkspace, { type Field } from "@/components/ModuleWorkspace";
export const dynamic="force-dynamic";
const fields:Field[]=[{"name":"prod_code","label":"Product code","required":true},{"name":"eff_date","label":"Effective date","type":"date","required":true},{"name":"unit_price","label":"Unit price","type":"number","required":true}];
export default async function Page(){
 const {user,role}=await requireApprovedUser(); if(!["admin","superadmin"].includes(role)) redirect("/dashboard");
 const db=createSupabaseAdminClient(); const result=await db.from("pricehist").select("*").order("prod_code",{ascending:true}).limit(500);
 return <><WorkspaceNav email={user.email??""} role={role}/><ModuleWorkspace config={{title:"Product Price History",description:"Maintain effective-dated unit prices. The latest active price effective on a sale date is used for line totals.",table:"pricehist",key:["prod_code","eff_date"],fields,rows:(result.data??[]) as Record<string,unknown>[],error:result.error?.message??null}}/></>;
}