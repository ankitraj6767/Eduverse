'use client';

import {useLayoutEffect,useRef,useState,useSyncExternalStore} from 'react';
import {installPrivateHistoryConcealment} from '../../../private-history';
import {createReviewedFormLifecycle,reviewedFormFields,type ReviewedFormFields,type ReviewedFormBasis} from '../../../../../../lib/reviewed-admission-form-draft-contracts';
import {reviewClosedAdmissionForm,confirmClosedAdmissionForm} from './actions';

const subscribe=()=>()=>{};
const readySnapshot=()=>true,serverSnapshot=()=>false;
const empty=():ReviewedFormFields=>({pipelineId:'',formKey:'',title:'',guidance:'',questions:[]});
type Selected={basis:ReviewedFormBasis;selection:string};
export function ReviewedFormEditor({school,pipelines}:{school:string;pipelines:{id:string;label:string}[]}){
  const ready=useSyncExternalStore(subscribe,readySnapshot,serverSnapshot);
  const [fields,setFields]=useState(empty);
  const [review,setReview]=useState<Selected|null>(null);
  const [confirmed,setConfirmed]=useState(false),[busy,setBusy]=useState(false);
  const [message,setMessage]=useState(''),[finished,setFinished]=useState(false);
  const lifecycle=useRef(createReviewedFormLifecycle()),sending=useRef(false);
  const visible=()=>document.visibilityState==='visible';
  useLayoutEffect(()=>{
    const gate=lifecycle.current;gate.mount();
    const removeHistory=installPrivateHistoryConcealment(window,document,'checking-reviewed-admission-form');
    const clear=()=>{
      gate.close();
      // Conceal synchronously before the browser can retain this document.
      // The closed gate never reopens, even if React has not committed state yet.
      const content=document.getElementById('content'),checking=document.getElementById('checking-reviewed-admission-form');
      if(content){content.inert=true;content.hidden=true;content.style.setProperty('display','none','important');}
      if(checking)checking.hidden=false;
      setFields(empty());setReview(null);setConfirmed(false);setBusy(false);setFinished(true);
      if(sending.current)setMessage('The earlier creation could not be confirmed. Do not resend.');
      else setMessage('Review closed. Return for a fresh current review.');
    };
    const hidden=()=>{if(document.visibilityState!=='visible')clear();};
    document.addEventListener('visibilitychange',hidden);window.addEventListener('pagehide',clear);
    if(document.visibilityState!=='visible')clear();
    return()=>{gate.unmount();removeHistory?.();document.removeEventListener('visibilitychange',hidden);window.removeEventListener('pagehide',clear);};
  },[]);
  const updateQuestion=(index:number,patch:Partial<ReviewedFormFields['questions'][number]>)=>
    setFields(current=>({...current,questions:current.questions.map((q,i)=>i===index?{...q,...patch}:q)}));
  async function prepare(){
    if(finished||!ready||review)return;
    const checked=reviewedFormFields.safeParse(fields);
    if(!checked.success){setMessage('Enter exact canonical field values and distinct question keys and options. No outer whitespace or line breaks.');return;}
    const gate=lifecycle.current,captured=gate.begin(visible());if(captured===null)return;
    setBusy(true);setMessage('');
    try{
      const result=await reviewClosedAdmissionForm(school,checked.data);
      if(!gate.accepts(captured,visible()))return;
      if(result.kind==='reviewed'){setFields(empty());setConfirmed(false);setReview({basis:result.basis,selection:result.selection});}
      else setMessage(result.message);
    }catch{if(gate.accepts(captured,visible()))setMessage('Current review could not be verified. No creation was sent.');}
    finally{if(gate.accepts(captured,visible()))setBusy(false);gate.finish(captured);}
  }
  async function send(){
    if(finished||!ready||!review||!confirmed)return;
    const gate=lifecycle.current,captured=gate.begin(visible());if(captured===null)return;
    sending.current=true;const selection=review.selection;
    setBusy(true);setConfirmed(false);setReview(null);setFields(empty());
    const settle=(notice:string)=>{
      if(!gate.accepts(captured,visible()))return;
      // Close synchronously before React commits the settled state. A stale
      // click from this document can no longer start another confirmation.
      gate.close();sending.current=false;
      setMessage(notice);setFinished(true);setBusy(false);
    };
    try{
      const result=await confirmClosedAdmissionForm(school,selection,true);
      settle(result.message);
    }catch{settle('Creation could not be confirmed. Do not resend or search by form key.');}
    finally{gate.finish(captured);}
  }
  return <section className="panel" aria-labelledby="reviewed-form-editor">
    <h2 id="reviewed-form-editor">Exact closed form definition</h2>
    <p className="hint">Enter plain text with no outer whitespace, control characters or line breaks. Use multiple-choice questions only.</p>
    {busy&&<p role="status">Checking exact private draft…</p>}
    {!review&&!finished&&!busy&&<form onSubmit={event=>{event.preventDefault();void prepare();}}>
      <fieldset disabled={!ready||busy}>
        <p><label htmlFor="reviewed-form-pipeline">Admissions pipeline</label><select id="reviewed-form-pipeline" required value={fields.pipelineId}
          onChange={e=>setFields({...fields,pipelineId:e.target.value})}><option value="">Choose a pipeline</option>
          {pipelines.map(p=><option key={p.id} value={p.id}>{p.label} ({p.id})</option>)}</select></p>
        <p><label htmlFor="reviewed-form-key">Form key</label><input id="reviewed-form-key" required maxLength={48} value={fields.formKey}
          onChange={e=>setFields({...fields,formKey:e.target.value})}/></p>
        <p><label htmlFor="reviewed-form-title">Form title</label><input id="reviewed-form-title" required maxLength={100} value={fields.title}
          onChange={e=>setFields({...fields,title:e.target.value})}/></p>
        <p><label htmlFor="reviewed-form-guidance">Instructions (optional)</label><input id="reviewed-form-guidance" maxLength={600} value={fields.guidance}
          onChange={e=>setFields({...fields,guidance:e.target.value})}/></p>
        {fields.questions.map((q,i)=><fieldset key={i}><legend>Question {i+1}</legend>
          <p><label htmlFor={'reviewed-q-key-'+i}>Question key</label><input id={'reviewed-q-key-'+i} value={q.key} required maxLength={24}
            onChange={e=>updateQuestion(i,{key:e.target.value})}/></p>
          <p><label htmlFor={'reviewed-q-label-'+i}>Question wording</label><input id={'reviewed-q-label-'+i} value={q.label} required maxLength={100}
            onChange={e=>updateQuestion(i,{label:e.target.value})}/></p>
          <label><input type="checkbox" checked={q.required} onChange={e=>updateQuestion(i,{required:e.target.checked})}/> Answer required</label>
          {q.options.map((value,j)=><p key={j}><label htmlFor={'reviewed-option-'+i+'-'+j}>Option {j+1}</label>
            <input id={'reviewed-option-'+i+'-'+j} required maxLength={60} value={value}
              onChange={e=>updateQuestion(i,{options:q.options.map((v,k)=>k===j?e.target.value:v)})}/>
            {q.options.length>2&&<button type="button" className="button secondary" onClick={()=>updateQuestion(i,{options:q.options.filter((_,k)=>k!==j)})}>Remove option {j+1}</button>}</p>)}
          <button className="button secondary" type="button" disabled={q.options.length>=10} onClick={()=>updateQuestion(i,{options:[...q.options,'']})}>Add option</button>
          <button className="button secondary" type="button" onClick={()=>setFields(current=>({...current,questions:current.questions.filter((_,k)=>k!==i)}))}>Remove question {i+1}</button>
        </fieldset>)}
        <button className="button secondary" type="button" disabled={fields.questions.length>=8}
          onClick={()=>setFields(current=>({...current,questions:[...current.questions,{key:'',label:'',required:false,options:['','']}] }))}>Add question</button>
        <button className="button" type="submit">Review exact closed form</button>
      </fieldset>
    </form>}
    {review&&!finished&&<div>
      <h3>Reviewed exact private draft</h3>
      <p>Pipeline: {review.basis.pipelineLabel} ({review.basis.fields.pipelineId})</p>
      <p>Form key: {review.basis.fields.formKey}</p><p>Title: {review.basis.fields.title}</p>
      <p>{review.basis.fields.guidance||'No instructions'}</p>
      <ol>{review.basis.fields.questions.map(q=><li key={q.key}>{q.label} ({q.key}, {q.required?'required':'optional'})
        <ul>{q.options.map((v,i)=><li key={i}>{v}</li>)}</ul></li>)}</ol>
      <p>The form will remain closed. This is not a reservation of the form key.</p>
      <label><input type="checkbox" checked={confirmed} disabled={busy} onChange={e=>setConfirmed(e.target.checked)}/> Confirm this exact closed form once</label>
      <button className="button" type="button" disabled={!ready||busy||!confirmed} onClick={()=>void send()}>Create exact closed form once</button>
      <button className="button secondary" type="button" disabled={busy} onClick={()=>{setReview(null);setConfirmed(false);setFields(empty());}}>Discard review</button>
    </div>}
    {message&&<p role="status">{message}</p>}
  </section>;
}
