import Link from "next/link";
import SignOutActions from "@/components/SignOutActions";
const items=[["/dashboard","Dashboard"],["/customer","Customers"],["/products","Products"],["/human-resources","Human Resources"],["/sales","Sales"],["/reports","Reports"],["/users","User Management"]];
export default function WorkspaceNav({email,role}:{email:string;role:string}) {
 return <header style={{background:"#fff",borderBottom:"1px solid var(--line)"}}>
  <div className="container" style={{minHeight:76,display:"flex",alignItems:"center",justifyContent:"space-between",gap:18,flexWrap:"wrap"}}>
   <Link href="/dashboard" className="brand"><span className="brand-mark"><span/><span/><span/></span>hope<span className="brand-period">.</span></Link>
   <nav style={{display:"flex",gap:18,flexWrap:"wrap",fontSize:13,color:"#58635d"}}>{items.map(([href,label])=><Link key={href} href={href}>{label}</Link>)}</nav>
   <div style={{display:"flex",alignItems:"center",gap:12,fontSize:12}}><span>{email}</span><b style={{color:"#397e68"}}>{role}</b><SignOutActions/></div>
  </div>
 </header>
}