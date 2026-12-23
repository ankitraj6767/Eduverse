'use client';
import {useActionState,useEffect,useRef,useState,useSyncExternalStore} from 'react';
import type {HomeworkScope} from '../../../../../lib/homework-contracts';
import {reviewHomework,confirmHomework,checkHomework,type ReviewedHomeworkResult} from './actions';
type Catalogue={terms:{id:string;label:string;startsOn:string;endsOn:string}[];subjects:{id:string;code:string;label:string}[]};
const subscribe=()=>()=>{},client=()=>true,server=()=>false;
type Local={epoch:number;result:ReviewedHomeworkResult};
type Review=Extract<ReviewedHomeworkResult,{kind:'reviewed'}>;
type Accepted={epoch:number;mode:'review'|'confirm'|'check';ticket:string};
const idle=(epoch=0):Local=>({epoch,result:{kind:'idle'}});
function Summary({v}:{v:Review}){
 return <div><p><strong>Reviewed draft:</strong> {v.term} · {v.subject} · Due {v.dueOn}</p><p><strong>Title:</strong> {v.title}</p><p style={{whiteSpace:'pre-wrap'}}><strong>Instructions:</strong> {v.instructions}</p></div>;
}
export function ReviewedHomeworkCreationForm({scope,ticket,catalogue}:{scope:HomeworkScope;ticket:string;catalogue:Catalogue}){
 const ready=useSyncExternalStore(subscribe,client,server),epoch=useRef(0),bound=useRef(false);
 const pending=useRef<Accepted|null>(null),recover=useRef<string|null>(null),attempted=useRef(false);
 const region=useRef<HTMLElement|null>(null),formRef=useRef<HTMLFormElement|null>(null);
 const [reviewConfirmed,setReviewConfirmed]=useState(false),[confirm,setConfirm]=useState(false),[visible,setVisible]=useState<number|null>(null);
 const [locked,setLocked]=useState(false),[heldSummary,setHeldSummary]=useState<Review|null>(null);
 const conceal=()=>{if(region.current){region.current.hidden=true;region.current.inert=true;}setVisible(null);};
 const invalidate=()=>{epoch.current++;conceal();setReviewConfirmed(false);setConfirm(false);};
 const [local,submit,busy]=useActionState<Local,FormData>(async(_prev,form)=>{
  const own=pending.current;if(!own)return idle();
  try{
   if(own.epoch!==epoch.current||document.visibilityState!=='visible')return idle(own.epoch);
   let result:ReviewedHomeworkResult;
   try{result=own.mode==='review'?await reviewHomework(scope,own.ticket,form):own.mode==='confirm'?await confirmHomework(scope,own.ticket,form):await checkHomework(scope,own.ticket);}
   catch{result={kind:own.mode==='review'?'unavailable':'unconfirmed'};}
   if(own.epoch!==epoch.current||document.visibilityState!=='visible')return idle(own.epoch);
   setReviewConfirmed(false);setConfirm(false);setVisible(own.epoch);return {epoch:own.epoch,result};
  }finally{if(pending.current===own)pending.current=null;}
 },idle());
 useEffect(()=>{
  const clear=()=>{epoch.current++;if(region.current){region.current.hidden=true;region.current.inert=true;}setVisible(null);setHeldSummary(null);setReviewConfirmed(false);setConfirm(false);formRef.current?.reset();};
  const visibility=()=>{if(document.visibilityState!=='visible')clear();};
  window.addEventListener('pagehide',clear);document.addEventListener('visibilitychange',visibility);bound.current=true;
  return ()=>{bound.current=false;epoch.current++;if(region.current){region.current.hidden=true;region.current.inert=true;}
   window.removeEventListener('pagehide',clear);document.removeEventListener('visibilitychange',visibility);};
 },[]);
 const shown=!busy&&visible===local.epoch?local.result:null;
 const reviewed=shown?.kind==='reviewed'?shown:null;
 function accept(mode:Accepted['mode'],event:{preventDefault:()=>void}){
  if(!ready||!bound.current||busy||pending.current!==null||document.visibilityState!=='visible'){event.preventDefault();return;}
  let selected=ticket;
  if(mode==='review'){
   if(attempted.current||!reviewConfirmed){event.preventDefault();return;}
  }else if(mode==='confirm'){
   if(attempted.current||!confirm||!reviewed){event.preventDefault();return;}
   selected=reviewed.ticket;attempted.current=true;recover.current=selected;setLocked(true);setHeldSummary(reviewed);
  }else{
   if(!attempted.current||!recover.current){event.preventDefault();return;}selected=recover.current;
  }
  conceal();pending.current={mode,ticket:selected,epoch:++epoch.current};
 }
 return <section className="panel">
  {!locked&&<form ref={formRef} aria-label="Review exact homework creation" action={submit} onSubmit={e=>accept('review',e)}>
   <fieldset disabled={!ready||busy}>
    <label>Term<select name="termId" defaultValue="" required onChange={invalidate}><option value="">Choose term</option>{catalogue.terms.map(v=><option key={v.id} value={v.id}>{v.label} · {v.startsOn} to {v.endsOn}</option>)}</select></label>
    <label>Subject<select name="subjectId" defaultValue="" required onChange={invalidate}><option value="">Choose subject</option>{catalogue.subjects.map(v=><option key={v.id} value={v.id}>{v.code} · {v.label}</option>)}</select></label>
    <label>Title<input name="title" maxLength={140} required onChange={invalidate}/></label>
    <label>Plain-text instructions<textarea name="instructions" maxLength={4000} required onChange={invalidate}/></label>
    <label>School-local due date<input name="dueOn" type="date" required onChange={invalidate}/></label>
    <label><input name="confirmed" type="checkbox" value="yes" checked={reviewConfirmed} required onChange={e=>{const value=e.target.checked;invalidate();setReviewConfirmed(value);}}/>Review precisely this homework draft first without saving it.</label>
    <button className="button secondary" disabled={!ready||busy||!reviewConfirmed}>{busy?'Reviewing…':'Review draft creation (read only)'}</button>
   </fieldset>
  </form>}
  {shown&&shown.kind!=='idle'&&<section key={local.epoch} ref={region} aria-label="Reviewed homework creation outcome">
   {reviewed?<><Summary v={reviewed}/>
    <p role="status">This exact intended draft was reviewed. No homework was saved or published by the review.</p>
    {<form aria-label="Confirm reviewed homework creation" action={submit} onSubmit={e=>accept('confirm',e)}>
      <label><input type="checkbox" name="confirmed" value="yes" checked={confirm} required disabled={!ready||busy} onChange={e=>setConfirm(e.target.checked)}/>Confirm creating precisely this reviewed homework draft once.</label>
      <button className="button" type="submit" disabled={!ready||busy||!confirm||locked}>Confirm exact draft creation once</button>
    </form>}
   </>:shown.kind==='unavailable'?<p role="status">The exact intended draft review could not be verified. No draft was saved by this review.</p>:<>
    {heldSummary&&<Summary v={heldSummary}/>}
    <p role="status">{shown.kind==='recorded'?'The exact historical creation receipt matches the reviewed homework intent.':'The exact recorded creation could not be verified. This does not establish absence or permission to retry.'}</p>
    <p>The receipt is historical creation evidence only. Current publication, term eligibility, notification and learner delivery are not established.</p>
   </>}
  </section>}
  {locked&&<section aria-label="Exact homework creation readback">
    <p>Confirmation was requested once in this view. Do not resend it. You may check the same reviewed operation while its private review is available.</p>
    <form action={submit} onSubmit={e=>accept('check',e)}><button className="button secondary" disabled={!ready||busy}>Check exact recorded operation (read only)</button></form>
  </section>}
 </section>;
}
