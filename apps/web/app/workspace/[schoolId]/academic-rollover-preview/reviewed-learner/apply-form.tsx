'use client';
import {useActionState,useState} from 'react';
import {confirmReviewedLearnerRollover,checkReviewedPromotionTarget,checkKnownPromotionTarget,
  type LearnerApplyResult,type RecordedTargetResult} from './apply-actions';
import type {LearnerReviewScope} from '../../../../../lib/academic-rollover-learner-review-contracts';

function ObservedTarget({result}:{result:RecordedTargetResult}){
  return result.kind==='matching'?<section aria-label="Matching recorded promotion target">
    <h3>Matching historical promotion observed</h3>
    <p>Learner UUID: <bdi>{result.learner}</bdi></p>
    <p role="status">A recorded promotion from this exact source year to the selected target class was observed. This does not establish who performed it, its time, or whether this particular attempt created it.</p>
  </section>:'message' in result?<p role="status">{result.message}</p>:null;
}

export function ConfirmLearnerRollover({scope,ticket}:{scope:LearnerReviewScope;ticket:string}){
  const [result,submit,busy]=useActionState<LearnerApplyResult,FormData>(
    (_previous,form)=>confirmReviewedLearnerRollover(scope,ticket,form),{kind:'idle'});
  const [observed,check,checking]=useActionState<RecordedTargetResult,FormData>(
    ()=>checkReviewedPromotionTarget(scope,ticket),{kind:'idle'});
  const attempted=result.kind!=='idle'&&result.kind!=='invalid';
  return <section aria-label="Confirm exact learner rollover">
    <h3>Confirm one learner rollover</h3>
    <p>Confirm only if this learner and both class references are correct. This is your action, not independent reviewer approval or a reservation. The server rechecks the exact review before recording a promotion.</p>
    {!attempted&&<form action={submit} aria-label="Apply one exact reviewed rollover">
      <fieldset disabled={busy}>
        <label><input type="checkbox" name="confirmed" value="yes" required/> Confirm promotion to the selected target class</label>
        <p><button type="submit" className="button">{busy?'Checking and applying…':'Apply reviewed rollover'}</button></p>
      </fieldset>
    </form>}
    {!busy&&result.kind==='recorded'?<section aria-label="Verified recorded promotion">
      <h3>Promotion recorded</h3>
      <p>Learner UUID: <bdi>{result.receipt.studentId}</bdi></p>
      <p>Receipt time: <time dateTime={result.receipt.promotedAt}>{result.receipt.promotedAt}</time></p>
      <p role="status">The exact new promotion receipt and matching recorded target were verified.</p>
      <p>This is recorded promotion history, not proof of continuing enrollment.</p>
    </section>:!busy&&'message'in result&&<p role="status">{result.message}</p>}
    {!busy&&attempted&&result.kind!=='recorded'&&<form action={check} aria-label="Check recorded target without resend">
      <p>No promotion request will be resent. A matching recorded target does not establish that this particular attempt created it.</p>
      <button type="submit" className="button secondary" disabled={checking}>{checking?'Checking…':'Check recorded target (read-only)'}</button>
    </form>}
    {!busy&&!checking&&<ObservedTarget result={observed}/>}
  </section>;
}

export function KnownPromotionTargetForm({scope}:{scope:LearnerReviewScope}){
  const [show,setShow]=useState(false);
  const [result,check,busy]=useActionState<RecordedTargetResult,FormData>(async(_previous,form)=>{
    const observed=await checkKnownPromotionTarget(scope,form);setShow(true);return observed;
  },{kind:'idle'});
  return <section className="panel" aria-labelledby="known-promotion-target">
    <h2 id="known-promotion-target">Check recorded promotion target</h2>
    <p>Use an exact previously reviewed learner UUID. This checks only the selected source and target; no promotion will be sent or repeated.</p>
    <form action={check} aria-label="Check previously reviewed learner target">
      <fieldset disabled={busy}>
        <label>Previously reviewed learner UUID<input name="learner" required maxLength={36} autoComplete="off" onChange={()=>setShow(false)}/></label>
        <p><button type="submit" className="button secondary">{busy?'Checking…':'Check matching recorded target'}</button></p>
      </fieldset>
    </form>
    {!busy&&show&&<ObservedTarget result={result}/>}
  </section>;
}
