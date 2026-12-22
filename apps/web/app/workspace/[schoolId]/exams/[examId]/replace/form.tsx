'use client';
import {useRef,useState,useSyncExternalStore} from 'react';
import type {ReplacementScope,ReplacementTarget,ReplacementReview,ReplacementOutcome} from '../../../../../../lib/reviewed-exam-replacement-contracts';
import {prepareExamReplacement,confirmExamReplacement,checkExamReplacement,checkKnownExamReplacement} from './actions';
const subscribe=()=>()=>{},hydrated=()=>true,server=()=>false;
type Ready={kind:'ready';review:ReplacementReview;selection:string};
function target(data:FormData):ReplacementTarget|null{
  const examOn=data.get('day'),startsAt=data.get('start'),endsAt=data.get('end');
  return typeof examOn==='string'&&typeof startsAt==='string'&&typeof endsAt==='string'?{examOn,startsAt,endsAt}:null;
}
function Dates(){return <>
  <label>New school-local date<input name="day" type="date" required/></label>
  <label>New local start time<input name="start" type="time" step={60} required/></label>
  <label>New local end time<input name="end" type="time" step={60} required/></label>
</>;}
function Evidence({r}:{r:ReplacementReview}){return <dl>
  <dt>Exact original exam</dt><dd>{r.originalId}</dd><dt>Title</dt><dd>{r.scope.title}</dd>
  <dt>Academic year</dt><dd>{r.scope.yearId}</dd><dt>Term</dt><dd>{r.scope.termId}</dd>
  <dt>Class</dt><dd>{r.scope.classId}</dd><dt>Subject</dt><dd>{r.scope.subjectId}</dd>
  <dt>Room</dt><dd>{r.scope.room??'Not set'}</dd>
  <dt>Original local interval</dt><dd>{r.source.examOn} · {r.source.startsAt} to {r.source.endsAt}</dd>
  <dt>Replacement local interval</dt><dd>{r.target.examOn} · {r.target.startsAt} to {r.target.endsAt}</dd>
  <dt>Reviewed school timezone/day</dt><dd>{r.reviewedTimezone} · {r.reviewedSchoolDay}</dd>
  <dt>Exact operation ID</dt><dd>{r.operationId}</dd><dt>Review fingerprint</dt><dd>{r.fingerprint}</dd>
</dl>;}
function Result({value}:{value:ReplacementOutcome}){
  return value.kind==='recorded'?<div role="status"><p className="success">The exact historical draft replacement is recorded.</p>
    <p>Recorded replacement exam ID: {value.receipt.replacementId}. This is not a statement about its current publication state or grades.</p><Evidence r={value.receipt}/></div>:
    <p role="alert" className="alert">The exact operation is unavailable, stale or unconfirmed. Do not submit it again. Check its recorded history only.</p>;
}
export function ReviewedReplacementForm({scope}:{scope:ReplacementScope}){
  const ready=useSyncExternalStore(subscribe,hydrated,server),running=useRef(false),attempted=useRef(false);
  const [busy,setBusy]=useState(false),[review,setReview]=useState<Ready>(),[confirmed,setConfirmed]=useState(false),[result,setResult]=useState<ReplacementOutcome>();
  async function prepare(data:FormData){
    if(!ready||running.current||attempted.current)return;const proposed=target(data);if(!proposed)return;
    running.current=true;setBusy(true);setConfirmed(false);setResult(undefined);
    try{const next=await prepareExamReplacement({scope,target:proposed});if(next.kind==='ready')setReview(next);else setResult(next);}
    catch{setResult({kind:'unavailable'});}finally{running.current=false;setBusy(false);}
  }
  async function confirm(){
    if(!ready||running.current||attempted.current||!review||!confirmed)return;running.current=true;attempted.current=true;setBusy(true);setConfirmed(false);
    try{setResult(await confirmExamReplacement({...scope,selection:review.selection,confirmed:true}));}
    catch{setResult({kind:'uncertain'});}finally{running.current=false;setBusy(false);}
  }
  async function check(){
    if(!ready||running.current||!review)return;running.current=true;attempted.current=true;setBusy(true);
    try{setResult(await checkExamReplacement({...scope,selection:review.selection}));}
    catch{setResult({kind:'uncertain'});}finally{running.current=false;setBusy(false);}
  }
  return <>
    {!review?<section className="panel"><h2>Propose the new interval</h2>
      <p>The exact school, original exam and immutable context will be verified before anything can be confirmed.</p>
      <form method="post" className="academic-form" onSubmit={e=>{e.preventDefault();void prepare(new FormData(e.currentTarget));}}>
        <fieldset disabled={!ready||busy} className="academic-fields"><Dates/></fieldset>
        <button type="submit" className="button" disabled={!ready||busy}>Review original and proposed interval</button>
      </form>{result&&<p role="alert">This exact draft or new interval could not be reviewed. No replacement was submitted.</p>}</section>:
      <section className="panel"><h2>Review exact original and replacement</h2><Evidence r={review.review}/>
        <p>Original draft revision 0 only. Confirming cancels it and creates one new draft; no mark policy transfers. Save the displayed recovery values if you need to check after leaving this page.</p>
        {!result&&<><label><input type="checkbox" checked={confirmed} disabled={!ready||busy} onChange={e=>setConfirmed(e.target.checked)}/>I explicitly confirm cancelling this exact original draft and creating the reviewed new draft.</label>
          <button type="button" className="button" disabled={!ready||busy||!confirmed} onClick={()=>void confirm()}>Confirm one replacement</button>
          <button type="button" className="button secondary" disabled={busy} onClick={()=>{if(!attempted.current){setReview(undefined);setConfirmed(false);}}}>Cancel review</button></>}
        {result&&<><Result value={result}/><button type="button" className="button secondary" disabled={!ready||busy} onClick={()=>void check()}>Check recorded replacement only</button></>}
      </section>}
    {busy&&<p role="status">Checking exact exam operation. No automatic mutation retry.</p>}
    <KnownHistory scope={scope}/>
  </>;
}
function KnownHistory({scope}:{scope:ReplacementScope}){
  const ready=useSyncExternalStore(subscribe,hydrated,server),running=useRef(false);
  const [busy,setBusy]=useState(false),[result,setResult]=useState<ReplacementOutcome>();
  async function check(data:FormData){
    const proposed=target(data);if(!ready||running.current||!proposed)return;
    running.current=true;setBusy(true);
    try{setResult(await checkKnownExamReplacement({scope,target:proposed,reviewedTimezone:data.get('zone'),
      reviewedSchoolDay:data.get('review-day'),fingerprint:data.get('fingerprint'),operationId:data.get('operation')}));}
    catch{setResult({kind:'uncertain'});}finally{running.current=false;setBusy(false);}
  }
  return <section className="panel"><h2>Check a known previous replacement</h2>
    <p>Exact historical receipt only. This cannot cancel, create, publish or change an exam.</p>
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
