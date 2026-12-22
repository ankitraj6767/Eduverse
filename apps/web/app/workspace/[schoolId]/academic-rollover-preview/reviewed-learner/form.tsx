'use client';
import {useActionState,useState} from 'react';
import {learnerReviewId,type LearnerReviewScope} from '../../../../../lib/academic-rollover-learner-review-contracts';
import {reviewIndividualRollover,type IndividualRolloverResult} from './actions';
import {ConfirmLearnerRollover,KnownPromotionTargetForm} from './apply-form';

export function IndividualRolloverForm({scope}:{scope:LearnerReviewScope}){
  const [learner,setLearner]=useState(''),[confirmed,setConfirmed]=useState(false),[show,setShow]=useState(false);
  const [result,submit,busy]=useActionState<IndividualRolloverResult,FormData>(async(_old,form)=>{
    const checked=await reviewIndividualRollover(scope,form);
    setConfirmed(false);setShow(true);return checked;
  },{kind:'idle'});
  const proof=show&&!busy&&result.kind==='reviewed'?result.proof:null;
  return <section className="panel" aria-labelledby="exact-individual-rollover">
    <h2 id="exact-individual-rollover">Review one known learner</h2>
    <p>Enter an exact learner UUID you already know from the selected source class. This does not search or list learners.</p>
    <form action={submit} aria-label="Review one exact learner for rollover">
      <fieldset disabled={busy}>
        <label>Known learner UUID<input name="learner" value={learner} required maxLength={36} autoComplete="off" spellCheck={false}
          onChange={event=>{setLearner(event.target.value);setConfirmed(false);setShow(false);}}/></label>
        <p><label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={confirmed}
          onChange={event=>{setConfirmed(event.target.checked);setShow(false);}}/> Review this exact learner and both selected classes.</label></p>
        <button type="submit" className="button secondary" disabled={!confirmed||!learnerReviewId.safeParse(learner).success}>
          {busy?'Checking current review…':'Check exact read-only review'}
        </button>
      </fieldset>
    </form>
    {busy?<p role="status">Checking exact learner review…</p>:show&&'message' in result?<p role="status">{result.message}</p>:null}
    {proof&&result.kind==='reviewed'&&<section aria-labelledby="individual-rollover-proof">
      <h3 id="individual-rollover-proof">Ready review observed (read-only)</h3>
      <dl><dt>Learner UUID</dt><dd style={{overflowWrap:'anywhere'}}>{result.learner}</dd>
        <dt>School date</dt><dd><time dateTime={proof.schoolDay}>{proof.schoolDay}</time></dd>
        <dt>School timezone</dt><dd>{proof.schoolTimezone}</dd>
        <dt>Recorded observation</dt><dd>{proof.reason==='READY_NEW_PLACEMENT'?
          'No target placement is recorded.':'A matching target placement is already recorded.'}</dd>
        <dt>Freshness fingerprint</dt><dd style={{overflowWrap:'anywhere'}}><code>{proof.fingerprint}</code></dd>
        <dt>Reviewed rollover action</dt><dd>{result.applyTicket?'Review confirmation available':'Unavailable'}</dd>
      </dl>
      <p>This is a point-in-time review bound to this account, exact learner, classes and school date. It does not approve, reserve, promote or establish current enrollment. The review itself makes no changes.</p>
      {result.applyTicket&&<ConfirmLearnerRollover key={result.applyTicket} scope={scope} ticket={result.applyTicket}/>}
    </section>}
    <KnownPromotionTargetForm key={JSON.stringify(scope)} scope={scope}/>
  </section>;
}
