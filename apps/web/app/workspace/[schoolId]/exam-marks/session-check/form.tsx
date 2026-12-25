'use client';
import {useEffect,useRef,useState,useSyncExternalStore} from 'react';
import {exactMarkMetadataScope,type MarkMetadataObservation} from '../../../../../lib/exam-mark-session-metadata-contracts';
import {checkMarkSession} from './actions';
const subscribe=()=>()=>{},client=()=>true,server=()=>false;
const stateLabel={DRAFT:'Draft',PUBLISHED:'Published',CANCELLED:'Cancelled'};
export function MarkSessionCheckForm({school}:{school:string}){
  const ready=useSyncExternalStore(subscribe,client,server);
  const [exam,setExam]=useState(''),[result,setResult]=useState<MarkMetadataObservation>(),[busy,setBusy]=useState(false);
  const running=useRef(false),generation=useRef(0);
  useEffect(()=>()=>{generation.current++;},[]);
  const scope=exactMarkMetadataScope.safeParse({school,exam:exam.trim().toLowerCase()});
  async function check(){
    if(!ready||running.current||!scope.success)return;
    running.current=true;setBusy(true);setResult(undefined);const fence=++generation.current;
    try{const observed=await checkMarkSession(scope.data);if(fence===generation.current)setResult(observed);}
    catch{if(fence===generation.current)setResult({kind:'unavailable'});}
    finally{running.current=false;if(fence===generation.current)setBusy(false);}
  }
  return <section className="panel" aria-label="Exact examination metadata check">
    <form method="post" aria-label="Check known examination session" onSubmit={event=>{event.preventDefault();void check();}}>
      <fieldset className="academic-fields" disabled={!ready||busy}>
        <label>Known examination session ID<input value={exam} required maxLength={36} autoComplete="off" spellCheck={false}
          onChange={event=>{generation.current++;setResult(undefined);setExam(event.target.value);}}/></label>
        <button className="button secondary" type="submit" disabled={!ready||busy||!scope.success}>Check exact session metadata only</button>
      </fieldset>
    </form>
    {busy&&<p role="status">Checking one exact private session.</p>}
    {result?.kind==='found'?<div role="status"><h2>Verified scheduled examination metadata</h2><dl>
      <dt>Title</dt><dd>{result.value.title}</dd><dt>Exam date</dt><dd><time dateTime={result.value.examOn}>{result.value.examOn}</time></dd>
      <dt>Class and section</dt><dd>{result.value.classLabel} · {result.value.section}</dd>
      <dt>Subject</dt><dd>{result.value.subjectLabel}</dd><dt>Recorded state</dt><dd>{stateLabel[result.value.state]}</dd>
      <dt>Permanent maximum</dt><dd>{result.value.maximumPoints===null?'No maximum recorded':result.value.maximumPoints+' points'}</dd>
    </dl><p>These saved schedule values do not establish learner attendance or a mark-entry, approval or release permission.</p></div>:
    result&&<p role="alert">This exact session could not be verified. No status was inferred.</p>}
  </section>;
}
