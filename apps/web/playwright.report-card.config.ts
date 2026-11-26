import { defineConfig } from '@playwright/test';

// Separate from mandatory browser acceptance: API-only, real synthetic services.
export default defineConfig({ testDir: './qa-live', workers: 1, timeout: 75_000, use: {trace: 'off'} });
