'use client';
import {useRef,useState,useSyncExternalStore} from 'react';
import type {PipelineCopyGraph,PipelineCopyScope,PipelineCopyReview,PipelineCopyOutcome} from '../../../../../../../lib/reviewed-pipeline-copy-contracts';
import {outcomeLabels} from '../../../../../../../lib/admission-contracts';
import {preparePipelineCopy,confirmPipelineCopy,checkPipelineCopy,checkKnownPipelineCopy} from './actions';
const subscribe=()=>()=>{},hydrated=()=>true,server=()=>false;
type Ready={kind:'ready';review:PipelineCopyReview;selection:string};
function Graph({graph}:{graph:PipelineCopyGraph}){
  const names=new Map(graph.stages.map(row=>[row.key,row.label]));
  return <div className="academic-layout">
    <section><h3>Ordered stages</h3><ol className="academic-list">{graph.stages.map(row=><li key={row.key}>
      <strong>{row.label} ({row.key})</strong><span>{row.entryPoint?'Entry stage':outcomeLabels[row.outcome]}</span>
    </li>)}</ol></section>
    <section><h3>Allowed transitions</h3><ul className="academic-list">{graph.transitions.map(edge=><li key={edge.fromStage+':'+edge.toStage}>
      {names.get(edge.fromStage)} → {names.get(edge.toStage)}
    </li>)}</ul></section>
  </div>;
}
function Outcome({result,scope}:{result:PipelineCopyOutcome;scope:PipelineCopyScope}){
  if(result.kind!=='recorded')return <p role="alert" className="alert">The exact recorded copy is unavailable, stale, or unconfirmed. Do not submit it again. Check the recorded operation only.</p>;
  const p=result.receipt.pipeline;
  return <div><p className="success" role="status">The exact immutable copy is recorded: <bdi>{p.label}</bdi>.</p>
    <p>{p.stages.length} stages and {p.transitions.length} transitions. Existing cases, forms and the source are not changed by this operation.</p>
    <p><a href={'/workspace/'+scope.school+'/admissions/pipelines/'+p.id}>Open the recorded new pipeline</a></p></div>;
}
export function ReviewedPipelineCopyForm({scope,initial}:{scope:PipelineCopyScope;initial:PipelineCopyGraph}){
  const ready=useSyncExternalStore(subscribe,hydrated,server);
  const [busy,setBusy]=useState(false),[review,setReview]=useState<Ready>(),[result,setResult]=useState<PipelineCopyOutcome>();
  const [confirm,setConfirm]=useState(false),running=useRef(false),attempted=useRef(false);
  async function prepare(data:FormData){
    if(!ready||running.current||attempted.current)return;
    const value=data.get('label');if(typeof value!=='string')return;
    running.current=true;setBusy(true);setResult(undefined);setConfirm(false);
    try{
      const next=await preparePipelineCopy({scope,label:value.trim()});
      if(next.kind==='ready')setReview(next);else setResult(next);
    }catch{setResult({kind:'unavailable'});}
    finally{running.current=false;setBusy(false);}
  }
  async function submit(){
    if(!ready||running.current||attempted.current||!review||!confirm)return;
    running.current=true;attempted.current=true;setBusy(true);setConfirm(false);
    try{setResult(await confirmPipelineCopy({school:scope.school,source:scope.source,selection:review.selection,confirmed:true}));}
    catch{setResult({kind:'uncertain'});}
    finally{running.current=false;setBusy(false);}
  }
  async function check(){
    if(!ready||running.current||!review)return;running.current=true;attempted.current=true;setBusy(true);
    try{setResult(await checkPipelineCopy({school:scope.school,source:scope.source,selection:review.selection}));}
    catch{setResult({kind:'uncertain'});}
    finally{running.current=false;setBusy(false);}
  }
  return <>
    {!review?<section className="panel"><h2>Exact source configuration</h2><Graph graph={initial}/>
      <form method="post" aria-label="Review exact pipeline copy" className="academic-form" onSubmit={event=>{event.preventDefault();void prepare(new FormData(event.currentTarget));}}>
        <fieldset className="academic-fields" disabled={!ready||busy}>
          <label>Independent new pipeline name<input name="label" maxLength={100} required autoComplete="off"/></label>
        </fieldset><button type="submit" className="button" disabled={!ready||busy}>Review copy as new</button>
      </form>{result&&<p className="alert" role="alert">The exact source or proposed new pipeline could not be reviewed. No copy was submitted here.</p>}</section>:
      <section className="panel"><h2>Review the exact new immutable pipeline</h2>
        <dl><dt>Original pipeline</dt><dd>{review.review.source.label}</dd><dt>New independent name</dt><dd>{review.review.newLabel}</dd>
        <dt>Exact operation ID for read-only recovery</dt><dd>{review.review.operationId}</dd></dl>
        <Graph graph={review.review.source}/>
        <p>This creates one new immutable graph. It does not edit the original or reconnect any existing application or form.</p>
        {!result&&<><label className="role-checkbox"><input type="checkbox" checked={confirm} disabled={!ready||busy}
          onChange={event=>setConfirm(event.target.checked)}/>I confirm the reviewed source graph and new independent name.</label>
          <div className="academic-form"><button className="button" type="button" disabled={!ready||busy||!confirm} onClick={()=>void submit()}>Confirm one pipeline copy</button>
          <button className="button secondary" type="button" disabled={busy} onClick={()=>{if(!attempted.current){setReview(undefined);setConfirm(false);}}}>Cancel review</button></div></>}
        {result&&<Outcome result={result} scope={scope}/>}
        {result&&<button type="button" className="button secondary" disabled={!ready||busy} onClick={()=>void check()}>Check exact recorded copy only</button>}
      </section>}
    {busy&&<p role="status">Checking the exact pipeline operation. No automatic retry.</p>}
    <KnownHistory scope={scope}/>
  </>;
}
function KnownHistory({scope}:{scope:PipelineCopyScope}){
  const ready=useSyncExternalStore(subscribe,hydrated,server);
  const [busy,setBusy]=useState(false),[result,setResult]=useState<PipelineCopyOutcome>();const running=useRef(false);
  async function check(data:FormData){
    if(!ready||running.current)return;running.current=true;setBusy(true);
    try{
      const label=data.get('label'),operation=data.get('operation');
      if(typeof label!=='string'||typeof operation!=='string'){setResult({kind:'unavailable'});return;}
      setResult(await checkKnownPipelineCopy({scope,label:label.trim(),operation}));
    }catch{setResult({kind:'uncertain'});}
    finally{running.current=false;setBusy(false);}
  }
  return <section className="panel"><h2>Check a known previous copy</h2>
    <p>This checks exact recorded immutable history only. It cannot create a pipeline or reconnect a case.</p>
    <form method="post" aria-label="Check previous pipeline copy" className="academic-form" onSubmit={event=>{event.preventDefault();void check(new FormData(event.currentTarget));}}>
      <fieldset className="academic-fields" disabled={!ready||busy}>
        <label>Reviewed new pipeline name<input name="label" required maxLength={100} autoComplete="off"/></label>
        <label>Exact operation ID<input name="operation" required maxLength={36} autoComplete="off" spellCheck={false}/></label>
      </fieldset><button type="submit" className="button secondary" disabled={!ready||busy}>Check recorded copy only</button>
    </form>
    {result&&<Outcome result={result} scope={scope}/>}
  </section>;
}
