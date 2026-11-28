'use client';

import {useActionState,useRef,useSyncExternalStore} from 'react';
import {cancelApplication,type CancellationState} from './actions';

const subscribe=()=>()=>{};
export function ApplicantCancellationForm({review}:{review:string}){
  const ready=useSyncExternalStore(subscribe,()=>true,()=>false);
  const sent=useRef(false);
  const [state,action,pending]=useActionState<CancellationState,FormData>(async (previous,fields)=>{
    // The confirmation is one-shot even if another reducer event was already queued.
    if(previous.kind!=='idle')return previous;
    try {
      return await cancelApplication(review,previous,fields);
    } catch {
      // Losing the browser response does not say whether the cancellation committed.
      return {kind:'error',message:'Could not confirm cancellation. Return to application status before taking any further action.'};
    }
  },{kind:'idle'});
  return <form action={action} className="academic-form" onSubmit={(event)=>{
    if(!ready||pending||state.kind!=='idle'||sent.current){event.preventDefault();return;}
    sent.current=true;
  }}>
    {state.kind==='idle'&&<fieldset className="academic-fields" disabled={!ready||pending}>
      <legend>Confirmation</legend>
      <label><input type="checkbox" name="reviewed" value="yes" required/> I want to cancel only this application.</label>
      <button type="submit" className="button secondary">{pending?'Confirming…':'Confirm application cancellation'}</button>
    </fieldset>}
    {state.message&&<p role={state.kind==='success'?'status':'alert'} className={state.kind==='success'?'success':'alert'}>{state.message}</p>}
  </form>;
}
