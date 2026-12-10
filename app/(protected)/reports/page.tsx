import Link from "next/link";
import { redirect } from "next/navigation";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import WorkspaceNav from "@/components/WorkspaceNav";
import PrintButton from "@/components/PrintButton";
export const dynamic="force-dynamic";
export default async function ReportsPage(){
 const {user,role}=await requireApprovedUser(); if(!["admin","superadmin"].includes(role)) redirect("/dashboard");
 const db=createSupabaseAdminClient();
 const [customers,products,employees,sales,details]=await Promise.all([
  db.from("customer").select("cust_no,cust_name,status").eq("status","Active"),
  db.from("product").select("prod_code,description,unit,status").eq("status","Active"),
  db.from("employee").select("emp_no,first_name,last_name,hire_date,sep_date,status"),
  db.from("sales").select("trans_no,sales_date,cust_no,emp_no,status").eq("status","Active"),
  db.from("salesdetail").select("trans_no,prod_code,quantity,status").eq("status","Active")
 ]);
 const errs=[customers,products,employees,sales,details].filter(r=>r.error).map(r=>r.error!.message);
 const custMap=new Map((customers.data??[]).map(r=>[r.cust_no,r.cust_name]));
 const prodMap=new Map((products.data??[]).map(r=>[r.prod_code,r.description]));
 const saleMap=new Map((sales.data??[]).map(r=>[r.trans_no,r]));
 const custTotals=new Map<string,number>(); const prodTotals=new Map<string,number>(); const saleTotals=new Map<stri¶»§q«^