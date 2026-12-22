'use client';
import {useRef,useState,useSyncExternalStore} from 'react';
import type {Scope,Mode,DraftView,PublicationView,Selection,Outcome,Action} from '../../../../../../lib/custom-page-private-contracts';
import {CustomPublicPageRenderer} from '../../../../../../lib/custom-public-page-renderer';
import {preparePageDraft,preparePagePublication,confirmPageSelection,checkKnownPagePublication} from './actions';
const subscribe=()=>()=>{},hydrated=()=>true,server=()=>false;
type Prepared={selection:Selection;ticket:string};
function Result({result}:{result:Outcome}){
  if(result.kind==='recorded')return <p role="status">Recorded historical {result.receipt.recordedAction.toLowerCase()} event {result.receipt.eventId}, publication revision {result.receipt.recordedPublicationRevision}, draft revision {result.receipt.recordedDraftRevision}. Not proof of current public visibility.</p>;
  if(result.kind==='saved')return <p role="status">Exact draft read back at revision {result.draft.revision}. No publication was performed.</p>;
  return <p role="alert">The result is unavailable, stale or unconfirmed. Do not repeat the mutation. Reload the exact draft or check the recorded publication event only.</p>;
}
export function CustomPagePrivateForm({scope,mode,verifiedSchoolSlug,initial}:{scope:Scope;mode:Mode;verifiedSchoolSlug:string;initial:DraftView|PublicationView}){
  const ready=useSyncExternalStore(subscribe,hydrated,server),running=useRef(false),attempted=useRef(false);
  const [busy,setBusy]=useState(false),[selected,setSelected]=useState<Prepared>(),[confirmed,setConfirmed]=useState(false),[result,setResult]=useState<Outcome>();
  const draft='revision' in initial&&mode==='draft'?initial:null;
  const publication='publicationRevision' in initial&&mode==='review'?initial:null;
  const [raw,setRaw]=useState(draft?.document?JSON.stringify(draft.document,null,2):'');
  async function prepare(action?:Action){
    if(!ready||running.current||attempted.current)return;
    running.current=true;setBusy(true);setConfirmed(false);setResult(undefined);setSelected(undefined);
    try{
      const next=draft?await preparePageDraft({scope,expectedRevision:draft.revision,raw}):publication&&action?await preparePagePublication({scope,action}):{kind:'unavailable' as const};
      if(next.kind==='ready')setSelected(next);else setResult({kind:'unavailable'});
    }catch{setResult({kind:'unavailable'});}finally{running.current=false;setBusy(false);}
  }
  async function confirm(){
    if(!ready||running.current||attempted.current||!selected||!confirmed)return;
    running.current=true;attempted.current=true;setBusy(true);setConfirmed(false);
    try{setResult(await confirmPageSelection({scope,mode,ticket:selected.ticket,confirmed:true}));}
    catch{setResult({kind:'unknown'});}finally{running.current=false;setBusy(false);}
  }
  async function checkSelected(){
    if(!ready||running.current||!selected||selected.selection.mode!=='review')return;
    const r=selected.selection.review;running.current=true;setBusy(true);
    try{setResult(await checkKnownPagePublication({scope,action:r.action,eventId:r.eventId,expectedPublicationRevision:r.expectedPublicationRevision,expectedDraftRevision:r.expectedDraftRevision}));}
    catch{setResult({kind:'unknown'});}finally{running.current=false;setBusy(false);}
  }
  return <>
    {draft&&!selected&&<section className="panel"><h2>Exact typed draft revision {draft.revision}</h2>
      <p>Use the closed version 1 JSON model: title, blocks with HERO, TEXT, FAQ or SCHOOL_LINK. Plain text only. Do not include personal information.</p>
      <form method="post" onSubmit={e=>{e.preventDefault();void prepare();}}><label>Typed draft document
        <textarea value={raw} required maxLength={24*1024} onChange={e=>setRaw(e.target.value)} rows={12} disabled={!ready||busy||attempted.current}/></label>
        <button type="submit" className="button" disabled={!ready||busy||attempted.current}>Review exact draft</button></form></section>}
    {publication&&!selected&&<section className="panel"><h2>Current reviewer projection</h2>
      <p>Publication revision {publication.publicationRevision}. Draft revision {publication.draftRevision??'None'}. Published draft revision {publication.publishedDraftRevision??'None'}.</p>
      {publication.draftDocument&&<CustomPublicPageRenderer verifiedSchoolSlug={verifiedSchoolSlug} document={publication.draftDocument}/>}
      {publication.canPublish&&<button type="button" className="button" disabled={!ready||busy||attempted.current} onClick={()=>void prepare('PUBLISH')}>Review exact publish</button>}
      {publication.canWithdraw&&<button type="button" className="button secondary" disabled={!ready||busy||attempted.current} onClick={()=>void prepare('WITHDRAW')}>Review exact withdrawal</button>}
      <p>Publication requires a different authorized reviewer from the draft author. Native authority determines eligibility.</p></section>}
    {selected&&<section className="panel"><h2>{selected.selection.mode==='draft'?'Review draft without publishing':'Review exact publication action'}</h2>
      {selected.selection.mode==='review'&&<dl><dt>Action</dt><dd>{selected.selection.review.action}</dd><dt>Expected publication revision</dt><dd>{selected.selection.review.expectedPublicationRevision}</dd>
        <dt>Selected draft revision</dt><dd>{selected.selection.review.expectedDraftRevision}</dd><dt>Event ID</dt><dd>{selected.selection.review.eventId}</dd></dl>}
      {selected.selection.mode==='draft'&&<p>Expected draft revision {selected.selection.review.expectedRevision}</p>}
      {selected.selection.review.document?<CustomPublicPageRenderer verifiedSchoolSlug={verifiedSchoolSlug} document={selected.selection.review.document}/>:
        <p>Document unavailable for preview; withdrawal may still remove its selected pointer.</p>}
      {!result&&<><label><input type="checkbox" checked={confirmed} disabled={!ready||busy||attempted.current} onChange={e=>setConfirmed(e.target.checked)}/>
        I explicitly confirm this exact school, page, review and action.</label>
        <button type="button" className="button" disabled={!ready||busy||!confirmed||attempted.current} onClick={()=>void confirm()}>Confirm one {mode==='draft'?'draft save':'publication action'}</button>
        <button type="button" className="button secondary" disabled={busy||attempted.current} onClick={()=>{setSelected(undefined);setConfirmed(false);}}>Cancel review</button></>}
      {result&&mode==='review'&&<button type="button" className="button secondary" disabled={!ready||busy} onClick={()=>void checkSelected()}>Check recorded event only</button>}
    </section>}
    {result&&<Result result={result}/>}
    {busy&&<p role="status">Verifying exact page operation. No automatic mutation retry.</p>}
    {mode==='review'&&<KnownReceipt scope={scope}/>}
  </>;
}
function KnownReceipt({scope}:{scope:Scope}){
  const ready=useSyncExternalStore(subscribe,hydrated,server),running=useRef(false);
  const [busy,setBusy]=useState(false),[result,setResult]=useState<Outcome>();
  async function check(data:FormData){
    if(!ready||running.current)return;
    const pub=data.get('pub'),draft=data.get('draft');
    if(typeof pub!=='string'||typeof draft!=='string'||!(/^(0|[1-9][0-9]{0,15})$/).test(pub)||!(/^[1-9][0-9]{0,15}$/).test(draft))return;
    running.current=true;setBusy(true);
    try{setResult(await checkKnownPagePublication({scope,action:data.get('action'),eventId:data.get('event'),expectedPublicationRevision:Number(pub),expectedDraftRevision:Number(draft)}));}
    catch{setResult({kind:'unknown'});}finally{running.current=false;setBusy(false);}
  }
  return <section className="panel"><h2>Check a known historical event</h2>
    <form method="post" onSubmit={e=>{e.preventDefault();void check(new FormData(e.currentTarget));}}>
      <fieldset disabled={!ready||busy}><label>Action<select name="action"><option value="PUBLISH">Publish</option><option value="WITHDRAW">Withdraw</option></select></label>
        <label>Expected publication revision<input name="pub" required inputMode="numeric" maxLength={16}/></label>
        <label>Selected draft revision<input name="draft" required inputMode="numeric" maxLength={16}/></label>
        <label>Exact event ID<input name="event" required maxLength={36} autoComplete="off" spellCheck={false}/></label>
      </fieldset><button type="submit" className="button secondary" disabled={!ready||busy}>Check recorded event only</button>
    </form>{result&&<Result result={result}/>}
  </section>;
}
