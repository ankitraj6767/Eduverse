import 'server-only';

import { z } from 'zod';
import { ApiError, response } from './api';
import {
  MEMBER_QUIZ_PAGE, guardianQuizList, memberQuizList, memberQuizPaper, memberQuizScore, orderedQuizList, type MemberQuizScore,
} from './member-quiz-contracts';

const base = (school: string, course: string, child?: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-learning' +
  (child ? '/children/' + z.uuid().parse(child) : '') + '/courses/' + z.uuid().parse(course);
const paging = (after?: string) => '?' + new URLSearchParams({ limit: String(MEMBER_QUIZ_PAGE + 1),
  ...(after ? { after: z.uuid().parse(after) } : {}) });
export async function readMemberQuizList(token: string, school: string, course: string, after?: string, child?: string) {
  const path = base(school, course, child) + (child ? '/quiz-scores' : '/quizzes') + paging(after);
  const body = await (await response(path, token)).json();
  const rows = child ? guardianQuizList.parse(body) : memberQuizList.parse(body);
  if (!orderedQuizList(rows, after)) throw new Error('Unexpected quiz list');
  return rows;
}
export async function readMemberQuizPaper(token: string, school: string, course: string, quiz: string) {
  const path = base(school, course) + '/quizzes/' + z.uuid().parse(quiz);
  const paper = memberQuizPaper.parse(await (await response(path, token)).json());
  if (paper.quiz.id !== quiz) throw new Error('Unexpected quiz paper');
  return paper;
}
type ScoreResult = { kind: 'saved'; score: MemberQuizScore } | { kind: 'missing' } | { kind: 'unavailable' };
export async function readMemberQuizScore(token: string, school: string, course: string, quiz: string, child?: string): Promise<ScoreResult> {
  const path = base(school, course, child) + '/quizzes/' + z.uuid().parse(quiz) + (child ? '/score' : '/attempt');
  try { return { kind: 'saved', score: memberQuizScore.parse(await (await response(path, token)).json()) }; }
  catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 404) return { kind: 'missing' };
      if ([401, 403].includes(cause.status)) throw cause;
    }
    return { kind: 'unavailable' };
  }
}
export async function submitMemberQuiz(token: string, school: string, course: string, quiz: string,
  operationId: string, answers: Array<{ questionId: string; choiceIndex: number }>) {
  const path = base(school, course) + '/quizzes/' + z.uuid().parse(quiz) + '/attempt';
  const res = await response(path, token, { operationId, answers }, 'POST');
  if (res.status !== 201 && res.status !== 200) throw new Error('Unexpected quiz attempt response');
  const score = memberQuizScore.parse(await res.json());
  if (score.total !== answers.length) throw new Error('Unexpected quiz attempt summary');
  return score;
}
