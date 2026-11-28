import { defineConfig, devices } from '@playwright/test';
import { assertPrivateBrowserWorkspace } from './qa-browser-report-card-live/private-receipt.ts';
import { signedChromiumLaunchOptions } from './lib/signed-browser-launch.ts';

const scratch = process.env.EDUVERSE_QA_GUARDIAN_REPORT_WORKSPACE ?? '';
if (process.env.EDUVERSE_QA_GUARDIAN_REPORT_BROWSER !== '1') {
  throw new Error('Explicit disposable signed guardian browser workspace required.');
}
assertPrivateBrowserWorkspace(scratch);
for (const name of ['PWDEBUG', 'DEBUG', 'NODE_DEBUG', 'NODE_DEBUG_NATIVE', 'NODE_OPTIONS', 'NODE_V8_COVERAGE',
  'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'http_proxy', 'https_proxy', 'all_proxy', 'NODE_USE_ENV_PROXY']) {
  if (process.env[name] !== undefined) throw new Error('Run signed browser QA with a clean local environment.');
}

export default defineConfig({
  testDir: './qa-browser-report-card-live',
  testMatch: 'exact-linked-report.spec.ts',
  workers: 1, retries: 0, forbidOnly: true, maxFailures: 1,
  timeout: 85_000, globalTimeout: 90_000,
  outputDir: scratch + '/guardian-browser-output',
  reporter: 'list',
  preserveOutput: 'never',
  use: {
    ...devices['Desktop Chrome'],
    browserName: 'chromium',
    baseURL: 'http://localhost:3000',
    launchOptions: { ...signedChromiumLaunchOptions(), downloadsPath: scratch + '/guardian-browser-downloads' },
    actionTimeout: 8_000, navigationTimeout: 10_000,
    serviceWorkers: 'block',
    acceptDownloads: true,
    trace: 'off', screenshot: 'off', video: 'off',
  },
});
