'use client';

import { useLayoutEffect } from 'react';

export function RestoreAssignedDraftScope() {
  useLayoutEffect(() => {
    const view = document.getElementById('assigned-draft-view');
    const waiting = document.getElementById('assigned-draft-reproof');
    if (!view || !waiting) return;
    const conceal = () => {
      view.inert = true;
      view.style.setProperty('display','none','important');
      waiting.hidden = false;
    };
    const hide = (event:PageTransitionEvent) => { if (event.persisted) conceal(); };
    let restarted = false;
    const show = (event:PageTransitionEvent) => {
      if (!event.persisted || restarted) return;
      restarted = true;
      conceal();
      window.location.reload();
    };
    addEventListener('pagehide',hide);
    addEventListener('pageshow',show);
    return () => {
      removeEventListener('pagehide',hide);
      removeEventListener('pageshow',show);
    };
  },[]);
  return null;
}
