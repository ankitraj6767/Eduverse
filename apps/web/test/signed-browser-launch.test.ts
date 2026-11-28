import assert from 'node:assert/strict';
import test from 'node:test';
import { signedChromiumLaunchOptions } from '../lib/signed-browser-launch.ts';

test('canonical and library signed configs request local sandboxed Chromium with no custom launch flags', async () => {
  const live = (await import('../playwright.live.config.ts')).default;
  const library = (await import('../playwright.library.config.ts')).default;
  for (const config of [live, library]) {
    assert.equal(config.use?.browserName, 'chromium');
    assert.deepEqual(config.use?.launchOptions, { chromiumSandbox: true });
    assert.equal(config.use?.connectOptions, undefined);
    assert.equal(config.use?.channel, undefined);
  }
  assert.equal(live.testDir, './e2e-live');
  assert.equal(library.testDir, './qa-library-live');
});

test('signed Chromium refuses alternate browser targets without disclosing values', () => {
  assert.deepEqual(signedChromiumLaunchOptions({}), { chromiumSandbox: true });
  for (const name of [
    'PLAYWRIGHT_CHROMIUM_EXECUTABLE',
    'PW_TEST_CONNECT_WS_ENDPOINT',
    'PW_TEST_CONNECT_HEADERS',
    'PW_TEST_CONNECT_EXPOSE_NETWORK',
    'SELENIUM_REMOTE_URL',
  ]) {
    for (const value of ['', 'synthetic-private-override']) {
      assert.throws(() => signedChromiumLaunchOptions({ [name]: value }), {
        message: `Signed browser acceptance requires local Playwright Chromium; unset ${name}.`,
      });
    }
  }
});

test('both signed configs enforce their override guard when loaded directly', async () => {
  for (const [path, name] of [
    ['../playwright.live.config.ts', 'PLAYWRIGHT_CHROMIUM_EXECUTABLE'],
    ['../playwright.library.config.ts', 'PW_TEST_CONNECT_WS_ENDPOINT'],
  ]) {
    const previous = process.env[name];
    try {
      process.env[name] = 'synthetic-private-override';
      const config = new URL(path, import.meta.url);
      config.searchParams.set('case', 'reject-override');
      await assert.rejects(import(config.href), {
        message: `Signed browser acceptance requires local Playwright Chromium; unset ${name}.`,
      });
    } finally {
      if (previous === undefined) delete process.env[name];
      else process.env[name] = previous;
    }
  }
});
