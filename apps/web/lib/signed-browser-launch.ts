const unsupportedOverrides = [
  'PLAYWRIGHT_CHROMIUM_EXECUTABLE',
  'PW_TEST_CONNECT_WS_ENDPOINT',
  'PW_TEST_CONNECT_HEADERS',
  'PW_TEST_CONNECT_EXPOSE_NETWORK',
  'SELENIUM_REMOTE_URL',
] as const;

export function signedChromiumLaunchOptions(env: Readonly<Record<string, string | undefined>> = process.env) {
  for (const name of unsupportedOverrides) {
    if (env[name] !== undefined) {
      throw new Error(`Signed browser acceptance requires local Playwright Chromium; unset ${name}.`);
    }
  }
  return { chromiumSandbox: true } as const;
}
