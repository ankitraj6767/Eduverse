import { z } from 'zod';

export const MEMBER_QUIZ_PAGE = 24;
const id = z.uuid().refine((value) => value === value.toLowerCase());
const title = z.string().trim().min(1).max(140).refine((value) => !/\p{Cc}/u.test(value));
const choice = z.string().trim().min(1).max(280).refine((value) => !/\p{Cc}/u.test(value));
const prompt = z.string().trim().min(1).max(1000).refine((value) => !/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]/.test(value));
const opaque = z.string().min(80).max(3500).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const picks = z.array(z.number().int().min(0).max(5)).min(1).max(50);
const course = { course: id };
const child = { child: id, childAfter: id.optional(), ...course };
export const memberQuizQuery = z.strictObject({ selection: opaque, edit: z.literal('1').optional() });
export const prepareMemberQuizInput = z.strictObject({ school: id, selection: opaque, picks });
export const confirmMemberQuizInput = z.strictObject({ school: id, selection: opaque, confirmed: z.literal(true) });
export const memberQuizSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('student-list'), ...course, after: id.optional() }),
  z.object({ kind: z.literal('student-paper'), ...course, quiz: id }),
  z.object({ kind: z.literal('student-review'), ...course, quiz: id, picks, operationId: id,
    fingerprint: z.string().regex(/^[a-f0-9]{64}$/) }),
  z.object({ kind: z.literal('guardian-list'), ...child, after: id.optional() }),
  z.object({ kind: z.literal('guardian-score'), ...child, quiz: id, title, after: id.optional() }),
]);

export const memberQuiz = z.object({ id, title, state: z.literal('PUBLISHED'),
  revision: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER) });
const question = z.object({
  id, position: z.number().int().min(1).max(50), prompt, choices: z.array(choice).min(2).max(6),
}).refine(({ choices }) => new Set(choices.map((item) => item.toLowerCase())).size === choices.length);
export const memberQuizPaper = z.object({ quiz: memberQuiz, questions: z.array(question).min(1).max(50) })
  .refine(({ questions }) => questions.every(({ position }, index) => position === index + 1) &&
    new Set(questions.map(({ id }) => id)).size === questions.length);
export const memberQuizList = z.array(memberQuiz).max(MEMBER_QUIZ_PAGE + 1);
const scoreShape = { score: z.number().int().min(0).max(50), total: z.number().int().min(1).max(50) };
const validScore = ({ score, total }: { score: number; total: number }) => score <= total;
export const memberQuizScore = z.object(scoreShape).refine(validScore);
export const guardianQuizList = z.array(z.object({ id, title, ...scoreShape }).refine(validScore)).max(MEMBER_QUIZ_PAGE + 1);
export type MemberQuizScore = z.output<typeof memberQuizScore>;
export type MemberQuizPaper = z.output<typeof memberQuizPaper>;
export type MemberQuizSelection = z.output<typeof memberQuizSelection>;
export type StudentReview = Extract<MemberQuizSelection, { kind: 'student-review' }>;
export function orderedQuizList(items: { id: string }[], after?: string) {
  let previous = after;
  return items.every(({ id }) => {
    if (previous && id <= previous) return false;
    previous = id;
    return true;
  });
}
export function exactQuizAnswers(paper: MemberQuizPaper, selections: number[]) {
  if (selections.length !== paper.questions.length || !picks.safeParse(selections).success) return null;
  if (paper.questions.some((item, index) => selections[index] >= item.choices.length)) return null;
  return paper.questions.map((item, index) => ({ questionId: item.id, choiceIndex: selections[index] }));
}
export function memberQuizUrl(school: string, selection: string, edit = false) {
  return '/workspace/' + school + '/my-learning/quizzes?' + new URLSearchParams({ selection, ...(edit ? { edit: '1' } : {}) });
}
