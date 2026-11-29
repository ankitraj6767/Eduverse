'use client';

import {useActionState,useEffect,useRef,useSyncExternalStore} from 'react';
import {cancelApplication,type CancellationState} from './actions';

const subscribe=()=>()=>{};
export function ApplicantCancellationForm({review,statusUrl}:{review:string;statusUrl:string}){
  const ready=useSyncExternalStore(subscribe,()=>true,()=>false);
  const sent=useRef(false);
  const submittedForm=useRef<HTMLFormElement|null>(null);
  const statusLink=useRef<HTMLAnchorElement|null>(null);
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
  const finished=state.kind!=='idle';
  useEffect(()=>{
    if(pending||!finished)return;
    const form=submittedForm.current;
    submittedForm.current=null;
    const link=statusLink.current;
    if(!form||!link||!form.contains(link))return;
    const {activeElement,body}=form.ownerDocument;
    // The terminal result removes the confirmation controls. Leave focus
    // alone if the applicant has already moved it to another control.
    if(activeElement===body||form.contains(activeElement))link.focus();
  },[finished,pending]);
  return <form action={action} className="academic-form" onSubmit={(event)=>{
    if(!ready||pending||finished||sent.current){event.preventDefault();return;}
    sent.current=true;
    const form=event.currentTarget;
    if(form.contains(form.ownerDocument.activeElement))submittedForm.current=form;
  }}>
    {!finished&&<fieldset className="academic-fields" disabled={!ready||pending}>
      <legend>Confirmation</legend>
      <label><input type="checkbox" name="reviewed" value="yes" required/> I want to cancel only this application.</label>
      <button type="submit" className="button secondary">{pending?'Confirming…':'Confirm application cancellation'}</button>
    </fieldset>}
    {state.message&&<p id="application-cancellation-result" role={state.kind==='success'?'status':'alert'} className={state.kind==='success'?'success':'alert'}>{state.message}</p>}
    <p><a ref={statusLink} className="text-link" aria-describedby={state.message?'application-cancellation-result':undefined}
      href={statusUrl}>Return to application status</a></p>
  </form>;
}
