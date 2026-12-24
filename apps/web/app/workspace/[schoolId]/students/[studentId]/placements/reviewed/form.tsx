'use client';
import {useActionState,useEffect,useRef,useState,useSyncExternalStore,type FormEvent} from 'react';
import type {PlacementClass,PlacementYear} from '../../../../../../../lib/reviewed-manual-placement';
import {reviewedPlacementAction,type PlacementResult,type PlacementReview} from './actions';
const subscribe=()=>()=>{},client=()=>true,server=()=>false;
type Pending={epoch:number;kind:'years'|'classes'|'review'|'confirm'|'check';ticket:string};
export function ReviewedPlacementForm({scope,initial}:{scope:{schoolId:string;studentId:string};initial:string}){
 const ready=useSyncExternalStore(subscribe,client,server);
 const [years,setYears]=useState<PlacementYear[]|null>(null),[yearId,setYear]=useState('');
 const [classes,setClasses]=useState<PlacementClass[]|null>(null),[classId,setClass]=useState('');
 const [review,setReview]=useState<PlacementReview|null>(null),[acceptedReview,setAcceptedReview]=useState(false),[confirmed,setConfirmed]=useState(false);
 const [attempted,setAttempted]=useState(false),[outcome,setOutcome]=useState<PlacementResult>({kind:'idle'});
 const epoch=useRef(0),bound=useRef(false),pending=useRef<Pending|null>(null),used=useRef(false),region=useRef<HTMLDivElement>(null);
 function conceal(){if(region.current){region.current.hidden=true;region.current.inert=true;}}
 function invalidate(){epoch.current++;conceal();setYears(null);setYear('');setClasses(null);setClass('');setReview(null);setConfirmed(false);setAcceptedReview(false);setOutcome({kind:'idle'});}
 useEffect(()=>{
  const hide=()=>{if(document.visibilityState!=='visible')invalidate();},leave=()=>invalidate();
  document.addEventListener('visibilitychange',hide);window.addEventListener('pagehide',leave);bound.current=true;
  return ()=>{bound.current=false;epoch.current++;conceal();document.removeEventListener('visibilitychange',hide);window.removeEventListener('pagehide',leave);};
 },[]);
 const [,dispatch,busy]=useActionState<PlacementResult,FormData>(async(previous,form)=>{
  const accepted=pending.current;if(!accepted)return previous;
  try{
   if(accepted.epoch!==epoch.current||document.visibilityState!=='visible')return previous;
   let result:PlacementResult;
   try{result=await reviewedPlacementAction(scope,accepted.ticket,accepted.kind,form);}
   catch{result={kind:accepted.kind==='confirm'||accepted.kind==='check'?'unknown':'unavailable',message:'The exact current placement could not be confirmed.'};}
   if(accepted.epoch===epoch.current&&document.visibilityState==='visible'&&bound.current){
    if(region.current){region.current.hidden=false;region.current.inert=false;}
    if(result.kind==='years'){setYears(result.years);setYear('');setClasses(null);setClass('');}
    if(result.kind==='classes'){setYears(rows=>rows?.map(y=>y.id===result.year.id?result.year:y)??null);setClasses(result.classes);setClass('');}
    if(result.kind==='reviewed'){setReview(result.review);setConfirmed(false);}
    setOutcome(result);
   }
   return result;
  }finally{if(pending.current===accepted)pending.current=null;}
 },{kind:'idle'});
 function accept(e:FormEvent<HTMLFormElement>,kind:Pending['kind'],ticket:string){
  if(!ready||!bound.current||pending.current||busy||document.visibilityState!=='visible'||
   (kind==='confirm'&&(used.current||!confirmed||!review?.canConfirm))||
   (kind==='review'&&(used.current||!acceptedReview||!classId||!yearId))||
   (kind==='classes'&&(!yearId||used.current))||(kind==='years'&&used.current)){e.preventDefault();return;}
  if(kind==='years'){setYears(null);setYear('');setClasses(null);setClass('');setAcceptedReview(false);setOutcome({kind:'idle'});}
  if(kind==='classes'){setClasses(null);setClass('');setAcceptedReview(false);setOutcome({kind:'idle'});}
  if(kind==='confirm'){used.current=true;setAttempted(true);}
  pending.current={epoch:epoch.current,kind,ticket};
 }
 const locked=!ready||busy||attempted;
 return <div>
  {!review&&!attempted&&<form className="panel" action={dispatch} onSubmit={e=>accept(e,'years',initial)} aria-label="Load academic years">
   <button type="submit" disabled={locked}>Load academic years</button>
  </form>}
  <div ref={region}>
   {!review&&!attempted&&years&&<section className="panel"><h2>Explicit academic year</h2>
    <p>Choose an available listed year. The bounded catalogue is not proof that all years are shown.</p>
    <label>Academic year <select value={yearId} disabled={locked} onChange={e=>{epoch.current++;setYear(e.target.value);setClasses(null);setClass('');setAcceptedReview(false);setOutcome({kind:'idle'});}}>
     <option value="">Choose an academic year</option>{years.map(y=><option key={y.id} value={y.id}>{y.label} ({y.startsOn} to {y.endsOn})</option>)}</select></label>
    <form action={dispatch} onSubmit={e=>accept(e,'classes',initial)} aria-label="Load selected year classes">
     <input type="hidden" name="yearId" value={yearId}/><button type="submit" disabled={locked||!yearId}>Load classes for selected year</button>
    </form>
   </section>}
   {!review&&!attempted&&classes&&<form className="panel" action={dispatch} onSubmit={e=>accept(e,'review',initial)} aria-label="Review selected learner placement">
    <h2>Explicit target class</h2>
    <label>Class and section <select name="classId" required value={classId} disabled={locked} onChange={e=>{epoch.current++;setClass(e.target.value);setAcceptedReview(false);setOutcome({kind:'idle'});}}>
     <option value="">Choose a class</option>{classes.map(c=><option key={c.id} value={c.id}>{c.label} · Section {c.section}</option>)}</select></label>
    <input type="hidden" name="yearId" value={yearId}/>
    <label><input type="checkbox" name="confirmed" value="yes" required disabled={locked} checked={acceptedReview} onChange={e=>setAcceptedReview(e.target.checked)}/> Review this exact selected academic year and class.</label>
    <button disabled={locked||!classId||!acceptedReview} type="submit">Review exact learner placement</button>
   </form>}
   {review&&<section className="panel"><h2>School-reviewed placement</h2>
    <dl><dt>Academic year</dt><dd>{review.yearLabel} · <time dateTime={review.startsOn}>{review.startsOn}</time> to <time dateTime={review.endsOn}>{review.endsOn}</time></dd>
      <dt>Class and section</dt><dd>{review.classLabel} · Section {review.section}</dd></dl>
    {review.observation==='SAME_CLASS_RECORDED'?<p>This exact class was already recorded. No placement write will be sent.</p>:<p>No placement for this year was recorded at review. This is not reservation, eligibility or enrollment.</p>}
    {!review.canConfirm&&review.observation==='ABSENT_AT_REVIEW'&&<p>This scope cannot be sent again from this process. Only check the exact recorded placement.</p>}
    {!attempted&&review.canConfirm&&<form action={dispatch} onSubmit={e=>accept(e,'confirm',review.ticket)} aria-label="Confirm exact manual placement">
     <label><input type="checkbox" name="confirmed" value="yes" checked={confirmed} required disabled={locked} onChange={e=>setConfirmed(e.target.checked)}/> Confirm recording this exact learner’s selected class for this academic year.</label>
     <button type="submit" disabled={locked||!confirmed}>Record reviewed placement</button>
    </form>}
    {!attempted&&<button type="button" disabled={locked} onClick={invalidate}>Back to selection</button>}
    {(attempted||!review.canConfirm)&&<form action={dispatch} onSubmit={e=>accept(e,'check',review.ticket)} aria-label="Check exact recorded placement">
     <button type="submit" disabled={!ready||busy}>Check exact recorded placement</button></form>}
   </section>}
   {outcome.kind!=='idle'&&outcome.kind!=='years'&&outcome.kind!=='classes'&&outcome.kind!=='reviewed'&&<p role="status">{outcome.message}</p>}
  </div>
  {attempted&&!review&&<p role="status">Return to the recorded placement history. This form will not resend.</p>}
 </div>;
}
