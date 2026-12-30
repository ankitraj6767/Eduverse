'use client';
import {useLayoutEffect,useRef,useState,useSyncExternalStore} from 'react';
import {installPrivateHistoryConcealment} from '../../../../private-history';
import type {ReviewedBasis,ReviewedPlacement,ReviewedScope} from '../../../../../../../lib/reviewed-recognition-draft';
import {recognitionKindLabel} from '../../../../../../../lib/staff-recognition-contracts';
import {prepareRecognition,confirmRecognition} from './actions';
const subscribe=()=>()=>{},nowReady=()=>true,serverReady=()=>false;
export function RecognitionAuthor({scope,placements}:{scope:ReviewedScope;placements:ReviewedPlacement[]}){
  const ready=useSyncExternalStore(subscribe,nowReady,serverReady);
  const [year,setYear]=useState(''),[kind,setKind]=useState(''),[title,setTitle]=useState('');
  const [review,setReview]=useState<{basis:ReviewedBasis;selection:string}|null>(null);
  const [confirmed,setConfirmed]=useState(false),[busy,setBusy]=useState(false),[finished,setFinished]=useState(false);
  const [message,setMessage]=useState('');
  const closed=useRef(false),pending=useRef(false),sending=useRef(false);
  const visible=()=>document.visibilityState==='visible';
  useLayoutEffect(()=>{
    closed.current=false;
    const remove=installPrivateHistoryConcealment(window,document,'checking-reviewed-recognition');
    const close=()=>{
      closed.current=true;
      const content=document.getElementById('content'),checking=document.getElementById('checking-reviewed-recognition');
      if(content){content.inert=true;content.hidden=true;content.style.setProperty('display','none','important');}
      if(checking)checking.hidden=false;
      setReview(null);setTitle('');setKind('');setYear('');setConfirmed(false);setFinished(true);
      setMessage(sending.current?'Creation could not be confirmed. Do not resend.':'This review is closed.');
    };
    const hidden=()=>{if(!visible())close();};
    document.addEventListener('visibilitychange',hidden);window.addEventListener('pagehide',close);
    if(!visible())close();
    return()=>{closed.current=true;remove?.();document.removeEventListener('visibilitychange',hidden);window.removeEventListener('pagehide',close);};
  },[]);
  async function prepare(){
    if(!ready||closed.current||pending.current||!visible()||finished||review)return;
    pending.current=true;setBusy(true);setMessage('');
    try{
      const result=await prepareRecognition(scope,{academicYearId:year,kind,title});
      if(closed.current||!visible())return;
      if(result.kind==='reviewed'){setReview(result);setYear('');setTitle('');setKind('');setConfirmed(false);}
      else setMessage(result.message);
    }catch{if(!closed.current&&visible())setMessage('Exact review unavailable. No creation was sent.');}
    finally{pending.current=false;if(!closed.current&&visible())setBusy(false);}
  }
  async function send(){
    if(!ready||closed.current||pending.current||!visible()||finished||!review||!confirmed)return;
    pending.current=true; sending.current=true;setBusy(true);setReview(null);setConfirmed(false);
    let notice='Creation could not be confirmed. Do not resend.';
    try{notice=(await confirmRecognition(scope,review.selection,true)).message;}catch{/* No retry. */}
    finally{
      if(!closed.current&&visible()){closed.current=true;setMessage(notice);setFinished(true);setBusy(false);}
      pending.current=false;sending.current=false;
    }
  }
  return <section className="panel">
    <h2>Exact positive recognition</h2>
    {!finished&&!review&&!busy&&<form onSubmit={e=>{e.preventDefault();void prepare();}}>
      <fieldset disabled={!ready}>
        <p><label htmlFor="recognition-reviewed-year">Current placement</label><select id="recognition-reviewed-year" required value={year} onChange={e=>setYear(e.target.value)}>
          <option value="">Select a placement</option>{placements.map(p=><option key={p.academicYearId} value={p.academicYearId}>{p.academicYearLabel} · {p.classLabel} · {p.section}</option>)}</select></p>
        <p><label htmlFor="recognition-reviewed-kind">Positive category</label><select id="recognition-reviewed-kind" required value={kind} onChange={e=>setKind(e.target.value)}>
          <option value="">Select a category</option>{Object.entries(recognitionKindLabel).map(([v,label])=><option key={v} value={v}>{label}</option>)}</select></p>
        <p><label htmlFor="recognition-reviewed-title">Positive achievement (one plain line)</label><input id="recognition-reviewed-title" required maxLength={100} value={title} onChange={e=>setTitle(e.target.value)}/></p>
        <p>Avoid names, sensitive details, scores, rankings or discipline.</p>
        <button className="button" type="submit" disabled={!placements.length}>Review exact draft</button>
      </fieldset>
    </form>}
    {review&&!finished&&<div>
      <h3>Reviewed exact private draft</h3>
      <p>{review.basis.placement.academicYearLabel} · {review.basis.placement.classLabel} · {review.basis.placement.section}</p>
      <p>School day: {review.basis.day}</p><p>{recognitionKindLabel[review.basis.input.kind]}: {review.basis.input.title}</p>
      <p>This review does not reserve a placement and the draft is not visible to the family.</p>
      <label><input type="checkbox" disabled={busy} checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/> Confirm this exact private draft once</label>
      <button type="button" className="button" disabled={!ready||busy||!confirmed} onClick={()=>void send()}>Create exact draft once</button>
      <button type="button" className="button secondary" disabled={busy} onClick={()=>{setReview(null);setConfirmed(false);}}>Discard review</button>
    </div>}
    {busy&&<p role="status">Checking exact private draft…</p>}
    {message&&<p role="status">{message}</p>}
  </section>;
}
