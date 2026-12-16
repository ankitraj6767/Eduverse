import { defineConfig, devices } from '@playwright/test';

const fixture = 'http://127.0.0.1:8024';
const apiBarrier = 'http://127.0.0.1:8025';
const web = 'http://127.0.0.1:3024';

export default defineConfig({
  testDir: './qa-guardian-transport-delivery',
  testMatch: 'race.spec.ts',
  workers: 1,
  retries: 0,
  timeout: 60_000,
  outputDir: process.env.EDUVERSE_GUARDIAN_OUTPUT_DIR,
  reporter: 'dot',
  use: { ...devices['Desktop Chrome'], baseURL: web, trace: 'off', screenshot: 'off', video: 'off' },
  webServer: [
    { command: 'node e2e/fixture.mjs', url: fixture + '/health', reuseExistingServer: false },
    {
      command: 'npm run dev -- --hostname 127.0.0.1 --port 3024',
      port: 3024, reuseExistingServer: false, timeout: 180_000,
      env: {
        EDUVERSE_WEB_ORIGIN: web, EDUVERSE_API_ORIGIN: apiBarrier, EDUVERSE_ALLOW_LOCAL_HTTP: '1',
        EDUVERSE_OIDC_ISSUER: fixture, EDUVERSE_OIDC_CLIENT_ID: 'fixture',
        EDUVERSE_OIDC_CLIENT_SECRET: 'non-secret-test-value',
        EDUVERSE_SESSION_KEY: Buffer.alloc(32, 93).toString('base64url'),
      },
    },
  ],
});
