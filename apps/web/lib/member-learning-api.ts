import 'server-only';

import { z } from 'zod';
import { ApiError, response } from './api';
import {
  MEMBER_LEARNING_PAGE, memberLearningCapability, memberLearningCoursePage, memberLearningDetail, orderedMemberCourses,
} from './member-learning-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-learning';
const coursePath = (school: string, child?: string) => root(school) +
  (child ? '/children/' + z.uuid().parse(child) : '') + '/courses';

export async function memberLearningEnabled(token: string, school: string) {
  return memberLearningCapability.parse(await (await response(root(school) + '/capabilities', token)).json()).enabled;
}
export function optionalLearningRelation<T>(promise: Promise<T>) {
  return promise.catch((cause: unknown) => {
    if (cause instanceof ApiError && (cause.status === 403 || cause.status === 404)) return null;
    throw cause;
  });
}
export async function readMemberLearningCourses(token: string, school: string, scope: { child?: string; after?: string }) {
  const query = new URLSearchParams({
    limit: String(MEMBER_LEARNING_PAGE + 1), ...(scope.after ? { after: z.uuid().parse(scope.after) } : {}),
  });
  const rows = memberLearningCoursePage.parse(await (await response(coursePath(school, scope.child) + '?' + query, token)).json());
  if (!orderedMemberCourses(rows, scope.after)) throw new Error('Unexpected learning course page');
  return rows;
}
export async function readMemberLearningCourse(token: string, school: string, course: string, child?: string) {
  const projection = memberLearningDetail.parse(await (await response(
    coursePath(school, child) + '/' + z.uuid().parse(course), token,
  )).json());
  if (projection.course.id !== course) throw new Error('Unexpected learning course');
  return projection;
}
