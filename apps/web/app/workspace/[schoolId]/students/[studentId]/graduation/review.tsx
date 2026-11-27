'use client';

import {useId,useRef,useState,useSyncExternalStore,useTransition} from 'react';
import type {GraduationScope} from '../../../../../../lib/graduation-contracts';
import {submitReviewedGraduation,type GraduationOutcome} from './actions';
import styles from './graduation.module.css';

const subscribe=()=>()=>{};
const yes=()=>true;
const no=()=>false;

export type GraduationReviewOption={action:'Draft'|'Release'|'Cancel draft';details:string;ticket:string};

export function GraduationReview({scope,options,reloadPath}:{
  scope:GraduationScope;options:GraduationReviewOption[];reloadPath:string;
}) {
  const ready=useSyncExternalStore(subscribe,yes,no);
  const uid=useId();
  const [review,setReview]=useState<GraduationReviewOption|null>(null);
  const [confirmed,setConfirmed]=useState(false);
  const [state,setState]=useState<GraduationOutcome|null>(null);
  const [working,start]=useTransition();
  const sent=useRef(false);
  function submit(){
    if(!ready||!confirmed||!review||sent.current)return;
    sent.current=true;
    const ticket=review.ticket;
    start(async()=>{
      try{setState(await submitReviewedGraduation(scope,ticket,true));}
      catch{setState({kind:'unconfirmed',message:'We couldn’t confirm this change. Reload the exact record before taking another action; nothing was retried.'});}
      setConfirmed(false);
    });
  }
  return <section className="panel" aria-labelledby={uid+'-review'}>
    <h2 id={uid+'-review'}>Review a graduation change</h2>
    {!review&&!state&&<div className={styles.buttons}>{options.map((option)=>
      <button className="button secondary" key={option.action} type="button" disabled={!ready||working}
        onClick={()=>setReview(option)}>Review {option.action.toLowerCase()}</button>)}</div>}
    {review&&!state&&<form aria-label="Confirm private graduation change" onSubmit={(event)=>{event.preventDefault();submit();}}>
      <p>{review.details}</p>
      <fieldset className={styles.confirm} disabled={!ready||working}>
        <legend className="sr-only">Review exact graduation change</legend>
        <label><input type="checkbox" checked={confirmed} onChange={(event)=>setConfirmed(event.target.checked)}/> Confirm this reviewed change</label>
        <button className="button" type="submit" disabled={!confirmed}>{review.action}</button>
        <button className="button secondary" type="button" onClick={()=>{if(sent.current)return;setConfirmed(false);setReview(null);}}>Go back</button>
      </fieldset>
    </form>}
    {state&&<>
      <p className={state.kind==='saved'?'success':'alert'} role={state.kind==='saved'?'status':'alert'}>{state.message}</p>
      <a className="button secondary" href={state.kind==='saved'&&state.href?state.href:reloadPath}>
        {state.kind==='saved'&&state.href?'Open exact graduation record':'Reload graduation view'}</a>
    </>}
    {working&&<p role="status">Working…</p>}
  </section>;
}
