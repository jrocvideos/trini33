import React, { useEffect, useMemo, useState } from "react";
import { createRoot } from "react-dom/client";
import { supabase, locationId } from "./supabase";
import "./style.css";

const starter = [
  { id:"demo-1", sku:"PRO-001", name:"All-purpose flour", category:"Dry goods", unit:"kg", quantity:18, par_level:10, unit_cost:2.1, supplier:"Harbour Foods" },
  { id:"demo-2", sku:"PRO-002", name:"Canola oil", category:"Oils", unit:"L", quantity:4, par_level:8, unit_cost:4.8, supplier:"Harbour Foods" },
  { id:"demo-3", sku:"PRO-003", name:"Chicken breast", category:"Protein", unit:"kg", quantity:12, par_level:10, unit_cost:13.5, supplier:"Coastal Meats" },
  { id:"demo-4", sku:"PRO-004", name:"Mozzarella", category:"Dairy", unit:"kg", quantity:2.5, par_level:5, unit_cost:11.2, supplier:"Dairy Direct" },
  { id:"demo-5", sku:"PRO-005", name:"Romaine lettuce", category:"Produce", unit:"case", quantity:6, par_level:4, unit_cost:28, supplier:"Fresh Route" }
];
const money = n => new Intl.NumberFormat("en-CA",{style:"currency",currency:"CAD"}).format(Number(n)||0);
function App(){
 const [items,setItems]=useState(starter),[loading,setLoading]=useState(!!supabase),[query,setQuery]=useState(""),[filter,setFilter]=useState("All"),[modal,setModal]=useState(false),[movement,setMovement]=useState(null),[notice,setNotice]=useState("");
 const [form,setForm]=useState({sku:"",name:"",category:"Produce",unit:"kg",quantity:"0",par_level:"0",unit_cost:"0",supplier:""});
 const [move,setMove]=useState({type:"received",quantity:"",reason:""});
 const demo=!supabase;
 async function load(){
   if(!supabase||!locationId){setLoading(false);return;}
   const {data,error}=await supabase.from("inventory_items").select("*").eq("location_id",locationId).order("name");
   if(error){setNotice(error.message);setLoading(false);return;} setItems(data||[]);setLoading(false);
 }
 useEffect(()=>{load();},[]);
 const low=items.filter(x=>Number(x.quantity)<=Number(x.par_level)).length;
 const value=items.reduce((s,x)=>s+Number(x.quantity)*Number(x.unit_cost),0);
 const shown=useMemo(()=>items.filter(x=>(x.name+" "+(x.sku||"")+" "+(x.supplier||"")).toLowerCase().includes(query.toLowerCase())&&(filter==="All"||(filter==="Low stock"?Number(x.quantity)<=Number(x.par_level):x.category===filter))),[items,query,filter]);
 function notify(s){setNotice(s);setTimeout(()=>setNotice(""),3500);}
 async function saveItem(e){
  e.preventDefault(); const row={...form,quantity:Number(form.quantity),par_level:Number(form.par_level),unit_cost:Number(form.unit_cost),location_id:locationId};
  if(demo){setItems(v=>[...v,{...row,id:crypto.randomUUID()}]);}
  else {const {data,error}=await supabase.from("inventory_items").insert(row).select().single();if(error){notify(error.message);return;}setItems(v=>[...v,data]);}
  setModal(false);setForm({sku:"",name:"",category:"Produce",unit:"kg",quantity:"0",par_level:"0",unit_cost:"0",supplier:""});notify("Inventory item added.");
 }
 async function applyMovement(e){
  e.preventDefault(); const qty=Number(move.quantity);if(!qty||qty<=0)return;
  const delta=move.type==="received"?qty:-qty;const item=movement;
  if(Number(item.quantity)+delta<0){notify("Not enough stock. Adjustment blocked.");return;}
  if(demo){setItems(v=>v.map(x=>x.id===item.id?{...x,quantity:Number(x.quantity)+delta}:x));}
  else {
   const {error}=await supabase.rpc("record_inventory_movement",{p_location_id:locationId,p_item_id:item.id,p_type:move.type,p_delta:delta,p_reason:move.reason||null});
   if(error){notify(error.message);return;} await load();
  }
  setMovement(null);setMove({type:"received",quantity:"",reason:""});notify("Stock movement recorded.");
 }
 function exportCsv(){
  const rows=[["SKU","Name","Category","Quantity","Unit","Par level","Unit cost CAD","Supplier"],...items.map(x=>[x.sku,x.name,x.category,x.quantity,x.unit,x.par_level,x.unit_cost,x.supplier])];
  const csv=rows.map(r=>r.map(v=>'"'+String(v??"").replaceAll('"','""')+'"').join(",")).join("\n");
  const a=document.createElement("a");a.href=URL.createObjectURL(new Blob([csv],{type:"text/csv"}));a.download="kitchen-inventory.csv";a.click();URL.revokeObjectURL(a.href);
 }
 const categories=["All","Low stock",...new Set(items.map(x=>x.category))];
 return <main className="shell">
  <header><div className="brand"><div className="logo">K</div><div><div className="eyebrow">OPERATIONS / STOCK CONTROL</div><h1>Kitchen inventory</h1></div></div><div className="header-right"><span className={"mode "+(demo?"demo":"live")}>{demo?"DEMO MODE":"SUPABASE CONNECTED"}</span><button className="secondary" onClick={exportCsv}>↓ Export CSV</button><button onClick={()=>setModal(true)}>＋ Add item</button></div></header>
  <section className="intro"><div><p className="eyebrow">INVENTORY OVERVIEW</p><h2>Know what’s in the kitchen.</h2><p className="muted">One clear view of stock, replenishment and ingredient value.</p></div><div className="date">{new Date().toLocaleDateString("en-CA",{weekday:"long",month:"long",day:"numeric"})}</div></section>
  {notice&&<div className="notice">{notice}</div>}
  <section className="stats"><article><span>Items tracked</span><strong>{items.length}</strong><small>Active inventory lines</small></article><article><span>Below par</span><strong className={low?"warning":""}>{low}</strong><small>Items to review</small></article><article><span>Inventory value</span><strong>{money(value)}</strong><small>Estimated on-hand value</small></article><article><span>Suppliers</span><strong>{new Set(items.map(x=>x.supplier).filter(Boolean)).size}</strong><small>Across current items</small></article></section>
  <section className="panel"><div className="panel-head"><div><p className="eyebrow">STOCK REGISTER</p><h3>All inventory</h3></div><span className="count">{shown.length} records</span></div>
   <div className="toolbar"><input value={query} onChange={e=>setQuery(e.target.value)} placeholder="Search item, SKU or supplier…"/><select value={filter} onChange={e=>setFilter(e.target.value)}>{categories.map(c=><option key={c}>{c}</option>)}</select></div>
   {loading?<p className="empty">Loading inventory…</p>:<div className="table-wrap"><table><thead><tr><th>ITEM</th><th>CATEGORY</th><th>ON HAND</th><th>PAR LEVEL</th><th>UNIT COST</th><th>STOCK VALUE</th><th>STATUS</th><th></th></tr></thead><tbody>{shown.map(x=>{const isLow=Number(x.quantity)<=Number(x.par_level);return <tr key={x.id}><td><b>{x.name}</b><small>{x.sku||"No SKU"} · {x.supplier||"No supplier"}</small></td><td>{x.category}</td><td><b>{Number(x.quantity).toLocaleString("en-CA")} {x.unit}</b></td><td>{x.par_level} {x.unit}</td><td>{money(x.unit_cost)}</td><td>{money(Number(x.quantity)*Number(x.unit_cost))}</td><td><span className={"status "+(isLow?"low":"good")}>{isLow?"Reorder":"In stock"}</span></td><td><button className="tiny secondary" onClick={()=>setMovement(x)}>Adjust</button></td></tr>})}</tbody></table>{!shown.length&&<p className="empty">No items match this view.</p>}</div>}
  </section>
  <footer><span>Standalone inventory · Integration-ready</span><span>{demo?"Changes are temporary in demo mode.":"Inventory data is stored in Supabase."}</span></footer>
  {modal&&<div className="overlay"><form className="dialog" onSubmit={saveItem}><div className="dialog-head"><div><p className="eyebrow">STOCK REGISTER</p><h3>Add inventory item</h3></div><button type="button" className="x" onClick={()=>setModal(false)}>×</button></div><div className="form-grid">{[["name","Item name","text"],["sku","SKU","text"],["category","Category","text"],["unit","Unit (kg, L, each…)","text"],["quantity","Opening quantity","number"],["par_level","Par level","number"],["unit_cost","Unit cost (CAD)","number"],["supplier","Supplier","text"]].map(([k,l,t])=><label key={k}>{l}<input required={["name","unit"].includes(k)} type={t} min={t==="number"?"0":undefined} step="any" value={form[k]} onChange={e=>setForm(v=>({...v,[k]:e.target.value}))}/></label>)}</div><div className="actions"><button type="button" className="secondary" onClick={()=>setModal(false)}>Cancel</button><button type="submit">Save item</button></div></form></div>}
  {movement&&<div className="overlay"><form className="dialog compact" onSubmit={applyMovement}><div className="dialog-head"><div><p className="eyebrow">STOCK MOVEMENT</p><h3>{movement.name}</h3><p className="muted">Current stock: {movement.quantity} {movement.unit}</p></div><button type="button" className="x" onClick={()=>setMovement(null)}>×</button></div><label>Movement type<select value={move.type} onChange={e=>setMove(v=>({...v,type:e.target.value}))}><option value="received">Receive stock (+)</option><option value="used">Record usage (−)</option><option value="waste">Record waste (−)</option><option value="adjustment">Decrease adjustment (−)</option></select></label><label>Quantity ({movement.unit})<input required type="number" min="0.001" step="any" value={move.quantity} onChange={e=>setMove(v=>({...v,quantity:e.target.value}))}/></label><label>Reason / reference<input value={move.reason} onChange={e=>setMove(v=>({...v,reason:e.target.value}))} placeholder="Delivery, prep, spoilage…"/></label><div className="actions"><button type="button" className="secondary" onClick={()=>setMovement(null)}>Cancel</button><button type="submit">Record movement</button></div></form></div>}
 </main>
}
createRoot(document.getElementById("root")).render(<App/>);
