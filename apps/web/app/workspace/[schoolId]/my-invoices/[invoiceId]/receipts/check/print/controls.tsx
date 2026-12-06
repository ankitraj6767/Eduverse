'use client';

import { useLayoutEffect, useSyncExternalStore } from 'react';
import { installPrivateHistoryConcealment } from '../../../../../private-history';

const subscribe = () => () => {};

export function ReceiptCopyHistoryGuard() {
  useLayoutEffect(() => installPrivateHistoryConcealment(window, document, 'checking-receipt-copy-access'), []);
  return <p id="checking-receipt-copy-access" role="status" hidden>Checking current receipt access…</p>;
}

export function PrintReceiptCopy() {
  const ready = useSyncExternalStore(subscribe, () => true, () => false);
  return <button type="button" className="button secondary" disabled={!ready} onClick={() => {
    const content = document.getElementById('content');
    if (content && !content.hidden && !content.inert) window.print();
  }}>Print this receipt copy</button>;
}
