'use client';
import {useActionState,useState} from 'react';
import {CERT_TRANSITIONS,certDraftInput,certificatePath,certificateSnapshot,type CertificateCapability,
  type CertificateOperation,type CertificateScope,type StaffCertificate} from '../../../../../../lib/staff-certificate-contracts';
import styles from '../../../homework/homework.module.css';
import {changeReviewedCertificate,draftReviewedCertificate,type CertificateSave} from './actions';
import {CertificateSnapshot} from './snapshot';

const idle:CertificateSave={kind:'idle'};
function Feedback({state,url}:{state:CertificateSave;url:string}){
  return <>
    {state.message&&<p role={state.kind==='saved'?'status':'alert'}>{state.message}</p>}
    {(state.kind==='stale'||state.kind==='denied')&&<p><a href={url}>Reload exact certificate workflow</a></p>}
  </>;
}
export function CertificateDraftForm({scope,caps}:{scope:CertificateScope;caps:CertificateCapability}){
  const [year,setYear]=useState('');
  const [reference,setReference]=useState('');
  const [checked,setChecked]=useState(false);
  const [state,submit,busy]=useActionState<CertificateSave,FormData>(
    (_state,data)=>draftReviewedCertificate(scope,certificateSnapshot(caps,year),data),idle);
  const valid=certDraftInput.safeParse({academicYearId:year,reference});
  const snapshot=valid.success?certificateSnapshot(caps,valid.data.academicYearId):null;
  return <form className={styles.form} action={submit} aria-label="Draft exact Bonafide certificate metadata">
    <fieldset className={styles.form} disabled={busy||['saved','stale','denied'].includes(state.kind)}>
      <label>Current academic placement<select name="academicYearId" required value={year}
        onChange={event=>{setYear(event.target.value);setChecked(false);}}>
        <option value="">Choose an exact current placement</option>
        {caps.eligibleYears.map(item=><option key={item.academicYearId} value={item.academicYearId}>
          {item.academicYearLabel} · {item.classLabel} · Section {item.section}
        </option>)}
      </select></label>
      <label>Certificate reference<input name="reference" maxLength={40} required autoComplete="off" value={reference}
        onChange={event=>{setReference(event.target.value);setChecked(false);}}/></label>
      <p>Use a school reference code, not personal details. It starts with a letter or number and may also contain periods, slashes, underscores and hyphens. The saved uppercase reference cannot be edited or reused.</p>
      {snapshot&&valid.success&&<section aria-label="Review immutable certificate details">
        <h3>Review exact snapshot</h3>
        <p><strong>Reference:</strong> {valid.data.reference}</p>
        <CertificateSnapshot value={snapshot}/>
        <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
          onChange={event=>setChecked(event.target.checked)}/> I reviewed this exact student, current placement and permanent reference.</label>
      </section>}
      <button className="button primary" type="submit" disabled={!snapshot||!checked}>{busy?'Checking…':'Create reviewed private draft'}</button>
    </fieldset>
    <Feedback state={state} url={certificatePath(scope)}/>
    {state.id&&<p><a href={certificatePath(scope,state.id)}>Open the created draft</a></p>}
  </form>;
}
const descriptions={
  approval:'Approving records your review. The snapshot remains private. The person who drafted it cannot approve it.',
  release:'This makes the approved metadata available only to eligible verified learners and guardians in Eduverse. You must be different from both the drafter and the approver. It does not send a message or create a signed document.',
  withdrawal:'This removes the released metadata from eligible learner and guardian views. It does not delete the staff history, change the reference or send a notice.',
} as const;
export function CertificateTransitionForm({scope,certificate,operation}:{scope:CertificateScope;certificate:StaffCertificate;operation:CertificateOperation}){
  const [checked,setChecked]=useState(false);
  const [state,submit,busy]=useActionState<CertificateSave,FormData>(
    (_state,data)=>changeReviewedCertificate(scope,certificate,operation,data),idle);
  const action=CERT_TRANSITIONS[operation].label;
  return <form className={styles.form} action={submit} aria-label={action}>
    <p>{descriptions[operation]}</p>
    <p><strong>Exact reference:</strong> {certificate.reference} · {certificate.studentLabel} · Review revision {certificate.revision}</p>
    <fieldset className={styles.form} disabled={busy||['saved','stale','denied'].includes(state.kind)}>
      <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
        onChange={event=>setChecked(event.target.checked)}/> I confirm this action for the exact certificate and revision above.</label>
      <button className="button primary" type="submit" disabled={!checked}>{busy?'Checking…':action}</button>
    </fieldset>
    <Feedback state={state} url={certificatePath(scope,certificate.id)}/>
  </form>;
}
