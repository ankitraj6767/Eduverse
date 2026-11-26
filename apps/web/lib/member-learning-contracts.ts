import { z } from 'zod';

export const MEMBER_LEARNING_PAGE = 24;
const id = z.uuid().refine((value) => value === value.toLowerCase());
const validPlain = (value: string, multiline: boolean) => !Array.from(value).some((char) =>
  /\p{Cc}/u.test(char) && !(multiline && ['\n', '\r', '\t'].includes(char)));
const text = (max: number, multiline = false) => z.string().trim().min(1).max(max).refine((value) => validPlain(value, multiline));
export const memberLearningCapability = z.object({ enabled: z.boolean() });
export const memberLearningQuery = z.object({
  view: z.enum(['self', 'children']).optional(), child: id.optional(), childAfter: id.optional(),
  after: id.optional(), course: id.optional(),
}).refine(({ view, child, childAfter, after, course }) => {
  if ((child || childAfter) && view !== 'children') return false;
  return !(after || course) || view === 'self' || (view === 'children' && Boolean(child));
});
export const memberLearningCourse = z.object({
  id, subjectLabel: text(160), title: text(140), summary: text(1200, true), state: z.literal('PUBLISHED'),
}).transform(({ id, subjectLabel, title, summary }) => ({ id, subjectLabel, title, summary }));
export const memberLearningCoursePage = z.array(memberLearningCourse).max(MEMBER_LEARNING_PAGE + 1);
const lesson = z.object({
  id, position: z.number().int().min(1).max(200), title: text(140), body: text(18000, true),
});
export const memberLearningDetail = z.object({ course: memberLearningCourse, lessons: z.array(lesson).max(200) })
  .refine(({ lessons }) => new Set(lessons.map((item) => item.id)).size === lessons.length &&
    lessons.every((item, index) => !index || item.position > lessons[index - 1].position));
export type MemberLearningQuery = z.output<typeof memberLearningQuery>;
type Course = z.output<typeof memberLearningCourse>;

export function orderedMemberCourses(courses: Course[], after?: string) {
  let previous = after;
  for (const course of courses) {
    if (previous && course.id <= previous) return false;
    previous = course.id;
  }
  return true;
}
export function memberLearningUrl(school: string, scope: MemberLearningQuery = {}) {
  const base = '/workspace/' + school + '/my-learning';
  const params = new URLSearchParams({
    ...(scope.view ? { view: scope.view } : {}), ...(scope.child ? { child: scope.child } : {}),
    ...(scope.childAfter ? { childAfter: scope.childAfter } : {}), ...(scope.after ? { after: scope.after } : {}),
    ...(scope.course ? { course: scope.course } : {}),
  });
  return params.size ? base + '?' + params : base;
}
