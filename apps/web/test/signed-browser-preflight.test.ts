import assert from 'node:assert/strict';
import { test } from 'node:test';

import { checkSignedBrowser } from '../lib/signed-browser-preflight.ts';

test('uses only the local signed chromium sandbox, blank renderer and clean close', async () => {
  const operations: string[] = [];
  const actual = await checkSignedBrowser(async (options) => {
    assert.deepEqual(options, { chromiumSandbox: true, timeout: 9000 });
    operations.push('launch');
    return {
      async newPage() {
        operations.push('new');
        return { async evaluate(callback) {
          assert.match(String(callback), /document\.URL === 'about:blank'/);
          operations.push('blank');
          return true;
        }};
      },
      async close() { operations.push('close'); },
    };
  }, {});
  assert.equal(actual, 'ready');
  assert.deepEqual(operations, ['launch', 'new', 'blank', 'close']);
});

test('existing unsupported remote or executable overrides cannot launch a renderer', async () => {
  let launched = false;
  const result = await checkSignedBrowser(async () => {
    launched = true;
    throw new Error('unexpected browser launch');
  }, { PW_TEST_CONNECT_WS_ENDPOINT: 'synthetic-only' });
  assert.equal(result, 'configuration-rejected');
  assert.equal(launched, false);
});

test('launch errors can report only a known sandbox category or generic failure', async () => {
  assert.equal(await checkSignedBrowser(async () => {
    throw new Error('No usable sandbox! synthetic-private-path');
  }, {}), 'sandbox-unavailable');
  assert.equal(await checkSignedBrowser(async () => {
    throw new Error('synthetic-private-path');
  }, {}), 'launch-failed');
});

test('blank failure is not green and still closes the browser', async () => {
  let closed = 0;
  assert.equal(await checkSignedBrowser(async () => ({
    async newPage() { throw new Error('synthetic-private-path'); },
    async close() { closed++; },
  }), {}), 'blank-page-failed');
  assert.equal(closed, 1);
});

test('a ready renderer does not pass if the browser did not close', async () => {
  assert.equal(await checkSignedBrowser(async () => ({
    async newPage() { return { async evaluate() { return true; } }; },
    async close() { throw new Error('synthetic-private-path'); },
  }), {}), 'close-failed');
});
