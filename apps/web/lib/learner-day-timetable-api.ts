import 'server-only';
import { ApiError, response } from './api';
import { learnerDayApiPath, verifiedLearnerDay } from './learner-day-timetable';
import { readCompleteTimetableJson } from './own-regular-timetable';
import { ownStudentSchema } from './student-homework-contracts';

export async function proveOwnTimetableLearner(token: string, schoolId: string) {
  const path = '/api/v1/schools/' + schoolId + '/my-student';
  const reply = await response(path, token);
  // Older own-student responses need not explicitly set no-store. This request
  // itself is always no-store and opts out of Next's render fetch deduplication.
  const proof = ownStudentSchema.safeParse(await readCompleteTimetableJson(reply, 4_096, false));
  return proof.success ? proof.data : null;
}

export async function readLearnerDay(token: string, schoolId: string, date: string) {
  try {
    const reply = await response(learnerDayApiPath(schoolId, date), token);
    const verified = await verifiedLearnerDay(reply, schoolId, date);
    return verified ? { kind: 'verified', ...verified } as const : { kind: 'unverified' } as const;
  } catch (cause) {
    if (cause instanceof ApiError && cause.status === 404) return { kind: 'unavailable' } as const;
    throw cause;
  }
}
