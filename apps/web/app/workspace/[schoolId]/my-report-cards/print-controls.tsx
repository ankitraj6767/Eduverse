'use client';

import { useEffect, useLayoutEffect, useSyncExternalStore } from 'react';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

/** Use a fresh authorized request if the browser restores a private report from its back-forward cache. */
export function RevalidatePrivatePage() {
  useEffect(() => {
    const recheck = (event: PageTransitionEvent) => { if (event.persisted) window.location.reload(); };
    window.addEventListener('pageshow', recheck);
    return () => window.removeEventListener('pageshow', recheck);
  }, []);
  return null;
}
/** Conceal retained family report UI before relying on a fresh authorized document. */
export function RetainedReportGuard() {
  useLayoutEffect(() => {
    const report = document.getElementById('content');
    const checking = document.getElementById('checking-current-report-access');
    if (!report || !checking) return;

    const conceal = () => {
      report.inert = true;
      report.hidden = true;
      report.style.setProperty('display', 'none', 'important');
      checking.hidden = false;
    };
    const save = (event: PageTransitionEvent) => { if (event.persisted) conceal(); };
    let reloadRequested = false;
    const restore = (event: PageTransitionEvent) => {
      if (!event.persisted || reloadRequested) return;
      reloadRequested = true;
      conceal();
      window.location.reload();
    };
    window.addEventListener('pagehide', save);
    window.addEventListener('pageshow', restore);
    return () => {
      window.removeEventListener('pagehide', save);
      window.removeEventListener('pageshow', restore);
    };
  }, []);
  return <p id="checking-current-report-access" className="workspace-main" role="status" hidden>Checking current report access…</p>;
}

export function PrintReport() {
  const ready = useSyncExternalStore(subscribe, client, server);
  return <button type="button" className="button secondary" disabled={!ready} onClick={() => window.print()}>Print report card</button>;
}
