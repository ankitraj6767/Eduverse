'use client';

import {useRef,useState,useSyncExternalStore,useTransition} from 'react';
import {submitReviewedPromotion,type PromotionOutcome} from './actions';

const subscribe=()=>()=>{};
const yes=()=>true,no=()=>false;

export function PromotionReview({school,ticket,statusPath,recordedCheckPath}:{school:string;ticket:string;statusPath:string;recordedCheckPath?:string}){
  const ready=useSyncExternalStore(subscribe,yes,no);
  const [confirm,setConfirm]=useState(false);
  const [pending,start]=useTransition();
  const [result,setResult]=useState<PromotionOutcome|null>(null);
  const submitted=useRef(false);
  return result?<div>
    <p role={result.kind==='recorded'?'status':'alert'}>{result.message}</p>
    <a className="button secondary" href={statusPath}>Check source placement</a>
    {result.kind==='unconfirmed'&&recordedCheckPath&&<p>
      <a className="button secondary" href={recordedCheckPath}>Check the exact recorded promotion</a>
    </p>}
  </div>:<form aria-label="Record reviewed student promotion" onSubmit={event=>{
    event.preventDefault();
    if(!ready||!confirm||submitted.current)return;
    submitted.current=true;
    start(async()=>{
      try{setResult(await submitReviewedPromotion(school,ticket,true));}
      catch{setResult({kind:'unconfirmed',message:'We could not confirm whether this promotion was recorded. Check the source placement before taking another action. Nothing was resent.'});}
    });
  }}>
    <fieldset disabled={!ready||pending}>
      <legend>Confirm this exact promotion</legend>
      <label><input type="checkbox" checked={confirm} onChange={event=>setConfirm(event.target.checked)}/>
        {' '}I reviewed this student, source placement and target class.</label>
      <button className="button" type="submit" disabled={!ready||!confirm||pending}>Record promotion</button>
    </fieldset>
    {pending&&<p role="status">Checking and recording the promotion…</p>}
  </form>;
}
