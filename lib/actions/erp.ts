"use server";

import { revalidatePath } from "next/cache";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import { createSupabaseServerClient } from "@/lib/supabase/server";

const TABLES = {
  customer: { key: ["cust_no"], fields: ["cust_no","cust_name","address","pay_terms"], statusField: "status" },
  product: { key: ["prod_code"], fields: ["prod_code","description","unit"], statusField: "status" },
  pricehist: { key: ["prodcode","effdate"], fields: ["prodcode","effdate","unitprice"], statusField: "status" },
  employee: { key: ["empno"], fields: ["empno","firstname","lastname","gender","birthdate","hiredate","sepdate"], statusField: "is_deleted" },
  job: { key: ["jobcode"], fields: ["jobcode","jobdesc"], statusField: "is_deleted" },
  department: { key: ["deptcode"], fields: ["deptcode","deptname"], statusField: "is_deleted" },
  jobhistory: { key: ["empno","jobcode","effdate"], fields: ["empno","jobcode","effdate","salary","deptcode"], statusField: "is_deleted" },
  sales: { key: ["transno"], fields: ["transno","salesdate","custno","empno"], statusField: "is_deleted" },
  salesdetail: { key: ["transno","prodcode"], fields: ["transno","prodcode","quantity"], statusField: "is_deleted" },
  payment: { key: ["orno"], fields: ["orno","paydate","amount","transno"], statusField: "is_deleted" },
} as const;

type TableName = keyof typeof TABLES;
type MutationResult = { error: { message: string } | null };
type QueryBuilder = PromiseLike<MutationResult> & {
¶»§q«^