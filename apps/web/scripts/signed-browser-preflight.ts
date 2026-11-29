import { chromium } from '@playwright/test';
import { checkSignedBrowser } from '../lib/signed-browser-preflight.ts';

async function main() {
  const result = await checkSignedBrowser((options) => chromium.launch(options), process.env);
  console.log('Signed Chromium preflight: ' + result + '.');
  if (result !== 'ready') process.exitCode = 1;
}

void main().catch(() => {
  console.log('Signed Chromium preflight: unexpected-failure.');
  process.exitCode = 1;
});
