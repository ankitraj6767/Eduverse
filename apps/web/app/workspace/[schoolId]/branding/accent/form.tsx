'use client';
import {useActionState,useEffect,useRef,useState,useSyncExternalStore,type FormEvent} from 'react';
import type {AccentState} from './actions';
import type {AccentContext} from '../../../../../lib/reviewed-school-accent';
const subscribe=()=>()=>{};
const ready=()=>true;
const notReady=()=>false;

export function ReviewedAccentForm({context,action}:{context:AccentContext;action:(state:AccentState,form:FormData)=>Promise<AccentState>}){
 const hydrated=useSyncExternalStore(subscribe,ready,notReady);
 const [state,dispatch,pending]=useActionState(action,{kind:'idle'} as AccentState);
 const [target,setTarget]=useState(context.brandColor);
 const [left,setLeft]=useState(false);
 const locked=useRef(false),confirmSent=useRef(false);
 useEffect(()=>{
  const hide=()=>{locked.current=true;setLeft(true);};
  const visibility=()=>{if(document.visibilityState!=='visible')hide();};
  window.addEventListener('pagehide',hide);document.addEventListener('visibilitychange',visibility);
  return ()=>{window.removeEventListener('pagehide',hide);document.removeEventListener('visibilitychange',visibility);};
 },[]);
 useEffect(()=>{if(!pending&&!confirmSent.current&&!left)locked.current=false;},[state,pending,left]);
 const ended=left||state.kind==='saved'||state.kind==='unavailable'||state.kind==='unconfirmed';
 const disabled=!hydrated||pending||ended||context.brandRevision===Number.MAX_SAFE_INTEGER;
 const isReviewed=state.kind==='reviewed'&&state.target===target;
 function submit(event:FormEvent<HTMLFormElement>){
  if(disabled||locked.current||document.visibilityState!=='visible'){event.preventDefault();return;}
  const submitter=(event.nativeEvent as SubmitEvent).submitter;
  if(submitter instanceof HTMLButtonElement&&submitter.value==='confirm'){
   if(!isReviewed||confirmSent.current){event.preventDefault();return;}
   confirmSent.current=true;
  }
  locked.current=true;
 }
 return <form action={dispatch} onSubmit={submit} className="panel academic-form">
  <h2>Review one color only</h2>
  <p>Current accent: <code>{context.brandColor}</code></p>
  <fieldset className="academic-fields" disabled={disabled}>
   <label htmlFor="reviewed-accent">New accent color</label>
   <input id="reviewed-accent" name="target" type="color" value={target.toLowerCase()} onChange={e=>setTarget(e.target.value)}/>
   <p>Selected color: <code>{target}</code></p>
   <button type="submit" name="operation" value="review" className="button secondary"
    disabled={isReviewed||target.toLowerCase()===context.brandColor.toLowerCase()}>Review color change</button>
   {isReviewed&&<section aria-label="Reviewed accent change">
    <p>Change <code>{context.brandColor}</code> to <code>{state.target}</code>.</p>
    <p>{context.publicEnabled?'This school is already public; the changed accent may appear publicly.':'This school stays private.'}</p>
    <label><input type="checkbox" name="confirmed" value="yes" required/> Confirm this exact school accent change</label>
    <button type="submit" name="operation" value="confirm" className="button">Confirm accent change</button>
   </section>}
  </fieldset>
  {state.message&&<p role={state.kind==='saved'?'status':'alert'}>{state.message}</p>}
  {left&&<p role="alert">This view was left. Reload before deciding on another change.</p>}
  {ended&&<a href={'/workspace/'+context.schoolId+'/branding/accent'}>Reload current accent</a>}
 </form>;
}
