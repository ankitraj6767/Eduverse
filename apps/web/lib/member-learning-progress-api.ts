import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { learningCompletionItem, learningProgressSchema, ownLessonCompletionTarget } from './member-learning-progress-contracts';

const base = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-learning';
const course = (root: string, courseId: string) => root + '/courses/' + z.uuid().parse(courseId);

export async function readLearningProgress(token: string, schoolId: string, courseId: string, child?: string) {
  const scope = base(schoolId) + (child ? '/children/' + z.uuid().parse(child) : '');
  const result = await response(course(scope, courseId) + '/progress', token);
  // Omitted completions mean 'not marked' only in the complete synchronous
  // projection, not in a ranged or pending reply with an otherwise valid shape.
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete lesson progress response');
  }
  return learningProgressSchema.parse(await result.json());
}

export async function putOwnLessonCompletion(token: string, untrusted: z.input<typeof ownLessonCompletionTarget>) {
  const { schoolId, courseId, lessonId } = ownLessonCompletionTarget.parse(untrusted);
  const path = course(base(schoolId), courseId) + '/lessons/' + lessonId + '/completion';
  const result = await response(path, token, undefined, 'PUT');
  // The synchronous completion endpoint returns the original exact saved item on every successful replay.
  if (result.status !== 200 || result.headers.has('content-range')) {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete lesson completion acknowledgment');
  }
  const saved = learningCompletionItem.parse(await result.json());
  if (saved.lessonId !== lessonId) throw new Error('Unexpected lesson completion acknowledgment');
  return saved;
}
