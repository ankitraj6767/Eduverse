'use client';
import {useRef,useState,useSyncExternalStore,useTransition} from 'react';
import {confirmOwnClaimRelease} from './actions';
import type {OwnClaimOutcome,OwnClaimScope} from '../../../../../../../lib/helpdesk-own-claim-release-contracts';
const subscribe=()=>()=>{},client=()=>true,server=()=>false;

export function OwnClaimReleaseForm({scope,review,checkHref}:{scope:OwnClaimScope;review:string;checkHref:string}){
  const hydrated=useSyncExternalStore(subscribe,client,server);
  const [confirmed,setConfirmed]=useState(false),[pending,start]=useTransition(),[outcome,setOutcome]=useState<OwnClaimOutcome>();
  const submitted=useRef(false);
  return <form aria-label="Confirm release of my exact helpdesk claim" onSubmit={event=>{
    event.preventDefault();
    if(!hydrated||!confirmed||pending||submitted.current)return;
    submitted.current=true;
    start(async()=>{try{setOutcome(await confirmOwnClaimRelease({...scope,review,confirmed}));}
      catch{setOutcome({kind:'uncertain'});}});
  }}>
    {!outcome&&<fieldset disabled={!hydrated||pending}>
      <legend>Confirm this exact change</legend>
      <label><input type="checkbox" checked={confirmed} onChange={event=>setConfirmed(event.target.checked)}/>
        {' '}Return only my reviewed claim to the open queue without another assignee.</label>
      <p><button className="button" type="submit" disabled={!confirmed}>{pending?'Checking and releasing…':'Confirm release of my claim'}</button></p>
    </fieldset>}
    {outcome?.kind==='verified'?<><p role="status" className="success">Your exact recorded claim release was verified at revision {outcome.recordedOpenRevision}.</p>
      <p>This is historical evidence. The ticket may have been claimed again or changed since this release.</p></>:
      outcome?.kind==='uncertain'?<p role="alert" className="alert">The exact release could not be confirmed. It may already be recorded. Do not submit again; check the recorded release.</p>:
      outcome?.kind==='stale'?<p role="alert">The exact review is unavailable or changed. No release was submitted.</p>:
      outcome?.kind==='unavailable'?<p role="alert">Current manager authority or exact receipt availability could not be verified. No release was submitted.</p>:null}
    {outcome&&<p><a className="button secondary" href={checkHref}>Check exact recorded release</a></p>}
  </form>;
}
