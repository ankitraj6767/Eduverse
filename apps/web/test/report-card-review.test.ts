import { test } from 'node:test';
import assert from 'node:assert/strict';
import { REPORT_CARD_APPROVE, REPORT_CARD_DRAFT } from '../lib/report-card-draft-contracts.ts';
import { availableReviewActions, REPORT_CARD_PUBLISH, reportReviewInput } from '../lib/report-card-review-contracts.ts';

const state = { reviewRevision: 4, approvedVersion: 1, releasedVersion: 1 };

test('review access and exact versions gate each action independently', () => {
  assert.deepEqual(availableReviewActions(state, 2, [REPORT_CARD_DRAFT]), []);
  assert.deepEqual(availableReviewActions(state, 2, [REPORT_CARD_APPROVE]), [{ action: 'APPROVE', version: 2 }]);
  assert.deepEqual(availableReviewActions(state, 2, [REPORT_CARD_PUBLISH]), [{ action: 'WITHDRAW', version: 1 }]);
  assert.deepEqual(availableReviewActions({ ...state, approvedVersion: 2 }, 2, [REPORT_CARD_PUBLISH]),
    [{ action: 'RELEASE', version: 2 }, { action: 'WITHDRAW', version: 1 }]);
  assert.deepEqual(availableReviewActions({ ...state, reviewRevision: Number.MAX_SAFE_INTEGER }, 2, [REPORT_CARD_APPROVE]), []);
});

test('review form parses canonical exact version and revision only', () => {
  assert.deepEqual(reportReviewInput.parse({ action: 'WITHDRAW', version: '2', expectedReviewRevision: '0' }),
    { action: 'WITHDRAW', version: 2, expectedReviewRevision: 0 });
  for (const fields of [
    { version: '0', expectedReviewRevision: '0', action: 'RELEASE' },
    { version: '1e1', expectedReviewRevision: '0', action: 'APPROVE' },
    { version: '1', expectedReviewRevision: '9007199254740991', action: 'RELEASE' },
    { version: '1', expectedReviewRevision: '0', action: 'PUBLISH' },
  ]) assert.equal(reportReviewInput.safeParse(fields).success, false);
});
