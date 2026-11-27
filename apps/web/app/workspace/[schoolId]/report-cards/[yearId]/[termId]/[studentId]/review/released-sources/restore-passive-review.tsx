'use client';

import {useEffect} from 'react';

/** A restored explicit comparison must reprove scope without another attendance read. */
export function RestorePassiveReview({href}:{href:string}){
  useEffect(()=>{
    const check=(event:PageTransitionEvent)=>{if(event.persisted)window.location.replace(href);};
    window.addEventListener('pageshow',check);
    return ()=>window.removeEventListener('pageshow',check);
  },[href]);
  return null;
}
