import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { Children, isValidElement, type ReactNode, type ReactElement } from 'react';
import ts from 'typescript';
import type { ConferenceOutcome } from '../app/workspace/[schoolId]/my-conferences/actions.ts';

const external = createRequire(import.meta.url);
const source = fileURLToPath(new URL('../app/workspace/[schoolId]/my-conferences/review-form.tsx', import.meta.url));
const school = '4585cbaa-c382-46a8-be50-000000000001';
const selection = 'exact-synthetic-reviewed-ticket';
const success: ConferenceOutcome = { kind: 'success', message: 'Conference reserved.' };
const uncertain: ConferenceOutcome = { kind: 'error', message: 'Review this reservation again if appropriate.' };

function find(node: ReactNode, type: string): ReactElement<Record<string, unknown>> | undefined {
  for (const child of Children.toArray(node)) {
    if (!isValidElement<{children?: ReactNode}>(child)) continue;
    if (child.type === type) return child;
    const nested = find(child.props.children, type);
    if (nested) return nested;
  }
}

function fixture(operation: 'book' | 'cancel' = 'book') {
  const calls: unknown[] = [], results: Array<(result: ConferenceOutcome) => void> = [];
  const states: unknown[] = [], transitions: Promise<void>[] = [], refs: { current: unknown }[] = [];
  const effects: (() => void)[] = [];
  let stateIndex = 0, refIndex = 0;
  const { outputText, diagnostics } = ts.transpileModule(readFileSync(source, 'utf8'), {
    fileName: source, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS,
      jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, ignoreDeprecations: '6.0' },
  });
  assert.deepEqual(diagnostics, []);
  const module = { exports: {} };
  compileFunction(outputText, ['require', 'module', 'exports'], { filename: source })((name: string) => {
    if (name === './actions') return { confirmMemberConference: (input: unknown) => {
      calls.push(input);
      return new Promise<ConferenceOutcome>((resolve) => { results.push(resolve); });
    } };
    if (name === 'react') return {
      useState: (initial: unknown) => {
        const index = stateIndex++;
        if (!(index in states)) states[index] = initial;
        return [states[index], (next: unknown) => { states[index] = next; }];
      },
      useRef: (initial: unknown) => refs[refIndex++] ?? (refs[refIndex - 1] = { current: initial }),
      useEffect: (effect: () => void) => effects.push(effect),
      useSyncExternalStore: (_subscribe: unknown, snapshot: () => boolean) => snapshot(),
      useTransition: () => [false, (work: () => Promise<void>) => { transitions.push(work()); }],
    };
    return external(name);
  }, module, module.exports);
  const { ConferenceReviewForm } = module.exports as typeof import('../app/workspace/[schoolId]/my-conferences/review-form.tsx');
  const render = () => {
    stateIndex = 0; refIndex = 0; effects.length = 0;
    const form = ConferenceReviewForm({ school, selection, operation });
    const onSubmit = form.props.onSubmit as (event: { preventDefault: () => void }) => void;
    const checkbox = find(form.props.children, 'input');
    const button = find(form.props.children, 'button');
    const message = find(form.props.children, 'p');
    for (const effect of effects) effect();
    return { submit: () => onSubmit({ preventDefault: () => {} }), check: () => {
      assert.ok(checkbox);
      (checkbox.props.onChange as (event: { target: { checked: boolean } }) => void)({ target: { checked: true } });
    }, button, message };
  };
  return { calls, render, async settle(result: ConferenceOutcome) {
    const resolve = results.shift();
    const transition = transitions.shift();
    assert.ok(resolve && transition);
    resolve(result); await transition;
  } };
}

test('the same uncommitted submit snapshot dispatches only one exact conference confirmation', async () => {
  for (const operation of ['book', 'cancel'] as const) {
    const f = fixture(operation);
    f.render().check();
    const present = f.render();
    present.submit();
    present.submit(); // same event-handler snapshot, before React commits pending state
    assert.deepEqual(f.calls, [{ school, selection, confirmed: true }]);
    await f.settle(success);
    present.submit(); // terminal receipt has resolved, before the next DOM commit
    assert.equal(f.calls.length, 1);
    assert.equal(f.render().button, undefined);
  }
});

test('an uncertain acknowledgement does not auto-resend; published retry remains a deliberate fresh click', async () => {
  const f = fixture();
  f.render().check();
  const previous = f.render();
  previous.submit();
  await f.settle(uncertain);
  previous.submit();
  assert.equal(f.calls.length, 1);
  const retry = f.render();
  assert.ok(retry.button);
  assert.equal(f.calls.length, 1);
  retry.submit();
  retry.submit();
  assert.equal(f.calls.length, 2);
  await f.settle(success);
  assert.equal(f.render().button, undefined);
});
