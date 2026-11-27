'use client';

import {useId,useRef,useState,useSyncExternalStore,useTransition} from 'react';
import type {StaffTimeAction} from '../../../../lib/my-staff-time-contracts';
import {submitOwnStaffTime,type StaffTimeOutcome} from './actions';
import styles from './time.module.css';

const subscribe=()=>()=>{};
const yes=()=>true;
const no=()=>false;

export function StaffTimeReview({ticket,action,day,timezone}:{ticket:string;action:StaffTimeAction;day:string;timezone:string}) {
  const hydrated=useSyncExternalStore(subscribe,yes,no);
  const uid=useId();
  const label=action==='CHECK_IN'?'check-in':'check-out';
  const [mode,setMode]=useState<'idle'|'confirm'|'retry'>('idle');
  const [confirmed,setConfirmed]=useState(false);
  const [outcome,setOutcome]=useState<StaffTimeOutcome|null>(null);
  const [working,start]=useTransition();
  const inFlight=useRef(false);
  const submitted=useRef<'none'|'running'|'uncertain'|'finished'>('none');
  function execute() {
    if(!hydrated||inFlight.current||!confirmed||mode==='idle'||
      (mode==='confirm'&&submitted.current!=='none')||(mode==='retry'&&submitted.current!=='uncertain'))return;
    inFlight.current=true;
    submitted.current='running';
    start(async()=>{
      let result:StaffTimeOutcome;
      try{result=await submitOwnStaffTime(ticket,true);}
      catch{result={kind:'uncertain',message:'We couldn’t confirm this action. Check your current record, or review an exact retry of this same action.'};}
      submitted.current=result.kind==='uncertain'?'uncertain':'finished';
      setOutcome(result);setMode('idle');setConfirmed(false);
      inFlight.current=false;
    });
  }
  return <section className="panel" aria-labelledby={uid+'-title'}>
    <h2 id={uid+'-title'}>Record time explicitly</h2>
    {!outcome&&mode==='idle'&&<button type="button" className="button" disabled={!hydrated||working} onClick={()=>setMode('confirm')}>Review {label}</button>}
    {mode==='idle'&&outcome&&<>
      <p role={outcome.kind==='saved'?'status':'alert'} className={outcome.kind==='saved'?'success':'alert'}>{outcome.message}</p>
      {outcome.kind==='uncertain'&&<p>The original request may have arrived. An exact retry uses the same operation only for this school date in this session. It never creates a second record.</p>}
      <div className={styles.buttons}>
        <button type="button" className="button secondary" disabled={!hydrated||working} onClick={()=>window.location.reload()}>Reload my current record</button>
        {outcome.kind==='uncertain'&&<button type="button" className="button secondary" disabled={!hydrated||working}
          onClick={()=>{setConfirmed(false);setMode('retry');}}>Review exact {label} retry</button>}
      </div>
    </>}
    {mode!=='idle'&&<form aria-label={mode==='retry'?'Confirm exact time retry':'Confirm staff time action'} onSubmit={(event)=>{event.preventDefault();execute();}}>
      <p>{mode==='retry'?'Retry the same ':'Record my '}{label} on <time dateTime={day}>{day}</time> in {timezone}. The school server supplies the recorded time.</p>
      <fieldset className={styles.confirm} disabled={!hydrated||working}>
        <legend className="sr-only">Review current school time action</legend>
        <label><input type="checkbox" checked={confirmed} onChange={(event)=>setConfirmed(event.target.checked)}/>
          {mode==='retry'?' Confirm the same action and original review':' Confirm this '+label}</label>
        <button type="submit" className="button" disabled={!confirmed}>{mode==='retry'?'Retry exact '+label:'Confirm '+label}</button>
        <button type="button" className="button secondary" onClick={()=>{if(inFlight.current)return;setConfirmed(false);setMode('idle');}}>Back</button>
      </fieldset>
    </form>}
    {working&&<p role="status">Working…</p>}
  </section>;
}
