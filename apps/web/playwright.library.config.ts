import { defineConfig, devices } from '@playwright/test';

// Optional real local Keycloak/PostgreSQL; not part of fixture browser CI.
export default defineConfig({
  testDir: './qa-library-live', workers: 1, timeout: 120_000,
  use: {
    ...devices['Desktop Chrome'], baseURL: 'http://localhost:3000', trace: 'off',
    launchOptions: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE
      ? { executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE } : {},
  },
});
