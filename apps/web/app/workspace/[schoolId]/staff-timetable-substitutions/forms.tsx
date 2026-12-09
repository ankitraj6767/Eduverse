'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {staffSubstitutionPath,substitutionLabel,type SubstitutionCandidate,type SubstitutionContext,type SubstitutionLocation,
  type SubstitutionRecord,type SubstitutionTarget} from '../../../../lib/staff-substitution-contracts';
import styles from '../homework/homework.module.css';
import {draftTeacherSubstitution,reviewTeacherSubstitution,type SubstitutionSave} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
const locked=(result:SubstitutionSave)=>['saved','stale','uncertain'].includes(result.kind);
function outcome(result:SubstitutionSave){
  return <>
    {result.message&&<p role={result.kind==='saved'?'status':'alert'}>{result.message}</p>}
    {result.receipt&&<p className="hint">Receipt: {result.receipt.id} · {substitutionLabel[result.receipt.state]} · Revision {result.receipt.revision}.</p>}
  </>;
}
export function ProposeTeacherCover({scope,context,candidates,after,canRead}:{scope:SubstitutionLocation;context:SubstitutionContext;
  candidates:SubstitutionCandidate[];after?:string;canRead:boolean}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [candidateId,setCandidateId]=useState('');
  const [checked,setChecked]=useState(false);
  const candidate=candidates.find(row=>row.id===candidateId);
  const [result,submit,busy]=useActionState<SubstitutionSave,FormData>(async(_prior,form)=>{
    const next=await draftTeacherSubstitution(scope,context,candidate,after,form);setChecked(false);return next;
  },{kind:'idle'});
  return <form action={submit} className={styles.form} aria-label="Propose reviewed teacher cover">
    <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>Choose a willing coverage teacher</legend>
      <label>Opted-in teacher<select value={candidateId} required onChange={e=>{setCandidateId(e.target.value);setChecked(false);}}>
        <option value="">Choose a teacher</option>
        {candidates.map(row=><option key={row.id} value={row.id}>{row.label}</option>)}
      </select></label>
      <p>These teachers opted in and are eligible for this class. This list does not promise that they are free at this time.</p>
      {candidate&&<>
        <p className={styles.instructions}><strong>Review:</strong> {candidate.label} for {context.subjectLabel}, {context.classLabel},
          {' '}{scope.date}, {context.startsAt} to {context.endsAt} ({context.timezone}).</p>
        <p>This creates a proposal only. Nothing is assigned automatically and the base timetable does not change.</p>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" checked={checked} required
          onChange={e=>setChecked(e.target.checked)}/> I confirm this exact teacher, dated period and school-local time.</label>
      </>}
      <button type="submit" className="button primary" disabled={!candidate||!checked}>{busy?'Checking…':'Save reviewed cover proposal'}</button>
    </fieldset>
    {outcome(result)}
    {result.receipt&&canRead&&<p><a href={staffSubstitutionPath(scope.school,scope,result.receipt.id)}>Open saved substitution</a></p>}
    {locked(result)&&!result.receipt&&<p><a href={staffSubstitutionPath(scope.school,scope)}>Recheck this dated occurrence</a></p>}
  </form>;
}
export function ChangeTeacherCover({scope,context,record,target}:{scope:SubstitutionLocation;context:SubstitutionContext;record:SubstitutionRecord;target:SubstitutionTarget}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<SubstitutionSave,FormData>(async(_prior,form)=>{
    const next=await reviewTeacherSubstitution(scope,context,record,form);setChecked(false);return next;
  },{kind:'idle'});
  const assign=target==='ASSIGNED',label=assign?'Assign reviewed teacher cover':'Cancel reviewed teacher cover';
  return <form action={submit} className={styles.form} aria-label={label}>
    <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>{label}</legend>
      <input type="hidden" name="target" value={target}/>
      <p className={styles.instructions}><strong>Review:</strong> {record.candidateLabel} · {context.subjectLabel} · {context.classLabel} · {record.coverOn}
        {' '}· Revision {record.revision}.</p>
      <p>Current timetable: {context.startsAt} to {context.endsAt} ({context.timezone}).</p>
      {record.timezone!==context.timezone&&<p>Recorded proposal timezone: {record.timezone}.</p>}
      <p>{assign?'A different staff member from the drafter must confirm this teacher. The server checks availability again when you save.':
        'Cancelling is permanent. It leaves the original manual period unchanged.'} No notice is sent.</p>
      <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" checked={checked} required
        onChange={e=>setChecked(e.target.checked)}/> I confirm this exact teacher, dated period, revision and action.</label>
      <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':label}</button>
    </fieldset>
    {outcome(result)}
    {locked(result)&&<p><a href={staffSubstitutionPath(scope.school,scope,record.id)}>Reload this exact substitution</a></p>}
  </form>;
}
