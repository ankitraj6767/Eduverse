import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { homeworkDraftDigest, sameCurrentHomeworkDraft, normalizedFeedbackComment } from '../lib/homework-draft-digest.ts';

const draft = { submissionRevision: 2, score: 8, maxScore: 10, comment: '\u3000Review with evidence\u001c' };
const reviewed = { expectedNext: 6, digest: homeworkDraftDigest(draft) };
const stored = { ...draft, comment: 'Review with evidence', published: false, revision: 6 };

test('exact saved, unpublished next revision matches the reviewed normalized score and answer version', () => {
  assert.equal(normalizedFeedbackComment(draft.comment), stored.comment);
  assert.equal(normalizedFeedbackComment('\u00a0not JS trim\u2007'), '\u00a0not JS trim\u2007');
  assert.equal(sameCurrentHomeworkDraft(reviewed, stored), true);
  assert.equal(homeworkDraftDigest(stored), reviewed.digest);
});

test('missing, same, newer, released or edited feedback cannot confirm the reviewed draft', () => {
  for (const row of [null, { ...stored, revision: 5 }, { ...stored, revision: 7 },
    { ...stored, published: true }, { ...stored, submissionRevision: 3 }, { ...stored, score: 9 },
    { ...stored, maxScore: 11 }, { ...stored, comment: 'Changed feedback' }])
    assert.equal(sameCurrentHomeworkDraft(reviewed, row), false);
});
