'use client';

import {useEffect,useRef,useState} from 'react';
import type {PromotionLinkResult} from '../../../../../lib/known-promotion-link';

export function KnownPromotionLinkForm({read}:{read:(targetLink:string)=>Promise<PromotionLinkResult>}){
  const [target,setTarget]=useState(''),[confirmed,setConfirmed]=useState(false);
  const [pending,setPending]=useState(false),[result,setResult]=useState<PromotionLinkResult|null>(null);
  const generation=useRef(0),busy=useRef(false),active=useRef(false),expiry=useRef<ReturnType<typeof setTimeout>|null>(null);
  const monotonicDeadline=useRef(0),renderGeneration=generation.current;
  function retire(){
    generation.current++;
    busy.current=false;monotonicDeadline.current=0;
    if(expiry.current!==null){clearTimeout(expiry.current);expiry.current=null;}
  }
  function clear(){
    retire();setResult(null);setPending(false);setTarget('');setConfirmed(false);
  }
  useEffect(()=>{
    active.current=true;
    const lost=()=>{if(document.visibilityState!=='visible')clear();};
    const leave=()=>{active.current=false;clear();};
    const enter=()=>{clear();active.current=true;};
    window.addEventListener('pagehide',leave);
    window.addEventListener('pageshow',enter);
    document.addEventListener('visibilitychange',lost);
    return ()=>{
      active.current=false;retire();
      window.removeEventListener('pagehide',leave);
      window.removeEventListener('pageshow',enter);
      document.removeEventListener('visibilitychange',lost);
    };
  },[]);
  async function verify(){
    if(!active.current||document.visibilityState!=='visible'||generation.current!==renderGeneration||
      busy.current||!confirmed||!target||target.length>2200)return;
    retire();
    const attempt=generation.current,link=target,started=performance.now();
    busy.current=true;
    setTarget('');setConfirmed(false);setResult(null);setPending(true);
    let value:PromotionLinkResult={kind:'unavailable'};
    try{value=await read(link);}catch{/* no response details or automatic retry */}
    if(!active.current||generation.current!==attempt||document.visibilityState!=='visible')return;
    busy.current=false;setPending(false);
    if(value.kind==='observed'){
      // Subtract the entire round trip from the server's bounded evidence lifetime.
      // This is conservative even if the browser wall clock is out of sync.
      const elapsed=Math.max(0,performance.now()-started);
      const remaining=Math.floor(Math.min(60_000,value.remainingMs-elapsed,value.deadline-Date.now()));
      if(!Number.isFinite(remaining)||remaining<=0){clear();return;}
      monotonicDeadline.current=performance.now()+remaining;
      expiry.current=setTimeout(()=>{if(generation.current===attempt)clear();},remaining);
    }
    setResult(value);
  }
  // Once either deadline is observed as expired, retire this generation during
  // this render. A subsequent wall-clock rollback cannot restore the result.
  const expired=result?.kind==='observed'&&(Date.now()>=result.deadline||performance.now()>=monotonicDeadline.current);
  if(expired){retire();setResult(null);}
  const visible=result?.kind==='observed'&&!expired;
  return <section className="panel" aria-labelledby="known-promotion-link">
    <h2 id="known-promotion-link">Verify one known promotion link</h2>
    <p>Open the other placement independently in its existing placement provenance view and copy its address here.
      Both selections must belong to the same learner and school, in distinct academic years. This check cannot discover a destination or establish enrollment, eligibility or causation.</p>
    <label htmlFor="known-placement-link">Other selected placement provenance link</label>
    <input id="known-placement-link" type="text" value={target} maxLength={2200} autoComplete="off" spellCheck={false}
      disabled={pending} onChange={event=>{retire();setResult(null);setConfirmed(false);setTarget(event.currentTarget.value);}}/>
    <label><input type="checkbox" checked={confirmed} disabled={pending||!target}
      onChange={event=>{retire();setResult(null);setConfirmed(event.currentTarget.checked);}}/>
      I selected this other placement independently and want to check only the stored record connecting these two placements.</label>
    <p><button type="button" className="button secondary" disabled={pending||!confirmed||!target} onClick={()=>void verify()}>
      {pending?'Checking…':'Verify selected pair'}</button>{' '}
      <button type="button" className="button secondary" onClick={clear}>Clear</button></p>
    {result?.kind==='unavailable'&&<p role="status">The selected pair could not be verified. No conclusion can be drawn.</p>}
    {visible&&result?.kind==='observed'&&<p role="status">{result.promotionRecordedAt===null
      ? 'No matching stored promotion record was observed for the selected pair.'
      : <>Stored promotion record: <time dateTime={result.promotionRecordedAt}>{result.promotionRecordedAt.replace('T',' ')}</time></>}</p>}
  </section>;
}
