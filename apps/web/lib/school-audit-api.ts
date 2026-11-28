import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { AUDIT_EVENT_PAGE, auditWindowParams, schoolAuditPageSchema, type AuditWindow } from './school-audit-contracts';

export async function readSchoolAudit(token: string, school: string, view: AuditWindow) {
  const params = auditWindowParams(view);
  params.set('limit', String(AUDIT_EVENT_PAGE + 1));
  try {
    const path = '/api/v1/schools/' + z.uuid().parse(school) + '/audit-events?' + params;
    const rows = schoolAuditPageSchema.parse(await (await response(path, token)).json());
    const from = Date.parse(view.from), to = Date.parse(view.to);
    // Filter bounds have whole-second precision. Truncating sub-millisecond event digits
    // cannot cross either bound; Date.parse compares instants across UTC offsets.
    if (rows.some(({action, occurredAt}) => {
      const occurred = Date.parse(occurredAt);
      return !(occurred >= from && occurred < to) || Boolean(view.prefix && !action.startsWith(view.prefix));
    })) throw new Error('Unexpected events outside the exact audit filter');
    return rows;
  } catch (cause) {
    if (cause instanceof ApiError && cause.status === 400) return null;
    throw cause;
  }
}
