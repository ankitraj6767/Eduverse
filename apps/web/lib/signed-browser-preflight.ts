import { signedChromiumLaunchOptions } from './signed-browser-launch.ts';

type BlankBrowser = {
  newPage(): Promise<{ evaluate(readBlank: () => boolean): Promise<boolean> }>;
  close(): Promise<void>;
};

export type SignedBrowserPreflightResult =
  | 'ready' | 'configuration-rejected' | 'sandbox-unavailable'
  | 'launch-failed' | 'blank-page-failed' | 'close-failed';

export async function checkSignedBrowser(
  launch: (options: { chromiumSandbox: true; timeout: number }) => Promise<BlankBrowser>,
  env: Readonly<Record<string, string | undefined>>,
): Promise<SignedBrowserPreflightResult> {
  let options: ReturnType<typeof signedChromiumLaunchOptions>;
  try {
    options = signedChromiumLaunchOptions(env);
  } catch {
    return 'configuration-rejected';
  }

  let browser: BlankBrowser;
  try {
    browser = await launch({ ...options, timeout: 9_000 });
  } catch (error) {
    // Recognize only Chromium's fixed diagnostic. Never return the exception,
    // stack, command, paths, or stderr; don't infer other sandbox failures.
    return error instanceof Error && error.message.includes('No usable sandbox!')
      ? 'sandbox-unavailable'
      : 'launch-failed';
  }

  let ready = false;
  try {
    const page = await browser.newPage();
    ready = await page.evaluate(() => document.URL === 'about:blank');
  } catch {
    // A process launch alone doesn't prove renderer initialization.
  }

  try {
    await browser.close();
  } catch {
    return 'close-failed';
  }
  return ready ? 'ready' : 'blank-page-failed';
}
