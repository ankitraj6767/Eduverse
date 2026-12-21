import { defineConfig, devices } from '@playwright/test';

const api = 'http://127.0.0.1:8024';
const baseURL = 'http://127.0.0.1:3024';

export default defineConfig({
  testDir: './e2e',
  metadata: { receiptCopyRuntime: 'next-dev' },
  workers: 1,
  timeout: 60_000,
  use: {
    ...devices['Desktop Chrome'], baseURL,
    launchOptions: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE ?
      { executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE } : {},
  },
  webServer: [
    { command: 'node e2e/fixture.mjs', url: api + '/health', reuseExistingServer: false },
    {
      command: 'npm run dev -- --hostname 127.0.0.1 --port 3024',
      url: baseURL,
      reuseExistingServer: false,
      timeout: 180_000,
      env: {
        EDUVERSE_WEB_ORIGIN: baseURL, EDUVERSE_API_ORIGIN: api,
        EDUVERSE_PUBLIC_WEB_ORIGIN: 'https://schools.example.test',
        EDUVERSE_ALLOW_LOCAL_HTTP: '1', EDUVERSE_OIDC_ISSUER: api,
        EDUVERSE_OIDC_CLIENT_ID: 'fixture', EDUVERSE_OIDC_CLIENT_SECRET: 'non-secret-test-value',
        EDUVERSE_SESSION_KEY: Buffer.alloc(32, 93).toString('base64url'),
      },
    },
  ],
});
