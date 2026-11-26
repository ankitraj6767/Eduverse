import 'server-only';
import { createHash } from 'node:crypto';
import { z } from 'zod';
import { ApiError, response } from './api';
import { exactReleasedStudentFeedback } from './student-feedback-contracts';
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
    const feedback = exactReleasedStudentFeedback(await (await response(path, token)).json(), expectedRevision);
    return feedback ? { kind: 'released' as const, feedback } : { kind: 'absent' as const };
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) return { kind: 'absent' as const };
    if (error instanceof ApiError && error.status === 403) return { kind: 'denied' as const };
    throw error;
  }
}
