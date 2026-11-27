'use client';

import {useId,useRef,useState,useSyncExternalStore,useTransition} from 'react';
import type {HelpdeskRecoveryScope} from '../../../../../../../lib/helpdesk-orphan-recovery-contracts';
import {submitHelpdeskRecovery,type HelpdeskRecoveryOutcome} from './actions';
import styles from './recovery.module.css';

const subscribe=()=>()=>{};
const yes=()=>true;
const no=()=>false;

export function HelpdeskRecoveryReview({scope,review,back}:{
  scope:HelpdeskRecoveryScope;review:string;back:string;
}){
  const ready=useSyncExternalStore(subscribe,yes,no),id=useId();
  const [confirmed,setConfirmed]=useState(false);
  const [outcome,setOutcome]=useState<HelpdeskRecoveryOutcome|null>(null);
  const [busy,start]=useTransition();
  const submitted=useRef(false);
  function apply(){
    if(!ready||submitted.current||!confirmed)return;
    submitted.current=true;
    start(async()=>{
      let result:HelpdeskRecoveryOutcome;
      try{result=await submitHelpdeskRecovery(scope,review,true);}
      catch{result={kind:'uncertain',message:'We couldn’t confirm the return. Reopen the exact ticket to check; nothing was retried.'};}
      setConfirmed(false);setOutcome(result);
    });
  }
  return <section className="panel" aria-labelledby={id+'-review'}>
    <h2 id={id+'-review'}>Confirm return to the open queue</h2>
    {!outcome&&<form aria-label="Confirm exact helpdesk return" onSubmit={(event)=>{event.preventDefault();apply();}}>
      <fieldset className={styles.confirm} disabled={!ready||busy}>
        <legend className="sr-only">Review the exact ticket revision</legend>
        <label><input type="checkbox" checked={confirmed} onChange={(event)=>setConfirmed(event.target.checked)}/> Confirm return of this exact ticket</label>
        <button type="submit" className="button" disabled={!confirmed}>Return to open queue</button>
      </fieldset>
    </form>}
    {outcome&&<>
      <p role={outcome.kind==='saved'?'status':'alert'} className={outcome.kind==='saved'?'success':'alert'}>{outcome.message}</p>
      <a className="button secondary" href={back}>Reopen exact ticket</a>
    </>}
    {busy&&<p role="status">Working…</p>}
  </section>;
}
