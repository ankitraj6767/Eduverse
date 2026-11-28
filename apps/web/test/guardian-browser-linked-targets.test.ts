import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import {
  assertFollowedLink, exactOwnedReport, guardianReports, guardianWeb, selectedChildLink, sibling, cedar, willow,
} from '../qa-browser-report-card-live/linked-targets.ts';

const learner = 'aa000000-0000-4000-8000-000000000001';
const otherLinked = 'aa000000-0000-4000-8000-000000000002';
const report = 'aa000000-0000-4000-8000-000000000003';
const bad = /did not preserve the selected child and requested revision/;
const child = (id: string) => guardianReports + '?mode=children&child=' + id;
const detail = (id: string, version: number) => child(id) + '&report=' + report + '&version=' + version;

test('the audit-independent browser chain keeps one exact linked child and report through both native links', () => {
  const selected = selectedChildLink(child(learner));
  assert.equal(selected.child, learner);
  assertFollowedLink(selected.url, guardianWeb + child(learner));
  for (const version of [1, 2] as const) {
    const exact = exactOwnedReport(detail(learner, version), version, selected.child);
    assertFollowedLink(exact, guardianWeb + detail(learner, version));
  }
});

test('rejects a different well-formed linked child on the named learner report link', () => {
  const selected = selectedChildLink(child(learner));
  // The old locator-plus-href checker accepted this UUID because it
  // only checked syntax and compared against one fixed denied sibling.
  assert.throws(() => exactOwnedReport(detail(otherLinked, 1), 1, selected.child), bad);
});

test('rejects another child or revision after the native link is followed', () => {
  const selected = selectedChildLink(child(learner));
  const exact = exactOwnedReport(detail(learner, 1), 1, selected.child);
  for (const landed of [child(otherLinked), detail(learner, 2), detail(otherLinked, 1),
    detail(learner, 1).replace(cedar, willow), detail(learner, 1) + '&child=' + learner]) {
    assert.throws(() => assertFollowedLink(exact, guardianWeb + landed), bad);
  }
});

test('rejects invalid or out-of-scope selection; no duplicate or continuation controls in exact first page', () => {
  for (const input of [null, child(sibling), child('missing'), child(learner) + '#fragment',
    child(learner).replace(cedar, willow), child(learner) + '&child=' + learner,
    child(learner) + '&childAfter=' + otherLinked, detail(learner, 1)]) {
    assert.throws(() => selectedChildLink(input), bad);
  }
  for (const input of [null, detail(sibling, 1), detail(learner, 2), detail(learner, 1) + '&version=1',
    detail(learner, 1).replace(report, 'missing')]) {
    assert.throws(() => exactOwnedReport(input, 1, learner), bad);
  }
});
