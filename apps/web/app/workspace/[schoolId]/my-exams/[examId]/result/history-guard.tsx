'use client';

import { useLayoutEffect } from 'react';
import { installPrivateHistoryConcealment } from '../../../private-history';

const statusId = 'checking-current-exam-result-access';

export function RetainedExamResultGuard() {
  useLayoutEffect(() => installPrivateHistoryConcealment(window, document, statusId), []);
  return <p id={statusId} className="workspace-main" role="status" hidden>Checking current exam result access…</p>;
}
