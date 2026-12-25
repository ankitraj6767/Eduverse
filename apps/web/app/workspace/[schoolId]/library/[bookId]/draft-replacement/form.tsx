'use client';
import {useEffect,useRef,useState,useSyncExternalStore} from 'react';
import {canonicalIsbn} from '../../../../../../lib/staff-library-contracts';
import {draftTitle,replacementSelection,type ReplacementScope,type ReplacementReview,type DraftTitle,type ReplacementPrepared,type ReplacementOutcome} from '../../../../../../lib/library-draft-replacement-contracts';
import {prepareReplacement,confirmReplacement} from './actions';
const subscribe=()=>()=>{},hydrated=()=>true,server=()=>false;
function Title({value}:{value:DraftTitle}){
  return <dl><dt>Title</dt><dd>{value.title}</dd><dt>Author</dt><dd>{value.author??'Not recorded'}</dd><dt>ISBN</dt><dd>{value.isbn??'Not recorded'}</dd></dl>;
}
export function ReplacementForm({scope,review}:{scope:ReplacementScope;review:ReplacementReview}){
  const ready=useSyncExternalStore(subscribe,hydrated,server);
  const [title,setTitle]=useState(''),[author,setAuthor]=useState(''),[isbn,setIsbn]=useState(''),[without,setWithout]=useState(false);
  const [prepared,setPrepared]=useState<ReplacementPrepared>(),[outcome,setOutcome]=useState<ReplacementOutcome>();
  const [busy,setBusy]=useState(false),[confirmed,setConfirmed]=useState(false),running=useRef(false),attempted=useRef(false),generation=useRef(0);
  useEffect(()=>()=>{generation.current++;},[]);
  const canonical=without?null:canonicalIsbn(isbn);
  const target=draftTitle.safeParse({title:title.trim(),author:author.trim()||null,isbn:without?null:canonical??undefined});
  const selection=target.success?replacementSelection.safeParse({review,target:target.data}):null;
  const locked=!ready||busy||!!prepared||!!outcome||attempted.current;
  async function prepare(){
    if(locked||running.current||!selection?.success)return;
    running.current=true;setBusy(true);const fence=generation.current;
    try{const value=await prepareReplacement({scope,selection:selection.data});if(fence===generation.current)setPrepared(value);}
    catch{if(fence===generation.current)setPrepared({kind:'unavailable'});}
    finally{running.current=false;if(fence===generation.current)setBusy(false);}
  }
  async function confirm(){
    if(!ready||running.current||attempted.current||!confirmed||prepared?.kind!=='review')return;
    running.current=true;attempted.current=true;setBusy(true);const fence=generation.current,ticket=prepared.ticket;
    setPrepared(undefined);
    try{const result=await confirmReplacement({scope,ticket,confirmed:true});if(fence===generation.current)setOutcome(result);}
    catch{if(fence===generation.current)setOutcome({kind:'uncertain'});}
    finally{running.current=false;if(fence===generation.current)setBusy(false);}
  }
  const back='/workspace/'+scope.school+'/library/'+scope.book;
  return <section className="panel" aria-label="Exact private draft replacement">
    {!outcome&&!attempted.current&&(!prepared||prepared.kind==='review')&&<><h2>Reviewed original draft</h2><p>Revision zero. Eligibility is checked again before confirmation.</p><Title value={review.original}/></>}
    {!prepared&&!outcome&&!attempted.current&&<>
      <fieldset className="academic-fields" disabled={locked}>
        <legend>Explicit replacement metadata</legend>
        <label>New title<input value={title} maxLength={180} onChange={event=>setTitle(event.target.value)} required/></label>
        <label>New author (optional)<input value={author} maxLength={160} onChange={event=>setAuthor(event.target.value)}/></label>
        <label className="role-checkbox"><input type="checkbox" checked={without} onChange={event=>{setWithout(event.target.checked);setIsbn('');}}/>Record the replacement without an ISBN</label>
        {!without&&<label>Different valid ISBN<input value={isbn} maxLength={24} onChange={event=>setIsbn(event.target.value)} required/></label>}
      </fieldset>
      <p>The original nonempty ISBN remains reserved even after archival. Choose a different unused valid ISBN or explicitly choose no ISBN.</p>
      <button className="button secondary" type="button" disabled={locked||!selection?.success} onClick={()=>void prepare()}>Review exact replacement</button>
    </>}
    {prepared?.kind==='review'&&<>
      <h2>Exact proposed new private draft</h2><Title value={prepared.selection.target}/>
      <p>The original title record is permanently archived with its existing metadata; the replacement starts as draft revision zero.</p>
      <label className="role-checkbox"><input type="checkbox" checked={confirmed} disabled={!ready||busy} onChange={event=>setConfirmed(event.target.checked)}/>I confirm archiving this exact original and creating this exact new private draft.</label>
      <button className="button" type="button" disabled={!ready||busy||!confirmed} onClick={()=>void confirm()}>Confirm reviewed replacement</button>
    </>}
    {busy&&<p role="status">Checking the exact reviewed draft. No automatic retry.</p>}
    {outcome?.kind==='recorded'?<div role="status"><p className="success">Exact replacement recorded. Original archived at revision one; new private draft at revision zero.</p><Title value={outcome.receipt.replacement}/>
      <a className="button secondary" href={'/workspace/'+scope.school+'/library/'+outcome.receipt.replacementId}>Open exact new draft</a></div>:
      (outcome||prepared&&prepared.kind!=='review')&&<p role="alert">The exact review or replacement is unavailable, stale, or unconfirmed. Do not resubmit or infer a replacement. Check only the original record.</p>}
    <p><a className="button secondary" href={back}>Return to exact original book</a></p>
  </section>;
}
