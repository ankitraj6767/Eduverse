'use client';

import { useEffect, useLayoutEffect, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { staffLeaveDayCount, staffLeaveMaximumEnd, myStaffLeaveStates } from '../../../../lib/my-staff-leave-contracts';
import { confirmMyStaffLeave, prepareMyStaffLeave, checkRecordedMyStaffLeave, type StaffLeaveOutcome, type StaffLeavePrepared, type StaffLeaveObservation } from './actions';
import styles from './staff-leave.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const unverified = {kind:'uncertain',message:'We could not verify the result. Do not resend. The recovery proof is unavailable.'} as const;

const withdrawalUnverified = {
  kind: 'uncertain', message: 'We could not verify the withdrawal. Check the current request without resending.',
} as const;

function Confirmation({ school, selection, readbackUrl, onEdit, onRetire }: {
  school: string; selection: string; readbackUrl?: string; onEdit?: () => void; onRetire?:()=>void;
}) {
  const withdrawal = readbackUrl !== undefined;
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const writeTicket=useRef<string|null>(selection);
  const observationTicket=useRef<string|null>(null);
  const bound=useRef({school,selection,readbackUrl,revoked:false});
  const mounted=useRef(false);
  const [confirmed, setConfirmed] = useState(false);
  const [outcome, setOutcome] = useState<StaffLeaveOutcome>();
  const [pending, start] = useTransition();
  const inFlight = useRef(false);
  const terminal=useRef(false);
  const [observation,setObservation]=useState<StaffLeaveObservation>();
  const [observing,startObservation]=useTransition();
  const checking=useRef(false),generation=useRef(0);
  // Never reuse an old mounted confirmation for changed review props.
  // Parent retirement deliberately clears only the old submit selection;
  // it must not remount the terminal unknown/recovery state.
  const matches=()=>!bound.current.revoked&&school===bound.current.school&&readbackUrl===bound.current.readbackUrl&&
    (selection===bound.current.selection||(selection===''&&!withdrawal&&terminal.current&&writeTicket.current===null));
  useLayoutEffect(()=>{
    mounted.current=true;
    return()=>{mounted.current=false;generation.current++;};
  },[]);
  useLayoutEffect(()=>{
    if(!matches()){
      bound.current.revoked=true;bound.current.selection='';writeTicket.current=null;observationTicket.current=null;generation.current++;
      setObservation(undefined);setOutcome(undefined);
    }else if(selection===''&&terminal.current)bound.current.selection='';
  },[school,selection,readbackUrl]);
  const current=()=>mounted.current&&matches();
  function checkRecorded(){
    if(!current()||!hydrated||withdrawal||outcome?.kind!=='uncertain'||!outcome.observation||observationTicket.current!==outcome.observation||checking.current||inFlight.current)return;
    checking.current=true;setObservation(undefined);const fence=generation.current,exactObservation=observationTicket.current;
    startObservation(async()=>{
      try{const result=await checkRecordedMyStaffLeave({school,selection:exactObservation});if(fence===generation.current&&current()){
        setObservation(result);
        if(result.kind==='denied'){observationTicket.current=null;setOutcome({kind:'denied',message:'This recovery proof is no longer available. Do not resend.'});}
      }}
      catch{if(fence===generation.current&&current())setObservation({kind:'unavailable'});}
      finally{checking.current=false;}
    });
  }
  if(!matches())return <p role="alert">This review changed. Its previous confirmation and recovery proof are no longer available.</p>;
  return <form onSubmit={(event) => {
    event.preventDefault();
    if (!current() || !hydrated || !confirmed || !writeTicket.current || inFlight.current || terminal.current || (outcome && outcome.kind !== 'error')) return;
    inFlight.current = true;
    const fence=generation.current,exactTicket=writeTicket.current;
    start(async () => {
      try {
        if(!current()||fence!==generation.current)return;
        const result = await confirmMyStaffLeave({ school, selection:exactTicket, confirmed: true });
        if(!current()||fence!==generation.current)return;
        if (result.kind !== 'error'){terminal.current=true;writeTicket.current=null;
          observationTicket.current=result.kind==='uncertain'?result.observation??null:null;onRetire?.();}
        setOutcome(result);
      } catch {
        if(!current()||fence!==generation.current)return;
        terminal.current = true;writeTicket.current=null;observationTicket.current=null;onRetire?.();
        setOutcome(withdrawal ? withdrawalUnverified : unverified);
      }
      finally { inFlight.current = false; }
    });
  }}>
    {(!outcome || outcome.kind === 'error') && <fieldset disabled={!hydrated || pending}>
      <legend>Confirm this exact change</legend>
      <label><input type="checkbox" checked={confirmed} onChange={(event) => setConfirmed(event.target.checked)} />{' '}
        {withdrawal ? 'I confirm withdrawal of this pending request.' : 'I confirm this category and inclusive date range.'}</label>
      <p className={styles.actions}><button className="button" type="submit" disabled={!confirmed}>
        {pending ? 'Confirming…' : outcome?.kind === 'error' ? 'Retry same review' : withdrawal ? 'Confirm withdrawal' : 'Confirm and request leave'}
      </button>
      {!outcome && onEdit && <button type="button" className="button secondary" onClick={onEdit}>Edit dates</button>}</p>
    </fieldset>}
    {outcome && <p role={outcome.kind === 'success' ? 'status' : 'alert'} className={outcome.kind === 'success' ? 'success' : 'alert'}>
      {outcome.message}{outcome.kind === 'success' && <> <a href={outcome.url}>View leave request</a></>}
    </p>}
    {outcome?.kind === 'uncertain' && readbackUrl && <p><a className="button secondary" href={readbackUrl}>Check this exact request without resending</a></p>}
    {outcome?.kind==='uncertain'&&!withdrawal&&outcome.observation&&<>
      <button type="button" className="button secondary" disabled={!hydrated||pending||observing} onClick={checkRecorded}>Check exact recorded request only</button>
      {observing&&<p role="status">Checking the recorded request without changing it.</p>}
      {observation?.kind==='found'?<div role="status"><p>An exact recorded request was observed: {myStaffLeaveStates[observation.state]} · revision {observation.revision}. This does not identify which attempt created it.</p>
        <a href={observation.url}>View exact observed request</a></div>:observation&&<p role="status">The exact request could not be verified. This is not permission to resend.</p>}
    </>}
  </form>;
}
export function StaffLeaveWithdrawalForm(props: { school: string; selection: string; readbackUrl: string }) {
  return <Confirmation {...props} />;
}
type StaffLeaveDraftProps={school:string;selection:string;category:string;categoryCode:string;schoolToday:string};
export function StaffLeaveDraftForm(props:StaffLeaveDraftProps){
  // The outer identity is the selected category, not the retired inner
  // submit-review ticket. New parent target cannot inherit old review state.
  return <StaffLeaveDraft key={JSON.stringify([props.school,props.selection])} {...props}/>;
}
function StaffLeaveDraft({school,selection,category,categoryCode,schoolToday}:StaffLeaveDraftProps){
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const [startsOn, setStart] = useState('');
  const [endsOn, setEnd] = useState('');
  const [result, setResult] = useState<StaffLeavePrepared>();
  const [pending, start] = useTransition();
  const inFlight = useRef(false);
  const heading = useRef<HTMLHeadingElement>(null);
  const reviewed = result?.kind === 'ready';
  useEffect(() => { if (reviewed) heading.current?.focus(); }, [reviewed]);
  if (result?.kind === 'ready') return <section aria-labelledby="staff-leave-review">
    <h3 id="staff-leave-review" tabIndex={-1} ref={heading}>Review your leave request</h3>
    <dl><dt>Category</dt><dd>{result.category} ({result.categoryCode})</dd><dt>Start date</dt><dd><time dateTime={result.startsOn}>{result.startsOn}</time></dd>
      <dt>End date</dt><dd><time dateTime={result.endsOn}>{result.endsOn}</time></dd>
      <dt>Calendar days (inclusive)</dt><dd>{staffLeaveDayCount(result.startsOn, result.endsOn)}</dd></dl>
    <p>This records a request for school review. It does not approve leave, change a calendar or payroll, or send a notification.</p>
    <Confirmation school={school} selection={result.selection} onEdit={() => setResult(undefined)} onRetire={()=>setResult(previous=>previous?.kind==='ready'?{...previous,selection:''}:previous)} />
  </section>;
  return <form aria-label="Prepare a leave request" onSubmit={(event) => {
    event.preventDefault();
    if (!hydrated || inFlight.current || result?.kind === 'denied') return;
    inFlight.current = true;
    start(async () => {
      try { setResult(await prepareMyStaffLeave({ school, selection, startsOn, endsOn })); }
      catch { setResult({ kind: 'error', message: 'We could not prepare a review. No request was submitted. Try again.' }); }
      finally { inFlight.current = false; }
    });
  }}>
    <p>Category: <strong>{category} ({categoryCode})</strong></p>
    <p id="staff-leave-date-guide">Choose 1 to 30 consecutive calendar days, including both dates.
      School-local today: <time dateTime={schoolToday}>{schoolToday}</time>.</p>
    <fieldset disabled={!hydrated || pending || result?.kind === 'denied'}>
      <legend>Leave dates</legend>
      <p><label htmlFor="staff-leave-start">Start date</label><br />
        <input id="staff-leave-start" type="date" required min={schoolToday} max="9999-12-31" value={startsOn}
          aria-describedby="staff-leave-date-guide" onChange={(event) => setStart(event.target.value)} /></p>
      <p><label htmlFor="staff-leave-end">End date</label><br />
        <input id="staff-leave-end" type="date" required min={startsOn || schoolToday}
          max={staffLeaveMaximumEnd(startsOn) ?? '9999-12-31'} value={endsOn}
          aria-describedby="staff-leave-date-guide" onChange={(event) => setEnd(event.target.value)} /></p>
      <button className="button" type="submit">{pending ? 'Preparing…' : 'Review request'}</button>
    </fieldset>
    {result && <p role="alert" className="alert">{result.message}</p>}
  </form>;
}
