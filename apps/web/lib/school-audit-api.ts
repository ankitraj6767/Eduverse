import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { AUDIT_EVENT_PAGE, auditWindowParams, schoolAuditPageSchema, type AuditWindow } from './school-audit-contracts';

export async function readSchoolAudit(token: string, school: string, view: AuditWindow) {
  const params = auditWindowParams(view);
  params.set('limit', String(AUDIT_EVENT_PAGE + 1));
  try {
    const path = '/api/v1/schools/' + z.uuid().parse(school) + '/audit-events?' + params;
    return schoolAuditPageSchema.parse(await (await response(path, token)).json());
  } catch (cause) {
    if (cause instanceof ApiError && cause.status === 400) return null;
    throw cause;
  }
}
