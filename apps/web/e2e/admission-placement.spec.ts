import { expect, test, type BrowserContext } from '@playwright/test';
import { readFile } from 'node:fs/promises';
import { attendanceCursor, attendanceDate, ids, labels, placementControl, placementCookie, placementHealth, reportTerm } from './admission-placement-fixture.mjs';

const origin = 'http://127.0.0.1:3024';
const base = '/workspace/' + ids.school;
const admission = base + '/admissions/' + ids.caseId;
const health = 'http://127.0.0.1:8024' + placementHealth;
type Counts = { enrollment: number; student: number; placement: number; roster: number; scopedAttempts: number; writesAttempted: number };

test('an enrolled admission opens its recorded roster and rejects a stale membership or wrong school', async ({ page, context, request, baseURL }) => {
  expect(baseURL).toBe(origin);
  const headers = { [placementControl]: '1' };
  const set = async (action: 'start' | 'revoke' | 'restore' | 'finish') =>
    expect((await request.post(health, { headers, data: { action } })).ok()).toBe(true);
  const counters = async (): Promise<Counts> => {
    const result = await request.get(health, { headers });
    expect(result.ok()).toBe(true);
    return result.json();
  };
  const neutralDenied = async (path: string) => {
    const response = await page.goto(path);
    expect(response?.status()).toBe(404);
    expect(response?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('heading', { name: 'This page isn’t available.', exact: true })).toBeVisible();
    await expect(page.getByRole('region', { name: 'Exact placement student', exact: true })).toHaveCount(0);
    await expect(page.getByRole('form', { name: 'Place a student', exact: true })).toHaveCount(0);
    const body = await response?.text();
    for (const value of [labels.name, labels.number, labels.original, ids.student])
      expect(body).not.toContain(value);
  };

  await set('start');
  try {
    const [name, value] = placementCookie.split('=');
    await context.addCookies([{ name: name!, value: value!, domain: '127.0.0.1', path: '/authorize', httpOnly: true }]);
    await page.goto('/workspace');
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
    await expect(page.getByRole('link', { name: /Fictional Enrolled Placement School/ })).toBeVisible();
    await expect(page.getByRole('link', { name: /Fictional Other Placement School/ })).toBeVisible();
    const before = await counters();
    const entry = await page.goto(admission);
    expect(entry?.status()).toBe(200);
    expect(entry?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('heading', { name: labels.name, exact: true })).toBeVisible();
    await expect(page.getByRole('link', { name: labels.number, exact: true })).toBeVisible();
    const continuation = page.getByRole('link', { name: 'Continue to class placement', exact: true });
    const href = await continuation.getAttribute('href');
    expect(href).toMatch(new RegExp('^' + base + '/academics\\?placement='));
    const handoff = href!;
    expect(handoff).not.toContain(ids.student);
    expect(handoff).not.toContain(ids.caseId);
    expect((await counters()).enrollment).toBe(before.enrollment + 1);
    await continuation.click();
    const student = page.getByRole('region', { name: 'Exact placement student', exact: true });
    await expect(student).toContainText(labels.name + ' (' + labels.number + ')');
    await expect(student.getByRole('link', { name: 'Back to this admission case', exact: true })).toHaveAttribute('href', admission);
    await page.getByRole('link', { name: 'View classes for ' + labels.year, exact: true }).click();
    const recorded = page.getByRole('region', { name: 'Recorded class for this year', exact: true });
    await expect(recorded).toContainText(labels.original + ' · Section A');
    const original = recorded.getByRole('link', { name: 'Open recorded class roster', exact: true });
    const originalHref = (await original.getAttribute('href'))!;
    await original.click();
    await expect(page.getByRole('region', { name: 'Class roster table', exact: true })
      .getByRole('row', { name: labels.number + ' ' + labels.name, exact: true })).toBeVisible();
    await expect(page.getByRole('region', { name: 'Placement already recorded', exact: true })).toBeVisible();
    await expect(page.getByRole('form', { name: 'Place a student', exact: true })).toHaveCount(0);

    await page.goto(originalHref.replace(ids.original, ids.other));
    await expect(student).toContainText('This is not the student’s recorded class.');
    await expect(page.getByRole('cell', { name: labels.number, exact: true })).toHaveCount(0);
    await expect(page.getByRole('form', { name: 'Place a student', exact: true })).toHaveCount(0);
    await page.getByRole('link', { name: 'Open the recorded class roster', exact: true }).click();
    await expect(page.getByRole('cell', { name: labels.number, exact: true })).toBeVisible();

    const foreign = handoff.replace('/workspace/' + ids.school + '/', '/workspace/' + ids.foreign + '/');
    const authorized = await counters();
    await neutralDenied(foreign);
    expect(await counters()).toEqual(authorized);

    await set('revoke');
    await neutralDenied(handoff);
    expect((await page.goto(admission))?.status()).toBe(404);
    expect(await counters()).toEqual(authorized);

    await set('restore');
    expect((await page.goto(originalHref))?.status()).toBe(200);
    await expect(page.getByRole('region', { name: 'Placement already recorded', exact: true })).toBeVisible();
    await expect(page.getByRole('cell', { name: labels.number, exact: true })).toBeVisible();
    expect((await counters()).writesAttempted).toBe(0);
  } finally {
    await set('finish');
  }
});

test('an uncertain committed enrollment is checked once per explicit read before continuing to the same learner placement', async ({page,context,request})=>{
  const headers = { [placementControl]: '1' };
  const set = async (action: 'start-enrollment-uncertain' | 'enrollment-mismatch' | 'enrollment-exact' | 'revoke' | 'finish') =>
    expect((await request.post(health, { headers, data: { action } })).ok()).toBe(true);
  const counters = async ():Promise<Counts & {enrollmentWrites: {expectedRevision:number;studentNumber:string}[]}> => {
    const result = await request.get(health, { headers });
    expect(result.ok()).toBe(true);
    return result.json();
  };
  await set('start-enrollment-uncertain');
  try {
    const [name,value] = placementCookie.split('=');
    await context.addCookies([{name:name!,value:value!,domain:'127.0.0.1',path:'/authorize',httpOnly:true}]);
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();

    const source = admission + '?caseListAfter=' + ids.pipeline + '&revisionAfter=0';
    await page.goto(source);
    const form = page.getByRole('form',{name:'Enroll student',exact:true});
    const submit = form.getByRole('button',{name:'Enroll student',exact:true});
    await expect(submit).toBeEnabled();
    await expect(page.getByRole('link',{name:'Continue to class placement',exact:true})).toHaveCount(0);
    const before = await counters();

    await form.getByLabel('New student number',{exact:true}).fill(labels.number);
    await submit.click();
    await expect(form.getByRole('alert')).toHaveText('Could not confirm enrollment. Check for a matching recorded enrollment before trying again.');
    await expect(submit).toBeDisabled();
    await expect(form.getByText('An enrollment is recorded for this case and student number.',{exact:true})).toHaveCount(0);
    const check = form.getByRole('link',{name:'Check recorded enrollment',exact:true});
    const href = await check.getAttribute('href');
    if (!href) throw new Error('Expected the private enrollment check link');
    const checkUrl = new URL(href,origin);
    expect(checkUrl.origin).toBe(origin);
    expect(checkUrl.pathname).toBe(admission + '/enrollment-check');
    expect([...checkUrl.searchParams.keys()]).toEqual(['selection']);
    expect(href).not.toContain(labels.number);
    expect(href).not.toContain(ids.student);
    const written = await counters();
    expect(written.enrollment).toBe(before.enrollment+1); // Explicit marked absence before the single PUT.
    expect(written.student).toBe(before.student);
    expect(written.placement).toBe(before.placement);
    expect(written.writesAttempted).toBe(1);
    expect(written.enrollmentWrites).toEqual([{expectedRevision:1,studentNumber:labels.number}]);

    await set('enrollment-mismatch');
    const matchCheck = (reply: import('@playwright/test').Response) =>
      reply.request().isNavigationRequest() && reply.url() === checkUrl.href;
    const [inconclusive] = await Promise.all([page.waitForResponse(matchCheck), check.click()]);
    expect(inconclusive.status()).toBe(200);
    expect(inconclusive.headers()['cache-control']).toContain('no-store');
    const proof = page.getByRole('region',{name:'Exact enrollment status',exact:true});
    await expect(proof.getByRole('alert')).toHaveText('No matching enrollment could be verified. This does not mean the request failed.');
    await expect(proof.getByRole('status')).toHaveCount(0);
    for (const marker of [labels.number,labels.name,ids.student,'FIX-CONTRADICTORY-OTHER'])
      await expect(proof).not.toContainText(marker);
    await expect(proof.getByRole('form')).toHaveCount(0);
    await expect(page.getByRole('link',{name:'Continue to class placement',exact:true})).toHaveCount(0);
    const retry = proof.getByRole('link',{name:'Check this same enrollment again',exact:true});
    await expect(retry).toHaveAttribute('href',href);
    const missed = await counters();
    expect(missed.enrollment).toBe(written.enrollment+1);
    expect(missed.writesAttempted).toBe(1);

    await set('enrollment-exact');
    const [recorded] = await Promise.all([page.waitForResponse(matchCheck), retry.click()]);
    expect(recorded.status()).toBe(200);
    expect(recorded.headers()['cache-control']).toContain('no-store');
    await expect(proof.getByRole('status')).toHaveText('An enrollment is recorded for this case and the submitted student number.');
    await expect(proof.getByText('This read-only check did not resend enrollment.',{exact:false})).toBeVisible();
    for (const marker of [labels.number,labels.name,ids.student,'FIX-CONTRADICTORY-OTHER'])
      await expect(proof).not.toContainText(marker);
    await expect(proof.getByRole('form')).toHaveCount(0);
    const observed = await counters();
    expect(observed.enrollment).toBe(missed.enrollment+1);
    expect(observed.student).toBe(before.student);
    expect(observed.placement).toBe(before.placement);
    expect(observed.writesAttempted).toBe(1);
    const back = proof.getByRole('link',{name:'Back to this admission case',exact:true});
    await expect(back).toHaveAttribute('href',source);
    await back.click();
    await expect(page).toHaveURL(source);
    await expect(form).toHaveCount(0);
    const handoff = page.getByRole('link',{name:'Continue to class placement',exact:true});
    await handoff.click();
    const student = page.getByRole('region',{name:'Exact placement student',exact:true});
    await expect(student).toContainText(labels.name+' ('+labels.number+')');
    await expect(student.getByRole('link',{name:'Back to this admission case',exact:true})).toHaveAttribute('href',source);

    const allowed = await counters();
    expect(allowed.writesAttempted).toBe(1);
    expect(allowed.enrollmentWrites).toEqual(written.enrollmentWrites);
    await set('revoke');
    const denied = await page.goto(href);
    expect(denied?.status()).toBe(404);
    expect(denied?.headers()['cache-control']).toContain('no-store');
    await expect(proof).toHaveCount(0);
    expect(await counters()).toEqual(allowed);
  } finally { await set('finish'); }
});

test('temporary attendance scope ambiguity keeps the exact admitted learner’s date and roster page on explicit retry', async ({page, context, request}) => {
  const headers = { [placementControl]: '1' };
  const set = async (action: 'start' | 'ambiguous' | 'clear-scope' | 'finish') =>
    expect((await request.post(health, { headers, data: { action } })).ok()).toBe(true);
  const counters = async () => (await request.get(health, { headers })).json();
  await set('start');
  try {
    const [name, value] = placementCookie.split('=');
    await context.addCookies([{ name: name!, value: value!, domain: '127.0.0.1', path: '/authorize', httpOnly: true }]);
    await page.goto('/workspace');
    await page.getByRole('button', {name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading', {name:'Choose a school'})).toBeVisible();
    await page.goto(admission);
    await page.getByRole('link', {name:'Continue to class placement', exact:true}).click();
    await page.getByRole('link', {name:'View classes for ' + labels.year, exact:true}).click();
    await page.getByRole('link', {name:'Open recorded class attendance', exact:true}).click();
    await page.getByLabel('Attendance date', {exact:true}).fill(attendanceDate);
    await page.getByRole('button', {name:'View attendance', exact:true}).click();
    await expect(page.getByText('The student from placement is not on this roster page.')).toBeVisible();
    const next = await page.getByRole('link', {name:'Next roster page', exact:true}).getAttribute('href');
    expect(next).not.toBeNull();
    const nextUrl = new URL(next!, origin);
    expect(nextUrl.searchParams.get('after')).toBe(attendanceCursor);
    const ticket = nextUrl.searchParams.get('fromPlacement');
    expect(ticket).toBeTruthy();
    const firstRead = {date:attendanceDate, after:'', limit:'25'};
    expect((await counters()).attendanceReads).toEqual([firstRead]);

    await set('ambiguous');
    const tampered = new URL(nextUrl);
    tampered.searchParams.set('fromPlacement', ticket!.replace(/\.([A-Za-z0-9_-])([A-Za-z0-9_-]*)$/, (_match, first, rest) =>
      '.' + (first === 'A' ? 'B' : 'A') + rest));
    expect(tampered.searchParams.get('fromPlacement') === ticket).toBe(false);
    await page.goto(tampered.href);
    const genericRetry = await page.getByRole('link', {name:'Reload attendance', exact:true}).getAttribute('href');
    expect(new URL(genericRetry!, origin).searchParams.has('fromPlacement')).toBe(false);

    const failed = await page.goto(nextUrl.href);
    expect(failed?.status()).toBe(200);
    expect(failed?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('heading', {name:'Attendance scope could not be verified', exact:true})).toBeVisible();
    const retryHref = await page.getByRole('link', {name:'Reload attendance', exact:true}).getAttribute('href');
    expect(retryHref).not.toBeNull();
    const retry = new URL(retryHref!, origin);
    expect(retry.searchParams.get('date')).toBe(attendanceDate);
    expect(retry.searchParams.get('after')).toBe(attendanceCursor);
    expect(retry.searchParams.get('fromPlacement') === ticket).toBe(true);
    expect((await counters()).attendanceReads).toEqual([firstRead]);
    const failedBody = (await failed?.text()) ?? '';
    for (const hidden of [labels.name, labels.number, ids.student, 'Synthetic conflicting attendance scope'])
      expect(failedBody).not.toContain(hidden);
    await expect(page.getByRole('link', {name:'Jump to student from placement'})).toHaveCount(0);

    await set('clear-scope');
    await page.getByRole('link', {name:'Reload attendance', exact:true}).click();
    await expect(page.getByRole('heading', {name:'Attendance for ' + attendanceDate, exact:true})).toBeVisible();
    await expect(page.getByRole('link', {name:'Jump to student from placement', exact:true})).toHaveAttribute('href','#student-from-placement');
    const target = page.locator('#student-from-placement');
    await expect(target).toContainText(labels.name);
    await expect(target).toContainText(labels.number);
    await expect(target).toContainText('Present');
    const final = await counters();
    expect(final.attendanceReads).toEqual([firstRead, {date:attendanceDate, after:attendanceCursor, limit:'25'}]);
    expect(final.writesAttempted).toBe(0);
  } finally {
    await set('finish');
  }
});

test('same-case staff release and linked guardian Web selection keep the original learner and exact PDF version', async ({page,context,browser,request}) => {
  test.setTimeout(120_000);
  const headers={ [placementControl]:'1' };
  const set=async(action:'start-linked-report'|'report-exact'|'finish') =>
    expect((await request.post(health,{headers,data:{action}})).ok()).toBe(true);
  const observed=async()=>(await request.get(health,{headers})).json();
  await set('start-linked-report');
  let guardian: BrowserContext|undefined;
  try {
    guardian=await browser.newContext({baseURL:origin,acceptDownloads:true});
    const [name,value]=placementCookie.split('=');
    await context.addCookies([{name:name!,value:value!,domain:'127.0.0.1',path:'/authorize',httpOnly:true}]);
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    await page.goto(admission);
    await page.getByRole('link',{name:'Continue to class placement',exact:true}).click();
    await page.getByRole('link',{name:'View classes for '+labels.year,exact:true}).click();
    await page.getByRole('link',{name:'Open recorded class attendance',exact:true}).click();
    await page.getByLabel('Attendance date',{exact:true}).fill(attendanceDate);
    await page.getByRole('button',{name:'View attendance',exact:true}).click();
    await page.getByRole('link',{name:'Next roster page',exact:true}).click();
    await expect(page.locator('#student-from-placement')).toContainText(labels.name);
    await expect(page.locator('#student-from-placement')).toContainText('Present');
    expect((await observed()).attendanceReads).toEqual([
      {date:attendanceDate,after:'',limit:'25'},{date:attendanceDate,after:attendanceCursor,limit:'25'},
    ]);
    await page.goto(admission);
    await page.getByRole('link',{name:'Continue to class placement',exact:true}).click();
    await page.getByRole('link',{name:'View classes for '+labels.year,exact:true}).click();
    await page.getByRole('link',{name:'Check report-card terms for this placement',exact:true}).click();
    await page.getByRole('link',{name:'Check report context for '+reportTerm,exact:true}).click();
    const verified=page.getByRole('region',{name:'Verified report context',exact:true});
    await expect(verified).toContainText(labels.name);
    await verified.getByRole('link',{name:'Leave this check and open the regular class report roster',exact:true}).click();
    await page.getByRole('link',{name:'Open report draft for '+labels.name,exact:true}).click();
    await page.getByRole('link',{name:'Review saved report card',exact:true}).click();
    const snapshot=page.getByRole('region',{name:'Draft version 1',exact:true});
    await expect(snapshot).toContainText(labels.name);
    await expect(snapshot).toContainText('Captured mark version 1');
    await expect(snapshot).toContainText('82.50 out of 100.00');
    await expect(snapshot).toContainText('Captured attendance');

    const family=await guardian.newPage();
    const familyBase=base+'/my-report-cards';
    const linkedList=familyBase+'?'+new URLSearchParams({mode:'children',child:ids.student});
    let browserPdfRequests=0, browserReportRequests=0;
    family.on('request',request=>{
      const target=new URL(request.url());
      if(target.origin===origin&&target.pathname===familyBase)browserReportRequests++;
      if(target.origin===origin&&target.pathname===familyBase+'/pdf')browserPdfRequests++;
    });
    await guardian.addCookies([{name:'fixture-family',value:'enabled',domain:'127.0.0.1',path:'/authorize',httpOnly:true}]);
    await family.goto('/workspace');
    await family.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(family.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    const school=family.getByRole('link',{name:/Fictional Enrolled Placement School/});
    await expect(school).toHaveAttribute('href',base);
    await school.click();
    await expect(family).toHaveURL(origin+base);
    const myChildren=family.getByRole('link',{name:'My children',exact:true});
    await expect(myChildren).toHaveAttribute('href',base+'/my-children');
    await myChildren.click();
    await expect(family).toHaveURL(origin+base+'/my-children');
    const roster=family.getByRole('region',{name:'Linked students',exact:true});
    await expect(roster.getByRole('listitem')).toHaveCount(1);
    const childReportLink=roster.getByRole('listitem').filter({hasText:labels.name})
      .getByRole('link',{name:'View released reports for '+labels.name,exact:true});
    await expect(childReportLink).toHaveAttribute('href',linkedList);
    await expect(childReportLink).toHaveAttribute('referrerpolicy','no-referrer');
    expect(browserReportRequests).toBe(0);
    expect(browserPdfRequests).toBe(0);
    const beforeFamilyChoice=await observed();
    expect(beforeFamilyChoice.linkedReportReads).toEqual([]);
    expect(beforeFamilyChoice.linkedPdfReads).toEqual([]);
    await childReportLink.click();
    await expect(family).toHaveURL(origin+linkedList);
    await expect(family.getByText('No released report cards are available on this page.',{exact:true})).toBeVisible();
    await expect(family.getByRole('button',{name:'Download PDF'})).toHaveCount(0);
    expect((await observed()).linkedPdfReads).toEqual([]);
    const form=page.getByRole('form',{name:'Review actions',exact:true});
    await form.getByRole('radio',{name:'Release version 1',exact:true}).check();
    await form.getByRole('checkbox').check();
    await form.getByRole('button',{name:'Release version 1',exact:true}).click();
    await expect(form.getByRole('alert')).toContainText('We could not confirm the change');
    const beforeCheck=await observed();
    expect(beforeCheck.reportWrites).toEqual([{action:'RELEASE',expectedReviewRevision:3,version:1}]);

    const check=form.getByRole('link',{name:'Check this exact release',exact:true});
    await check.click();
    const releasePath=base+'/report-cards/'+ids.year+'/'+ids.term+'/'+ids.student+'/review/release-check';
    await expect(page).toHaveURL((url)=>url.pathname===releasePath);
    const readback=page.getByRole('region',{name:'Exact release readback',exact:true});
    await expect(readback.getByRole('alert')).toHaveText('The current review does not confirm this exact release.');
    await expect(readback.getByText('Reviewed report version 1 is currently recorded as released.')).toHaveCount(0);
    await expect(readback).not.toContainText(labels.name);
    await expect(readback).not.toContainText('73.00 out of 100.00');
    await expect(readback.getByRole('form')).toHaveCount(0);
    expect((await observed()).reportReads).toBe(beforeCheck.reportReads+1);

    await set('report-exact');
    const retry=readback.getByRole('link',{name:'Check this exact release again',exact:true});
    expect(new URL((await retry.getAttribute('href'))!,origin).href).toBe(page.url());
    await retry.click();
    await expect(readback.getByRole('status')).toHaveText('Reviewed report version 1 is currently recorded as released.');
    const final=await observed();
    expect(final.reportReads).toBe(beforeCheck.reportReads+2);
    expect(final.reportWrites).toEqual(beforeCheck.reportWrites);
    expect(final.writesAttempted).toBe(1);

    await family.reload();
    const card=family.getByRole('link',{name:'Open report card for '+reportTerm+', Synthetic exam report, version 1',exact:true});
    const detail=linkedList+'&'+new URLSearchParams({report:ids.report,version:'1'});
    await expect(card).toHaveAttribute('href',detail);
    expect((await observed()).linkedReportReads).toEqual([]);
    expect(browserPdfRequests).toBe(0);
    await card.click();
    await expect(family).toHaveURL(origin+detail);
    await expect(family.getByRole('main')).toContainText(labels.name);
    await expect(family.getByRole('main')).toContainText(labels.original);
    await expect(family.getByRole('main')).toContainText(/82\.5/);
    await expect(family.getByRole('main')).toContainText('Present');
    const selected={child:ids.student,cursor:ids.report,version:1};
    expect((await observed()).linkedReportReads).toEqual([selected]);
    expect((await observed()).linkedPdfReads).toEqual([]);
    expect(browserPdfRequests).toBe(0);
    expect((await observed()).linkedPdfAttempts).toBe(0);

    const response=family.waitForResponse(item=>{
      const requested=new URL(item.url());
      return requested.origin===origin&&requested.pathname===familyBase+'/pdf'&&
        requested.searchParams.get('child')===ids.student&&requested.searchParams.get('report')===ids.report&&
        requested.searchParams.get('version')==='1';
    });
    const download=family.waitForEvent('download');
    await family.getByRole('button',{name:'Download PDF',exact:true}).click();
    const received=await response;
    expect(received.status()).toBe(200);
    expect(received.headers()['cache-control']).toContain('no-store');
    expect(received.headers()['content-type']).toBe('application/pdf');
    const file=await download;
    expect(file.suggestedFilename()).toBe('Eduverse-Report-Card.pdf');
    const bytes=await received.body();
    expect(bytes.subarray(0,8).toString()).toBe('%PDF-1.4');
    expect(await readFile(await file.path())).toEqual(bytes);

    const pdf=new URL(received.url());
    const wrongChild=new URL(pdf), wrongVersion=new URL(pdf), wrongSchool=new URL(pdf);
    wrongChild.searchParams.set('child',ids.unlinked);
    wrongVersion.searchParams.set('version','2');
    wrongSchool.pathname=pdf.pathname.replace(ids.school,ids.foreign);
    for(const refused of [wrongChild,wrongVersion,wrongSchool]){
      expect((await guardian.request.get(refused.href,{headers:{'Sec-Fetch-Site':'same-origin'}})).status()).toBe(404);
    }
    const completed=await observed();
    expect(browserPdfRequests).toBe(1);
    expect(completed.linkedPdfAttempts).toBe(1);
    expect(completed.linkedPdfReads).toEqual([selected]);
    expect(completed.reportWrites).toEqual(beforeCheck.reportWrites);
    expect(completed.writesAttempted).toBe(1);
  } finally {
    try { await guardian?.close(); }
    finally { await set('finish'); }
  }
});

test('an incomplete admission classroom rechecks the same authorized selection before showing a placement form', async ({page,context,request}) => {
  const headers={ [placementControl]:'1' };
  const set=async(action:'start'|'placement-partial'|'placement-empty'|'placement-recorded'|'finish') =>
    expect((await request.post(health,{headers,data:{action}})).ok()).toBe(true);
  const counts=async():Promise<Counts>=>{
    const response=await request.get(health,{headers});
    expect(response.ok()).toBe(true);
    return response.json();
  };
  await set('start');
  try {
    const [name,value]=placementCookie.split('=');
    await context.addCookies([{name:name!,value:value!,domain:'127.0.0.1',path:'/authorize',httpOnly:true}]);
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    await page.goto(admission);
    await page.getByRole('link',{name:'Continue to class placement',exact:true}).click();
    await page.getByRole('link',{name:'View classes for '+labels.year,exact:true}).click();
    const link=page.getByRole('link',{name:'Open recorded class roster',exact:true});
    await expect(link).toBeVisible();
    const selected=new URL((await link.getAttribute('href'))!,origin);
    expect(selected.searchParams.get('placement')).toBeTruthy();
    expect(selected.searchParams.get('class')).toBe(ids.original);
    const before=await counts();
    await set('placement-partial');
    await link.click();
    const form=page.getByRole('form',{name:'Place a student',exact:true});
    await expect(page.getByRole('heading',{name:'Placement could not be verified',exact:true})).toBeVisible();
    await expect(page.getByText('Placing:',{exact:true})).toHaveCount(0);
    await expect(page.getByRole('region',{name:'Class roster table',exact:true})).toHaveCount(0);
    await expect(page.getByRole('link',{name:'Class attendance'})).toHaveCount(0);
    await expect(form).toHaveCount(0);
    await expect(page.getByRole('link',{name:'Back to this admission case'})).toHaveAttribute('href',admission);
    const retry=page.getByRole('link',{name:'Check this classroom placement again',exact:true});
    await expect(retry).toBeVisible();
    expect(new URL((await retry.getAttribute('href'))!,origin).href).toBe(selected.href);
    const failed=await counts();
    expect(failed.placement).toBe(before.placement+1);
    expect(failed.roster).toBe(before.roster);
    expect(failed.writesAttempted).toBe(0);

    await set('placement-empty');
    await retry.click();
    await expect(form).toBeVisible();
    await expect(form.getByRole('combobox',{name:'Student'})).toHaveValue(ids.student);
    await expect(page.getByRole('region',{name:'Placement already recorded',exact:true})).toHaveCount(0);
    await set('placement-recorded');
    await page.reload();
    await expect(page.getByRole('region',{name:'Placement already recorded',exact:true})).toBeVisible();
    await expect(form).toHaveCount(0);
    expect((await counts()).writesAttempted).toBe(0);
  } finally {await set('finish');}
});

test('an initial report placement outage retries exactly once before loading report context',async({page,context,request})=>{
  const headers={ [placementControl]:'1' };
  const set=async(action:'start-report'|'placement-outage'|'placement-recorded'|'placement-denied'|'finish') =>
    expect((await request.post(health,{headers,data:{action}})).ok()).toBe(true);
  type ReportCounts=Counts&{reportCohorts:number;reportContexts:number;reportWrites:unknown[]};
  const counts=async():Promise<ReportCounts>=>{
    const reply=await request.get(health,{headers});
    expect(reply.ok()).toBe(true);
    return reply.json();
  };
  await set('start-report');
  try {
    const [name,value]=placementCookie.split('=');
    await context.addCookies([{name:name!,value:value!,domain:'127.0.0.1',path:'/authorize',httpOnly:true}]);
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    await page.goto(admission);
    await page.getByRole('link',{name:'Continue to class placement',exact:true}).click();
    await page.getByRole('link',{name:'View classes for '+labels.year,exact:true}).click();
    await page.getByRole('link',{name:'Check report-card terms for this placement',exact:true}).click();
    const chosen=page.getByRole('link',{name:'Check report context for '+reportTerm,exact:true});
    const target=new URL((await chosen.getAttribute('href'))!,origin);
    expect(target.pathname).toBe(base+'/report-cards');
    expect(target.searchParams.get('reportPlacement')).toBeTruthy();
    expect(target.searchParams.get('cohort')).toBeTruthy();
    expect(target.search).not.toContain(ids.student);
    const before=await counts();
    await set('placement-outage');
    await chosen.click();
    await expect(page.getByRole('heading',{name:'Could not verify the report context',exact:true})).toBeVisible();
    await expect(page.getByRole('region',{name:'Verified report context',exact:true})).toHaveCount(0);
    await expect(page.getByText(labels.name,{exact:true})).toHaveCount(0);
    await expect(page.getByRole('link',{name:/Open private report draft|regular class report roster/})).toHaveCount(0);
    const retry=page.getByRole('link',{name:'Retry this report placement check',exact:true});
    await expect(retry).toHaveAttribute('href',target.pathname+target.search);
    const failed=await counts();
    expect(failed.placement).toBe(before.placement+1);
    expect(failed.reportCohorts).toBe(before.reportCohorts);
    expect(failed.reportContexts).toBe(before.reportContexts);
    expect(failed.writesAttempted).toBe(0);
    await set('placement-recorded');
    expect(await counts()).toEqual(failed);
    await retry.click();
    const exact=page.getByRole('region',{name:'Verified report context',exact:true});
    await expect(exact).toContainText(labels.name);
    await expect(exact).toContainText(reportTerm);
    await expect(exact.getByRole('form')).toHaveCount(0);
    const verified=await counts();
    expect(verified.placement).toBe(failed.placement+1);
    expect(verified.reportCohorts).toBe(failed.reportCohorts+1);
    expect(verified.reportContexts).toBe(failed.reportContexts+1);
    await set('placement-denied');
    expect((await page.goto(target.href))?.status()).toBe(404);
    await expect(page.getByRole('link',{name:'Retry this report placement check'})).toHaveCount(0);
    await expect(page.getByText(labels.name,{exact:true})).toHaveCount(0);
    const denied=await counts();
    expect(denied.placement).toBe(verified.placement+1);
    expect(denied.reportCohorts).toBe(verified.reportCohorts);
    expect(denied.reportContexts).toBe(verified.reportContexts);
    expect(denied.writesAttempted).toBe(0);
    expect(denied.reportWrites).toEqual([]);
  } finally {await set('finish');}
});
