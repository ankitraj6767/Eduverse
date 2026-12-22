'use client';
import {useRef,useState,useSyncExternalStore} from 'react';
import type {ReplacementScope,ReplacementTarget,ReplacementReview,ReplacementOutcome} from '../../../../../../lib/reviewed-calendar-replacement-contracts';
import {prepareCalendarReplacement,confirmCalendarReplacement,checkCalendarReplacement,checkKnownCalendarReplacement} from './actions';
const subscribe=()=>()=>{},hydrated=()=>true,server=()=>false;
type Ready={kind:'ready';review:ReplacementReview;selection:string};
function target(data:FormData):ReplacementTarget|null{
  const startsOn=data.get('start'),endsOn=data.get('end');
  return typeof startsOn==='string'&&typeof endsOn==='string'?{startsOn,endsOn}:null;
}
function Dates(){return <>
  <label>New school-local start date<input name="start" type="date" min="1900-01-01" max="9999-12-31" required/></label>
  <label>New school-local end date<input name="end" type="date" min="1900-01-01" max="9999-12-31" required/></label>
</>;}
function Evidence({r}:{r:ReplacementReview}){return <dl>
  <dt>Exact original event</dt><dd>{r.originalId}</dd><dt>Title</dt><dd>{r.scope.title}</dd>
  <dt>Academic year</dt><dd>{r.scope.yearId}</dd><dt>Class</dt><dd>{r.scope.classId}</dd>
  <dt>Event kind</dt><dd>{r.scope.kind}</dd>
  <dt>Original local dates</dt><dd>{r.source.startsOn} to {r.source.endsOn}</dd>
  <dt>Replacement local dates</dt><dd>{r.target.startsOn} to {r.target.endsOn}</dd>
  <dt>Reviewed school timezone/day</dt><dd>{r.reviewedTimezone} · {r.reviewedSchoolDay}</dd>
  <dt>Exact operation ID</dt><dd>{r.operationId}</dd><dt>Review fingerprint</dt><dd>{r.fingerprint}</dd>
</dl>;}
function Result({value}:{value:ReplacementOutcome}){
  return value.kind==='recorded'?<div role="status"><p className="success">The exact historical draft replacement is recorded.</p>
    <p>Recorded replacement event ID: {value.receipt.replacementId}. This is not a statement about current publication, seat configuration or registration.</p><Evidence r={value.receipt}/></div>:
    <p role="alert" className="alert">The exact operation is unavailable, stale or unconfirmed. Do not submit it again. Check its recorded history only.</p>;
}
export function ReviewedReplacementForm({scope}:{scope:ReplacementScope}){
  const ready=useSyncExternalStore(subscribe,hydrated,server),running=useRef(false),attempted=useRef(false);
  const [busy,setBusy]=useState(false),[review,setReview]=useState<Ready>(),[confirmed,setConfirmed]=useState(false),[result,setResult]=useState<ReplacementOutcome>();
  async function prepare(data:FormData){
    if(!ready||running.current||attempted.current)return;const proposed=target(data);if(!proposed)return;
    running.current=true;setBusy(true);setConfirmed(false);setResult(undefined);
    try{const next=await prepareCalendarReplacement({scope,target:proposed});if(next.kind==='ready')setReview(next);else setResult(next);}
    catch{setResult({kind:'unavailable'});}finally{running.current=false;setBusy(false);}
  }
  async function confirm(){
    if(!ready||running.current||attempted.current||!review||!confirmed)return;running.current=true;attempted.current=true;setBusy(true);setConfirmed(false);
    try{setResult(await confirmCalendarReplacement({...scope,selection:review.selection,confirmed:true}));}
    catch{setResult({kind:'uncertain'});}finally{running.current=false;setBusy(false);}
  }
  async function check(){
    if(!ready||running.current||!review)return;running.current=true;attempted.current=true;setBusy(true);
    try{setResult(await checkCalendarReplacement({...scope,selection:review.selection}));}
    catch{setResult({kind:'uncertain'});}finally{running.current=false;setBusy(false);}
  }
  return <>
    {!review?<section className="panel"><h2>Propose the new interval</h2>
      <p>The exact school, original class event and immutable context will be verified before anything can be confirmed.</p>
      <form method="post" className="academic-form" onSubmit={e=>{e.preventDefault();void prepare(new FormData(e.currentTarget));}}>
        <fieldset disabled={!ready||busy} className="academic-fields"><Dates/></fieldset>
        <button type="submit" className="button" disabled={!ready||busy}>Review original and proposed interval</button>
      </form>{result&&<p role="alert">This exact draft or new interval could not be reviewed. No replacement was submitted.</p>}</section>:
      <section className="panel"><h2>Review exact original and replacement</h2><Evidence r={review.review}/>
        <p>Original never-published class EVENT revision 0 only. Confirming cancels it and creates one new draft; no seat configuration or registration transfers. Save the displayed recovery values if you need to check after leaving this page.</p>
        {!result&&<><label><input type="checkbox" checked={confirmed} disabled={!ready||busy} onChange={e=>setConfirmed(e.target.checked)}/>I explicitly confirm cancelling this exact original draft and creating the reviewed new draft.</label>
          <button type="button" className="button" disabled={!ready||busy||!confirmed} onClick={()=>void confirm()}>Confirm one replacement</button>
          <button type="button" className="button secondary" disabled={busy} onClick={()=>{if(!attempted.current){setReview(undefined);setConfirmed(false);}}}>Cancel review</button></>}
        {result&&<><Result value={result}/><button type="button" className="button secondary" disabled={!ready||busy} onClick={()=>void check()}>Check recorded replacement only</button></>}
      </section>}
    {busy&&<p role="status">Checking exact class event operation. No automatic mutation retry.</p>}
    <KnownHistory scope={scope}/>
  </>;
}
function KnownHistory({scope}:{scope:ReplacementScope}){
  const ready=useSyncExternalStore(subscribe,hydrated,server),running=useRef(false);
  const [busy,setBusy]=useState(false),[result,setResult]=useState<ReplacementOutcome>();
  async function check(data:FormData){
    const proposed=target(data);if(!ready||running.current||!proposed)return;
    running.current=true;setBusy(true);
    try{setResult(await checkKnownCalendarReplacement({scope,target:proposed,reviewedTimezone:data.get('zone'),
      reviewedSchoolDay:data.get('review-day'),fingerprint:data.get('fingerprint'),operationId:data.get('operation')}));}
    catch{setResult({kind:'uncertain'});}finally{running.current=false;setBusy(false);}
  }
  return <section className="panel"><h2>Check a known previous replacement</h2>
    <p>Exact historical receipt only. This cannot cancel, create, publish or change an event.</p>
    <form method="post" className="academic-form" onSubmit={e=>{e.preventDefault();void check(new FormData(e.currentTarget));}}>
      <fieldset disabled={!ready||busy} className="academic-fields"><Dates/>
        <label>Reviewed timezone<input name="zone" required maxLength={100} autoComplete="off"/></label>
        <label>Reviewed school day<input name="review-day" type="date" required/></label>
        <label>Exact operation ID<input name="operation" required maxLength={36} autoComplete="off" spellCheck={false}/></label>
        <label>Review fingerprint<input name="fingerprint" required maxLength={64} autoComplete="off" spellCheck={false}/></label>
      </fieldset><button type="submit" className="button secondary" disabled={!ready||busy}>Check recorded replacement only</button>
    </form>{result&&<Result value={result}/>}
  </section>;
}
