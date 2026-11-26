import assert from 'node:assert/strict';
import test from 'node:test';
import { learningCompletionItem, learningProgressSchema, matchesLearningProgress, ownLessonCompletionTarget } from '../lib/member-learning-progress-contracts.ts';

const id = (n: number) => '3aac953d-f0d0-4d26-b7f4-' + String(n).padStart(12, '0');
const done = (n: number) => ({ lessonId: id(n), completedOn: '2026-11-26', privateMetadata: 'omit' });
test('self-only completion target and exact school-local dates are required', () => {
  const target = { schoolId: id(1), courseId: id(2), lessonId: id(3) };
  assert.ok(ownLessonCompletionTarget.safeParse(target).success);
  assert.ok(!ownLessonCompletionTarget.safeParse({ ...target, child: id(3) }).success);
  assert.ok(!ownLessonCompletionTarget.safeParse({ ...target, lessonId: 'invalid' }).success);
  assert.deepEqual(learningCompletionItem.parse(done(3)), { lessonId: id(3), completedOn: '2026-11-26' });
  assert.ok(!learningCompletionItem.safeParse({ ...done(3), completedOn: '2026-11-26T00:00:00Z' }).success);
  assert.ok(!learningCompletionItem.safeParse({ ...done(3), completedOn: '2026-02-30' }).success);
});
test('progress matches exactly the current ordered published lessons and never treats mismatches as zero', () => {
  const lessons = [{ id: id(1) }, { id: id(2) }, { id: id(3) }];
  const progress = (completed: ReturnType<typeof done>[]) => learningProgressSchema.parse({ lessonCount: 3, completed });
  assert.ok(matchesLearningProgress(progress([]), lessons));
  assert.ok(matchesLearningProgress(progress([done(1), done(3)]), lessons));
  assert.ok(!matchesLearningProgress(progress([done(3), done(1)]), lessons));
  assert.ok(!matchesLearningProgress(progress([done(7)]), lessons));
  assert.ok(!matchesLearningProgress(progress([done(1)]), [{ id: id(1) }, { id: id(2) }]));
  assert.ok(!learningProgressSchema.safeParse({ lessonCount: 0, completed: [] }).success);
  assert.ok(!learningProgressSchema.safeParse({ lessonCount: 2, completed: [done(1), done(1)] }).success);
  assert.ok(!learningProgressSchema.safeParse({ lessonCount: 1, completed: [done(1), done(2)] }).success);
});
