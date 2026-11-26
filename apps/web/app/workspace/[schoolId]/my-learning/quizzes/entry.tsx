import 'server-only';

import { key } from '../../../../../lib/auth';
import { memberQuizUrl } from '../../../../../lib/member-quiz-contracts';
import { sealMemberQuiz } from '../../../../../lib/member-quiz-ticket';

export async function MemberQuizEntry({ school, token, course, child, childAfter }: {
  school: string; token: string; course: string; child?: string; childAfter?: string;
}) {
  const selection = await sealMemberQuiz(key(), token, school, child ? { kind: 'guardian-list', course, child, childAfter } :
    { kind: 'student-list', course });
  return <p><a className="button secondary" href={memberQuizUrl(school, selection)}>{child ? 'View quiz scores' : 'Open course quizzes'}</a></p>;
}
