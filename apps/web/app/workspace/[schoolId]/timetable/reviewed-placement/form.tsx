'use client';
import {useActionState,useEffect,useRef,useState,useSyncExternalStore} from 'react';
import {termWeekdays,WEEKDAYS} from '../../../../../lib/curriculum-contracts';
import type {PlacementPreviewScope,PlacementPreviewCatalogue} from '../../../../../lib/manual-timetable-placement-preview';
import {reviewSchedule,confirmSchedule,checkSchedule,type ReviewedScheduleResult} from './actions';
const subscribe=()=>()=>{},client=()=>true,server=()=>false;
type Local={epoch:number;result:ReviewedScheduleResult};
type Review=Extract<ReviewedScheduleResult,{kind:'reviewed'}>;
type Accepted={epoch:number;mode:'review'|'confirm'|'check';ticket:string};
const idle=(epoch=0):Local=>({epoch,result:{kind:'idle'}});
function Summary({v}:{v:Review}){
 return <p><strong>Reviewed proposal:</strong> {v.subject} · {WEEKDAYS[v.weekday-1]} · {v.startsAt} to {v.endsAt} · Room: {v.room??'Not provided'} · No assigned teacher.</p>;
}
export function ReviewedScheduleForm({scope,ticket,catalogue}:{scope:PlacementPreviewScope;ticket:string;catalogue:PlacementPreviewCatalogue}){
 const ready=useSyncExternalStore(subscribe,client,server),epoch=useRef(0),bound=useRef(false);
 const pending=useRef<Accepted|null>(null),recover=useRef<string|null>(null),attempted=useRef(false);
 const region=useRef<HTMLElement|null>(null),formRef=useRef<HTMLFormElement|null>(null);
 const [reviewConfirmed,setReviewConfirmed]=useState(false),[confirm,setConfirm]=useState(false),[visible,setVisible]=useState<number|null>(null);
 const [locked,setLocked]=useState(false),[heldSummary,setHeldSummary]=useState<Review|null>(null);
 const conceal=()=>{if(region.current){region.current.hidden=true;region.current.inert=true;}setVisible(null);};
 const invalidate=()=>{epoch.current++;conceal();setReviewConfirmed(false);setConfirm(false);};
 const [local,submit,busy]=useActionState<Local,FormData>(async(_prev,form)=>{
  const own=pending.current;if(!own)return idle();
  try{
   if(own.epoch!==epoch.current||document.visibilityState!=='visible')return idle(own.epoch);
   let result:ReviewedScheduleResult;
   try{result=own.mode==='review'?await reviewSchedule(scope,own.ticket,form):own.mode==='confirm'?await confirmSchedule(scope,own.ticket,form):await checkSchedule(scope,own.ticket);}
   catch{result={kind:own.mode==='review'?'unavailable':'unconfirmed'};}
   if(own.epoch!==epoch.current||document.visibilityState!=='visible')return idle(own.epoch);
   setReviewConfirmed(false);setConfirm(false);setVisible(own.epoch);return {epoch:own.epoch,result};
  }finally{if(pending.current===own)pending.current=null;}
 },idle());
 useEffect(()=>{
  const clear=()=>{epoch.current++;if(region.current){region.current.hidden=true;region.current.inert=true;}setVisible(null);setHeldSummary(null);setReviewConfirmed(false);setConfirm(false);formRef.current?.reset();};
  const visibility=()=>{if(document.visibilityState!=='visible')clear();};
  window.addEventListener('pagehide',clear);document.addEventListener('visibilitychange',visibility);bound.current=true;
  return ()=>{bound.current=false;epoch.current++;if(region.current){region.current.hidden=true;region.current.inert=true;}
   window.removeEventListener('pagehide',clear);document.removeEventListener('visibilitychange',visibility);};
 },[]);
 const shown=!busy&&visible===local.epoch?local.result:null;
 const reviewed=shown?.kind==='reviewed'?shown:null;
 function accept(mode:Accepted['mode'],event:{preventDefault:()=>void}){
  if(!ready||!bound.current||busy||pending.current!==null||document.visibilityState!=='visible'){event.preventDefault();return;}
  let selected=ticket;
  if(mode==='review'){
   if(attempted.current||!reviewConfirmed){event.preventDefault();return;}
  }else if(mode==='confirm'){
   if(attempted.current||!confirm||!reviewed||reviewed.observation!=='NO_RECORDED_CLASH'){event.preventDefault();return;}
   selected=reviewed.ticket;attempted.current=true;recover.current=selected;setLocked(true);setHeldSummary(reviewed);
  }else{
   if(!attempted.current||!recover.current){event.preventDefault();return;}selected=recover.current;
  }
  conceal();pending.current={mode,ticket:selected,epoch:++epoch.current};
 }
 return <section className="panel">
  {!locked&&<form ref={formRef} aria-label="Review exact schedule proposal" action={submit} onSubmit={e=>accept('review',e)}>
   <fieldset disabled={!ready||busy}>
    <label>Subject<select name="subjectId" defaultValue="" required onChange={invalidate}><option value="">Choose subject</option>{catalogue.subjects.map(v=><option key={v.id} value={v.id}>{v.code} · {v.label}</option>)}</select></label>
    <label>Weekday<select name="weekday" defaultValue="" required onChange={invalidate}><option value="">Choose weekday</option>{termWeekdays(catalogue.term).map(d=><option key={d.value} value={d.value}>{d.label}</option>)}</select></label>
    <label>Start time at school<input name="startsAt" type="time" step={60} required onChange={invalidate}/></label>
    <label>End time at school<input name="endsAt" type="time" step={60} required onChange={invalidate}/></label>
    <label>Room (optional)<input name="room" maxLength={100} onChange={invalidate}/></label>
    <p>No teacher is assigned by this reviewed workflow.</p>
    <label><input name="confirmed" type="checkbox" value="yes" checked={reviewConfirmed} required onChange={e=>{const value=e.target.checked;invalidate();setReviewConfirmed(value);}}/>Review precisely this proposal first without scheduling.</label>
    <button className="button secondary" disabled={!ready||busy||!reviewConfirmed}>{busy?'Reviewing…':'Review exact period (read only)'}</button>
   </fieldset>
  </form>}
  {shown&&shown.kind!=='idle'&&<section key={local.epoch} ref={region} aria-label="Reviewed schedule outcome">
   {reviewed?<><Summary v={reviewed}/>
    <p role="status">{reviewed.observation==='CLASH'?'A recorded clash was found. No period was scheduled.':'No recorded clash was found for this proposal. This is not a reservation or future availability check.'}</p>
    {reviewed.observation==='NO_RECORDED_CLASH'&&<form aria-label="Confirm reviewed schedule" action={submit} onSubmit={e=>accept('confirm',e)}>
      <label><input type="checkbox" name="confirmed" value="yes" checked={confirm} required disabled={!ready||busy} onChange={e=>setConfirm(e.target.checked)}/>Confirm scheduling precisely this reviewed period once.</label>
      <button className="button" type="submit" disabled={!ready||busy||!confirm||locked}>Confirm exact schedule once</button>
    </form>}
   </>:shown.kind==='unavailable'?<p role="status">The exact proposal review could not be verified. Nothing was scheduled.</p>:<>
    {heldSummary&&<Summary v={heldSummary}/>}
    <p role="status">{shown.kind==='recorded'?'The exact recorded operation and visible period match this reviewed proposal.':'The exact recorded period could not be verified. This does not establish absence or permission to retry.'}</p>
    <p>No assigned teacher, reservation, guaranteed future availability or schedule delivery is confirmed.</p>
   </>}
  </section>}
  {locked&&<section aria-label="Exact scheduled-operation readback">
    <p>Confirmation was requested once in this view. Do not resend it. You may check the same reviewed operation while its private review is available.</p>
    <form action={submit} onSubmit={e=>accept('check',e)}><button className="button secondary" disabled={!ready||busy}>Check exact recorded operation (read only)</button></form>
  </section>}
 </section>;
}
