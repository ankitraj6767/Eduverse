'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {projectOrderedSubjects,sameOrderedSubjects,subjectGroupCodeInput,subjectGroupEdit,subjectGroupLabel,subjectGroupPath,
  type SubjectGroupCatalogItem,type SubjectGroupDetail,type SubjectGroupYearScope}
  from '../../../../lib/subject-group-contracts';
import type {academicYearSchema} from '../../../../lib/contracts';
import styles from '../homework/homework.module.css';
import {retireReviewedSubjectGroup,saveReviewedSubjectGroup,type SubjectGroupSave} from './actions';

type Year=ReturnType<typeof academicYearSchema.parse>;
const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
const locked=(result:SubjectGroupSave)=>['saved','stale','uncertain'].includes(result.kind);
function move<T>(rows:T[],from:number,to:number){
  if(to<0||to>=rows.length)return rows;
  const copy=[...rows];[copy[from],copy[to]]=[copy[to],copy[from]];return copy;
}
function outcome(result:SubjectGroupSave,scope:SubjectGroupYearScope,code?:string){
  return <>
    {result.message&&<p role={result.kind==='saved'?'status':'alert'}>{result.message}</p>}
    {result.receipt&&<p className="hint">{result.receipt.code} · {result.receipt.state==='ACTIVE'?'Active':'Retired'} · Revision {result.receipt.revision}.</p>}
    {locked(result)&&<p><a href={subjectGroupPath(scope.schoolId,scope.yearId,result.receipt?.code??code)}>Check the current subject group</a></p>}
  </>;
}

export function SubjectGroupEditor({scope,year,catalog,prior}:{scope:SubjectGroupYearScope;year:Year;catalog:SubjectGroupCatalogItem[];
  prior:SubjectGroupDetail|null}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [code,setCode]=useState(prior?.code??'');
  const [label,setLabel]=useState(prior?.label??'');
  const [ids,setIds]=useState(prior?.subjects.map(row=>row.id)??[]);
  const [choice,setChoice]=useState('');
  const [preview,setPreview]=useState(false);
  const [checked,setChecked]=useState(false);
  const parsedCode=subjectGroupCodeInput.safeParse(code),parsedLabel=subjectGroupLabel.safeParse(label);
  const selected=projectOrderedSubjects(catalog,ids);
  const [result,submit,busy]=useActionState<SubjectGroupSave,FormData>(async(_prior,form)=>{
    const next=await saveReviewedSubjectGroup({...scope,groupCode:parsedCode.data},year,prior,selected,form);
    setChecked(false);return next;
  },{kind:'idle'});
  const input=subjectGroupEdit.safeParse({expectedRevision:prior?.revision??0,label,subjectIds:ids});
  const changed=parsedCode.success&&input.success&&!!selected&&
    (!prior||prior.label!==input.data.label||!sameOrderedSubjects(prior.subjects.map(row=>row.id),ids));
  const available=catalog.filter(row=>!ids.includes(row.id));
  return <>
    {!preview&&<fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>{prior?'Edit exact subject group':'Select an ordered subject group'}</legend>
      <p>Choose up to 16 subjects from the catalog for {year.label}. A group is a private catalog list, not a teaching or enrollment assignment.</p>
      {!prior?<label>Group code<input maxLength={24} autoComplete="off" required value={code} onChange={event=>setCode(event.target.value)}/></label>:
        <p>Group code {prior.code} cannot be changed.</p>}
      <label>Group label<input maxLength={160} required value={label} onChange={event=>setLabel(event.target.value)}/></label>
      {ids.length>0&&<ol>{ids.map((id,index)=>{
        const row=catalog.find(subject=>subject.id===id);
        return <li key={id}>
          <p>{row?row.code+' · '+row.label:'Previously selected catalog subject is unavailable'}</p>
          <div className="pagination">
            <button type="button" className="button secondary" disabled={index===0}
              onClick={()=>setIds(current=>move(current,index,index-1))}>Move subject {index+1} up</button>
            <button type="button" className="button secondary" disabled={index===ids.length-1}
              onClick={()=>setIds(current=>move(current,index,index+1))}>Move subject {index+1} down</button>
            <button type="button" className="button secondary" onClick={()=>setIds(current=>current.filter(item=>item!==id))}>Remove subject {index+1}</button>
          </div>
        </li>;
      })}</ol>}
      {ids.length<16&&available.length>0&&<>
        <label>Available same-year subject<select value={choice} onChange={event=>setChoice(event.target.value)}>
          <option value="">Choose a catalog subject</option>
          {available.map(row=><option value={row.id} key={row.id}>{row.code} · {row.label}</option>)}
        </select></label>
        <button type="button" className="button secondary" disabled={!available.some(row=>row.id===choice)}
          onClick={()=>{
            if(available.some(row=>row.id===choice)){setIds(current=>[...current,choice]);setChoice('');}
          }}>Add selected subject</button>
      </>}
      <p className="hint">Group codes are stored in uppercase. Use a short catalog label, not personal details or notes.</p>
      {!selected&&<p role="alert">A selected subject could not be verified in this year’s catalog. Review the available list before saving.</p>}
      <button type="button" className="button primary" disabled={!changed}
        onClick={()=>{setChecked(false);setPreview(true);}}>Review exact subject group</button>
    </fieldset>}
    {preview&&parsedCode.success&&parsedLabel.success&&selected&&<form action={submit} className={styles.form} aria-label="Save reviewed subject group">
      <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
        <legend>Review exact group and order</legend>
        <input name="label" type="hidden" value={parsedLabel.data}/>
        <p className={styles.instructions}>{year.label} · {parsedCode.data} · {parsedLabel.data} · Revision {prior?.revision??0}.</p>
        <ol>{selected.map(row=><li key={row.id}>{row.code} · {row.label}</li>)}</ol>
        <p>This order is saved to the group only. Subjects, schedules and enrollment are unchanged.</p>
        <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
          onChange={event=>setChecked(event.target.checked)}/> I confirm this exact school year, group code and ordered subject list.</label>
        <button className="button primary" type="submit" disabled={!checked}>{busy?'Checking…':'Save reviewed subject group'}</button>
        <button type="button" className="button secondary" onClick={()=>{setPreview(false);setChecked(false);}}>Back to editing</button>
      </fieldset>
      {outcome(result,scope,prior?.code)}
    </form>}
  </>;
}
export function SubjectGroupRetirement({scope,year,prior}:{scope:SubjectGroupYearScope;year:Year;prior:SubjectGroupDetail}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<SubjectGroupSave,FormData>(async(_prior,form)=>{
    const next=await retireReviewedSubjectGroup({...scope,groupCode:prior.code},year,prior,form);
    setChecked(false);return next;
  },{kind:'idle'});
  return <form action={submit} className={styles.form} aria-label="Review permanent subject group retirement">
    <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>Retire the reviewed group</legend>
      <p>{year.label} · {prior.code} · {prior.label} · Revision {prior.revision}.</p>
      <p>Retirement is permanent. The ordered group remains visible in this year, but the code cannot be edited or reused. Subjects and schedules are unchanged.</p>
      <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
        onChange={event=>setChecked(event.target.checked)}/> I confirm irreversible retirement of this exact group revision.</label>
      <button className="button primary" type="submit" disabled={!checked}>{busy?'Checking…':'Retire this reviewed group permanently'}</button>
    </fieldset>
    {outcome(result,scope,prior.code)}
  </form>;
}
