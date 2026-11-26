'use client';

import { useEffect, useRef, useState, useSyncExternalStore } from 'react';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const fallback = 'The report PDF is unavailable right now. You can print the report instead.';
const downloadName = 'Eduverse-Report-Card.pdf';
type DownloadState = { state: 'idle' | 'pending' | 'error' | 'started'; message?: string };

export function ReportPdfButton({ url }: { url: string }) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [result, setResult] = useState<DownloadState>({ state: 'idle' });
  const active = useRef<AbortController | null>(null);
  useEffect(() => () => active.current?.abort(), []);

  async function start() {
    if (active.current) return;
    const controller = new AbortController();
    active.current = controller;
    setResult({ state: 'pending' });
    try {
      const target = new URL(url, window.location.origin);
      if (target.origin !== window.location.origin) throw new Error('Invalid private report URL');
      const response = await fetch(target, {
        credentials: 'same-origin', mode: 'same-origin', cache: 'no-store', redirect: 'error',
        signal: controller.signal, headers: { Accept: 'application/pdf' },
      });
      if (response.status === 401) return setResult({ state: 'error', message: 'Sign in again before downloading the report.' });
      if (response.status === 403 || response.status === 404)
        return setResult({ state: 'error', message: 'That released report is no longer available. Reopen the report list to check access.' });
      if (response.status !== 200 || response.headers.get('content-type') !== 'application/pdf')
        return setResult({ state: 'error', message: fallback });
      const blob = await response.blob();
      const href = window.URL.createObjectURL(blob);
      const link = document.createElement('a');
      link.href = href;
      link.download = downloadName;
      link.hidden = true;
      document.body.appendChild(link);
      try { link.click(); }
      finally {
        link.remove();
        window.setTimeout(() => window.URL.revokeObjectURL(href), 10_000);
      }
      setResult({ state: 'started', message: 'PDF download started.' });
    } catch {
      if (!controller.signal.aborted) setResult({ state: 'error', message: fallback });
    } finally {
      if (active.current === controller) active.current = null;
    }
  }

  return <>
    <button type="button" className="button" disabled={!ready || result.state === 'pending'} onClick={start}>
      {result.state === 'pending' ? 'Preparing PDF…' : 'Download PDF'}
    </button>
    {result.message && <p role={result.state === 'error' ? 'alert' : 'status'}
      className={result.state === 'error' ? 'alert' : 'hint'}>{result.message}</p>}
  </>;
}
