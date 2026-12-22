'use client';
import {useActionState,useRef,useSyncExternalStore} from 'react';
import {reviewStaffIntake,confirmStaffIntake,checkStaffIntakeReceipt,type StaffIntakeReviewResult} from './reviewed-intake-actions';
import type {StaffIntakeScope,StaffIntakeResult} from '../../../../lib/reviewed-staff-intake-contracts';

const subscribe=()=>()=>{};
function useReady(){return useSyncExternalStore(subscribe,()=>true,()=>false);}
function Receipt({scope,result}:{scope:StaffIntakeScope;result:StaffIntakeResult}){
  if(result.kind==='idle')return null;
  if(result.kind==='recorded')return <section aria-label="Verified historical staff intake receipt">
    <h3>Admission case creation recorded</h3>
    <p role="status">The exact original creation receipt was verified.</p>
    <p>Recorded entry stage: {result.receipt.recordedEntryStage}. Initial revision: {result.receipt.recordedRevision}.</p>
    <p>This does not establish the current case stage, admission decision or enrollment.</p>
    <a className="button secondary" href={'/workspace/'+scope.school+'/admissions/'+result.receipt.caseId}>Open recorded case</a>
  </section>;
  const message=result.kind==='invalid'?'Confirm the exact review or enter a valid opaque operation ID.':
    result.kind==='unavailable'?'Current pipeline or intake authority could not be verified. No case creation is confirmed.':
      'The original receipt could not be verified. This does not prove that an interrupted intake failed.';
  return <p role="status">{message}</p>;
}
function Confirm({scope,review}:{scope:StaffIntakeScope;review:Extract<StaffIntakeReviewResult,{kind:'reviewed'}>}){
  const ready=useReady(),sent=useRef(false);
  const [result,submit,busy]=useActionState<StaffIntakeResult,FormData>(async(_prior,data)=>{
    if(sent.current)return {kind:'uncertain'};
    if(data.getAll('confirmed').length!==1||data.get('confirmed')!=='yes')return {kind:'invalid'};
    sent.current=true;
    return confirmStaffIntake(scope,review.ticket,data);
  },{kind:'idle'});
  const [observed,check,checking]=useActionState<StaffIntakeResult,FormData>((_prior,data)=>checkStaffIntakeReceipt(scope,data),{kind:'idle'});
  const attempted=result.kind!=='idle'&&result.kind!=='invalid';
  return <section aria-label="Confirm exact reviewed staff intake">
    {!attempted&&<>
      <h3>Confirm normalized intake details</h3>
      <dl><dt>Applicant name</dt><dd>{review.applicantName}</dd>
        <dt>Case reference</dt><dd>{review.reference}</dd>
        <dt>Pipeline</dt><dd>{scope.pipelineLabel}</dd>
        <dt>Initial stage</dt><dd>{scope.entryStageLabel}</dd></dl>
      <form action={submit} onSubmit={event=>{if(!ready||busy||sent.current)event.preventDefault();}}>
        <fieldset disabled={!ready||busy}>
          <label><input name="confirmed" value="yes" type="checkbox" required/> Confirm creating this one case at the reviewed initial stage</label>
          <p><button type="submit" className="button primary" disabled={!ready||busy}>{busy?'Checking and creating…':'Create reviewed admission case'}</button></p>
        </fieldset>
      </form>
    </>}
    <p>Opaque operation ID for read-only receipt recovery: <bdi>{review.operationId}</bdi>.</p>
    {!busy&&<Receipt scope={scope} result={result}/>}
    {attempted&&result.kind!=='recorded'&&!busy&&<form action={check} aria-label="Check exact reviewed staff intake receipt" onSubmit={e=>{if(!ready||checking)e.preventDefault();}}>
      <input type="hidden" name="operationId" value={review.operationId}/>
      <p>Do not resend the intake. Check only this recorded operation.</p>
      <button className="button secondary" type="submit" disabled={!ready||checking}>{checking?'Checking…':'Check original receipt (read-only)'}</button>
    </form>}
    {!checking&&<Receipt scope={scope} result={observed}/>}
  </section>;
}
export function ReviewedStaffIntakeForm({scope}:{scope:StaffIntakeScope}){
  const ready=useReady();
  const [review,submit,busy]=useActionState<StaffIntakeReviewResult,FormData>((prior,data)=>
    prior.kind==='reviewed'?Promise.resolve(prior):reviewStaffIntake(scope,data),{kind:'idle'});
  const [observed,check,checking]=useActionState<StaffIntakeResult,FormData>((_prior,data)=>checkStaffIntakeReceipt(scope,data),{kind:'idle'});
  return <section className="panel academic-form" aria-labelledby="reviewed-intake-heading">
    <h2 id="reviewed-intake-heading">Reviewed staff admission intake</h2>
    <p>{scope.pipelineLabel} · Initial stage: {scope.entryStageLabel}</p>
    <p>Review the entered details first. The intake does not admit or enroll a learner, submit a public form or send notifications.</p>
    {review.kind!=='reviewed'&&<form action={submit} aria-label="Review exact staff intake" onSubmit={e=>{if(!ready||busy)e.preventDefault();}}>
      <fieldset className="academic-fields" disabled={!ready||busy}>
        <label>Applicant name<input name="applicantName" required maxLength={160} autoComplete="off"/></label>
        <label>Case reference<input name="reference" required maxLength={40} autoComplete="off"/></label>
      </fieldset><p><button type="submit" className="button secondary" disabled={!ready||busy}>{busy?'Checking…':'Review staff intake'}</button></p>
      {review.kind==='invalid'&&<p role="alert">Enter a valid case reference and applicant name.</p>}
      {review.kind==='unavailable'&&<p role="alert">An exact current review could not be verified. No case was created.</p>}
    </form>}
    {review.kind==='reviewed'&&<Confirm key={review.operationId} scope={scope} review={review}/>}
    <section aria-labelledby="known-intake-receipt">
      <h3 id="known-intake-receipt">Check an earlier intake operation</h3>
      <p>Enter a known opaque operation ID for this exact pipeline. This will not create or resend any case.</p>
      <form action={check} aria-label="Check known opaque staff intake receipt" onSubmit={e=>{if(!ready||checking)e.preventDefault();}}>
        <label>Operation ID<input name="operationId" required maxLength={36} autoComplete="off"/></label>
        <p><button type="submit" className="button secondary" disabled={!ready||checking}>{checking?'Checking…':'Check exact receipt (read-only)'}</button></p>
      </form>
      {!checking&&<Receipt scope={scope} result={observed}/>}
    </section>
  </section>;
}
