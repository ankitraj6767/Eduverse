'use client';

import {useEffect,useSyncExternalStore} from 'react';

const subscribe=()=>()=>{};
export function PrintOwnExamResult(){
  const ready=useSyncExternalStore(subscribe,()=>true,()=>false);
  useEffect(()=>{
    const recheck=(event:PageTransitionEvent)=>{if(event.persisted)window.location.reload();};
    window.addEventListener('pageshow',recheck);
    return ()=>window.removeEventListener('pageshow',recheck);
  },[]);
  return <button className="button secondary" type="button" disabled={!ready}
    onClick={()=>window.print()}>Print this released result</button>;
}
