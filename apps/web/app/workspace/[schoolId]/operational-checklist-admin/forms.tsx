'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {checklistAdminCodes,checklistAdminKnownRevision,checklistAdminPath,checklistDailyPath,sameChecklistCodes,type ChecklistAdminCode,
  type ChecklistAdminDayScope,type ChecklistAdminKind,type ChecklistAdminViewDay,type ChecklistAdminViewTemplate}
  from '../../../../lib/operational-checklist-admin-contracts';
import {checklistCodeLabels,checklistKindLabels,operationalChecklistCode,operationalChecklistKind} from '../../../../lib/operational-checklist-day-contracts';
import styles from '../homework/homework.module.css';
import {closeReviewedChecklist,configureReviewedChecklist,retireReviewedChecklist,type ChecklistAdminSave} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
const locked=(result:ChecklistAdminSave)=>['saved','stale','uncertain'].includes(result.kind);
function message(result:ChecklistAdminSave){
  return <>
    {result.message&&<p role={result.kind==='saved'?'status':'alert'}>{result.message}</p>}
    {result.receipt&&<p className="hint">Receipt {result.receipt.id} · Revision {result.receipt.revision}.</p>}
  </>;
}
function move<T>(rows:T[],from:number,to:number){
  if(to<0||to>=rows.length)return rows;
  const next=[...rows];[next[from],next[to]]=[next[to],next[from]];return next;
}

export function ChecklistTemplateEditor({school,prior,allowedKinds,canRead}:{school:string;prior:ChecklistAdminViewTemplate|null;
  allowedKinds:ChecklistAdminKind[];canRead:boolean}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [kind,setKind]=useState(prior?.kind??'');
  const [revision,setRevision]=useState(prior?String(prior.revision):canRead?'0':'');
  const [items,setItems]=useState<ChecklistAdminCode[]>(prior?.itemCodes??[]);
  const [available,setAvailable]=useState('');
  const [preview,setPreview]=useState(false);
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<ChecklistAdminSave,FormData>(async(_prior,form)=>{
    const next=await configureReviewedChecklist({school,kind},prior,items,form);setChecked(false);return next;
  },{kind:'idle'});
  const next=operationalChecklistCode.safeParse(available),reviewKind=operationalChecklistKind.safeParse(kind);
  const valid=reviewKind.success&&allowedKinds.includes(reviewKind.data)&&checklistAdminCodes.safeParse(items).success&&
    checklistAdminKnownRevision.safeParse(revision).success&&(!prior||!sameChecklistCodes(items,prior.itemCodes));
  return <>
    {!preview&&<fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>Choose fixed routine and ordered items</legend>
      {!prior&&<label>Routine kind<select value={kind} required onChange={e=>setKind(e.target.value)}>
        <option value="">Choose a fixed routine type</option>
        {allowedKinds.map(value=><option key={value} value={value}>{checklistKindLabels[value]}</option>)}
      </select></label>}
      {!canRead&&<label>Known template revision<input value={revision} required maxLength={16} inputMode="numeric"
        onChange={e=>setRevision(e.target.value)}/></label>}
      {!canRead&&<p>This account can configure but cannot read templates. Use revision 0 only for a known new routine. Otherwise use an independently verified current revision.</p>}
      {prior&&<p>{checklistKindLabels[prior.kind]} · current template version {prior.version} · revision {prior.revision}.</p>}
      <ol>{items.map((code,index)=><li key={code}>
        <p>{checklistCodeLabels[code]}</p>
        <div className="pagination">
          <button type="button" className="button secondary" disabled={index===0}
            onClick={()=>setItems(current=>move(current,index,index-1))}>Move item {index+1} up</button>
          <button type="button" className="button secondary" disabled={index===items.length-1}
            onClick={()=>setItems(current=>move(current,index,index+1))}>Move item {index+1} down</button>
          <button type="button" className="button secondary" onClick={()=>setItems(current=>current.filter(row=>row!==code))}>Remove item {index+1}</button>
        </div>
      </li>)}</ol>
      {items.length<12&&<>
        <label>Available routine item<select value={available} onChange={e=>setAvailable(e.target.value)}>
          <option value="">Choose a fixed item</option>
          {operationalChecklistCode.options.filter(code=>!items.includes(code)).map(code=><option key={code} value={code}>{checklistCodeLabels[code]}</option>)}
        </select></label>
        <button type="button" className="button secondary" disabled={!next.success||items.includes(next.data)}
          onClick={()=>{if(next.success&&!items.includes(next.data)){setItems(current=>[...current,next.data]);setAvailable('');}}}>Add selected item</button>
      </>}
      <button type="button" className="button primary" disabled={!valid}
        onClick={()=>{setPreview(true);setChecked(false);}}>Review exact template</button>
    </fieldset>}
    {preview&&reviewKind.success&&<form action={submit} className={styles.form} aria-label="Save reviewed routine template">
      <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
        <legend>Review {checklistKindLabels[reviewKind.data]} · revision {revision}</legend>
        <input name="expectedRevision" type="hidden" value={revision}/>
        <ol>{items.map(code=><li key={code}>{checklistCodeLabels[code]}</li>)}</ol>
        <p>The displayed fixed order becomes the next template version if changed. Already opened daily checklists are never rewritten.</p>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
          onChange={e=>setChecked(e.target.checked)}/> I confirm this exact routine type, current revision and new ordered item list.</label>
        <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':'Save reviewed routine template'}</button>
        <button type="button" className="button secondary" onClick={()=>{setPreview(false);setChecked(false);}}>Back to editing</button>
      </fieldset>
      {message(result)}
      {locked(result)&&<p><a href={checklistAdminPath(school)}>Reload checklist administration</a></p>}
    </form>}
  </>;
}

export function ChecklistRetireForm({school,prior}:{school:string;prior:ChecklistAdminViewTemplate}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<ChecklistAdminSave,FormData>(async(_prior,form)=>{
    const next=await retireReviewedChecklist({school,kind:prior.kind},prior,form);setChecked(false);return next;
  },{kind:'idle'});
  return <form action={submit} className={styles.form} aria-label={'Review retirement of '+checklistKindLabels[prior.kind]}>
    <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>Review template retirement</legend>
      <p>{checklistKindLabels[prior.kind]} · template version {prior.version} · revision {prior.revision}.</p>
      <p>Retirement is permanent. No new days can start for this routine; prior manifests and opened days stay unchanged.</p>
      <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
        onChange={e=>setChecked(e.target.checked)}/> I confirm retirement of this exact routine and current version.</label>
      <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':'Retire reviewed template permanently'}</button>
    </fieldset>
    {message(result)}
    {locked(result)&&<p><a href={checklistAdminPath(school)}>Reload checklist administration</a></p>}
  </form>;
}

export function ChecklistCloseForm({scope,day}:{scope:ChecklistAdminDayScope;day:ChecklistAdminViewDay}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<ChecklistAdminSave,FormData>(async(prior,form)=>{
    if(locked(prior))return prior;
    let next:ChecklistAdminSave;
    try {
      next=await closeReviewedChecklist(scope,day,form);
    } catch(cause) {
      if(!(cause instanceof TypeError||cause instanceof DOMException&&['AbortError','TimeoutError'].includes(cause.name)))throw cause;
      next={kind:'uncertain',message:'We couldn’t confirm closure. Check this exact school day; no retry was made.'};
    }
    setChecked(false);
    return next;
  },{kind:'idle'});
  return <form action={submit} className={styles.form} aria-label="Review terminal checklist closure">
    <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>Review exact checklist closure</legend>
      <p>{checklistKindLabels[day.kind]} · {day.day} · frozen template version {day.templateVersion} · revision {day.revision}.</p>
      <p>Closing stops checklist changes permanently. Routine completion is not safety certification. No notice is sent.</p>
      <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" checked={checked} required
        onChange={e=>setChecked(e.target.checked)}/> I reviewed every checked item in this exact dated version and confirm permanent closure.</label>
      <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':'Close reviewed checklist permanently'}</button>
    </fieldset>
    {message(result)}
    {locked(result)&&<p><a href={checklistDailyPath(scope.school,scope)}>Reload this exact daily checklist</a></p>}
  </form>;
}
