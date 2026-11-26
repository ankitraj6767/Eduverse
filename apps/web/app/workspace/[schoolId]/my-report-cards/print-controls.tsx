'use client';

import { useEffect, useSyncExternalStore } from 'react';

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
export function PrintReport() {
  const ready = useSyncExternalStore(subscribe, client, server);
  return <button type="button" className="button secondary" disabled={!ready} onClick={() => window.print()}>Print report card</button>;
}
