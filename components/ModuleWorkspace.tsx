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
    <div style={{ display:"flex", justifyContent:"space-between", alignItems:"center", gap:16, flexWrap:"wrap" }}>
      <div><p className="eyebrow">HOPE ERP / WORKSPACE</p><h1 style={{fontSize:34, margin:"8px 0"}}>{title}</h1><p style={{color:"var(--muted)", margin:0}}>{description}</p></div>
      <Link className="button button-secondary" href="/dashboard">Back to dashboard</Link>
    </div>
    <section style={{background:"#fff", border:"1px solid var(--line)", borderRadius:10, padding:22, marginTop:25}}>
      <h2 style={{fontSize:19, marginTop:0}}>Add {title.replace(/ Management|s$/,"")}</h2>
      <form action={saveErpRecord} style={{display:"grid", gridTemplateColumns:"repeat(auto-fit,minmax(190px,1fr))", gap:13}}>
        <input type="hidden" name="table" value={table}/><input type="hidden" name="mode" value="create"/>
        {fields.map(field=><label key={field.name} style={{display:"grid",gap:6,fontSize:12,color:"var(--muted)",fontWeight:650}}>{field.label}
          {field.options ? <select name={field.name} required={field.required} defaultValue="" style={inputStyle}><option value="">Select {field.label}</option>{field.options.map(v=><option key={v} value={v}>{v}</option>)}</select> :
          <input name={field.name} type={field.type ?? "text"} required={field.required} placeholder={field.label} style={inputStyle}/>}
        </label>)}
        <div style={{display:"flex",alignItems:"end"}}><button className="button button-dark" type="submit">Save record</button></div>
      </form>
    </section>
    <section style={{marginTop:25, background:"#fff", border:"1px solid var(--line)", borderRadius:10, padding:22}}>
      <div style={{display:"flex",justifyContent:"space-between",gap:12,alignItems:"center"}}><h2 style={{fontSize:19,margin:"0 0 15px"}}>Records</h2><span style={{fontSize:12,color:"var(--muted)"}}>{rows.length} loaded</span></div>
      {error ? <p role="alert" style={{color:"#a63232"}}>{error}</p> : null}
      <div style={{overflowX:"auto"}}><table style={{width:"100%",borderCollapse:"collapse",fontSize:13}}>
        <thead><tr>{[...fields.map(f=>f.label),"Status","Last activity","Actions"].map(h=><th key={h} style={thStyle}>{h}</th>)}</tr></thead>
        <tbody>{rows.map((row,index)=><tr key={key.map(k=>row[k]).join("-") || index}>
          {fields.map(field=><td key={field.name} style={tdStyle}>{String(row[field.name] ?? "—")}</td>)}
          <td style={tdStyle}><span style={{color:(row.status==="Inactive" || row.is_deleted===true)?"#a63232":"#397e68",fontWeight:700}}>{(row.status==="Inactive" || row.is_deleted===true) ? "Inactive" : "Active"}</span></td>
          <td style={tdStyle}>{String(row.stamp ?? "—")}</td>
          <td style={tdStyle}>
            <details><summary style={{cursor:"pointer",color:"#397e68",fontWeight:700}}>Edit</summary>
              <form action={saveErpRecord} style={{display:"grid",gap:8,minWidth:220,padding:8}}>
                <input type="hidden" name="table" value={table}/><input type="hidden" name="mode" value="edit"/>
                {key.map(k=><input key={k} type="hidden" name={`original_${k}`} value={String(row[k] ?? "")}/>)}
                {fields.map(f=><label key={f.name} style={{display:"grid",gap:3,fontSize:11}}>{f.label}<input name={f.name} type={f.type??"text"} defaultValue={String(row[f.name] ?? "")} required={f.required} style={inputStyle}/></label>)}
                <button className="button button-dark button-small" type="submit">Update</button>
              </form>
            </details>
            <form action={setErpRecordStatus} style={{marginTop:6}}>
              <input type="hidden" name="table" value={table}/><input type="hidden" name="status" value={(row.status==="Inactive" || row.is_deleted===true) ? "Active" : "Inactive"}/>
              {key.map(k=><input key={k} type="hidden" name={`key_${k}`} value={String(row[k] ?? "")}/>)}
              <button className="button button-secondary button-small" type="submit">{(row.status==="Inactive" || row.is_deleted===true) ? "Restore" : "Move to inactive"}</button>
            </form>
          </td>
        </tr>)}</tbody>
      </table></div>
      {!rows.length && !error ? <p style={{color:"var(--muted)"}}>No records yet. Add your first record above.</p> : null}
    </section>
  </main>;
}
const inputStyle: CSSProperties = {width:"100%",minHeight:40,padding:"9px 10px",border:"1px solid #dfe3dc",borderRadius:6,background:"#fff",color:"#202c29"};
const thStyle: CSSProperties = {textAlign:"left",padding:"11px 10px",borderBottom:"1px solid #e9e9e2",color:"#697571",whiteSpace:"nowrap"};
const tdStyle: CSSProperties = {padding:"12px 10px",borderBottom:"1px solid #eef0eb",verticalAlign:"top"};
