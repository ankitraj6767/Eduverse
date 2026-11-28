import { defineConfig, devices } from '@playwright/test';
import { signedChromiumLaunchOptions } from './lib/signed-browser-launch.ts';

export default defineConfig({
  testDir: './e2e-live',
  workers: 1,
  use: {
    ...devices['Desktop Chrome'],
    browserName: 'chromium',
    baseURL: 'http://localhost:3000',
    launchOptions: signedChromiumLaunchOptions(),
  },
});
