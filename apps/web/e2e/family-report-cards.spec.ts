import { expect, test, type APIRequestContext, type Locator, type Page } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850';
const base = orchard + '/my-report-cards';
const trace = 'http://127.0.0.1:8024/health/family-reports';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const otherChild = '636ab583-65cb-4dd6-82fa-afc117433481';
const reportId = '12f96c77-4e5e-4284-9c34-000000000001';
const reportTerm = '713ee52c-9c91-490c-b306-000000000001';
const mark = '8.25 / 10 points · Grade A';
const own = base + '?mode=student';
const family = base + '?mode=children&child=' + child;
const report = (root: string, version = 2) => root + '&report=' + reportId + '&version=' + version;
type ReportRead = { detail: boolean; linkedChild: string | null; term: string | null; exact?: true; replacementRecheckUnavailable?: true };
async function reportReads(request: APIRequestContext): Promise<ReportRead[]> {
  const reply = await request.get(trace);
  expect(reply.ok()).toBeTruthy();
  return reply.json();
}
const childList: ReportRead = { detail: false, linkedChild: child, term: null };
const childDetail: ReportRead = { detail: true, linkedChild: child, term: reportTerm, exact: true };

const currentReleaseLink = { name: 'Open current released report', exact: true } as const;
async function expectVerifiedCurrentRelease(recovery: Locator, href: string) {
  await expect(recovery.getByRole('status')).toHaveText('This link does not open the current released version. Open the current report or return to this list.');
  const current = recovery.getByRole('link', currentReleaseLink);
  await expect(current).toBeVisible();
  await expect(current).toHaveAttribute('href', href);
}

async function expectPrivateReleaseRecovery(page: Page, url: string, currentHref: string) {
  const response = await page.goto(url);
  expect(response?.status()).toBe(200);
  expect(response?.headers()['cache-control']).toContain('no-store');
  const recovery = page.getByRole('region', { name: 'A newer report version is available', exact: true });
  await expect(recovery.getByRole('heading')).toBeVisible();
  await expectVerifiedCurrentRelease(recovery, currentHref);
  await expect(recovery.getByRole('link', { name: 'Back to released reports', exact: true })).toHaveAttribute('href', family);
  await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: /Download PDF|Print report card|Check report availability/ })).toHaveCount(0);
  await expect(page.getByRole('link', { name: /Open report card/ })).toHaveCount(0);
  const body = await response?.text();
  for (const canary of ['Synthetic Learner', 'Fixture Progress Summary', 'Literal comment', mark, 'private-fixture-report@example.test'])
    expect(body).not.toContain(canary);
}

async function signIn(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('guardian deliberately chooses child and release, with ordered text, print layout and no eager data', async ({ page, context, request, browser, baseURL }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await signIn(page);
  const before = await (await request.get(trace)).json();
  await page.goto(orchard);
  await page.getByRole('link', { name: 'My report cards', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'My report cards' })).toBeVisible();
  await expect(page.getByText('Synthetic Learner', { exact: true })).toHaveCount(0);
  await expect(page.getByText(mark, { exact: true })).toHaveCount(0);
  expect(await (await request.get(trace)).json()).toEqual(before);
  await page.getByRole('link', { name: 'Choose a linked child' }).click();
  await expect(page.getByText('Synthetic Learner', { exact: true })).toBeVisible();
  expect(await (await request.get(trace)).json()).toEqual(before);
  await page.getByRole('link', { name: 'View reports for Synthetic Learner' }).click();
  const reports = page.getByRole('region', { name: 'Released reports Linked child: Synthetic Learner', exact: true });
  await expect(reports.getByRole('heading', { name: 'Released reports', exact: true })).toBeVisible();
  await expect(reports.getByText('Synthetic Learner', { exact: true })).toBeVisible();
  await expect(page.getByText(mark)).toHaveCount(0);
  const lastPage = page.getByRole('navigation', { name: 'Report card pages' });
  await lastPage.getByRole('link', { name: 'Next page' }).click();
  await expect(page.getByRole('link', { name: 'Open report card for Report Term 21, Fixture Progress Summary, version 2' })).toBeVisible();
  await lastPage.getByRole('link', { name: 'First page' }).click();
  const selected = page.getByRole('link', { name: 'Open report card for Report Term 01, Fixture Progress Summary, version 2' });
  await expect(selected).toHaveAttribute('href', report(family));
  const raw = await page.goto(report(family));
  expect(raw?.headers()['cache-control']).toContain('no-store');
  const card = page.getByRole('article', { name: 'Released report card' });
  await expect(card.getByText(mark)).toBeVisible();
  await expect(card.getByText('<strong>Literal comment</strong>', { exact: false })).toBeVisible();
  await expect(card.locator('strong').filter({ hasText: 'Literal comment' })).toHaveCount(0);
  await expect(card.getByRole('heading', { level: 3 })).toHaveText(['Teacher note', 'Released examination results', 'Attendance tally']);
  await expect(page.locator('body')).not.toContainText('private-fixture-report@example.test');
  await page.setViewportSize({ width: 320, height: 780 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  await page.emulateMedia({ media: 'print' });
  await expect(page.getByRole('button', { name: 'Print report card' })).toBeHidden();
  await expect(card.getByText(mark)).toBeVisible();
  await page.emulateMedia({ media: 'screen' });
  // Warmed by the authorized guardian above; no session from that context may reach this visitor.
  const beforePublic = await reportReads(request);
  const visitor = await browser.newContext({ baseURL });
  try {
    const visitorPage = await visitor.newPage();
    const schoolWebsite = await visitorPage.goto('/schools/orchard');
    expect(schoolWebsite?.status()).toBe(200);
    await expect(visitorPage.getByRole('heading', { name: 'Orchard Learning School', exact: true })).toBeVisible();
    for (const url of ['/schools/orchard', report(family), report(family, 1)]) {
      if (url !== '/schools/orchard') {
        await visitorPage.goto(url);
        await expect(visitorPage).toHaveURL(new URL('/workspace', baseURL).href);
        await expect(visitorPage.getByRole('heading', { name: 'Sign in to Eduverse', exact: true })).toBeVisible();
      }
      await expect(visitorPage.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
      await expect(visitorPage.getByRole('link', currentReleaseLink)).toHaveCount(0);
      await expect(visitorPage.getByRole('button', { name: /Download PDF|Print report card/ })).toHaveCount(0);
      const html = await visitorPage.content();
      for (const canary of ['Synthetic Learner', 'Fixture Progress Summary', 'Literal comment', mark])
        expect(html).not.toContain(canary);
    }
    expect(await reportReads(request)).toEqual(beforePublic);
  } finally {
    await visitor.close();
  }
  const beforeStale = await reportReads(request);
  await expectPrivateReleaseRecovery(page, report(family, 1), report(family, 2));
  const afterStale = [...beforeStale, childList];
  expect(await reportReads(request)).toEqual(afterStale);
  expect((await page.goto(report(base + '?mode=children&child=' + otherChild)))?.status()).toBe(404);
  await expect(page.getByRole('link', currentReleaseLink)).toHaveCount(0);
  expect((await page.goto(own))?.status()).toBe(404);
  await expect(page.getByRole('link', currentReleaseLink)).toHaveCount(0);
  expect((await page.goto(foreign + '/my-report-cards'))?.status()).toBe(404);
  await expect(page.getByRole('link', currentReleaseLink)).toHaveCount(0);
  expect(await reportReads(request)).toEqual(afterStale);

  const pdfTrace = 'http://127.0.0.1:8024/health/report-pdf';
  const beforePdf = await (await request.get(pdfTrace)).json();
  try {
    expect((await request.post(trace, { data: { mismatch: true } })).ok()).toBeTruthy();
    const mismatch = await page.goto(report(family));
    expect(mismatch?.status()).toBe(404);
    expect(mismatch?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
    await expect(page.getByRole('heading', { name: 'A newer report version is available' })).toHaveCount(0);
    await expect(page.getByRole('button', { name: /Download PDF|Print report card|Check report availability/ })).toHaveCount(0);
    await expect(page.getByRole('link', { name: /Open report card/ })).toHaveCount(0);
    await expect(page.getByRole('link', currentReleaseLink)).toHaveCount(0);
    const mismatchBody = await mismatch?.text();
    for (const canary of ['Synthetic Learner', 'Fixture Progress Summary', 'Literal comment', mark, 'private-fixture-report@example.test'])
      expect(mismatchBody).not.toContain(canary);
    const afterMismatch = [...afterStale, childList, childDetail];
    expect(await reportReads(request)).toEqual(afterMismatch);

    expect((await request.post(trace, { data: { mismatch: false, advanceAfterList: true } })).ok()).toBeTruthy();
    await expectPrivateReleaseRecovery(page, report(family), report(family, 3));
    const afterRace = [...afterMismatch, childList, childDetail, childList];
    expect(await reportReads(request)).toEqual(afterRace);
    await page.getByRole('link', { name: 'Back to released reports', exact: true }).click();
    await expect(page.getByRole('link', { name: 'Open report card for Report Term 01, Fixture Progress Summary, version 3' }))
      .toHaveAttribute('href', report(family, 3));
    await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
    const afterManual = [...afterRace, childList];
    expect(await reportReads(request)).toEqual(afterManual);

    expect((await request.post(trace, { data: { advanceAfterList: false, linked: false } })).ok()).toBeTruthy();
    expect((await page.goto(report(family)))?.status()).toBe(404);
    await expect(page.getByRole('article')).toHaveCount(0);
    await expect(page.getByRole('link', currentReleaseLink)).toHaveCount(0);
    expect(await reportReads(request)).toEqual(afterManual);
    expect(await (await request.get(pdfTrace)).json()).toEqual(beforePdf);
  } finally {
    await request.post(trace, { data: { mismatch: false, advanceAfterList: false, linked: true, released: true } });
  }
});

test('verified student can see own release, while an unlinked staff account cannot browse reports', async ({ page, browser, baseURL, request }) => {
  await signIn(page);
  expect((await page.goto(base))?.status()).toBe(404);
  const student = await browser.newContext({ baseURL });
  try {
    await student.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const ownPage = await student.newPage();
    await signIn(ownPage);
    await ownPage.goto(base);
    await expect(ownPage.getByRole('link', { name: 'Choose a linked child' })).toHaveCount(0);
    await expect(ownPage.getByText('Fixture Student', { exact: true })).toHaveCount(0);
    await ownPage.getByRole('link', { name: 'View my report cards' }).click();
    await expect(ownPage.getByRole('link', { name: 'Open report card for Report Term 01, Fixture Progress Summary, version 2' }))
      .toHaveAttribute('href', report(own));
    const beforeExact = await reportReads(request);
    const exactResponse = await ownPage.goto(report(own));
    expect(exactResponse?.status()).toBe(200);
    expect(exactResponse?.headers()['cache-control']).toContain('no-store');
    await expect(ownPage.getByRole('article').getByText('Fixture Student', { exact: true })).toBeVisible();
    const beforeRejected = [...beforeExact, { detail: false, linkedChild: null, term: null },
      { detail: true, linkedChild: null, term: reportTerm, exact: true }];
    expect(await reportReads(request)).toEqual(beforeRejected);
    expect((await ownPage.goto(report(family)))?.status()).toBe(404);
    await expect(ownPage.getByRole('link', currentReleaseLink)).toHaveCount(0);
    expect(await reportReads(request)).toEqual(beforeRejected);
    expect((await request.post(trace, { data: { released: false } })).ok()).toBeTruthy();
    expect((await ownPage.goto(report(own)))?.status()).toBe(404);
    await expect(ownPage.getByRole('article')).toHaveCount(0);
    await expect(ownPage.getByRole('link', currentReleaseLink)).toHaveCount(0);
    expect(await reportReads(request)).toEqual([...beforeRejected, { detail: false, linkedChild: null, term: null }]);
  } finally {
    await request.post(trace, { data: { mismatch: false, linked: true, released: true } });
    await student.close();
  }
});

test('guardian retries a temporarily unavailable linked-child report page without losing its cursor', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await signIn(page);
  const availabilityTrace = 'http://127.0.0.1:8024/health/family-report-availability';
  const pdfTrace = 'http://127.0.0.1:8024/health/report-pdf';
  try {
    expect((await request.post(trace, { data: { listOutage: true, linked: true, released: true } })).ok()).toBeTruthy();
    await page.goto(base);
    await page.getByRole('link', { name: 'Choose a linked child', exact: true }).click();
    await page.getByRole('link', { name: 'View reports for Synthetic Learner', exact: true }).click();
    const list = page.getByRole('navigation', { name: 'Report card pages', exact: true });
    const next = list.getByRole('link', { name: 'Next page', exact: true });
    const after = '12f96c77-4e5e-4284-9c34-000000000020';
    const exact = family + '&after=' + after;
    await expect(next).toHaveAttribute('href', exact);

    const before = await reportReads(request);
    const pdfBefore = await (await request.get(pdfTrace)).json();
    const availabilityBefore = await (await request.get(availabilityTrace)).json();
    const response = page.waitForResponse((res) => res.request().isNavigationRequest() && new URL(res.url()).pathname === base &&
      new URL(res.url()).searchParams.get('after') === after);
    await next.click();
    const outage = await response;
    expect(outage.headers()['cache-control']).toContain('no-store');
    const recovery = page.getByRole('region', { name: 'Could not verify this page of released reports', exact: true });
    await expect(recovery.getByRole('alert')).toHaveText('Reload the list for the same selection. No report or download was opened.');
    const retry = recovery.getByRole('link', { name: 'Reload released reports', exact: true });
    await expect(retry).toHaveAttribute('href', exact);
    await expect(page.getByRole('link', { name: /Open report card/ })).toHaveCount(0);
    await expect(page.getByRole('button', { name: /Download PDF|Print report card|Check report availability/ })).toHaveCount(0);
    await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
    await expect(page.getByRole('link', currentReleaseLink)).toHaveCount(0);
    const body = await outage.text();
    for (const canary of ['Synthetic hidden report-list cause', 'Synthetic Learner', 'Fixture Progress Summary', 'Literal comment', mark])
      expect(body).not.toContain(canary);
    expect(await reportReads(request)).toEqual([...before, { ...childList, unavailableAfter: after }]);
    expect(await (await request.get(pdfTrace)).json()).toEqual(pdfBefore);
    expect(await (await request.get(availabilityTrace)).json()).toEqual(availabilityBefore);

    expect((await request.post(trace, { data: { listOutage: false } })).ok()).toBeTruthy();
    await retry.click();
    await expect(page).toHaveURL(exact);
    const restored = page.getByRole('region', { name: 'Released reports Linked child: Synthetic Learner', exact: true });
    await expect(restored.getByRole('link', { name: 'Open report card for Report Term 21, Fixture Progress Summary, version 2', exact: true })).toBeVisible();
    await expect(restored.getByRole('link', { name: 'Open report card for Report Term 01, Fixture Progress Summary, version 2', exact: true })).toHaveCount(0);
    const afterListRecovery = [...before, { ...childList, unavailableAfter: after }, childList];
    expect(await reportReads(request)).toEqual(afterListRecovery);
    const reportOnPage = restored.getByRole('link', { name: 'Open report card for Report Term 21, Fixture Progress Summary, version 2', exact: true });
    const entry = exact + '&report=12f96c77-4e5e-4284-9c34-000000000021&version=2';
    await expect(reportOnPage).toHaveAttribute('href', entry);
    expect((await request.post(trace, { data: { listOutage: true } })).ok()).toBeTruthy();
    await reportOnPage.click();
    await expect(page).toHaveURL(entry);
    await expect(recovery.getByRole('alert')).toHaveText('Try the same report again or reload its list. No report or download was opened.');
    const retryEntry = recovery.getByRole('link', { name: 'Retry this report', exact: true });
    await expect(retryEntry).toHaveAttribute('href', entry);
    await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
    await expect(page.getByRole('link', currentReleaseLink)).toHaveCount(0);
    const afterExactOutage = [...afterListRecovery, { ...childList, unavailableAfter: after }];
    expect(await reportReads(request)).toEqual(afterExactOutage);

    expect((await request.post(trace, { data: { listOutage: false } })).ok()).toBeTruthy();
    await retryEntry.click();
    await expect(page).toHaveURL(entry);
    await expect(page.getByRole('article', { name: 'Released report card' }).getByText('Report Term 21', { exact: true })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Back to released reports', exact: true })).toHaveAttribute('href', exact);
    expect(await reportReads(request)).toEqual([...afterExactOutage, childList, {
      detail: true, linkedChild: child, term: '713ee52c-9c91-490c-b306-000000000021', exact: true,
    }]);
    expect(await (await request.get(pdfTrace)).json()).toEqual(pdfBefore);
    expect(await (await request.get(availabilityTrace)).json()).toEqual(availabilityBefore);
  } finally {
    expect((await request.post(trace, { data: { listOutage: false, linked: true, released: true } })).ok()).toBeTruthy();
  }
});

for (const linkProof of ['outage', 'partial', 'ranged'] as const) {
  test('guardian retries the same exact bookmark for ' + linkProof + ', not after revocation', async ({ page, context, request }) => {
    await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    await signIn(page);
    const writes: string[] = [];
    page.on('request', (request) => {
      if (request.method() !== 'GET') writes.push(request.method());
    });
    const pdfTrace = 'http://127.0.0.1:8024/health/report-pdf';
    const availabilityTrace = 'http://127.0.0.1:8024/health/family-report-availability';
    const counts = async () => Promise.all([reportReads(request), (await request.get(pdfTrace)).json(),
      (await request.get(availabilityTrace)).json()]);
    // A saved report on the second report page with a known previous child-page cursor.
    const childAfter = '636ab583-65cb-4dd6-82fa-afc117433481';
    const after = '12f96c77-4e5e-4284-9c34-000000000020';
    const cursor = '12f96c77-4e5e-4284-9c34-000000000021';
    const bookmark = family + '&childAfter=' + childAfter + '&after=' + after + '&report=' + cursor + '&version=2';
    async function noReport(response: Awaited<ReturnType<Page['goto']>>, previous: Awaited<ReturnType<typeof counts>>) {
      expect(response?.headers()['cache-control']).toContain('no-store');
      await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
      await expect(page.getByRole('link', { name: /Open report card|View reports for/ })).toHaveCount(0);
      await expect(page.getByRole('button', { name: /Download PDF|Print report card|Check report availability/ })).toHaveCount(0);
      const html = await response?.text();
      for (const canary of ['Synthetic Learner', 'Synthetic sibling canary', 'Synthetic linkage failure canary',
        'Fixture Progress Summary', 'Report Term 21', mark]) expect(html).not.toContain(canary);
      expect(await counts()).toEqual(previous);
    }
    try {
      const before = await counts();
      expect((await request.post(trace, { data: { linkProof } })).ok()).toBeTruthy();
      const response = await page.goto(bookmark);
      expect(response?.status()).toBe(200);
      const neutral = page.getByRole('region', { name: 'Could not verify linked students', exact: true });
      await expect(neutral.getByRole('alert')).toHaveText('No linked student or report was opened. Retry the same selection.');
      await expect(neutral.getByRole('link', { name: 'Retry this selection', exact: true })).toHaveAttribute('href', bookmark);
      await noReport(response, before);

      expect((await request.post(trace, { data: { linkProof: 'normal' } })).ok()).toBeTruthy();
      await page.getByRole('link', { name: 'Retry this selection', exact: true }).click();
      await expect(page).toHaveURL(bookmark);
      await expect(page.getByRole('article', { name: 'Released report card' }).getByText('Report Term 21', { exact: true })).toBeVisible();
      expect(await counts()).toEqual([
        [...before[0], childList, { detail: true, linkedChild: child, term: '713ee52c-9c91-490c-b306-000000000021', exact: true }],
        before[1], before[2],
      ]);
      const afterRecovery = await counts();
      expect((await request.post(trace, { data: { linkProof: 'sibling-only' } })).ok()).toBeTruthy();
      const denied = await page.goto(bookmark);
      expect(denied?.status()).toBe(404);
      await expect(page.getByRole('link', { name: 'Retry this selection', exact: true })).toHaveCount(0);
      await noReport(denied, afterRecovery);
      expect(writes).toEqual([]);
    } finally {
      expect((await request.post(trace, { data: { linkProof: 'normal' } })).ok()).toBeTruthy();
    }
  });
}

test('a later-page report Back resets on session loss and needs fresh permission to reopen that list', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await signIn(page);
  const childAfter = otherChild;
  const after = '12f96c77-4e5e-4284-9c34-000000000020';
  const cursor = '12f96c77-4e5e-4284-9c34-000000000021';
  const expectedList = family + '&childAfter=' + childAfter + '&after=' + after;
  const entry = expectedList + '&report=' + cursor + '&version=2';
  const link = { name: 'Open report card for Report Term 21, Fixture Progress Summary, version 2', exact: true } as const;
  const article = page.getByRole('article', { name: 'Released report card' });

  try {
    expect((await request.post(trace, { data: { linkProof: 'normal', linked: true, released: true } })).ok()).toBe(true);
    await page.goto(entry);
    await expect(article.getByText('Report Term 21', { exact: true })).toBeVisible();
    const back = page.getByRole('link', { name: 'Back to released reports', exact: true });
    await expect(back).toHaveAttribute('href', expectedList);
    const heldList = await back.getAttribute('href');
    if (!heldList) throw new Error('Expected the current report list link');
    const before = await reportReads(request);

    // Keep the private report open, then simulate an expired loopback session.
    const cookie = 'eduverse-session';
    expect((await context.cookies()).some(item => item.name === cookie)).toBe(true);
    await context.clearCookies({ name: cookie });
    const backNavigation = page.waitForRequest(item =>
      item.method() === 'GET' && item.isNavigationRequest() &&
      new URL(item.url()).pathname + new URL(item.url()).search === heldList);
    await back.click();
    await backNavigation;
    await expect(page).toHaveURL('/workspace');
    await expect(page.getByRole('heading', { name: 'Sign in to Eduverse', exact: true })).toBeVisible();
    await expect(article).toHaveCount(0);
    await expect(page.getByRole('link', link)).toHaveCount(0);
    expect(await reportReads(request)).toEqual(before);

    // The same guardian can sign in, but this selection is no longer authorized.
    expect((await request.post(trace, { data: { linkProof: 'sibling-only' } })).ok()).toBe(true);
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a school', exact: true })).toBeVisible();
    await expect(page).toHaveURL('/workspace');
    await expect(page.getByRole('link', link)).toHaveCount(0);
    expect(await reportReads(request)).toEqual(before);

    // Deliberate opening of the previously saved list URL still needs fresh linkage.
    const denied = await page.goto(heldList);
    expect(denied?.status()).toBe(404);
    expect(denied?.headers()['cache-control']).toContain('no-store');
    await expect(article).toHaveCount(0);
    await expect(page.getByRole('link', { name: /Open report card|View reports for/ })).toHaveCount(0);
    const refused = await denied?.text();
    for (const marker of ['Synthetic Learner', 'Synthetic sibling canary', 'Report Term 21', mark]) {
      expect(refused).not.toContain(marker);
    }
    expect(await reportReads(request)).toEqual(before);

    expect((await request.post(trace, { data: { linkProof: 'normal' } })).ok()).toBe(true);
    await page.goto(heldList);
    await expect(page).toHaveURL(expectedList);
    const list = page.getByRole('region', { name: 'Released reports Linked child: Synthetic Learner', exact: true });
    await expect(list.getByRole('link', link)).toHaveAttribute('href', entry);
    await expect(list.getByRole('link', { name: /Report Term 01,/ })).toHaveCount(0);
    await expect(article).toHaveCount(0);
    expect(await reportReads(request)).toEqual([...before, childList]);
  } finally {
    expect((await request.post(trace, { data: { linkProof: 'normal', linked: true, released: true } })).ok()).toBe(true);
  }
});

test('guardian can retry an exact report when the replacement recheck temporarily fails', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await signIn(page);
  const pdfTrace = 'http://127.0.0.1:8024/health/report-pdf';
  const availabilityTrace = 'http://127.0.0.1:8024/health/family-report-availability';
  const pdfBefore = await (await request.get(pdfTrace)).json();
  const availabilityBefore = await (await request.get(availabilityTrace)).json();
  const before = await reportReads(request);
  try {
    expect((await request.post(trace, { data: { advanceAfterList: true, replacementListOutage: true } })).ok()).toBeTruthy();
    const response = await page.goto(report(family));
    expect(response?.status()).toBe(200);
    expect(response?.headers()['cache-control']).toContain('no-store');
    const retryPanel = page.getByRole('region', { name: 'Could not verify this released report', exact: true });
    await expect(retryPanel.getByRole('alert')).toHaveText('No report or download was opened. You can try this link again or go back to the list.');
    await expect(page.getByRole('link', currentReleaseLink)).toHaveCount(0);
    const retry = retryPanel.getByRole('link', { name: 'Retry this report', exact: true });
    await expect(retry).toHaveAttribute('href', report(family));
    await expect(retryPanel.getByRole('link', { name: 'Back to released reports', exact: true })).toHaveAttribute('href', family);
    await expect(page.getByRole('heading', { name: 'A newer report version is available' })).toHaveCount(0);
    await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: /Open report card/ })).toHaveCount(0);
    await expect(page.getByRole('button', { name: /Download PDF|Print report card|Check report availability/ })).toHaveCount(0);
    const body = await response?.text();
    for (const canary of ['Synthetic Learner', 'Fixture Progress Summary', 'Literal comment', mark,
      'private-fixture-report@example.test', 'Synthetic hidden replacement recheck cause']) expect(body).not.toContain(canary);
    const afterOutage = [...before, childList, childDetail, { ...childList, replacementRecheckUnavailable: true }];
    expect(await reportReads(request)).toEqual(afterOutage);

    expect((await request.post(trace, { data: { replacementListOutage: false } })).ok()).toBeTruthy();
    const retried = page.waitForResponse((item) => item.request().isNavigationRequest() && item.url() === response?.url());
    await retry.click();
    expect((await retried).status()).toBe(200);
    const confirmed = page.getByRole('region', { name: 'A newer report version is available', exact: true });
    await expectVerifiedCurrentRelease(confirmed, report(family, 3));
    await expect(confirmed.getByRole('link', { name: 'Back to released reports', exact: true })).toHaveAttribute('href', family);
    await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
    expect(await reportReads(request)).toEqual([...afterOutage, childList]);
    expect(await (await request.get(pdfTrace)).json()).toEqual(pdfBefore);
    expect(await (await request.get(availabilityTrace)).json()).toEqual(availabilityBefore);
  } finally {
    expect((await request.post(trace, { data: { advanceAfterList: false, replacementListOutage: false } })).ok()).toBeTruthy();
  }
});

for (const mode of ['partial', 'ranged', 'empty', 'denied'] as const)
  test('exact linked report after a replacement recheck: ' + mode, async ({ page, context, request }) => {
    await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    await signIn(page);
    const pdfTrace = 'http://127.0.0.1:8024/health/report-pdf';
    const availabilityTrace = 'http://127.0.0.1:8024/health/family-report-availability';
    const pdfBefore = await (await request.get(pdfTrace)).json();
    const availabilityBefore = await (await request.get(availabilityTrace)).json();

    try {
      await page.goto(family);
      const selected = page.getByRole('link', { name: 'Open report card for Report Term 01, Fixture Progress Summary, version 2', exact: true });
      const entry = report(family);
      await expect(selected).toHaveAttribute('href', entry);
      const before = await reportReads(request);
      expect((await request.post(trace, { data: { advanceAfterList: true, replacementListOutage: mode } })).ok()).toBeTruthy();
      const navigation = page.waitForResponse(item => {
        const url = new URL(item.url());
        return item.request().isNavigationRequest() && url.pathname + url.search === entry;
      });
      await selected.click();
      const response = await navigation;
      await expect(page).toHaveURL(entry);
      const recoverable = mode === 'partial' || mode === 'ranged';
      expect(response.status()).toBe(recoverable ? 200 : 404);
      expect(response.headers()['cache-control']).toContain('no-store');
      await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
      await expect(page.getByRole('button', { name: /Download PDF|Print report card|Check report availability/ })).toHaveCount(0);
      await expect(page.getByRole('link', currentReleaseLink)).toHaveCount(0);
      await expect(page.getByRole('link', { name: /Open report card/ })).toHaveCount(0);
      const body = await response.text();
      for (const canary of ['Synthetic Learner', 'Fixture Progress Summary', 'Literal comment', mark, 'private-fixture-report@example.test'])
        expect(body).not.toContain(canary);

      const recheck = [...before, childList, childDetail, { ...childList, replacementRecheck: mode }];
      expect(await reportReads(request)).toEqual(recheck);
      const retry = page.getByRole('link', { name: 'Retry this report', exact: true });
      const back = page.getByRole('link', { name: 'Back to released reports', exact: true });
      if (!recoverable) {
        await expect(retry).toHaveCount(0);
        await expect(back).toHaveCount(0);
      } else {
        const panel = page.getByRole('region', { name: 'Could not verify this released report', exact: true });
        await expect(panel).toBeVisible();
        await expect(retry).toHaveAttribute('href', entry);
        await expect(back).toHaveAttribute('href', family);
        expect((await request.post(trace, { data: { replacementListOutage: false } })).ok()).toBeTruthy();
        await retry.click();
        await expectVerifiedCurrentRelease(page.getByRole('region', { name: 'A newer report version is available', exact: true }), report(family, 3));
        await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
        expect(await reportReads(request)).toEqual([...recheck, childList]);
      }
      expect(await (await request.get(pdfTrace)).json()).toEqual(pdfBefore);
      expect(await (await request.get(availabilityTrace)).json()).toEqual(availabilityBefore);
    } finally {
      expect((await request.post(trace, { data: { advanceAfterList: false, replacementListOutage: false } })).ok()).toBeTruthy();
    }
  });

test('verified learner must manually choose a replacement after an exact own release changes', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await signIn(page);
  const ownList: ReportRead = { detail: false, linkedChild: null, term: null };
  const ownExact: ReportRead = { detail: true, linkedChild: null, term: reportTerm, exact: true };
  const pdfTrace = 'http://127.0.0.1:8024/health/report-pdf';
  const pdfBefore = await (await request.get(pdfTrace)).json();
  try {
    await page.goto(own);
    const saved = page.getByRole('link', { name: 'Open report card for Report Term 01, Fixture Progress Summary, version 2', exact: true });
    await expect(saved).toHaveAttribute('href', report(own));
    const before = await reportReads(request);
    expect((await request.post(trace, { data: { advanceOwnAfterList: true } })).ok()).toBeTruthy();
    // Act on the old link. Its first authorized list snapshot is still v2,
    // but the intervening release makes the exact v2 read unavailable.
    const response = await page.goto(report(own));
    expect(response?.status()).toBe(200);
    expect(response?.headers()['cache-control']).toContain('no-store');
    const recovery = page.getByRole('region', { name: 'A newer report version is available', exact: true });
    await expectVerifiedCurrentRelease(recovery, report(own, 3));
    const back = recovery.getByRole('link', { name: 'Back to released reports', exact: true });
    await expect(back).toHaveAttribute('href', own);
    await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: /Open report card/ })).toHaveCount(0);
    await expect(page.getByRole('button', { name: /Download PDF|Print report card|Check report availability/ })).toHaveCount(0);
    const body = await response?.text();
    for (const privateValue of ['Fixture Student', 'Literal comment', mark, 'private-fixture-report@example.test'])
      expect(body).not.toContain(privateValue);
    const afterRace = [...before, ownList, ownExact, ownList];
    expect(await reportReads(request)).toEqual(afterRace);

    await back.click();
    await expect(page).toHaveURL(own);
    await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
    const current = page.getByRole('link', { name: 'Open report card for Report Term 01, Fixture Progress Summary, version 3', exact: true });
    await expect(current).toHaveAttribute('href', report(own, 3));
    await expect(saved).toHaveCount(0);
    expect(await reportReads(request)).toEqual([...afterRace, ownList]);
    await current.click();
    await expect(page).toHaveURL(report(own, 3));
    const card = page.getByRole('article', { name: 'Released report card' });
    await expect(card.getByText('Report Term 01', { exact: true })).toBeVisible();
    await expect(card.getByText('Fixture Student', { exact: true })).toBeVisible();
    expect(await reportReads(request)).toEqual([...afterRace, ownList, ownList, ownExact]);
    expect(await (await request.get(pdfTrace)).json()).toEqual(pdfBefore);
  } finally {
    expect((await request.post(trace, { data: { advanceOwnAfterList: false } })).ok()).toBeTruthy();
  }
});

test('guardian keeps the prior report through staff draft and approval, then selects its replacement', async ({ page, browser, baseURL, request }) => {
  const learner = 'daf6859c-c5c8-4414-a29f-30c1fce67bd7';
  const year = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
  const term = '49a2ba43-f560-472a-a6e3-87d6c9e1cb29';
  const selection = 'e38c7013-2664-4151-af44-dabb2cba94e4';
  const familyList = base + '?mode=children&child=' + learner;
  const selectedReport = (version: number) => familyList + '&report=' + selection + '&version=' + version;
  const priorRemarks = 'Previously released synthetic remarks';
  const successorRemarks = 'Synthetic successor version remarks';
  const staffTrace = 'http://127.0.0.1:8024/health/report-card-review';
  const reviewWrites = async () => (await (await request.get(staffTrace)).json()).putCalls;
  const familyListRead: ReportRead = { detail: false, linkedChild: learner, term: null };
  const familyDetailRead: ReportRead = { detail: true, linkedChild: learner, term, exact: true };
  const guardian = await browser.newContext({ baseURL });
  try {
    expect((await request.post(trace, { data: { crossCheckReview: true } })).ok()).toBe(true);
    const start = (await reviewWrites()).length;
    await guardian.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const guardianPage = await guardian.newPage();
    await signIn(page);
    await signIn(guardianPage);
    await page.goto(orchard + '/report-cards/' + year + '/' + term + '/' + learner + '/review');
    const review = page.getByRole('form', { name: 'Review actions' });
    const card = guardianPage.getByRole('article', { name: 'Released report card' });
    const prior = guardianPage.getByRole('link', { name: 'Open report card for Fixture report term, Complete report template, version 1', exact: true });
    const successor = guardianPage.getByRole('link', { name: 'Open report card for Fixture report term, Complete report template, version 2', exact: true });
    await expect(page.getByText('Version 1 remains released.', { exact: false })).toBeVisible();
    await expect(review.getByRole('radio', { name: 'Approve version 2' })).toBeVisible();
    await guardianPage.goto(base);
    await guardianPage.getByRole('link', { name: 'Choose a linked child' }).click();
    await guardianPage.getByRole('link', { name: 'View reports for Synthetic review learner' }).click();
    await expect(prior).toHaveAttribute('href', selectedReport(1));
    await expect(successor).toHaveCount(0);
    await prior.click();
    await expect(card.getByText(priorRemarks)).toBeVisible();
    await expect(guardianPage.getByText(successorRemarks)).toHaveCount(0);

    await review.getByRole('radio', { name: 'Approve version 2' }).check();
    await review.getByRole('checkbox').check();
    await review.getByRole('button', { name: 'Approve version 2' }).click();
    await expect(review.getByRole('status')).toContainText('Version 2 approved. It has not been released');
    const beforeApprovedRead = await reportReads(request);
    const approved = await guardianPage.reload();
    expect(approved?.status()).toBe(200);
    expect(approved?.headers()['cache-control']).toContain('no-store');
    await expect(card.getByText(priorRemarks)).toBeVisible();
    await expect(guardianPage.getByText(successorRemarks)).toHaveCount(0);
    expect(await reportReads(request)).toEqual([...beforeApprovedRead, familyListRead, familyDetailRead]);

    await review.getByRole('radio', { name: 'Release version 2' }).check();
    await review.getByRole('checkbox').check();
    await review.getByRole('button', { name: 'Release version 2' }).click();
    await expect(review.getByRole('status')).toContainText('Version 2 released for verified students and linked guardians');
    const beforeStale = await reportReads(request);
    const stale = await guardianPage.reload();
    expect(stale?.status()).toBe(200);
    expect(stale?.headers()['cache-control']).toContain('no-store');
    await expect(guardianPage).toHaveURL(selectedReport(1));
    const recovery = guardianPage.getByRole('region', { name: 'A newer report version is available', exact: true });
    await expectVerifiedCurrentRelease(recovery, selectedReport(2));
    await expect(recovery.getByRole('link', { name: 'Back to released reports', exact: true })).toHaveAttribute('href', familyList);
    await expect(card).toHaveCount(0);
    await expect(guardianPage.getByRole('button', { name: /Download PDF|Print report card/ })).toHaveCount(0);
    const html = await stale?.text();
    expect(html).not.toContain(priorRemarks);
    expect(html).not.toContain(successorRemarks);
    expect(await reportReads(request)).toEqual([...beforeStale, familyListRead]);

    await recovery.getByRole('link', { name: 'Back to released reports', exact: true }).click();
    await expect(successor).toHaveAttribute('href', selectedReport(2));
    await expect(prior).toHaveCount(0);
    await expect(card).toHaveCount(0);
    await successor.click();
    await expect(card.getByText(successorRemarks)).toBeVisible();
    await expect(guardianPage.getByText(priorRemarks)).toHaveCount(0);
    expect(await reportReads(request)).toEqual([...beforeStale, familyListRead, familyListRead, familyListRead, familyDetailRead]);
    const writes = (await reviewWrites()).slice(start);
    expect(writes.map(({ action, version, expectedReviewRevision }: { action: string; version: number; expectedReviewRevision: number }) =>
      [action, version, expectedReviewRevision])).toEqual([
      ['APPROVE', 2, 0], ['RELEASE', 2, 1],
    ]);
  } finally {
    await guardian.close();
    expect((await request.post(trace, { data: { crossCheckReview: false } })).ok()).toBe(true);
  }
});
