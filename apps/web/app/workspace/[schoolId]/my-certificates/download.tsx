'use client';

import { useEffect, useRef, useState, useSyncExternalStore } from 'react';
import { CERTIFICATE_PDF_NAME } from '../../../../lib/member-certificate-contracts';

const subscribe = () => () => {};
const readyOnBrowser = () => true;
const notOnServer = () => false;
const fallback = 'The certificate PDF is unavailable right now. You can still view the released details.';
type DownloadStatus = { kind: 'pending' | 'success' | 'error'; message?: string };

export function CertificateDownload({ url }: { url: string }) {
  const ready = useSyncExternalStore(subscribe, readyOnBrowser, notOnServer);
  const active = useRef<AbortController | null>(null);
  const [status, setStatus] = useState<DownloadStatus>();
  useEffect(() => () => active.current?.abort(), []);
  async function start() {
    if (!ready || active.current) return;
    const controller = new AbortController();
    active.current = controller;
    setStatus({ kind: 'pending' });
    try {
      const target = new URL(url, window.location.origin);
      if (target.origin !== window.location.origin) throw new Error('Invalid download destination');
      const reply = await fetch(target, {
        mode: 'same-origin', credentials: 'same-origin', cache: 'no-store', redirect: 'error', signal: controller.signal,
        headers: { Accept: 'application/pdf', 'X-Eduverse-Certificate-Download': '1' },
      });
      if (reply.status === 401) return setStatus({ kind: 'error', message: 'Sign in again before downloading the certificate.' });
      if (reply.status === 403 || reply.status === 404)
        return setStatus({ kind: 'error', message: 'That released certificate is no longer available. Reopen the list to check access.' });
      if (reply.status !== 200 || reply.headers.has('content-range') || reply.headers.get('content-type') !== 'application/pdf')
        return setStatus({ kind: 'error', message: fallback });
      const href = URL.createObjectURL(await reply.blob());
      const link = document.createElement('a');
      link.href = href; link.download = CERTIFICATE_PDF_NAME; link.hidden = true;
      document.body.appendChild(link);
      try { link.click(); }
      finally { link.remove(); window.setTimeout(() => URL.revokeObjectURL(href), 10_000); }
      setStatus({ kind: 'success', message: 'PDF download started.' });
    } catch {
      if (!controller.signal.aborted) setStatus({ kind: 'error', message: fallback });
    } finally { if (active.current === controller) active.current = null; }
  }
  return <>
    <button type="button" className="button" onClick={start} disabled={!ready || status?.kind === 'pending'}>
      {status?.kind === 'pending' ? 'Preparing certificate PDF…' : 'Download certificate PDF'}
    </button>
    {status?.message && <p role={status.kind === 'error' ? 'alert' : 'status'}
      className={status.kind === 'error' ? 'alert' : 'hint'}>{status.message}</p>}
  </>;
}
