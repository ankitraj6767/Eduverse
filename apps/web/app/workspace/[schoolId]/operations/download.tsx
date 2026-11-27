'use client';

import {useEffect,useRef,useState,useSyncExternalStore} from 'react';
import {OPERATIONS_CSV_INTENT,OPERATIONS_CSV_NAME,OPERATIONS_CSV_TYPE,readOperationsCsv}
  from '../../../../lib/operations-csv-contracts';

const subscribe=()=>()=>{};
const readyOnBrowser=()=>true;
const notOnServer=()=>false;
const fallback='The operations CSV is unavailable right now.';
type Status={kind:'pending'|'success'|'error';message?:string};

export function OperationsCsvDownload({url,schoolToday,day}:{url:string;schoolToday:string;day:string}){
  const ready=useSyncExternalStore(subscribe,readyOnBrowser,notOnServer);
  const active=useRef<AbortController|null>(null);
  const [status,setStatus]=useState<Status>();
  useEffect(()=>()=>active.current?.abort(),[]);
  async function download(){
    if(!ready||active.current)return;
    const controller=new AbortController();
    active.current=controller;
    setStatus({kind:'pending'});
    try{
      const target=new URL(url,window.location.origin);
      if(target.origin!==window.location.origin)throw new Error('Invalid download destination');
      const reply=await fetch(target,{
        mode:'same-origin',credentials:'same-origin',cache:'no-store',redirect:'error',signal:controller.signal,
        headers:{Accept:OPERATIONS_CSV_TYPE,[OPERATIONS_CSV_INTENT]:'1'},
      });
      if(reply.status===401)return setStatus({kind:'error',message:'Sign in again before downloading the CSV.'});
      if(reply.status===400)return setStatus({kind:'error',message:'Choose an available school-local attendance date.'});
      if(reply.status===403||reply.status===404)return setStatus({kind:'error',message:'This operations export is unavailable.'});
      const bytes=await readOperationsCsv(reply,schoolToday,day);
      const file=new Blob([bytes],{type:OPERATIONS_CSV_TYPE+'; charset=utf-8'});
      const href=URL.createObjectURL(file);
      const link=document.createElement('a');
      link.href=href;link.download=OPERATIONS_CSV_NAME;link.hidden=true;
      document.body.appendChild(link);
      try{link.click();}finally{link.remove();window.setTimeout(()=>URL.revokeObjectURL(href),10_000);}
      setStatus({kind:'success',message:'CSV download started.'});
    }catch{
      if(!controller.signal.aborted)setStatus({kind:'error',message:fallback});
    }finally{
      if(active.current===controller)active.current=null;
    }
  }
  return <>
    <button type="button" className="button secondary" onClick={download} disabled={!ready||status?.kind==='pending'}>
      {status?.kind==='pending'?'Preparing summary CSV…':'Download summary CSV'}
    </button>
    {status?.message&&<p role={status.kind==='error'?'alert':'status'} className={status.kind==='error'?'alert':'hint'}>{status.message}</p>}
  </>;
}
