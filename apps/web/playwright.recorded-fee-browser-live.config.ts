import {defineConfig,devices} from '@playwright/test';
import {signedChromiumLaunchOptions} from './lib/signed-browser-launch.ts';
if(process.env.EDUVERSE_RECORDED_FEE_SIGNED_BROWSER!=='1')throw new Error('Use the explicitly approved disposable recorded-fee browser launcher.');
export default defineConfig({
 testDir:'./qa-recorded-fee-browser-live',workers:1,retries:0,repeatEach:1,timeout:240_000,
 use:{...devices['Desktop Chrome'],browserName:'chromium',baseURL:'http://localhost:3000',
  launchOptions:signedChromiumLaunchOptions(),trace:'off',screenshot:'off',video:'off'},
});
