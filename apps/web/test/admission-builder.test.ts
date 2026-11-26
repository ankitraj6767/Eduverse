import { test } from 'node:test';
import assert from 'node:assert/strict';
import { validatePipeline } from '../lib/admission-builder-contracts.ts';

const entry = { key: 'start', label: 'Start', entryPoint: true, outcome: 'OPEN' };
const review = { key: 'review', label: 'Review', entryPoint: false, outcome: 'OPEN' };
const terminal = { key: 'approved', label: 'Approved', entryPoint: false, outcome: 'ADMITTED' };
const transition = (fromStage: string, toStage: string) => ({ fromStage, toStage });
const valid = { label: 'Fixture workflow', stages: [entry, review, terminal],
  transitions: [transition('start', 'review'), transition('review', 'approved')] };

test('admission graph accepts branching and cycles with an exit', () => {
  const result = validatePipeline({
    ...valid,
    transitions: [...valid.transitions, transition('review', 'start'), transition('start', 'approved')],
  });
  assert.ok('draft' in result);
});
test('admission graph rejects unreachable stages, dead ends, terminal exits and duplicate edges', () => {
  const cases = [
    [{ ...valid, transitions: [transition('start', 'approved')] }, 'reachable from the entry point'],
    [{ ...valid, transitions: [transition('start', 'review'), transition('start', 'approved')] }, 'path to a final outcome'],
    [{ ...valid, transitions: [...valid.transitions, transition('approved', 'start')] }, 'cannot leave a final outcome'],
    [{ ...valid, transitions: [...valid.transitions, valid.transitions[0]] }, 'duplicate'],
    [{ ...valid, transitions: [...valid.transitions, transition('review', 'review')] }, 'cannot point to the same stage'],
    [{ ...valid, stages: [entry, { ...review, key: 'start' }, terminal] }, 'unique key'],
    [{ ...valid, stages: [{ ...entry, entryPoint: false }, review, { ...terminal, entryPoint: true }] }, 'in-progress stage'],
  ] as const;
  for (const [definition, expected] of cases) {
    const result = validatePipeline(definition);
    assert.ok('errors' in result && result.errors.some((message) => message.includes(expected)));
  }
});
