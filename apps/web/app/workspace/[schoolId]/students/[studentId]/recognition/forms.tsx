'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {expectedState,recognitionDraftInput,recognitionId,recognitionKindLabel,recognitionKnownRevision,recognitionStateInput,recognitionStateLabel,
  recognitionTarget,staffRecognitionPath,type RecognitionPlacement,type RecognitionRow,type RecognitionScope,type RecognitionTarget}
  from '../../../../../../lib/staff-recognition-contracts';
import styles from '../../../homework/homework.module.css';
import {changeKnownRecognition,saveRecognitionDraft,type RecognitionSave} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
const settled=(result:RecognitionSave)=>['saved','stale','uncertain'].includes(result.kind);
const operation={APPROVED:'Approve',DECLINED:'Decline',RELEASED:'Release privately',WITHDRAWN:'Withdraw'};
const explanations={
  APPROVED:'This records a review, not release. The learner and their guardian still cannot see it.',
  DECLINED:'Declining is permanent and does not add any disciplinary or behaviour record.',
  RELEASED:'This makes the honour visible only to eligible verified learner and guardian views. It does not issue a certificate or send a notice.',
  WITHDRAWN:'This removes the honour from learner and guardian views permanently. No notice is sent.',
};
function resultText(result:RecognitionSave){
  return <>
    {result.message&&<p role={result.kind==='saved'?'status':'alert'}>{result.message}</p>}
    {result.receipt&&<p className="hint">Receipt: {result.receipt.id} · {recognitionStateLabel[result.receipt.state]} · Revision {result.receipt.revision}.</p>}
  </>;
}

export function RecognitionDraftForm({scope,placements,guidance,schoolToday,canRead}:{scope:RecognitionScope;placements:RecognitionPlacement[];
  guidance:string;schoolToday:string;canRead:boolean}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [year,setYear]=useState('');
  const [kind,setKind]=useState('');
  const [title,setTitle]=useState('');
  const [checked,setChecked]=useState(false);
  const placement=placements.find(row=>row.academicYearId===year);
  const draft=recognitionDraftInput.safeParse({academicYearId:year,kind,title});
  const [result,submit,busy]=useActionState<RecognitionSave,FormData>(async(_prior,form)=>{
    const result=await saveRecognitionDraft(scope,placement,form);setChecked(false);return result;
  },{kind:'idle'});
  return <form action={submit} className={styles.form} aria-label="Draft exact positive recognition">
    <fieldset className={styles.form} disabled={!ready||busy||settled(result)}>
      <legend>Recognize the exact current placement</legend>
      <p>{guidance}</p>
      <label>Academic placement<select name="academicYearId" value={year} required onChange={e=>{setYear(e.target.value);setChecked(false);}}>
        <option value="">Choose a verified placement</option>
        {placements.map(row=><option key={row.academicYearId} value={row.academicYearId}>{row.academicYearLabel} · {row.classLabel}
          {row.section?' · Section '+row.section:''}</option>)}
      </select></label>
      <label>Recognition category<select name="kind" value={kind} required onChange={e=>{setKind(e.target.value);setChecked(false);}}>
        <option value="">Choose a positive category</option>
        {Object.entries(recognitionKindLabel).map(([value,label])=><option key={value} value={value}>{label}</option>)}
      </select></label>
      <label>Positive achievement title<input name="title" maxLength={100} required value={title} onChange={e=>{setTitle(e.target.value);setChecked(false);}}/></label>
      {placement&&draft.success&&<>
        <p className={styles.instructions}><strong>Review exact draft:</strong> Student {scope.studentId} · {placement.academicYearLabel} · {placement.classLabel}
          {placement.section?' · Section '+placement.section:''} · {recognitionKindLabel[draft.data.kind]} · {draft.data.title}.</p>
        <p>School date at review: {schoolToday}. The server records its school date when saving. Content cannot be edited after drafting.</p>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
          onChange={e=>setChecked(e.target.checked)}/> I confirm this exact student and placement and that this title contains only a positive achievement.</label>
      </>}
      <button type="submit" className="button primary" disabled={!placement||!draft.success||!checked}>{busy?'Checking…':'Save reviewed recognition draft'}</button>
    </fieldset>
    {resultText(result)}
    {result.receipt&&canRead&&<p><a href={staffRecognitionPath(scope,result.receipt.id)}>Open saved recognition</a></p>}
    {settled(result)&&<p><a href={staffRecognitionPath(scope)}>Reload exact student recognition</a></p>}
  </form>;
}

export function RecognitionStateForm({scope,prior,choices}:{scope:RecognitionScope;prior:RecognitionRow|null;choices:RecognitionTarget[]}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [record,setRecord]=useState('');
  const [revision,setRevision]=useState('');
  const [desired,setDesired]=useState('');
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<RecognitionSave,FormData>(async(_prior,form)=>{
    const result=await changeKnownRecognition(scope,prior,form);setChecked(false);return result;
  },{kind:'idle'});
  const target=recognitionTarget.safeParse(desired),id=recognitionId.safeParse(prior?.id??record);
  const revisionValue=recognitionKnownRevision.safeParse(prior?String(prior.revision):revision);
  const canConfirm=target.success&&choices.includes(target.data)&&id.success&&revisionValue.success&&
    recognitionStateInput.safeParse({state:target.data,expectedRevision:revisionValue.data}).success;
  return <form action={submit} className={styles.form} aria-label={prior?'Review exact recognition change':'Change known recognition without read access'}>
    <fieldset className={styles.form} disabled={!ready||busy||settled(result)}>
      {!prior&&<>
        <p>You cannot read recognition records. Use an independently verified exact record ID and revision. No lookup is made.</p>
        <label>Known recognition ID<input name="record" maxLength={36} required value={record} autoComplete="off"
          onChange={e=>{setRecord(e.target.value);setChecked(false);}}/></label>
        <label>Known revision<input name="expectedRevision" maxLength={1} inputMode="numeric" required value={revision}
          onChange={e=>{setRevision(e.target.value);setChecked(false);}}/></label>
      </>}
      <label>Recognition action<select name="target" value={desired} required onChange={e=>{setDesired(e.target.value);setChecked(false);}}>
        <option value="">Choose an action</option>
        {choices.map(target=><option key={target} value={target}>{operation[target]}</option>)}
      </select></label>
      {target.success&&revisionValue.success&&!canConfirm&&id.success&&<p>Check that the exact current revision matches this action.</p>}
      {canConfirm&&target.success&&id.success&&<>
        <p className={styles.instructions}><strong>Review exactly:</strong> Student {scope.studentId} · Recognition {id.data}
          {' '}· revision {revisionValue.data} · {recognitionStateLabel[expectedState(target.data)]} to {recognitionStateLabel[target.data]}.</p>
        <p>{explanations[target.data]}</p>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
          onChange={e=>setChecked(e.target.checked)}/> I confirm this exact learner record, revision and recognition change.</label>
      </>}
      <button type="submit" className="button primary" disabled={!canConfirm||!checked}>{busy?'Checking…':'Save reviewed recognition change'}</button>
    </fieldset>
    {resultText(result)}
    {settled(result)&&<p><a href={staffRecognitionPath(scope,prior?.id)}>Reload exact recognition workspace</a></p>}
  </form>;
}
