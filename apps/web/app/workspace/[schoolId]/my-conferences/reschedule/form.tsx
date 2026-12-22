'use client';
import {useRef,useState,useSyncExternalStore,useTransition} from 'react';
import {confirmReviewedConferenceMove} from './actions';
import type {MoveOutcome} from '../../../../../lib/conference-reschedule-contracts';

const subscribe=()=>()=>{},hydrated=()=>true,ssr=()=>false;
export function ConferenceMoveForm({school,ticket,checkHref}:{school:string;ticket:string;checkHref:string}){
  const available=useSyncExternalStore(subscribe,hydrated,ssr);
  const [confirmed,setConfirmed]=useState(false),[pending,start]=useTransition(),[result,setResult]=useState<MoveOutcome>();
  const submitted=useRef(false);
  return <form aria-label="Confirm exact conference reschedule" onSubmit={event=>{
    event.preventDefault();
    if(!available||!confirmed||pending||submitted.current)return;
    submitted.current=true;
    start(async()=>{try{setResult(await confirmReviewedConferenceMove({school,ticket,confirmed}));}
      catch{setResult({kind:'uncertain'});}});
  }}>
    {!result&&<fieldset disabled={!available||pending}>
      <legend>Confirm this exact change</legend>
      <label><input type="checkbox" checked={confirmed} onChange={event=>setConfirmed(event.target.checked)}/>
        {' '}Cancel my original reservation and reserve this reviewed replacement time together.</label>
      <p><button className="button" type="submit" disabled={!confirmed}>{pending?'Checking and rescheduling…':'Confirm reschedule'}</button></p>
    </fieldset>}
    {result?.kind==='verified'?<><p role="status" className="success">{result.observed?'Matching historical conference reschedule evidence was observed. This does not establish which submission created it.':'The recorded conference reschedule has been verified.'}</p>
      <p>{result.destinationCancelled?'A cancellation of the replacement has since been recorded.':'No cancellation of the replacement was recorded at read-back.'} This is historical evidence, not proof of a current or upcoming appointment.</p></>:
      result?.kind==='uncertain'?<p role="alert" className="alert">The reschedule could not be confirmed. It may already be recorded. Do not submit it again; check the exact recorded move.</p>:
      result?.kind==='stale'?<p role="alert">This exact review is no longer valid. No new reschedule was submitted from this review.</p>:
      result?.kind==='unavailable'?<p role="alert">The current linked child or conference review could not be verified. No new reschedule was submitted.</p>:null}
    {result&&<p><a className="button secondary" href={checkHref}>Check exact recorded move</a></p>}
  </form>;
}
