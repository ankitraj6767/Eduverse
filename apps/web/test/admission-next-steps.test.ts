import { test } from 'node:test';
import assert from 'node:assert/strict';
import { admissionNextSteps } from '../lib/admission-next-steps.ts';

const workflow = {
  stages: [
    {key: 'initial', label: 'Intake', outcome: 'OPEN'},
    {key: 'review', label: 'Review', outcome: 'OPEN'},
    {key: 'approve', label: 'Approve', outcome: 'ADMITTED'},
    {key: 'reject', label: 'Reject', outcome: 'REJECTED'},
  ],
  transitions: [
    {fromStage: 'initial', toStage: 'review'},
    {fromStage: 'initial', toStage: 'reject'},
    {fromStage: 'review', toStage: 'approve'},
  ],
} as const;
const initial = {stageKey: 'initial', outcome: 'OPEN'} as const;
const review = {stageKey: 'review', outcome: 'OPEN'} as const;
const approved = {stageKey: 'approve', outcome: 'ADMITTED'} as const;
const rejected = {stageKey: 'reject', outcome: 'REJECTED'} as const;
const decide = 'admissions.decide';
const transition = 'admissions.transition';
const enroll = 'admissions.enroll';
const create = 'students.create';
const read = 'students.read';
const model = (record: typeof initial | typeof review | typeof approved | typeof rejected, grants: string[], enrolled = false) =>
  admissionNextSteps(record, workflow, new Set(grants), enrolled);

test('transition-only staff can continue review but must hand a decision to authorized staff', () => {
  assert.deepEqual(model(initial, [transition]), {
    stages: [{key: 'review', label: 'Review', outcome: 'OPEN'}],
    moveStatus: 'decision-restricted', enrollmentStatus: 'not-approved',
  });
  assert.deepEqual(model(review, [transition]), {
    stages: [], moveStatus: 'decision-restricted', enrollmentStatus: 'not-approved',
  });
});

test('decision permission never grants a move by itself', () => {
  for (const grants of [[], [decide]]) {
    assert.deepEqual(model(initial, grants), {
      stages: [], moveStatus: 'read-only', enrollmentStatus: 'not-approved',
    });
  }
});

test('authorized staff get only the targets from the current exact stage', () => {
  assert.deepEqual(model(initial, [transition, decide]), {
    stages: [
      {key: 'review', label: 'Review', outcome: 'OPEN'},
      {key: 'reject', label: 'Reject', outcome: 'REJECTED'},
    ],
    moveStatus: 'available', enrollmentStatus: 'not-approved',
  });
  assert.deepEqual(model(review, [transition, decide]).stages, [{key: 'approve', label: 'Approve', outcome: 'ADMITTED'}]);
  assert.deepEqual(model(rejected, [transition, decide, enroll, create, read]), {
    stages: [], moveStatus: 'no-moves', enrollmentStatus: 'not-approved',
  });
});

test('approval never implies enrollment and all existing permissions remain necessary', () => {
  assert.equal(model(approved, [enroll, create, read]).enrollmentStatus, 'available');
  assert.equal(model(approved, [enroll, create, read], true).enrollmentStatus, 'enrolled');
  assert.equal(model(approved, [enroll, read]).enrollmentStatus, 'read-only');
  assert.equal(model(approved, [create, read]).enrollmentStatus, 'read-only');
  assert.equal(model(initial, [enroll, create, read]).enrollmentStatus, 'not-approved');
});

test('without student-read access the model does not disclose whether enrollment exists', () => {
  assert.equal(model(approved, [enroll, create], true).enrollmentStatus, 'not-visible');
  assert.equal(model(approved, [enroll, create], false).enrollmentStatus, 'not-visible');
});

test('when there are no mapped targets, no actionable stage is invented', () => {
  assert.deepEqual(admissionNextSteps(initial, {stages: workflow.stages, transitions: []},
    new Set([transition, decide]), false), {stages: [], moveStatus: 'no-moves', enrollmentStatus: 'not-approved'});
});

test('the display model preserves the original form visibility across the full permission matrix', () => {
  const relevant = [transition, decide, enroll, create, read];
  for (const record of [initial, review, approved, rejected]) {
    for (let mask = 0; mask < 1 << relevant.length; mask++) {
      const grants = relevant.filter((_, index) => (mask & (1 << index)) !== 0);
      for (const alreadyEnrolled of [false, true]) {
        const state = model(record, grants, alreadyEnrolled);
        const expectedTargets = workflow.stages.filter((stage) =>
          workflow.transitions.some((move) => move.fromStage === record.stageKey && move.toStage === stage.key)
          && (stage.outcome === 'OPEN' || grants.includes(decide)),
        );
        assert.equal(state.stages.length > 0, grants.includes(transition) && expectedTargets.length > 0);
        assert.equal(state.enrollmentStatus === 'available', record.outcome === 'ADMITTED'
          && !alreadyEnrolled && grants.includes(enroll) && grants.includes(create) && grants.includes(read));
      }
    }
  }
});

test('terminal snapshots never expose a sibling move action alongside enrollment', () => {
  const grants = new Set([transition, decide, enroll, create, read]);
  const inconsistentWorkflow = {...workflow, transitions: [
    ...workflow.transitions,
    {fromStage: 'approve', toStage: 'review'},
  ]};
  const model = admissionNextSteps(approved, inconsistentWorkflow, grants, false);
  assert.deepEqual(model.stages, []);
  assert.equal(model.moveStatus, 'no-moves');
  assert.equal(model.enrollmentStatus, 'available');
  assert.equal(admissionNextSteps(approved, inconsistentWorkflow, grants, true).enrollmentStatus, 'enrolled');
});
