'use client';
import {useActionState,useRef,useState,useSyncExternalStore} from 'react';
import {objectiveList,objectiveWorkspacePath,sameObjectiveText,
  type ObjectiveAction,type ObjectiveContext,type ObjectiveDraft,type ObjectivePointerUpdate,type ObjectivePublished,type ObjectiveScope} from '../../../../lib/curriculum-objective-contracts';
import styles from '../homework/homework.module.css';
import {moveReviewedObjectives,saveReviewedObjectives,withdrawReviewedObjectivePointer,type ObjectiveSave} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
const locked=(result:ObjectiveSave)=>['saved','stale','uncertain'].includes(result.kind);
function feedback(result:ObjectiveSave,scope:ObjectiveScope){
  return <>
    {result.message&&<p role={result.kind==='saved'?'status':'alert'}>{result.message}</p>}
    {result.receipt&&<p className="hint">Workspace revision {result.receipt.revision}.</p>}
    {locked(result)&&<p><a href={objectiveWorkspacePath(scope.schoolId,scope)}>Reload these exact objectives</a></p>}
  </>;
}
function order<T>(rows:T[],index:number,next:number){
  if(next<0||next>=rows.length)return rows;
  const copy=[...rows];[copy[index],copy[next]]=[copy[next],copy[index]];return copy;
}
export function ScopeReviewText({context}:{context:ObjectiveContext}){
  return <>{context.academicYearLabel} · {context.termLabel} · {context.classLabel}{context.section?' · Section '+context.section:''}
    {' '}· {context.subjectCode} · {context.subjectLabel}</>;
}
export function ObjectiveDraftForm({scope,context,prior}:{scope:ObjectiveScope;context:ObjectiveContext;prior:ObjectiveDraft|null}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [rows,setRows]=useState(()=>prior?prior.objectives.map((text,id)=>({id,text})):[{id:0,text:''}]);
  const nextId=useRef(rows.length);
  const [preview,setPreview]=useState<string[]|null>(null);
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<ObjectiveSave,FormData>(async(_prior,form)=>{
    const next=await saveReviewedObjectives(scope,context,prior,{objectives:preview,expectedRevision:prior?.revision??0},form);
    setChecked(false);return next;
  },{kind:'idle'});
  const parsed=objectiveList.safeParse(rows.map(row=>row.text));
  const changed=parsed.success&&(!prior||!sameObjectiveText(parsed.data,prior.objectives));
  return <>
    {!preview&&<fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>Edit ordered curriculum objectives</legend>
      <p>Use 1–12 short objectives, each no more than 240 characters. Keep them about learning goals only.
        Do not enter names, progress notes, contact information, links, or formatting markup.</p>
      {rows.map((row,index)=><fieldset className={styles.form} key={row.id}>
        <legend>Objective {index+1}</legend>
        <label>Objective {index+1} text<input required maxLength={480} value={row.text}
          onChange={event=>setRows(current=>current.map(item=>item.id===row.id?{...item,text:event.target.value}:item))}/></label>
        <div className="pagination">
          <button type="button" className="button secondary" disabled={index===0}
            onClick={()=>setRows(current=>order(current,index,index-1))}>Move objective {index+1} up</button>
          <button type="button" className="button secondary" disabled={index===rows.length-1}
            onClick={()=>setRows(current=>order(current,index,index+1))}>Move objective {index+1} down</button>
          {rows.length>1&&<button type="button" className="button secondary"
            onClick={()=>setRows(current=>current.filter(item=>item.id!==row.id))}>Remove objective {index+1}</button>}
        </div>
      </fieldset>)}
      {rows.length<12&&<button type="button" className="button secondary" onClick={()=>{
        const id=nextId.current++;setRows(current=>[...current,{id,text:''}]);
      }}>Add objective</button>}
      <button type="button" className="button primary" disabled={!changed} onClick={()=>{
        if(parsed.success){setChecked(false);setPreview(parsed.data);}
      }}>Review exact objectives draft</button>
    </fieldset>}
    {preview&&<form action={submit} className={styles.form} aria-label="Save reviewed objectives draft">
      <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
        <legend>Private draft review · Revision {prior?.revision??0}</legend>
        <p><ScopeReviewText context={context}/></p>
        <ol>{preview.map((text,index)=><li key={index}>{text}</li>)}</ol>
        <p>Saving creates a private snapshot. Current published objectives stay unchanged.</p>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" checked={checked} required
          onChange={event=>setChecked(event.target.checked)}/> I confirm this exact scope, ordered learning goals and revision.</label>
        <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':'Save reviewed private objectives draft'}</button>
        <button type="button" className="button secondary" onClick={()=>{setPreview(null);setChecked(false);}}>Back to editing</button>
      </fieldset>
      {feedback(result,scope)}
    </form>}
  </>;
}
export function ObjectivePointerForm({scope,context,draft,snapshot,action}:{scope:ObjectiveScope;context:ObjectiveContext;draft:ObjectiveDraft;
  snapshot:ObjectivePublished;action:ObjectiveAction}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<ObjectiveSave,FormData>(async(_prior,form)=>{
    const next=await moveReviewedObjectives(scope,context,action,draft,snapshot,form);setChecked(false);return next;
  },{kind:'idle'});
  const publish=action==='publish',label=publish?'Publish reviewed objectives':'Withdraw reviewed objectives';
  return <form action={submit} className={styles.form} aria-label={label}>
    <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>{label}</legend>
      <p><ScopeReviewText context={context}/> · Snapshot {snapshot.snapshotId} · Revision {draft.revision}.</p>
      <p>{publish?'These exact saved objectives will be visible only to staff with published-read access in this school. Publishing requires a different staff member from the draft author.':
        'This removes the reviewed snapshot from published view. The private draft remains available to authorized staff.'}
        {' '}It does not schedule teaching, allocate a subject or send a notice.</p>
      <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
        onChange={event=>setChecked(event.target.checked)}/> I confirm this exact snapshot, academic scope and revision.</label>
      <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':label}</button>
    </fieldset>
    {feedback(result,scope)}
  </form>;
}

export function ObjectiveMetadataWithdrawalForm({scope,context,review}:{scope:ObjectiveScope;context:ObjectiveContext;review:ObjectivePointerUpdate}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<ObjectiveSave,FormData>(async(_prior,form)=>{
    const next=await withdrawReviewedObjectivePointer(scope,context,review,form);setChecked(false);return next;
  },{kind:'idle'});
  return <form action={submit} className={styles.form} aria-label="Review metadata-only publication withdrawal">
    <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>Withdraw the current publication</legend>
      <p><ScopeReviewText context={context}/></p>
      <p className={styles.instructions}>Currently published snapshot {review.snapshotId} · Workspace revision {review.expectedRevision}.</p>
      <p>This account cannot read the published text. This action removes the entire current publication for this exact scope.
        It does not remove or publish the newer private draft shown separately. The withdrawn version cannot be restored from this workspace.</p>
      <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
        onChange={event=>setChecked(event.target.checked)}/> I confirm withdrawal of this entire published snapshot without seeing its text.</label>
      <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':'Withdraw current publication without viewing text'}</button>
    </fieldset>
    {feedback(result,scope)}
  </form>;
}
