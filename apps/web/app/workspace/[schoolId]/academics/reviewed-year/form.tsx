'use client';
import {useActionState,useEffect,useRef,useState,useSyncExternalStore,type FormEvent} from 'react';
import {reviewedYearAction,type YearCreationResult,type YearReview} from './actions';
const subscribe=()=>()=>{},client=()=>true,server=()=>false;
type Pending={epoch:number;kind:'review'|'confirm'|'check';ticket:string};
export function ReviewedYearForm({scope,initial}:{scope:{schoolId:string};initial:string}){
 const ready=useSyncExternalStore(subscribe,client,server);
 const [label,setLabel]=useState(''),[startsOn,setStart]=useState(''),[endsOn,setEnd]=useState('');
 const [review,setReview]=useState<YearReview|null>(null),[confirmed,setConfirmed]=useState(false),[acceptedReview,setAcceptedReview]=useState(false);
 const [attempted,setAttempted]=useState(false),[outcome,setOutcome]=useState<YearCreationResult>({kind:'idle'});
 const epoch=useRef(0),bound=useRef(false),pending=useRef<Pending|null>(null),used=useRef(false),region=useRef<HTMLDivElement>(null);
 function conceal(){if(region.current){region.current.hidden=true;region.current.inert=true;}}
 function invalidate(){epoch.current++;conceal();setReview(null);setConfirmed(false);setAcceptedReview(false);setOutcome({kind:'idle'});}
 useEffect(()=>{
  const hide=()=>{if(document.visibilityState!=='visible')invalidate();},leave=()=>invalidate();
  document.addEventListener('visibilitychange',hide);window.addEventListener('pagehide',leave);bound.current=true;
  return ()=>{bound.current=false;epoch.current++;conceal();document.removeEventListener('visibilitychange',hide);window.removeEventListener('pagehide',leave);};
 },[]);
 const [,dispatch,busy]=useActionState<YearCreationResult,FormData>(async(previous,form)=>{
  const accepted=pending.current;if(!accepted)return previous;
  try{
   if(accepted.epoch!==epoch.current||document.visibilityState!=='visible')return previous;
   let result:YearCreationResult;
   try{result=await reviewedYearAction(scope,accepted.ticket,accepted.kind,form);}
   catch{result={kind:accepted.kind==='review'?'unavailable':'unknown',message:accepted.kind==='review'?'Review could not be confirmed. No creation was attempted.':'Creation could not be confirmed. Check the exact current record without resending.'};}
   if(accepted.epoch===epoch.current&&document.visibilityState==='visible'&&bound.current){
    if(region.current){region.current.hidden=false;region.current.inert=false;}
    if(result.kind==='reviewed'){setReview(result.review);setConfirmed(false);}setOutcome(result);
   }
   return result;
  }finally{if(pending.current===accepted)pending.current=null;}
 },{kind:'idle'});
 function accept(e:FormEvent<HTMLFormElement>,kind:Pending['kind'],ticket:string){
  if(!ready||!bound.current||pending.current||busy||document.visibilityState!=='visible'||
   (kind==='confirm'&&(used.current||!confirmed))||(kind==='review'&&(used.current||!acceptedReview))){e.preventDefault();return;}
  if(kind==='confirm'){used.current=true;setAttempted(true);}
  pending.current={epoch:epoch.current,kind,ticket};
 }
 const locked=!ready||busy||attempted;
 return <div>
  {!review&&!attempted&&<form className="panel" action={dispatch} onReset={e=>e.preventDefault()} onSubmit={e=>accept(e,'review',initial)} aria-label="Review unused academic year label">
   <fieldset disabled={locked}><legend>Exact label and dates</legend>
    <label>Year label <input name="label" value={label} maxLength={100} required onChange={e=>{invalidate();setLabel(e.target.value);}}/></label>
    <label>Start date <input type="date" name="startsOn" value={startsOn} required min="1900-01-01" max="9999-12-31" onChange={e=>{invalidate();setStart(e.target.value);}}/></label>
    <label>End date <input type="date" name="endsOn" value={endsOn} required min={startsOn||'1900-01-01'} max="9999-12-31" onChange={e=>{invalidate();setEnd(e.target.value);}}/></label>
    <label><input type="checkbox" name="confirmed" value="yes" checked={acceptedReview} required onChange={e=>setAcceptedReview(e.target.checked)}/> Check this exact label and both dates.</label>
    <button type="submit" disabled={!acceptedReview}>Review unused year label</button>
   </fieldset>
  </form>}
  <div ref={region}>{review&&<section className="panel"><h2>School-reviewed year</h2>
   <p>{review.label} · <time dateTime={review.startsOn}>{review.startsOn}</time> to <time dateTime={review.endsOn}>{review.endsOn}</time></p>
   <p>The label was unused at review only. It is not reserved or an active year.</p>
   {!attempted&&<form action={dispatch} onSubmit={e=>accept(e,'confirm',review.ticket)} aria-label="Confirm exact new academic year">
    <label><input type="checkbox" name="confirmed" value="yes" checked={confirmed} required disabled={locked} onChange={e=>setConfirmed(e.target.checked)}/> Confirm creating this exact reviewed academic year.</label>
    <button type="submit" disabled={locked||!confirmed}>Create reviewed academic year</button>
    <button type="button" disabled={locked} onClick={invalidate}>Back to editing</button>
   </form>}
   {attempted&&<form action={dispatch} onSubmit={e=>accept(e,'check',review.ticket)} aria-label="Check exact current year">
    <button type="submit" disabled={!ready||busy}>Check exact saved year</button></form>}
  </section>}
  {outcome.kind!=='idle'&&outcome.kind!=='reviewed'&&<p role="status">{outcome.message}</p>}</div>
  {attempted&&!review&&<p role="status">Return to academic setup to check the current records. This form will not resubmit.</p>}
 </div>;
}
