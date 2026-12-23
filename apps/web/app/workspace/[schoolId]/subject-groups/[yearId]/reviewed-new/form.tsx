'use client';
import {useActionState,useEffect,useRef,useState,useSyncExternalStore,type FormEvent} from 'react';
import {reviewedGroupAction,type GroupCreationResult,type GroupReviewResult} from './actions';
const subscribe=()=>()=>{},client=()=>true,server=()=>false;
type Scope={schoolId:string;yearId:string};
type Subject={id:string;code:string;label:string};
type Pending={epoch:number;kind:'review'|'confirm'|'check';ticket:string};
export function ReviewedGroupCreationForm({scope,catalog,initial}:{scope:Scope;catalog:Subject[];initial:string}){
 const ready=useSyncExternalStore(subscribe,client,server);
 const [code,setCode]=useState(''),[label,setLabel]=useState(''),[ids,setIds]=useState<string[]>([]),[choice,setChoice]=useState('');
 const [review,setReview]=useState<GroupReviewResult|null>(null),[confirmed,setConfirmed]=useState(false),[acceptReview,setAcceptReview]=useState(false);
 const [attempted,setAttempted]=useState(false),[outcome,setOutcome]=useState<GroupCreationResult>({kind:'idle'});
 const epoch=useRef(0),bound=useRef(false),pending=useRef<Pending|null>(null),used=useRef(false),region=useRef<HTMLDivElement>(null);
 function conceal(){if(region.current){region.current.hidden=true;region.current.inert=true;}}
 function invalidate(){epoch.current++;conceal();setReview(null);setConfirmed(false);setAcceptReview(false);setOutcome({kind:'idle'});}
 useEffect(()=>{
  const hide=()=>{if(document.visibilityState!=='visible')invalidate();};
  const leave=()=>invalidate();
  document.addEventListener('visibilitychange',hide);window.addEventListener('pagehide',leave);bound.current=true;
  return ()=>{bound.current=false;epoch.current++;conceal();document.removeEventListener('visibilitychange',hide);window.removeEventListener('pagehide',leave);};
 },[]);
 const [,dispatch,busy]=useActionState<GroupCreationResult,FormData>(async(previous,form)=>{
  const accepted=pending.current;if(!accepted)return previous;
  try{
   if(accepted.epoch!==epoch.current||document.visibilityState!=='visible')return previous;
   let result:GroupCreationResult;
   try{result=await reviewedGroupAction(scope,accepted.ticket,accepted.kind,form);}
   catch{result={kind:accepted.kind==='review'?'unavailable':'unknown',message:accepted.kind==='review'?'The exact review could not be confirmed. No creation was attempted.':'Creation could not be confirmed. Check the exact current record without resubmitting.'};}
   if(accepted.epoch===epoch.current&&document.visibilityState==='visible'&&bound.current){
    if(region.current){region.current.hidden=false;region.current.inert=false;}
    if(result.kind==='reviewed'){setReview(result.review);setConfirmed(false);}
    setOutcome(result);
   }
   return result;
  }finally{if(pending.current===accepted)pending.current=null;}
 },{kind:'idle'});
 function accept(e:FormEvent<HTMLFormElement>,kind:Pending['kind'],ticket:string){
  if(!ready||!bound.current||pending.current||busy||document.visibilityState!=='visible'||
   (kind==='confirm'&&(used.current||!confirmed))||(kind==='review'&&(used.current||!acceptReview))){e.preventDefault();return;}
  if(kind==='confirm'){used.current=true;setAttempted(true);}
  pending.current={epoch:epoch.current,kind,ticket};
 }
 const locked=!ready||busy||attempted;
 function edit(){invalidate();setChoice('');}
 function move(index:number,delta:number){edit();setIds(old=>{const copy=[...old];[copy[index],copy[index+delta]]=[copy[index+delta],copy[index]];return copy;});}
 return <div>
  {!review&&!attempted&&<form action={dispatch} onReset={e=>e.preventDefault()} onSubmit={e=>accept(e,'review',initial)} className="panel" aria-label="Review unused subject group">
   <fieldset disabled={locked}><legend>Explicit ordered subjects</legend>
    <label>Group code <input name="code" value={code} maxLength={24} required onChange={e=>{edit();setCode(e.target.value);}}/></label>
    <label>Group label <input name="label" value={label} maxLength={256} required onChange={e=>{edit();setLabel(e.target.value);}}/></label>
    <ol>{ids.map((id,i)=>{const row=catalog.find(c=>c.id===id);return <li key={id}>
     <input type="hidden" name="subjectId" value={id}/>{row?.code} · {row?.label}
     <button type="button" disabled={i===0} onClick={()=>move(i,-1)}>Move subject {i+1} up</button>
     <button type="button" disabled={i===ids.length-1} onClick={()=>move(i,1)}>Move subject {i+1} down</button>
     <button type="button" onClick={()=>{edit();setIds(old=>old.filter(v=>v!==id));}}>Remove subject {i+1}</button></li>;})}</ol>
    <label>Add same-year subject <select value={choice} onChange={e=>setChoice(e.target.value)}><option value="">Choose a subject</option>
     {catalog.filter(c=>!ids.includes(c.id)).map(c=><option key={c.id} value={c.id}>{c.code} · {c.label}</option>)}</select></label>
    <button type="button" disabled={!choice||ids.length>=16||ids.includes(choice)||!catalog.some(c=>c.id===choice)} onClick={()=>{const value=choice;edit();setIds(old=>[...old,value]);}}>Add subject</button>
    <label><input type="checkbox" name="confirmed" value="yes" checked={acceptReview} onChange={e=>setAcceptReview(e.target.checked)} required/> Check this exact proposed code and order.</label>
    <button type="submit" disabled={!acceptReview||!ids.length}>Check unused code and ordered subjects</button>
   </fieldset>
  </form>}
  <div ref={region}>{review&&<section className="panel"><h2>School-reviewed unused code</h2><p>{review.code} · {review.label}</p>
   <ol>{review.subjects.map(c=><li key={c.id}>{c.code} · {c.label}</li>)}</ol>
   <p>The code was unused at review only. It is not reserved; the server checks current authority and revision on creation.</p>
   {!attempted&&<form action={dispatch} onReset={e=>e.preventDefault()} onSubmit={e=>accept(e,'confirm',review.ticket)} aria-label="Confirm exact new subject group">
    <label><input type="checkbox" name="confirmed" value="yes" checked={confirmed} required disabled={locked} onChange={e=>setConfirmed(e.target.checked)}/> Confirm creating this exact reviewed group.</label>
    <button type="submit" disabled={locked||!confirmed}>Create reviewed subject group</button>
    <button type="button" disabled={locked} onClick={edit}>Back to editing</button>
   </form>}
   {attempted&&<form action={dispatch} onSubmit={e=>accept(e,'check',review.ticket)} aria-label="Check exact current subject group">
     <button type="submit" disabled={!ready||busy}>Check exact saved record</button></form>}
  </section>}
  {outcome.kind!=='idle'&&outcome.kind!=='reviewed'&&<p role="status">{outcome.message}</p>}
  </div>{attempted&&!review&&<p role="status">Reload the subject-group catalogue to check the current record. This form will not resubmit.</p>}
 </div>;
}
