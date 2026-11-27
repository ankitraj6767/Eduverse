'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {HOMEPAGE_BLOCK_LABELS,homepageCmsPath,sameHomepageBlocks,type HomepageCmsChange,type HomepageSnapshot}
  from '../../../../lib/homepage-cms-contracts';
import {schoolHomepageBlocks,type SchoolHomepageBlock} from '../../../../lib/school-homepage-contracts';
import {SchoolHomepageBlocks} from '../../../schools/school-homepage-blocks';
import styles from '../homework/homework.module.css';
import {saveReviewedHomepage,updateReviewedHomepagePointer,type HomepageCmsSave} from './actions';

type BlockKind=SchoolHomepageBlock['kind'];
type FaqBlock=Extract<SchoolHomepageBlock,{kind:'FAQ'}>;
const choices=['ABOUT','ADMISSIONS','FAQ'] as const;
const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
const locked=(result:HomepageCmsSave)=>['saved','stale','uncertain'].includes(result.kind);
function feedback(result:HomepageCmsSave,school:string){
  return <>
    {result.message&&<p role={result.kind==='saved'?'status':'alert'}>{result.message}</p>}
    {result.receipt&&<p className="hint">Workspace revision {result.receipt.revision}.</p>}
    {locked(result)&&<p><a href={homepageCmsPath(school)}>Reload exact homepage workspace</a></p>}
  </>;
}
function reorder<T>(values:T[],index:number,target:number){
  if(target<0||target>=values.length)return values;
  const next=[...values];[next[index],next[target]]=[next[target],next[index]];
  return next;
}
function newBlock(kind:BlockKind):SchoolHomepageBlock{
  if(kind==='FAQ')return {kind,heading:'',entries:[{question:'',answer:''}]};
  return {kind,heading:'',body:''};
}

export function HomepageDraftForm({school,draft,revision}:{school:string;draft:HomepageSnapshot|null;revision:number}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [blocks,setBlocks]=useState<SchoolHomepageBlock[]>(draft?.blocks??[]);
  const [preview,setPreview]=useState<SchoolHomepageBlock[]|null>(null);
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<HomepageCmsSave,FormData>(async(_prior,form)=>{
    const next=await saveReviewedHomepage(school,draft?.id??null,{blocks:preview,expectedRevision:revision},form);setChecked(false);return next;
  },{kind:'idle'});
  const parsed=schoolHomepageBlocks.safeParse(blocks);
  const changed=parsed.success&&!sameHomepageBlocks(parsed.data,draft?.blocks??[]);
  function update(kind:BlockKind,change:(block:SchoolHomepageBlock)=>SchoolHomepageBlock){
    setBlocks(current=>current.map(block=>block.kind===kind?change(block):block));
  }
  function updateFaq(change:(entries:FaqBlock['entries'])=>FaqBlock['entries']){
    update('FAQ',block=>block.kind==='FAQ'?{...block,entries:change(block.entries)}:block);
  }
  return <>
    {!preview&&<fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>Edit private homepage sections</legend>
      <p>Use one About, one Admissions and one FAQ section at most. Use short plain text only.
        Do not enter links, email addresses, markup, contact information or sensitive personal details.</p>
      {blocks.map((block,index)=><fieldset key={block.kind} className={styles.form}>
        <legend>{HOMEPAGE_BLOCK_LABELS[block.kind]} · position {index+1}</legend>
        <label>{HOMEPAGE_BLOCK_LABELS[block.kind]} heading<input maxLength={100} value={block.heading} required
          onChange={e=>update(block.kind,row=>({...row,heading:e.target.value}))}/></label>
        {block.kind==='FAQ'?<>
          {block.entries.map((entry,position)=><fieldset key={position} className={styles.form}>
            <legend>FAQ item {position+1}</legend>
            <label>Question {position+1}<input maxLength={120} required value={entry.question}
              onChange={e=>updateFaq(entries=>entries.map((item,i)=>i===position?{...item,question:e.target.value}:item))}/></label>
            <label>Answer {position+1}<input maxLength={400} required value={entry.answer}
              onChange={e=>updateFaq(entries=>entries.map((item,i)=>i===position?{...item,answer:e.target.value}:item))}/></label>
            <div className="pagination" aria-label={'Reorder FAQ item '+(position+1)}>
              <button type="button" className="button secondary" disabled={position===0}
                onClick={()=>updateFaq(entries=>reorder(entries,position,position-1))}>Move question {position+1} up</button>
              <button type="button" className="button secondary" disabled={position===block.entries.length-1}
                onClick={()=>updateFaq(entries=>reorder(entries,position,position+1))}>Move question {position+1} down</button>
              {block.entries.length>1&&<button type="button" className="button secondary"
                onClick={()=>updateFaq(entries=>entries.filter((_,i)=>i!==position))}>Remove question {position+1}</button>}
            </div>
          </fieldset>)}
          {block.entries.length<6&&<button className="button secondary" type="button"
            onClick={()=>updateFaq(entries=>[...entries,{question:'',answer:''}])}>Add FAQ item</button>}
        </>:
          <label>{HOMEPAGE_BLOCK_LABELS[block.kind]} text<input maxLength={600} value={block.body} required
            onChange={e=>update(block.kind,row=>row.kind!=='FAQ'?{...row,body:e.target.value}:row)}/></label>}
        <div className="pagination" aria-label={'Arrange '+HOMEPAGE_BLOCK_LABELS[block.kind]+' section'}>
          <button type="button" className="button secondary" disabled={index===0}
            onClick={()=>setBlocks(current=>reorder(current,index,index-1))}>Move {HOMEPAGE_BLOCK_LABELS[block.kind]} up</button>
          <button type="button" className="button secondary" disabled={index===blocks.length-1}
            onClick={()=>setBlocks(current=>reorder(current,index,index+1))}>Move {HOMEPAGE_BLOCK_LABELS[block.kind]} down</button>
          <button type="button" className="button secondary"
            onClick={()=>setBlocks(current=>current.filter(item=>item.kind!==block.kind))}>Remove {HOMEPAGE_BLOCK_LABELS[block.kind]} section</button>
        </div>
      </fieldset>)}
      <div className="pagination" aria-label="Add homepage section">
        {choices.filter(kind=>!blocks.some(block=>block.kind===kind)).map(kind=><button key={kind} type="button" className="button secondary"
          onClick={()=>setBlocks(current=>[...current,newBlock(kind)])}>Add {HOMEPAGE_BLOCK_LABELS[kind]} section</button>)}
      </div>
      {!parsed.success&&<p className="hint">Complete each displayed section using valid plain text. Each FAQ needs a question and answer for every item.</p>}
      <button type="button" className="button primary" disabled={!changed} onClick={()=>{
        if(parsed.success){setChecked(false);setPreview(parsed.data);}
      }}>Preview draft changes</button>
    </fieldset>}
    {preview&&<form action={submit} className={styles.form} aria-label="Save reviewed homepage draft">
      <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
        <legend>Private draft preview · Workspace revision {revision}</legend>
        <p>This preview is visible only in the staff workspace. Saving does not make it public.</p>
        {preview.length?<SchoolHomepageBlocks blocks={preview} preview/>:
          <p>This saves an empty private draft. It cannot be published and does not remove existing public content.</p>}
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
          onChange={e=>setChecked(e.target.checked)}/> I reviewed these exact sections and their order.</label>
        <button className="button primary" type="submit" disabled={!checked}>{busy?'Checking…':'Save reviewed private draft'}</button>
        <button type="button" className="button secondary" onClick={()=>{setChecked(false);setPreview(null);}}>Back to editing</button>
      </fieldset>
      {feedback(result,school)}
    </form>}
  </>;
}

export function HomepagePointerForm({school,snapshot,revision,change}:{school:string;snapshot:HomepageSnapshot;revision:number;change:HomepageCmsChange}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<HomepageCmsSave,FormData>(async(_prior,form)=>{
    const next=await updateReviewedHomepagePointer(school,change,{snapshotId:snapshot.id,expectedRevision:revision},form);setChecked(false);return next;
  },{kind:'idle'});
  const publish=change==='publish',label=publish?'Publish reviewed homepage sections':'Withdraw reviewed public sections';
  return <form action={submit} className={styles.form} aria-label={label}>
    <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      <legend>{label}</legend>
      <p className={styles.instructions}>Reviewed snapshot {snapshot.id} · Workspace revision {revision}.</p>
      <p>{publish?'These exact sections will become visible to anyone who can open the public school page, replacing earlier custom sections. This does not change branding or admissions configuration.':
        'These exact custom sections will no longer appear on the public school page. The base school page, branding and private draft are not changed.'}</p>
      <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
        onChange={e=>setChecked(e.target.checked)}/> I confirm this exact snapshot, revision and {publish?'public publication':'withdrawal from public view'}.</label>
      <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':label}</button>
    </fieldset>
    {feedback(result,school)}
  </form>;
}
