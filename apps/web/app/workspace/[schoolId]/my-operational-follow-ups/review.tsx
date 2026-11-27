'use client';

import {useId,useRef,useState,useSyncExternalStore,useTransition} from 'react';
import {followUpChoice,followUpKind,followUpLabels,followUpPriority,followUpPriorityLabels,permittedFollowUpDueOn,
  type FollowUpCapability,type FollowUpChoice,type FollowUpTerminal} from '../../../../lib/operational-follow-ups-contracts';
import {submitOwnFollowUp,type OwnFollowUpOutcome} from './actions';
import styles from './follow-ups.module.css';

const subscribe=()=>()=>{};
const yes=()=>true;
const no=()=>false;
const uncertain:OwnFollowUpOutcome={kind:'uncertain',message:'We couldn’t confirm this change. Reload your private list or exact item to check; nothing was retried.'};
function useReviewedSend(school:string){
  const ready=useSyncExternalStore(subscribe,yes,no);
  const [working,start]=useTransition();
  const [outcome,setOutcome]=useState<OwnFollowUpOutcome|null>(null);
  const sent=useRef(false);
  const send=(ticket:string,input:unknown)=>{
    if(!ready||sent.current)return;
    sent.current=true;
    start(async()=>{
      let result:OwnFollowUpOutcome;
      try{result=await submitOwnFollowUp(school,ticket,input,true);}
      catch{result=uncertain;}
      setOutcome(result);
      if(result.kind==='invalid')sent.current=false;
    });
  };
  return {ready,working,outcome,setOutcome,send,sent};
}
function Outcome({result,reload}:{result:OwnFollowUpOutcome;reload:string}){
  return <>
    <p role={result.kind==='saved'?'status':'alert'} className={result.kind==='saved'?'success':'alert'}>{result.message}</p>
    {result.kind!=='invalid'&&<a className="button secondary" href={result.href??reload}>
      {result.href?'Open exact follow-up':'Reload my follow-ups'}</a>}
  </>;
}
export function CreateFollowUpReview({school,ticket,capability,back}:{
  school:string;ticket:string;capability:FollowUpCapability;back:string;
}){
  const id=useId(),{ready,working,outcome,setOutcome,send,sent}=useReviewedSend(school);
  const [kind,setKind]=useState(''),[priority,setPriority]=useState(''),[dueOn,setDueOn]=useState('');
  const [review,setReview]=useState<FollowUpChoice|null>(null),[confirm,setConfirm]=useState(false);
  const locked=!!outcome&&outcome.kind!=='invalid';
  function prepare(){
    if(!ready||sent.current)return;
    const choice=followUpChoice.safeParse({kind,priority,dueOn});
    if(!choice.success||!permittedFollowUpDueOn(dueOn,capability)){
      setOutcome({kind:'invalid',message:'Choose a supported kind, priority and date inside the reviewed school window.'});return;
    }
    setOutcome(null);setConfirm(false);setReview(choice.data);
  }
  return <section className="panel" aria-labelledby={id+'-title'}>
    <h2 id={id+'-title'}>Add a private operational follow-up</h2>
    <p>Choose a supported kind and priority and a date from <time dateTime={capability.schoolToday}>{capability.schoolToday}</time> through{' '}
      <time dateTime={capability.latestDueOn}>{capability.latestDueOn}</time> in {capability.timezone}.</p>
    {!review&&!locked&&<form aria-label="Choose follow-up details" onSubmit={(event)=>{event.preventDefault();prepare();}}>
      <fieldset className={styles.fields} disabled={!ready||working}>
        <legend className="sr-only">Exact operational follow-up choices</legend>
        <div className={styles.field}><label htmlFor={id+'-kind'}>Kind</label><select id={id+'-kind'} value={kind} onChange={(event)=>setKind(event.target.value)} required>
          <option value="" disabled>Choose kind</option>
          {followUpKind.options.map((code)=><option value={code} key={code}>{followUpLabels[code]}</option>)}
        </select></div>
        <div className={styles.field}><label htmlFor={id+'-priority'}>Priority</label><select id={id+'-priority'} value={priority} onChange={(event)=>setPriority(event.target.value)} required>
          <option value="" disabled>Choose priority</option>
          {followUpPriority.options.map((code)=><option value={code} key={code}>{followUpPriorityLabels[code]}</option>)}
        </select></div>
        <label>School due date<input value={dueOn} type="date" min={capability.schoolToday} max={capability.latestDueOn}
          onChange={(event)=>setDueOn(event.target.value)} required/></label>
        <button type="submit" className="button">Review follow-up</button>
      </fieldset>
    </form>}
    {review&&!locked&&<form aria-label="Confirm exact follow-up" onSubmit={(event)=>{
      event.preventDefault();if(confirm)send(ticket,review);
    }}>
      <p>{followUpLabels[review.kind]} · {followUpPriorityLabels[review.priority]} priority · due {review.dueOn}.</p>
      <p>Reviewed school date: {capability.schoolToday} ({capability.timezone}).</p>
      <fieldset className={styles.confirm} disabled={!ready||working}>
        <legend className="sr-only">Review this exact choice</legend>
        <label><input type="checkbox" checked={confirm} onChange={(event)=>setConfirm(event.target.checked)}/> Confirm this follow-up</label>
        <button type="submit" className="button" disabled={!confirm}>Add reviewed follow-up</button>
        <button type="button" className="button secondary" onClick={()=>{if(sent.current)return;setConfirm(false);setReview(null);}}>Back to editing</button>
      </fieldset>
    </form>}
    {outcome&&<Outcome result={outcome} reload={back}/>}
    {working&&<p role="status">Working…</p>}
  </section>;
}

export function ChangeFollowUpReview({school,options,back}:{
  school:string;options:{state:FollowUpTerminal;ticket:string}[];back:string;
}){
  const id=useId(),{ready,working,outcome,send,sent}=useReviewedSend(school);
  const [review,setReview]=useState<(typeof options)[number]|null>(null);
  const [confirm,setConfirm]=useState(false);
  const label=(state:FollowUpTerminal)=>state==='COMPLETED'?'mark complete':'dismiss';
  return <section className="panel" aria-labelledby={id+'-title'}>
    <h2 id={id+'-title'}>Review a change to this follow-up</h2>
    {!review&&!outcome&&<div className={styles.controls}>{options.map((option)=>
      <button key={option.state} type="button" className="button secondary" disabled={!ready||working}
        onClick={()=>setReview(option)}>Review {label(option.state)}</button>)}</div>}
    {review&&!outcome&&<form aria-label="Confirm exact follow-up change" onSubmit={(event)=>{
      event.preventDefault();if(confirm)send(review.ticket,null);
    }}>
      <p>{review.state==='COMPLETED'?'Mark this item complete in your private list only. It does not certify completed physical work.':
        'Dismiss this item from your open list. Its recorded entry remains private.'}</p>
      <fieldset className={styles.confirm} disabled={!ready||working}>
        <legend className="sr-only">Confirm exact item change</legend>
        <label><input type="checkbox" checked={confirm} onChange={(event)=>setConfirm(event.target.checked)}/> Confirm this exact change</label>
        <button type="submit" className="button" disabled={!confirm}>{review.state==='COMPLETED'?'Mark complete in list':'Dismiss follow-up'}</button>
        <button type="button" className="button secondary" onClick={()=>{if(sent.current)return;setConfirm(false);setReview(null);}}>Go back</button>
      </fieldset>
    </form>}
    {outcome&&<Outcome result={outcome} reload={back}/>}
    {working&&<p role="status">Working…</p>}
  </section>;
}
