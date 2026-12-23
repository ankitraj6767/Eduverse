'use client';
import {useActionState,useEffect,useRef,useState,useSyncExternalStore} from 'react';
import {termWeekdays} from '../../../../../lib/curriculum-contracts';
import type {PlacementPreviewScope,PlacementPreviewCatalogue} from '../../../../../lib/manual-timetable-placement-preview';
import {checkManualPlacement,type PlacementPreviewAction} from './actions';
const subscribe=()=>()=>{},client=()=>true,server=()=>false;
type SubmittedProposal={subject:string;weekday:string;startsAt:string;endsAt:string;room:string;teacherSupplied:boolean};
type Local={epoch:number;value:PlacementPreviewAction;proposal?:SubmittedProposal};
function describedProposal(form:FormData,catalogue:PlacementPreviewCatalogue):SubmittedProposal|null{
 const subject=catalogue.subjects.find(v=>v.id===form.get('subjectId')),
  weekday=termWeekdays(catalogue.term).find(v=>String(v.value)===form.get('weekday')),
  startsAt=form.get('startsAt'),endsAt=form.get('endsAt'),room=form.get('room'),teacher=form.get('teacherSubject');
 if(!subject||!weekday||typeof startsAt!=='string'||typeof endsAt!=='string'||typeof room!=='string'||typeof teacher!=='string'||
   ![startsAt,endsAt].every(v=>/^([01][0-9]|2[0-3]):[0-5][0-9](?![\s\S])/.test(v))||startsAt>=endsAt||room.length>100)return null;
 return {subject:subject.code+' · '+subject.label,weekday:weekday.label,startsAt,endsAt,room:room.trim(),teacherSupplied:teacher.length>0};
}
const idle=(epoch=0):Local=>({epoch,value:{kind:'idle'}});
export function PlacementPreviewForm({scope,ticket,catalogue}:{scope:PlacementPreviewScope;ticket:string;catalogue:PlacementPreviewCatalogue}){
 const ready=useSyncExternalStore(subscribe,client,server),epoch=useRef(0),bound=useRef(false);
 const accepted=useRef<{epoch:number}|null>(null),region=useRef<HTMLElement|null>(null),formRef=useRef<HTMLFormElement|null>(null);
 const [confirmed,setConfirmed]=useState(false),[visible,setVisible]=useState<number|null>(null);
 const invalidate=()=>{epoch.current++;if(region.current){region.current.hidden=true;region.current.inert=true;}setVisible(null);setConfirmed(false);};
 const [result,submit,busy]=useActionState<Local,FormData>(async(_p,f)=>{
  const attempt=accepted.current;if(!attempt)return idle();
  try{
   if(attempt.epoch!==epoch.current||document.visibilityState!=='visible')return idle(attempt.epoch);
   const proposal=describedProposal(f,catalogue);
   let value:PlacementPreviewAction;try{value=proposal?await checkManualPlacement(scope,ticket,f):{kind:'unavailable'};}catch{value={kind:'unavailable'};}
   if(attempt.epoch!==epoch.current||document.visibilityState!=='visible')return idle(attempt.epoch);
   setVisible(attempt.epoch);setConfirmed(false);return {epoch:attempt.epoch,value,...(proposal?{proposal}:{})};
  }finally{if(accepted.current===attempt)accepted.current=null;}
 },idle());
 useEffect(()=>{
  const clear=()=>{epoch.current++;if(region.current){region.current.hidden=true;region.current.inert=true;}setVisible(null);setConfirmed(false);formRef.current?.reset();};
  const visibility=()=>{if(document.visibilityState!=='visible')clear();};
  window.addEventListener('pagehide',clear);document.addEventListener('visibilitychange',visibility);bound.current=true;
  return ()=>{bound.current=false;epoch.current++;if(region.current){region.current.hidden=true;region.current.inert=true;}
   window.removeEventListener('pagehide',clear);document.removeEventListener('visibilitychange',visibility);};
 },[]);
 const blocked=!ready||busy||!confirmed;
 const shown=!busy&&visible===result.epoch?result.value.kind:'idle';
 return <section className="panel">
  <h2>Choose one proposed weekly period</h2>
  <form ref={formRef} action={submit} aria-label="Check exact manual placement" onSubmit={event=>{
   if(blocked||!bound.current||accepted.current!==null||document.visibilityState!=='visible'){event.preventDefault();return;}
   if(region.current){region.current.hidden=true;region.current.inert=true;}setVisible(null);accepted.current={epoch:++epoch.current};
  }}>
   <fieldset disabled={!ready||busy}>
    <label>Subject<select name="subjectId" defaultValue="" required onChange={invalidate}><option value="">Choose subject</option>
     {catalogue.subjects.map(s=><option key={s.id} value={s.id}>{s.code} · {s.label}</option>)}</select></label>
    <label>Weekday<select name="weekday" defaultValue="" required onChange={invalidate}><option value="">Choose weekday</option>
     {termWeekdays(catalogue.term).map(d=><option key={d.value} value={d.value}>{d.label}</option>)}</select></label>
    <label>Start time at school<input name="startsAt" type="time" step={60} required onChange={invalidate}/></label>
    <label>End time at school<input name="endsAt" type="time" step={60} required onChange={invalidate}/></label>
    <label>Room (optional)<input name="room" maxLength={100} onChange={invalidate}/></label>
    <label>Exact assigned teacher ID (optional)<input name="teacherSubject" maxLength={255} autoComplete="off" spellCheck={false} onChange={invalidate}/></label>
    <p>Enter a teacher identity already known to you and assigned to this exact class, if relevant. No teacher discovery occurs here.</p>
    <label><input name="confirmed" type="checkbox" value="yes" required checked={confirmed} onChange={e=>{const v=e.target.checked;invalidate();setConfirmed(v);}}/>Check this exact proposal without writing.</label>
    <button type="submit" className="button secondary" disabled={blocked}>{busy?'Checking…':'Check placement (read only)'}</button>
   </fieldset>
  </form>
  {shown!=='idle'&&<section key={result.epoch} ref={region} aria-label="Recorded placement observation" role="status">
   {result.proposal&&<p><strong>Submitted proposal:</strong> {result.proposal.subject} · {result.proposal.weekday} · {result.proposal.startsAt} to {result.proposal.endsAt} · Room: {result.proposal.room||'Not provided'} · {result.proposal.teacherSupplied?'Teacher ID supplied (not displayed)':'No teacher ID supplied'}.</p>}
   <p>{shown==='CLASH'?'A recorded clash was found.':shown==='NO_RECORDED_CLASH'?'No recorded clash was found for the submitted proposal.':'The exact placement observation could not be verified.'}</p>
   <p>No period was scheduled or reserved. This is not a guarantee of availability or future successful scheduling.</p>
  </section>}
 </section>;
}
