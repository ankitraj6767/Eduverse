'use client';

import {useActionState,useState,useSyncExternalStore} from 'react';
import {academicProgramsEditContent,samePrograms,type AcademicProgramsBlock,type AcademicProgramsContent}
  from '../../../../../lib/academic-programs-draft-contracts';
import {saveReviewedProgramsDraft,type ProgramsDraftResult} from '../actions';

const names={PROGRAMS:'Programs',OVERVIEW:'Overview',LEARNING_APPROACH:'Learning approach'} as const;
const optional=['OVERVIEW','LEARNING_APPROACH'] as const;
const empty:AcademicProgramsContent={title:'',blocks:[{kind:'PROGRAMS',heading:'',items:[{title:'',summary:''}]}]};
const subscribe=()=>()=>{};
const yes=()=>true,no=()=>false;
const locked=(result:ProgramsDraftResult)=>result.kind==='saved'||result.kind==='reload'||result.kind==='uncertain';

function moved<T>(list:T[],index:number,offset:number){
  const next=index+offset;
  if(next<0||next>=list.length)return list;
  const values=[...list];
  [values[index],values[next]]=[values[next],values[index]];
  return values;
}

export function ProgramsDraftEditor({school,saved,ticket,readUrl}:{
  school:string;saved:{revision:number;draft:AcademicProgramsContent|null};ticket:string;readUrl:string;
}){
  const [content,setContent]=useState<AcademicProgramsContent>(saved.draft??empty);
  const [review,setReview]=useState<AcademicProgramsContent|null>(null);
  const [problem,setProblem]=useState('');
  const [result,save,pending]=useActionState<ProgramsDraftResult,FormData>(async(previous,fields)=>{
    if(locked(previous)||!review||fields.get('confirm')!=='yes')return previous;
    try{
      return await saveReviewedProgramsDraft(school,ticket,review,true);
    }catch(cause){
      if(!(cause instanceof TypeError))throw cause;
      return {kind:'uncertain',message:'We couldn’t confirm the save. Open the saved draft to check it. This edit was not retried.'};
    }
  },{kind:'idle'});
  const ready=useSyncExternalStore(subscribe,yes,no);
  const frozen=!ready||pending||locked(result);
  const updateBlock=(index:number,block:AcademicProgramsBlock)=>setContent(current=>({...current,
    blocks:current.blocks.map((value,i)=>i===index?block:value)}));
  const updateBlocks=(fn:(blocks:AcademicProgramsBlock[])=>AcademicProgramsBlock[])=>setContent(current=>({...current,blocks:fn(current.blocks)}));
  function reviewContent(){
    const clean=academicProgramsEditContent.safeParse(content);
    if(!clean.success){setProblem('Check the required fields, distinct program names and length limits.');return;}
    if(samePrograms(clean.data,saved.draft)){setProblem('Nothing has changed from the saved draft.');return;}
    setProblem('');
    setReview(clean.data);
  }
  return <section className="panel" aria-labelledby="programs-private-editor">
    <h2 id="programs-private-editor">Private draft editor</h2>
    <p>Based on saved revision {saved.revision}. Use single-line plain text without contact details or links.</p>
    {!review&&<fieldset disabled={frozen} className="academic-fields">
      <legend>Draft content</legend>
      <label>Draft title<input value={content.title} maxLength={200} onChange={event=>setContent({...content,title:event.target.value})} /></label>
      {content.blocks.map((block,index)=><fieldset key={block.kind}>
        <legend>{index+1}. {names[block.kind]}</legend>
        <label>{names[block.kind]} heading<input value={block.heading} maxLength={200}
          onChange={event=>updateBlock(index,{...block,heading:event.target.value})} /></label>
        {block.kind==='PROGRAMS'?<>
          {block.items.map((item,itemIndex)=><fieldset key={itemIndex}>
            <legend>Program {itemIndex+1}</legend>
            <label>Program {itemIndex+1} name<input value={item.title} maxLength={200} onChange={event=>updateBlock(index,{...block,
              items:block.items.map((entry,i)=>i===itemIndex?{...entry,title:event.target.value}:entry)})} /></label>
            <label>Program {itemIndex+1} summary<input value={item.summary} maxLength={500} onChange={event=>updateBlock(index,{...block,
              items:block.items.map((entry,i)=>i===itemIndex?{...entry,summary:event.target.value}:entry)})} /></label>
            <button type="button" disabled={itemIndex===0} onClick={()=>updateBlock(index,{...block,items:moved(block.items,itemIndex,-1)})}>Move program {itemIndex+1} up</button>
            <button type="button" disabled={itemIndex===block.items.length-1} onClick={()=>updateBlock(index,{...block,items:moved(block.items,itemIndex,1)})}>Move program {itemIndex+1} down</button>
            <button type="button" disabled={block.items.length===1} onClick={()=>updateBlock(index,{...block,items:block.items.filter((_,i)=>i!==itemIndex)})}>Remove program {itemIndex+1}</button>
          </fieldset>)}
          {block.items.length<6&&<button type="button" onClick={()=>updateBlock(index,{...block,items:[...block.items,{title:'',summary:''}]})}>Add program</button>}
        </>:<>
          <label>{names[block.kind]} text<input value={block.body} maxLength={960} onChange={event=>updateBlock(index,{...block,body:event.target.value})} /></label>
          <button type="button" onClick={()=>updateBlocks(blocks=>blocks.filter(item=>item.kind!==block.kind))}>Remove {names[block.kind]}</button>
        </>}
        <button type="button" disabled={index===0} onClick={()=>updateBlocks(blocks=>moved(blocks,index,-1))}>Move {names[block.kind]} up</button>
        <button type="button" disabled={index===content.blocks.length-1} onClick={()=>updateBlocks(blocks=>moved(blocks,index,1))}>Move {names[block.kind]} down</button>
      </fieldset>)}
      {optional.filter(kind=>!content.blocks.some(block=>block.kind===kind)).map(kind=><button key={kind} type="button"
        onClick={()=>updateBlocks(blocks=>[...blocks,{kind,heading:'',body:''}])}>Add {names[kind]}</button>)}
      <button type="button" className="button primary" onClick={reviewContent}>Review private draft</button>
    </fieldset>}
    {problem&&<p role="alert">{problem}</p>}
    {review&&<>
      <h3>Reviewed draft text</h3>
      <p><strong>{review.title}</strong></p>
      <ol>{review.blocks.map(block=><li key={block.kind}>
        <p><strong>{names[block.kind]}: {block.heading}</strong></p>
        {block.kind==='PROGRAMS'?<ol>{block.items.map(item=><li key={item.title}>{item.title}: {item.summary}</li>)}</ol>:<p>{block.body}</p>}
      </li>)}</ol>
      {!locked(result)&&<form action={save} aria-label="Confirm private draft save">
        <fieldset disabled={frozen} key={result.kind}>
          <legend>Confirm this exact draft</legend>
          <label><input type="checkbox" name="confirm" value="yes" required /> Save this order and text as a new private revision</label>
          <button type="submit" className="button primary">{pending?'Saving…':'Save private draft'}</button>
          <button type="button" onClick={()=>setReview(null)}>Back to editing</button>
        </fieldset>
      </form>}
    </>}
    {result.kind==='saved'&&<p role="status">Private draft revision {result.revision} saved. Nothing was published.</p>}
    {result.kind!=='idle'&&result.kind!=='saved'&&<p role="alert">{result.message}</p>}
    {locked(result)&&<>
      <p>Keep this tab open to compare or copy your reviewed text before making another edit.</p>
      <a href={readUrl} target="_blank" rel="noopener noreferrer">Open saved draft in a new tab</a>
    </>}
  </section>;
}
