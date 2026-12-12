'use client';

import { useLayoutEffect } from 'react';
import { installPrivateHistoryConcealment } from '../../private-history';

export function RetainedClosureGuard() {
  useLayoutEffect(() => installPrivateHistoryConcealment(window, document, 'checking-current-closure-access'), []);
  return <p id="checking-current-closure-access" className="workspace-main" role="status" hidden>
    Checking current closure access…
  </p>;
}
