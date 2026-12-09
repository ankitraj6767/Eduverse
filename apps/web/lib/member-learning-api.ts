import 'server-only';

import { z } from 'zod';
import { ApiError, response } from './api';
import { selectOwnPublishedLesson } from './own-published-lesson';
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
export class IncompleteMemberCourseListRead extends Error {
  constructor() { super('Incomplete published course list response'); }
}

export async function readMemberLearningCourses(token: string, school: string, scope: { child?: string; after?: string }) {
  const query = new URLSearchParams({
    limit: String(MEMBER_LEARNING_PAGE + 1), ...(scope.after ? { after: z.uuid().parse(scope.after) } : {}),
  });
  const result = await response(coursePath(school, scope.child) + '?' + query, token);
  const media = result.headers.get('content-type');
  if (result.status !== 200 || result.headers.has('content-range') || media?.includes(',') ||
      media?.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteMemberCourseListRead();
  }
  const rows = memberLearningCoursePage.parse(await result.json());
  if (!orderedMemberCourses(rows, scope.after)) throw new Error('Unexpected learning course page');
  return rows;
}
export class IncompleteMemberCourseRead extends Error {
  constructor() { super('Incomplete published course response'); }
}

export async function readMemberLearningCourse(token: string, school: string, course: string, child?: string) {
  const result = await response(coursePath(school, child) + '/' + z.uuid().parse(course), token);
  const media = result.headers.get('content-type');
  if (result.status !== 200 || result.headers.has('content-range') || media?.includes(',') ||
      media?.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteMemberCourseRead();
  }
  const projection = memberLearningDetail.parse(await result.json());
  if (projection.course.id !== course) throw new Error('Unexpected learning course');
  return projection;
}

export async function readOwnPublishedLesson(token: string, school: string, course: string, lesson: string) {
  const path = coursePath(school) + '/' + z.uuid().parse(course);
  const result = await response(path, token);
  if (result.status !== 200 || result.headers.has('content-range') ||
      result.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase() !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete published course response');
  }
  const state = memberLearningDetail.parse(await result.json());
  if (state.course.id !== course) throw new Error('Unexpected learning course');
  return selectOwnPublishedLesson({ course, lesson }, state);
}
