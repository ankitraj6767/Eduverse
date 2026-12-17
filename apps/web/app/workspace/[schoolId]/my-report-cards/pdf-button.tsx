'use client';

import { cloneElement, Component, createRef, isValidElement, useLayoutEffect, useRef, useState, useSyncExternalStore, type ReactNode, type Ref } from 'react';
import { isWholePrivateReportPdf, looksLikeReportPdf, MAX_REPORT_PDF_BYTES, REPORT_PDF_NAME } from '../../../../lib/report-card-pdf-contracts';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const fallback = 'The report PDF is unavailable right now. You can print the report instead.';
const downloadTimeout = 60_000;
const timeoutMessage = 'The download timed out. Try again or print the report instead.';
type DownloadState = { url: string; state: 'idle' | 'pending' | 'error' | 'stale' | 'started'; message?: string };

type PdfPrintRecoveryProps = { url: string; listUrl: string; result: DownloadState; printControl?: ReactNode };

class PdfPrintRecovery extends Component<PdfPrintRecoveryProps> {
  private readonly print = createRef<HTMLButtonElement>();
  private readonly recovery = createRef<HTMLAnchorElement>();

  getSnapshotBeforeUpdate(previous: PdfPrintRecoveryProps) {
    if (previous.url !== this.props.url || previous.result.state === 'stale' || this.props.result.state !== 'stale')
      return null;
    // Check focus at the DOM commit, not when the asynchronous request settled.
    const print = this.print.current;
    return print && print.ownerDocument.activeElement === print ? print : null;
  }

  componentDidUpdate(_previous: PdfPrintRecoveryProps, _state: unknown, retiredPrint: HTMLButtonElement | null) {
    const recovery = this.recovery.current;
    if (retiredPrint && !retiredPrint.isConnected && recovery &&
        retiredPrint.ownerDocument === recovery.ownerDocument &&
        recovery.ownerDocument.activeElement === recovery.ownerDocument.body) {
      recovery.focus();
    }
  }

  render() {
    const { listUrl, result, printControl } = this.props;
    const stale = result.state === 'stale';
    const alert = result.state === 'error' || stale;
    return <>
      {!stale && (isValidElement<{ ref?: Ref<HTMLButtonElement> }>(printControl)
        ? cloneElement(printControl, { ref: this.print }) : printControl)}
      {result.message && <p role={alert ? 'alert' : 'status'} className={alert ? 'alert' : 'hint'}>{result.message}
        {stale && <> <a ref={this.recovery} href={listUrl}>Check the released reports list</a></>}</p>}
    </>;
  }
}


export function ReportPdfButton({ url, listUrl, controlsClassName, backControl, printControl, children }: {
  url: string; listUrl: string; controlsClassName?: string; backControl?: ReactNode; printControl?: ReactNode; children?: ReactNode;
}) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [download, setDownload] = useState<DownloadState>({ url, state: 'idle' });
  const result: DownloadState = download.url === url ? download : { url, state: 'idle' };
  const pending = result.state === 'pending';
  const stale = result.state === 'stale';
  const blockedUrl = useRef<string | null>(null);
  const active = useRef<AbortController | null>(null);
  const visibleUrl = useRef<string | null>(null);
  useLayoutEffect(() => {
    visibleUrl.current = url;
    blockedUrl.current = null;
    const invalidate = () => {
      visibleUrl.current = null;
      const controller = active.current;
      active.current = null;
      controller?.abort();
    };
    // A retained private document can receive late bytes without unmounting.
    // Only a fresh authorized document may start another download after pagehide.
    window.addEventListener('pagehide', invalidate);
    return () => {
      window.removeEventListener('pagehide', invalidate);
      invalidate();
    };
  }, [url]);

  async function start() {
    if (!ready || pending || stale || blockedUrl.current === url || active.current || visibleUrl.current !== url) return;
    const controller = new AbortController();
    active.current = controller;
    const current = () => visibleUrl.current === url && active.current === controller && !controller.signal.aborted;
    const update = (state: DownloadState['state'], message?: string) => {
      if (current()) setDownload({ url, state, message });
    };
    update('pending');
    // The server bounds upstream calls, but the browser can still stall while receiving the response.
    const deadline = window.setTimeout(() => {
      if (!current()) return;
      update('error', timeoutMessage);
      active.current = null;
      controller.abort();
    }, downloadTimeout);
    controller.signal.addEventListener('abort', () => window.clearTimeout(deadline), { once: true });
    try {
      const target = new URL(url, window.location.origin);
      if (target.origin !== window.location.origin) throw new Error('Invalid private report URL');
      const response = await fetch(target, {
        credentials: 'same-origin', mode: 'same-origin', cache: 'no-store', redirect: 'error',
        signal: controller.signal, headers: { Accept: 'application/pdf' },
      });
      if (!current()) return;
      if (response.status === 401 || response.status === 404) {
        blockedUrl.current = url;
        return update('stale', response.status === 401
          ? 'Sign in again to check access to this report.'
          : 'That released report is no longer available.');
      }
      if (response.status === 403)
        return update('error', 'That released report is no longer available. Reopen the report list to check access.');
      if (!isWholePrivateReportPdf(response)) {
        // Reject an incomplete or non-private reply before buffering any of it.
        void response.body?.cancel().catch(() => {});
        return update('error', fallback);
      }
      const length = response.headers.get('content-length');
      const encoding = response.headers.get('content-encoding');
      if (length !== null && (!/^\d{1,7}$/.test(length) || Number(length) < 16 || Number(length) > MAX_REPORT_PDF_BYTES))
        return update('error', fallback);
      const declared = length !== null && (!encoding || encoding.toLowerCase() === 'identity') ? Number(length) : null;
      const reader = response.body?.getReader();
      if (!reader) return update('error', fallback);
      const chunks: Uint8Array[] = [];
      let total = 0;
      try {
        for (;;) {
          const next = await reader.read();
          // Keep late bytes tied to the private report that started the read.
          if (!current()) return;
          if (next.done) break;
          total += next.value.byteLength;
          if (total > MAX_REPORT_PDF_BYTES || (declared !== null && total > declared)) return update('error', fallback);
          chunks.push(next.value);
        }
      } finally {
        await reader.cancel().catch(() => {});
        reader.releaseLock();
      }
      if (!current()) return;
      if (total < 16 || (declared !== null && total !== declared)) return update('error', fallback);
      const bytes = new Uint8Array(total);
      let offset = 0;
      for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
      if (!looksLikeReportPdf(bytes)) return update('error', fallback);
      const blob = new Blob([bytes], { type: 'application/pdf' });
      const href = window.URL.createObjectURL(blob);
      try {
        const link = document.createElement('a');
        link.href = href;
        link.download = REPORT_PDF_NAME;
        link.hidden = true;
        document.body.appendChild(link);
        try { link.click(); } finally { link.remove(); }
        window.setTimeout(() => window.URL.revokeObjectURL(href), 10_000);
      } catch (error) {
        window.URL.revokeObjectURL(href);
        throw error;
      }
      update('started', 'PDF download started.');
    } catch {
      update('error', fallback);
    } finally {
      window.clearTimeout(deadline);
      if (active.current === controller) active.current = null;
    }
  }

  const controls = <>
    {backControl}
    {/* Keep the activated control focusable while the pending attempt is guarded above. */}
    <button type="button" className="button" disabled={!ready} aria-disabled={pending || stale || undefined} onClick={start}>
      {pending ? 'Preparing PDF…' : 'Download PDF'}
    </button>
    <PdfPrintRecovery url={url} listUrl={listUrl} result={result} printControl={printControl} />
  </>;
  return <>
    {controlsClassName ? <div className={controlsClassName}>{controls}</div> : controls}
    {/* A definitive same-request denial also retires this document's printable copy. */}
    {!stale && children}
  </>;
}
