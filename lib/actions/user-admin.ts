"use server";
import { revalidatePath } from "next/cache";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import { createSupabaseServerClient } from "@/lib/supabase/server";
async function actorContext(){
 const supabase=await createSupabaseServerClient(); const {data:{user}}=await supabase.auth.getUser();
 if(!user) throw new Error("Sign in required.");
 const db=createSupabaseAdminClient(); const {data:actor,error}=await db.from("profiles").select("role,approval_status,is_blocked").eq("id",user.id).maybeSingle();
 if(error||!actor||actor.approval_status!=="approved"||actor.is_blocked||!["admin","superadmin"].includes(actor.role)) throw new Error("Approved Admin or Superadmin access required.");
 return {db,user,role:actor.role};
}
export async function updateUserAccount(formData:FormData){
 const {db,user,role}=await actorContext(); const id=String(formData.get("userId")??"");
 const operation=String(formData.get("operation")??""); const target=await db.from("profiles").select("role").eq("id",id).maybeSingle();
 if(!target.data||target.error) throw new Error("User not found.");
 if(id===user.id) throw new Error("You cannot change your own account access here.");
 if(target.data.role==="superadmin") throw new Error("Superadmin accounts cannot be modified here.");
 if(operation==="block"||operation==="unblock"){
  const {error}=await db.from("profiles").update({is_blocked:operation==="block"}).eq("id",id);
  if(error) throw new Error(error.message);
 } else if(operation==="make-admin"||operation==="make-user"){
  if(role!=="superadmin") throw new Error("Only a Superadmin can change administrator roles.");
  const {error}=await db.from("profiles").update({role:operation==="make-admin"?"admin":"user"}).eq("id",id);
  if(error) throw new Error(error.message);
 } else throw new Error("Unsupported account operation.");
 revalidatePath("/users"); revalidatePath("/dashboard");
}