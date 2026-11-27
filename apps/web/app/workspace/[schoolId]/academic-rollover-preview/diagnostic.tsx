'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {EXACT_ROLLOVER_REASONS,rolloverId} from '../../../../lib/academic-rollover-contracts';
import styles from '../homework/homework.module.css';
import type {RolloverDiagnostic} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
export function ExactRolloverDiagnostic({diagnose,refreshPath}:{
  diagnose:(prior:RolloverDiagnostic,form:FormData)=>Promise<RolloverDiagnostic>;refreshPath:string;
}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [learner,setLearner]=useState('');
  const [confirmed,setConfirmed]=useState(false);
  const [view,setView]=useState(false);
  const [result,submit,busy]=useActionState<RolloverDiagnostic,FormData>(async(prior,form)=>{
    const result=await diagnose(prior,form);
    setLearner('');setConfirmed(false);setView(true);return result;
  },{kind:'idle'});
  const reason=view&&!busy&&result.reason?EXACT_ROLLOVER_REASONS[result.reason]:null;
  return <form action={submit} className={styles.form} aria-label="Check one known learner against this preview">
    <fieldset className={styles.form} disabled={!ready||busy||result.kind==='stale'}>
      <p>Check only a learner you already know is in this source class. This is one read-only explanation, not a roster search or promotion.</p>
      <label>Known learner ID<input name="learner" maxLength={36} required autoComplete="off" value={learner}
        onChange={change=>{setLearner(change.target.value);setConfirmed(false);setView(false);}}/></label>
      <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={confirmed}
        onChange={change=>setConfirmed(change.target.checked)}/> Check this exact learner against the displayed preview.</label>
      <button className="button secondary" type="submit" disabled={!confirmed||!rolloverId.safeParse(learner).success}>{busy?'Checking…':'Check exact eligibility only'}</button>
    </fieldset>
    {!busy&&view&&result.message&&<p role="alert">{result.message}</p>}
    {reason&&<div role="status"><p><strong>{reason.title}</strong></p><p>{reason.explanation} This is not approval or a reservation.</p></div>}
    {result.kind==='stale'&&<p><a href={refreshPath}>Refresh the exact aggregate preview</a></p>}
  </form>;
}
