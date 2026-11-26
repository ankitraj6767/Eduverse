import { test } from 'node:test';
import assert from 'node:assert/strict';
import { admissionCaseSchema, caseHistory, enrollmentInput, intake, moveInput, outcomeLabels } from '../lib/admission-contracts.ts';

const pipelineId = 'ab300000-0000-4000-8000-000000000001';

test('admission intake, state and enrollment protect distinct identifiers and revisions', () => {
  assert.equal(intake.parse({pipelineId, reference: 'CASE-QA-001', applicantName: ' Applicant '}).applicantName, 'Applicant');
  assert.equal(intake.safeParse({pipelineId, reference: 'case/unsafe', applicantName: 'Applicant'}).success, false);
  assert.equal(moveInput.safeParse({targetStage: 'new', expectedRevision: '9007199254740992'}).success, false);
  assert.equal(moveInput.safeParse({targetStage: 'offer-review', expectedRevision: '2'}).success, true);
  assert.equal(moveInput.safeParse({targetStage: 'Offer approved', expectedRevision: '2'}).success, false);
  assert.deepEqual(enrollmentInput.parse({studentNumber: 'REG.01', expectedRevision: '0'}), {studentNumber: 'REG.01', expectedRevision: 0});
  assert.equal(admissionCaseSchema.safeParse({id: pipelineId, pipelineId, reference: 'case1', applicantName: 'Synthetic',
    stageKey: 'accept', stageLabel: 'Offer accepted', outcome: 'ENROLLED', revision: 1}).success, false);
  assert.equal(outcomeLabels.ADMITTED, 'Approved');
  assert.equal(caseHistory.safeParse({revision: 0, previousStage: null, nextStage: 'start', occurredAt: '2025-01-01T12:00:00Z'}).success, true);
});
