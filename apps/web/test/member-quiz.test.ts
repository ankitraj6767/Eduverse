import assert from 'node:assert/strict';
import test from 'node:test';
import { exactQuizAnswers, guardianQuizList, memberQuizPaper, memberQuizScore, orderedQuizList,
  confirmMemberQuizInput, type StudentReview } from '../lib/member-quiz-contracts.ts';
import { openMemberQuiz, quizFingerprint, sealMemberQuiz } from '../lib/member-quiz-ticket.ts';

const id = (n: number) => '7c1a54ee-304a-4129-b19e-' + String(n).padStart(12, '0');
const quiz = { id: id(1), title: 'Fixture quiz', state: 'PUBLISHED', revision: 3 };
const questions = [1, 2].map((position) => ({ id: id(position+10), position,
  prompt: '<b>Read as text</b>\nSecond line', choices: ['One', 'Two'], correctIndex: 1, secret: 'not learner data' }));
test('quiz paper never retains keys and complete reviewed answers map to the exact ordered question IDs', () => {
  const paper = memberQuizPaper.parse({ quiz, questions });
  assert.ok(!Object.hasOwn(paper.questions[0], 'correctIndex'));
  assert.ok(!Object.hasOwn(paper.questions[0], 'secret'));
  assert.deepEqual(exactQuizAnswers(paper, [1, 0]), [{ questionId: id(11), choiceIndex: 1 }, { questionId: id(12), choiceIndex: 0 }]);
  assert.equal(exactQuizAnswers(paper, [1]), null);
  assert.equal(exactQuizAnswers(paper, [2, 0]), null);
  assert.ok(!memberQuizPaper.safeParse({ quiz, questions: questions.toReversed() }).success);
  assert.ok(!memberQuizPaper.safeParse({ quiz: { ...quiz, state: 'DRAFT' }, questions }).success);
  assert.equal(quizFingerprint(paper), quizFingerprint(memberQuizPaper.parse({ quiz, questions: questions.map((q) => ({ ...q, correctIndex: 0 })) })));
  assert.notEqual(quizFingerprint(paper), quizFingerprint(memberQuizPaper.parse({ quiz, questions: [questions[0], { ...questions[1], choices: ['Three', 'Four'] }] })));
});
test('guardian projections contain only published quiz score summaries and enforce safe bounds', () => {
  const rows = guardianQuizList.parse([{ id: id(1), title: 'Fixture quiz', score: 1, total: 2, questions }]);
  assert.deepEqual(rows, [{ id: id(1), title: 'Fixture quiz', score: 1, total: 2 }]);
  assert.deepEqual(memberQuizScore.parse({ score: 1, total: 2, correctIndex: 1, questions }), { score: 1, total: 2 });
  assert.ok(!memberQuizScore.safeParse({ score: 3, total: 2 }).success);
  assert.ok(!orderedQuizList([...rows, ...rows]));
});
test('encrypted review preserves one operation and answers, tenant/session boundaries and explicit confirmation', async () => {
  const key = Buffer.alloc(32, 212), token = 'synthetic quiz session';
  const review: StudentReview = { kind: 'student-review', course: id(2), quiz: id(1),
    picks: [1, 0], operationId: id(3), fingerprint: quizFingerprint(memberQuizPaper.parse({ quiz, questions })) };
  const sealed = await sealMemberQuiz(key, token, id(7), review);
  assert.ok(!sealed.includes(review.operationId) && !sealed.includes(review.quiz));
  assert.deepEqual(await openMemberQuiz(key, sealed, token, id(7)), review);
  assert.deepEqual(await openMemberQuiz(key, sealed, token, id(7)), review);
  assert.equal(await openMemberQuiz(key, sealed, token + 'x', id(7)), null);
  assert.equal(await openMemberQuiz(key, sealed, token, id(8)), null);
  assert.ok(!confirmMemberQuizInput.safeParse({ school: id(7), selection: sealed, confirmed: false }).success);
  assert.ok(!confirmMemberQuizInput.safeParse({ school: id(7), selection: sealed, confirmed: true, picks: [0, 1] }).success);
});
