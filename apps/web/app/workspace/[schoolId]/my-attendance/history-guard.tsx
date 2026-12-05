'use client';

import { useLayoutEffect } from 'react';
import { installPrivateHistoryConcealment } from '../private-history';

const statusId = 'checking-current-attendance-access';

export function RetainedAttendanceGuard() {
  useLayoutEffect(() => installPrivateHistoryConcealment(window, document, statusId), []);
  return <p id={statusId} className="workspace-main" role="status" hidden>Checking current attendance access…</p>;
}
