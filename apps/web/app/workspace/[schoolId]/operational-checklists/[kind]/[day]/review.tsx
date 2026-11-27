'use client';

import {useId,useRef,useState,useSyncExternalStore,useTransition} from 'react';
import {submitOperationalChecklistDay,type ChecklistChangeResult} from './actions';
import styles from '../../checklist.module.css';

const subscribe=()=>()=>{};
const yes=()=>true;
const no=()=>false;

export type ChecklistReviewOption={key:string;label:string;description:string;ticket:string};

export function ChecklistReview({options}:{options:ChecklistReviewOption[]}) {
  const ready=useSyncExternalStore(subscribe,yes,no);
  const id=useId();
  const [selected,setSelected]=useState<ChecklistReviewOption|null>(null);
  const [confirmed,setConfirmed]=useState(false);
  const [outcome,setOutcome]=useState<ChecklistChangeResult|null>(null);
  const [busy,start]=useTransition();
  const submitted=useRef(false);
  function apply() {
    if(!ready||!selected||!confirmed||submitted.current)return;
    submitted.current=true;
    const ticket=selected.ticket;
    start(async()=>{
      try{setOutcome(await submitOperationalChecklistDay(ticket,true));}
      catch{setOutcome({kind:'unconfirmed',message:'We couldn’t confirm this change. Reload the exact routine to check its current state; nothing was retried.'});}
      setConfirmed(false);
    });
  }
  return <section className="panel" aria-labelledby={id+'-title'}>
    <h2 id={id+'-title'}>Review a routine change</h2>
    {!selected&&!outcome&&<ul className={styles.actions} role="list">{options.map((option)=>
      <li key={option.key}><button type="button" className="button secondary" disabled={!ready||busy} onClick={()=>setSelected(option)}>{option.label}</button></li>)}</ul>}
    {selected&&!outcome&&<form aria-label="Confirm routine change" onSubmit={(event)=>{event.preventDefault();apply();}}>
      <p>{selected.description}</p>
      <fieldset className={styles.confirm} disabled={!ready||busy}>
        <legend className="sr-only">Review exact daily routine change</legend>
        <label><input type="checkbox" checked={confirmed} onChange={(event)=>setConfirmed(event.target.checked)}/> Confirm this change</label>
        <button type="submit" className="button" disabled={!confirmed}>Apply reviewed change</button>
        <button type="button" className="button secondary" onClick={()=>{if(submitted.current)return;setSelected(null);setConfirmed(false);}}>Back to changes</button>
      </fieldset>
    </form>}
    {outcome&&<>
      <p role={outcome.kind==='saved'?'status':'alert'} className={outcome.kind==='saved'?'success':'alert'}>{outcome.message}</p>
      <button className="button secondary" type="button" disabled={!ready||busy} onClick={()=>window.location.reload()}>Reload checklist</button>
    </>}
    {busy&&<p role="status">Working…</p>}
  </section>;
}
