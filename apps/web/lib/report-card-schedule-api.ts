import 'server-only';
import { ApiError, response } from './api';
import { reportCardScopeSchema, type ReportCardScope } from './report-card-draft-contracts';
import { reportScheduleSchema, sameScheduleInstant, scheduleAvailabilitySchema, type CancelReportSchedule, type SaveReportSchedule } from './report-card-schedule-contracts';

function path(scope: ReportCardScope) {
  const { schoolId, yearId, termId, studentId } = reportCardScopeSchema.parse(scope);
  return '/api/v1/schools/' + schoolId + '/academic-years/' + yearId + '/terms/' + termId + '/students/' + studentId + '/report-card/schedule';
}
export async function reportScheduleAvailable(token: string, scope: ReportCardScope) {
  try {
    return scheduleAvailabilitySchema.parse(await (await response(path(scope) + '/availability', token)).json()).enabled;
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) return false;
    throw error;
  }
}

export async function reportSchedule(token: string, scope: ReportCardScope) {
  try {
    return reportScheduleSchema.parse(await (await response(path(scope), token)).json());
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) return null;
    throw error;
  }
}
export async function scheduleReportRelease(token: string, scope: ReportCardScope, input: SaveReportSchedule) {
  const result = reportScheduleSchema.parse(await (await response(path(scope), token, input, 'PUT')).json());
  if (result.state !== 'PENDING' || result.scheduleRevision !== input.expectedScheduleRevision + 1 ||
      result.cardVersion !== input.version || !sameScheduleInstant(result.publishAt, input.publishAt))
    throw new Error('Unexpected saved schedule');
  return result;
}
export async function cancelReportSchedule(token: string, scope: ReportCardScope, input: CancelReportSchedule) {
  const result = reportScheduleSchema.parse(await (await response(path(scope) + '/cancel', token, input, 'PUT')).json());
  if (result.state !== 'CANCELLED' || result.scheduleRevision !== input.expectedScheduleRevision + 1)
    throw new Error('Unexpected cancelled schedule');
  return result;
}
