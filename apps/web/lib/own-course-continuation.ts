import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { memberLearningDetail } from './member-learning-contracts';
import { learningCompletionItem, learningProgressSchema, matchesLearningProgress } from './member-learning-progress-contracts';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const search = z.strictObject({ after: id.optional() });
const position = z.number().int().min(1).max(200);
const pointer = z.discriminatedUnion('state', [
  z.strictObject({ state: z.literal('FIRST_NOT_MARKED'), lessonId: id, position }),
  z.strictObject({ state: z.literal('ALL_MARKED_COMPLETE'), lessonId: z.null(), position: z.null() }),
]);
const progressKeys = z.strictObject({
  lessonCount: z.number().int().min(1).max(200),
  completed: z.array(learningCompletionItem.strict()).max(200),
});
type Choice =
  | { kind: 'lesson'; lesson: { id: string; position: number; title: string } }
  | { kind: 'all' };

export function ownCourseContinuationQuery(school: unknown, course: unknown, query: unknown) {
  const scope = z.strictObject({ school: id, course: id }).safeParse({ school, course });
  const selected = search.safeParse(query);
  if (!scope.success || !selected.success || (selected.data.after && selected.data.after >= scope.data.course))
    return null;
  return { ...scope.data, after: selected.data.after };
}

export function ownCourseContinuationUrl(school: string, course: string, after?: string) {
  const scope = ownCourseContinuationQuery(school, course, {});
  if (!scope) throw Error('Invalid own course scope');
  const root = '/workspace/' + scope.school + '/my-learning/courses/' + scope.course + '/continue';
  const origin = ownCourseContinuationQuery(school, course, { after })?.after;
  return origin ? root + '?' + new URLSearchParams({ after: origin }) : root;
}

function uniqueJson(raw: string): unknown {
  const groups: (Set<string> | null)[] = [];
  let previous = '';
  for (const [token] of raw.matchAll(/"(?:[^"\\]|\\[\s\S])*"|[{}\[\]:]/g)) {
    if (token === '{' || token === '[') {
      if (groups.length >= 4) throw new Error('Unexpected continuation shape');
      groups.push(token === '{' ? new Set() : null);
    } else if (token === '}' || token === ']') {
      if (!groups.length) throw new Error('Unexpected continuation shape');
      groups.pop();
    } else if (token === ':') {
      const keys = groups.at(-1);
      if (!keys || !previous.startsWith('"')) throw new Error('Unexpected continuation shape');
      const key = JSON.parse(previous) as string;
      if (keys.has(key)) throw new Error('Duplicate continuation field');
      keys.add(key);
    }
    previous = token;
  }
  return JSON.parse(raw) as unknown;
}

async function completePrivateJson(result: Response, maxBytes: number): Promise<unknown> {
  const media = result.headers.get('content-type')?.trim();
  const cache = result.headers.get('cache-control')?.split(',').map((part) => part.trim().toLowerCase());
  if (result.status !== 200 || result.headers.has('content-range') || !cache?.includes('no-store') ||
      cache.some((part) => !['no-store', 'private', 'no-cache', 'max-age=0', 'must-revalidate'].includes(part)) ||
      !media || !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(media)) {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete continuation response');
  }
  const reader = result.body?.getReader();
  if (!reader) throw new Error('Incomplete continuation response');
  try {
    const decoder = new TextDecoder('utf-8', { fatal: true });
    let length = 0, raw = '';
    for (;;) {
      const chunk = await reader.read();
      if (chunk.done) break;
      length += chunk.value.byteLength;
      if (length > maxBytes) throw new Error('Oversized continuation response');
      raw += decoder.decode(chunk.value, { stream: true });
    }
    return uniqueJson(raw + decoder.decode());
  } finally {
    void reader.cancel().catch(() => {});
    reader.releaseLock();
  }
}

async function verifiedCourseProgress(token: string, path: string, lessons: readonly { id: string }[]) {
  const exact = progressKeys.safeParse(await completePrivateJson(await response(path + '/progress', token), 32 * 1024));
  if (!exact.success) return null;
  const progress = learningProgressSchema.safeParse(exact.data);
  return progress.success && matchesLearningProgress(progress.data, lessons) ? progress.data : null;
}

export async function readOwnLessonCompletionReview(token: string, school: string, course: string, lesson: string) {
  const scope = ownCourseContinuationQuery(school, course, {});
  if (!scope || !id.safeParse(lesson).success) throw new Error('Invalid own lesson completion scope');
  const path = '/api/v1/schools/' + scope.school + '/my-learning/courses/' + scope.course;
  // Keep the same complete, private bounded transport as course continuation.
  // Only the selected title and its own completion date reach the review.
  const detail = memberLearningDetail.safeParse(await completePrivateJson(await response(path, token), 24 * 1024 * 1024));
  if (!detail.success || detail.data.course.id !== scope.course) return null;
  const selected = detail.data.lessons.find(({ id }) => id === lesson);
  if (!selected) return null;
  const progress = await verifiedCourseProgress(token, path, detail.data.lessons);
  if (!progress) return null;
  return { title: selected.title, completed: progress.completed.find(({ lessonId }) => lessonId === lesson) ?? null };
}

export async function readOwnCourseContinuation(token: string, school: string, course: string): Promise<Choice | null> {
  const scope = ownCourseContinuationQuery(school, course, {});
  if (!scope) throw Error('Invalid own course scope');
  const path = '/api/v1/schools/' + scope.school + '/my-learning/courses/' + scope.course;
  const next = pointer.safeParse(await completePrivateJson(await response(path + '/first-unmarked-lesson', token), 1024));
  if (!next.success) return null;
  // 200 lessons × 18,000 text code units, bounded even at JSON's six-byte
  // escape size; no lesson bodies leave the server's authorized snapshot.
  const detail = memberLearningDetail.safeParse(await completePrivateJson(await response(path, token), 24 * 1024 * 1024));
  if (!detail.success || detail.data.course.id !== course || !detail.data.lessons.length) return null;
  const progress = await verifiedCourseProgress(token, path, detail.data.lessons);
  if (!progress) return null;
  const completed = new Set(progress.completed.map(({ lessonId }) => lessonId));
  const lesson = detail.data.lessons.find(({ id }) => !completed.has(id));
  if (next.data.state === 'ALL_MARKED_COMPLETE') return lesson ? null : { kind: 'all' };
  if (!lesson || lesson.id !== next.data.lessonId || lesson.position !== next.data.position) return null;
  return { kind: 'lesson', lesson: { id: lesson.id, position: lesson.position, title: lesson.title } };
}
