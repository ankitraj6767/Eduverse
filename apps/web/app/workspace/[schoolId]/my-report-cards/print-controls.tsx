'use client';

import { useEffect, useLayoutEffect, useSyncExternalStore, type Ref } from 'react';
import { installPrivateHistoryConcealment } from '../private-history';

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
  useLayoutEffect(() => installPrivateHistoryConcealment(window, document, 'checking-current-report-access'), []);
  return <p id="checking-current-report-access" className="workspace-main" role="status" hidden>Checking current report access…</p>;
}

export function PrintReport({ ref }: { ref?: Ref<HTMLButtonElement> }) {
  const ready = useSyncExternalStore(subscribe, client, server);
  return <button ref={ref} type="button" className="button secondary" disabled={!ready} onClick={() => window.print()}>Print report card</button>;
}
