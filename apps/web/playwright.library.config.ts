import { defineConfig, devices } from '@playwright/test';
import { signedChromiumLaunchOptions } from './lib/signed-browser-launch.ts';

// Optional real local Keycloak/PostgreSQL; not part of fixture browser CI.
export default defineConfig({
  testDir: './qa-library-live', workers: 1, timeout: 120_000,
  use: {
    ...devices['Desktop Chrome'], baseURL: 'http://localhost:3000', trace: 'off',
    browserName: 'chromium',
    launchOptions: signedChromiumLaunchOptions(),
  },
});
