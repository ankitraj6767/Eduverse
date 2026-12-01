import 'server-only';
import { createHash } from 'node:crypto';
import { z } from 'zod';
import { ApiError, response } from './api';
import { classifyReleasedStudentFeedback } from './student-feedback-contracts';
import type { ownHomeworkSchema } from './student-homework-contracts';

export function studentAssignmentFingerprint(value: z.output<typeof ownHomeworkSchema>) {
  // No private answer or student identity enters the URL. Bind selection to the displayed published assignment.
  return createHash('sha256').update(JSON.stringify([
    value.id, value.title, value.instructions, value.dueOn, value.classLabel, value.section, value.subjectLabel,
  ])).digest('hex');
}
export async function currentStudentFeedback(token: string, schoolId: string, workId: string, expectedRevision: number) {
  const path = '/api/v1/schools/' + z.uuid().parse(schoolId) + '/my-student-homework/' + z.uuid().parse(workId) + '/feedback';
  try {
    const result = await response(path, token);
    const state = classifyReleasedStudentFeedback(await result.json(), expectedRevision);
    // Only a complete current response proves the answer advanced after the separate selection checks.
    if (state.kind === 'changed' && (result.status !== 200 || result.headers.has('Content-Range')))
      return { kind: 'absent' as const };
    return state;
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) return { kind: 'absent' as const };
    if (error instanceof ApiError && error.status === 403) return { kind: 'denied' as const };
    throw error;
  }
}
