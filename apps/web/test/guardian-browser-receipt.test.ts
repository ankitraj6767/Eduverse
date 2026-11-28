import { strict as assert } from 'node:assert';
import { chmod, link, mkdir, mkdtemp, rm, symlink, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { test } from 'node:test';
import {
  assertPrivateBrowserWorkspace, loadPrivateReceipt, parsePrivateReceipt,
} from '../qa-browser-report-card-live/private-receipt.ts';

const now = 1_795_896_000;
const password = 'a'.repeat(40); // inert test input, never used to reach a service
const header = 'eduverse-v104-guardian-report-v1';
const audit = 'qa_v104_admission_exam_report_continuity_audit';
const v2Audit = 'qa_admission_report_v2_audit';
const invalid = /Fresh, private disposable owner-gated browser receipt required/;
type Phase = 'current-v1' | 'current-v2';
const fixture = (phase: Phase = 'current-v1', at = now) =>
  [header, phase, phase === 'current-v1' ? audit : v2Audit, 'unchanged', String(at), password, ''].join('\n');

async function ownWorkspace<T>(task: (path: string, receipt: string) => Promise<T>): Promise<T> {
  const path = await mkdtemp('/tmp/edu-auth-check.');
  try { return await task(path, join(path, 'guardian-browser.receipt')); }
  finally { await rm(path, { recursive: true, force: true }); }
}

test('strictly decodes only the two exact phase/owner pairs and inclusive age boundary', () => {
  assert.deepEqual(parsePrivateReceipt(fixture(), now), {version: 1, password});
  assert.deepEqual(parsePrivateReceipt(fixture('current-v2', now - 90), now), {version: 2, password});
});

test('rejects wrong/missing phase evidence, malformed fields and altered terminators', () => {
  for (const raw of [
    '', fixture().replace(header, 'other'),
    fixture().replace('current-v1', 'current-v3'),
    fixture().replace(audit, v2Audit),
    fixture().replace(v2Audit, audit).replace('current-v1', 'current-v2'),
    fixture().replace(audit + '\n', ''), fixture().replace('unchanged', 'passed'),
    fixture().replace(password, ''), fixture().replace(password, password.toUpperCase()),
    fixture().replace(password, 'a'.repeat(41)), fixture().replace(password, 'b'.repeat(300)),
    fixture().replace(String(now), '2026-11-28'), fixture().replace(String(now), '0' + now),
    fixture().replaceAll('\n', '\r\n'), fixture().slice(0, -1), fixture() + '\n', fixture() + '\0',
  ]) assert.throws(() => parsePrivateReceipt(raw, now), invalid);
});

test('rejects stale and future timestamps with no grace, and invalid caller clocks', () => {
  for (const at of [now - 91, now + 1]) assert.throws(() => parsePrivateReceipt(fixture('current-v1', at), now), invalid);
  for (const clock of [Infinity, NaN, now + 0.5]) assert.throws(() => parsePrivateReceipt(fixture(), clock), invalid);
});

test('rejects missing and unsafe receipt files without touching any external value', async () =>
  ownWorkspace(async (path, receipt) => {
    await assert.rejects(loadPrivateReceipt(path, now), invalid);
    await writeFile(receipt, fixture(), { mode: 0o640 });
    await assert.rejects(loadPrivateReceipt(path, now), invalid);
    await chmod(receipt, 0o600);
    await link(receipt, join(path, 'link'));
    await assert.rejects(loadPrivateReceipt(path, now), invalid);
    await rm(join(path, 'link'));
    await rm(receipt);
    await mkdir(receipt);
    await assert.rejects(loadPrivateReceipt(path, now), invalid);
  }));

test('rejects both dangling and existing symlinks without following them', async () =>
  ownWorkspace(async (path, receipt) => {
    const sameFixtureTarget = join(path, 'allowed-local-target');
    await symlink(sameFixtureTarget, receipt);
    await assert.rejects(loadPrivateReceipt(path, now), invalid);
    await writeFile(sameFixtureTarget, fixture(), { mode: 0o600 });
    await assert.rejects(loadPrivateReceipt(path, now), invalid);
  }));

test('rejects overly large content and nonprivate parent or pre-existing browser paths', async () =>
  ownWorkspace(async (path, receipt) => {
    await writeFile(receipt, 'x'.repeat(257), { mode: 0o600 });
    await assert.rejects(loadPrivateReceipt(path, now), invalid);
    await chmod(path, 0o755);
    assert.throws(() => assertPrivateBrowserWorkspace(path), /workspace must be private/);
    await assert.rejects(loadPrivateReceipt(path, now), invalid);
    await chmod(path, 0o700);
    await symlink(join(path, 'not-created'), join(path, 'guardian-browser-downloads'));
    assert.throws(() => assertPrivateBrowserWorkspace(path), /workspace must be private/);
    await rm(join(path, 'guardian-browser-downloads'));
    await mkdir(join(path, 'guardian-browser-output'));
    assert.throws(() => assertPrivateBrowserWorkspace(path), /workspace must be private/);
  }));

test('exact private owned inode accepts a rechecked receipt; uid 0 explicitly refuses', async () =>
  ownWorkspace(async (path, receipt) => {
    await writeFile(receipt, fixture('current-v2'), { mode: 0o600 });
    if (process.getuid?.() === 0) {
      assert.throws(() => assertPrivateBrowserWorkspace(path), /workspace must be private/);
      await assert.rejects(loadPrivateReceipt(path, now), invalid);
    } else {
      assert.doesNotThrow(() => assertPrivateBrowserWorkspace(path));
      assert.deepEqual(await loadPrivateReceipt(path, now), {version: 2, password});
      // Playwright can have prepared its output dir by the time beforeAll loads.
      await mkdir(join(path, 'guardian-browser-output'));
      assert.deepEqual(await loadPrivateReceipt(path, now), {version: 2, password});
    }
  }));
