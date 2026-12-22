'use client';
import {useRef,useState,useSyncExternalStore} from 'react';
import type {ReviewedModuleOutcome,ReviewedModuleReview} from '../../../../../lib/reviewed-module-change-contracts';
import {confirmReviewedModule,checkReviewedModule,checkKnownModuleHistory} from './actions';
const subscribe=()=>()=>{};
const hydrated=()=>true,server=()=>false;
export function ReviewedModuleForm({school,review,selection,label,back}:{
  school:string;review:ReviewedModuleReview;selection:string;label:string;back:string;
}){
  const ready=useSyncExternalStore(subscribe,hydrated,server);
  const [confirm,setConfirm]=useState(false),[busy,setBusy]=useState(false);
  const [result,setResult]=useState<ReviewedModuleOutcome>();
  const attempted=useRef(false),running=useRef(false);
  async function submit(){
    if(!ready||!confirm||running.current||attempted.current)return;
    running.current=true;attempted.current=true;setBusy(true);
    try{setResult(await confirmReviewedModule({school,module:review.module,selection,confirmed:true}));}
    catch{setResult({kind:'uncertain'});}
    finally{running.current=false;setBusy(false);}
  }
  async function check(){
    if(!ready||running.current)return;running.current=true;attempted.current=true;setBusy(true);
    try{setResult(await checkReviewedModule({school,module:review.module,selection}));}
    catch{setResult({kind:'uncertain'});}
    finally{running.current=false;setBusy(false);}
  }
  const disabled=!ready||busy||result!==undefined;
  return <section className="panel" aria-label="Exact reviewed module change">
    <h2>{label}</h2><dl><dt>Reviewed state</dt><dd>{review.beforeEnabled?'Enabled':'Disabled'}</dd>
      <dt>Reviewed revision</dt><dd>{review.beforeRevision}</dd><dt>Proposed target</dt><dd>{review.targetEnabled?'Enabled':'Disabled'}</dd>
      <dt>Exact operation ID</dt><dd>{review.operationId}</dd></dl>
    <p>This is a single reviewed change, not a grant to any member. A later reversal requires a separate fresh review.</p>
    {!result&&<><label className="role-checkbox"><input type="checkbox" checked={confirm} disabled={disabled} onChange={event=>setConfirm(event.target.checked)}/>
      I confirm this exact current revision and target state.</label>
      <button className="button" type="button" disabled={disabled||!confirm} onClick={()=>void submit()}>Confirm one module toggle</button></>}
    {busy&&<p role="status">Checking this exact operation. No automatic retry.</p>}
    {result?.kind==='recorded'?<div role="status"><p className="success">Exact historical change recorded: revision {result.receipt.recordedRevision}.</p>
      <p>The operation recorded {result.receipt.recordedEnabled?'enabled':'disabled'}. This is not the current module setting; a later change may exist.</p></div>:
      result&&<p className="alert" role="alert">The exact operation is unavailable, stale, or unconfirmed. Do not resubmit it. Check recorded status without changing the module.</p>}
    {result&&<button type="button" className="button secondary" disabled={!ready||busy} onClick={()=>void check()}>Check exact recorded change only</button>}
    <p><a className="button secondary" href={back}>Check current module settings</a></p>
  </section>;
}

export function CheckKnownModuleHistoryForm({school,module}:{school:string;module:string}){
  const ready=useSyncExternalStore(subscribe,hydrated,server);
  const [busy,setBusy]=useState(false),[result,setResult]=useState<ReviewedModuleOutcome>();
  const running=useRef(false);
  async function check(data:FormData){
    if(!ready||running.current)return;running.current=true;setBusy(true);
    try{
      const raw=data.get('revision'),before=data.get('before'),operationId=data.get('operation');
      if(typeof raw!=='string'||!(/^(0|[1-9][0-9]{0,15})$/).test(raw)||!Number.isSafeInteger(Number(raw))||
        Number(raw)>=Number.MAX_SAFE_INTEGER||(before!=='true'&&before!=='false')||typeof operationId!=='string'){
        setResult({kind:'unavailable'});return;
      }
      setResult(await checkKnownModuleHistory({scope:{school,module},review:{module,beforeRevision:Number(raw),beforeEnabled:before==='true',
        targetEnabled:before!=='true',operationId}}));
    }catch{setResult({kind:'uncertain'});}
    finally{running.current=false;setBusy(false);}
  }
  return <section className="panel"><h2>Check a known earlier operation</h2>
    <p>Enter the exact previous review details. This only checks recorded history; it cannot enable or disable a module.</p>
    <form method="post" aria-label="Check exact historical module change" onSubmit={event=>{event.preventDefault();void check(new FormData(event.currentTarget));}}>
      <fieldset className="academic-fields" disabled={!ready||busy}>
        <label>Operation ID<input name="operation" required maxLength={36} autoComplete="off" spellCheck={false}/></label>
        <label>Reviewed previous revision<input name="revision" inputMode="numeric" required maxLength={16} autoComplete="off"/></label>
        <label>Reviewed previous state<select name="before" required defaultValue=""><option value="">Choose previous state</option>
          <option value="true">Enabled</option><option value="false">Disabled</option></select></label>
      </fieldset>
      <button className="button secondary" type="submit" disabled={!ready||busy}>Check historical receipt only</button>
    </form>
    {result?.kind==='recorded'?<p className="success" role="status">Recorded revision {result.receipt.recordedRevision}: {result.receipt.recordedEnabled?'enabled':'disabled'}. This is historical, not current effective state.</p>:
      result&&<p className="alert" role="alert">Exact recorded history could not be confirmed. No setting was changed.</p>}
  </section>;
}
