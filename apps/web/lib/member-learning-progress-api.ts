import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { learningCompletionItem, learningProgressSchema, ownLessonCompletionTarget } from './member-learning-progress-contracts';

const base = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-learning';
const course = (root: string, courseId: string) => root + '/courses/' + z.uuid().parse(courseId);

export async function readLearningProgress(token: string, schoolId: string, courseId: string, child?: string) {
  const scope = base(schoolId) + (child ? '/children/' + z.uuid().parse(child) : '');
  return learningProgressSchema.parse(await (await response(course(scope, courseId) + '/progress', token)).json());
}

export async function putOwnLessonCompletion(token: string, untrusted: z.input<typeof ownLessonCompletionTarget>) {
  const { schoolId, courseId, lessonId } = ownLessonCompletionTarget.parse(untrusted);
  const path = course(base(schoolId), courseId) + '/lessons/' + lessonId + '/completion';
  const saved = learningCompletionItem.parse(await (await response(path, token, undefined, 'PUT')).json());
  if (saved.lessonId !== lessonId) throw new Error('Unexpected lesson completion acknowledgment');
  return saved;
}
