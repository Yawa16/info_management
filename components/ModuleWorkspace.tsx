import Link from "next/link";
import type { CSSProperties } from "react";
import { saveErpRecord, setErpRecordStatus } from "@/lib/actions/erp";

export type Field = { name: string; label: string; type?: string; required?: boolean; options?: string[] };
export type ModuleConfig = { title: string; description: string; table: string; key: string[]; fields: Field[]; rows: Record<string, unknown>[]; error?: string | null };


export default function ModuleWorkspace({ config }: { config: ModuleConfig }) {
  const { title, description, table, key, fields, rows, error } = config;
  const related = table === "product" || table === "pricehist" ? [["/products","Products"],["/products/prices","Price history"]] : table === "employee" || table === "job" || table === "department" || table === "jobhistory" ? [["/human-resources","Employees"],["/human-resources/jobs","Jobs"],["/human-resources/departments","Departments"],["/human-resources/job-history","Job history"]] : table === "sales" || table === "salesdetail" || table === "payment" ? [["/sales","Transactions"],["/sales/details","Sales details"],["/sales/payments","Payments"]] : [];
  return <main className="container" style={{ paddingBlock: "38px 70px" }}>
    {related.length ? <nav style={{display:"flex",gap:10,flexWrap:"wrap",marginBottom:20}}>{related.map(([href,label])=><Link key={href} href={href} className="button button-secondary button-small">{label}</Link>)}</nav> : null}
    <div style={{ display:"flex", justifyContent:"space-¶»§q«^