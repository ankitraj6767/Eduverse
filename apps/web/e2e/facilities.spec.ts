import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 130_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const root = school + '/facilities';
const trace = 'http://127.0.0.1:8024/health/facilities';
const category = '09cbfc22-552a-4300-9ec3-000000000001';
const room = 'cb0670ce-3647-4a76-8cbd-000000000001';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
async function refs(page: Page) {
  await page.getByLabel('Category reference').fill(category);
  await page.getByLabel('Facility reference').fill(room);
}
async function booking(page: Page, day: string, start: string, end: string) {
  await page.goto(root);
  await page.getByRole('link', { name: 'Book a known facility' }).click();
  await expect(page.getByRole('button', { name: 'Verify school offsets' })).toBeEnabled();
  await refs(page);
  await page.getByLabel('Start day').fill(day);
  await page.getByLabel('Start time').fill(start);
  await page.getByLabel('End day').fill(day);
  await page.getByLabel('End time').fill(end);
  await page.getByRole('button', { name: 'Verify school offsets' }).click();
}
test('book-only never reads catalogue or schedule, rejects a DST gap and retries one exact repeated-hour booking', async ({ page, request }) => {
  await login(page);
  await request.post(trace, { data:{ mode:'book', schoolToday:'2027-03-01', reset:true } });
  try {
    await booking(page,'2027-03-14','02:15','04:00');
    const form = page.getByRole('region', { name:'Prepare a reservation' });
    await expect(form.getByRole('alert')).toContainText('The start time does not exist');
    expect(await (await request.get(trace)).json()).toEqual([]);
    await request.post(trace, { data:{ mode:'book', schoolToday:'2027-10-01' } });
    await booking(page,'2027-11-07','01:45','01:15');
    await expect(form.getByText('This school-local hour occurs more than once', {exact:false})).toBeVisible();
    await expect(form.getByRole('link', { name:'View a schedule' })).toHaveCount(0);
    await expect(page.getByRole('link', { name:'Browse facility categories' })).toHaveCount(0);
    const startOffset = form.getByLabel('Start UTC offset'), endOffset = form.getByLabel('End UTC offset');
    await expect(startOffset.getByRole('option', { name:'UTC-04:00' })).toHaveCount(1);
    await expect(startOffset.getByRole('option', { name:'UTC-05:00' })).toHaveCount(1);
    await expect(form.getByRole('button', { name:'Review booking' })).toBeDisabled();
    await startOffset.selectOption('-04:00');
    await endOffset.selectOption('-05:00');
    await form.getByRole('button', { name:'Review booking' }).click();
    const review = form.getByRole('region', { name:'Book facility' });
    await expect(review.getByRole('heading')).toBeFocused();
    await expect(review.getByText('2027-11-07 01:45 UTC-04:00 (America/New_York)')).toBeVisible();
    await expect(review.getByText('2027-11-07 01:15 UTC-05:00 (America/New_York)')).toBeVisible();
    await expect(review.getByRole('button', { name:'Confirm change' })).toBeDisabled();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await review.getByRole('checkbox').check();
    await review.getByRole('button', { name:'Confirm change' }).click();
    await expect(review.getByRole('alert')).toContainText('We could not verify the booking.');
    await review.getByRole('button', { name:'Retry same booking' }).click();
    await expect(review.getByRole('status')).toContainText('Original booking receipt confirmed.');
    const events = await (await request.get(trace)).json();
    expect(events).toHaveLength(2);
    expect(events[0]).toEqual(events[1]);
    expect(events[0]).toMatchObject({ action:'book', input:{ startsAt:'2027-11-07T01:45:00-04:00',
      endsAt:'2027-11-07T01:15:00-05:00', operationId:expect.stringMatching(/^[0-9a-f-]{36}$/) } });
  } finally { await request.post(trace, { data:{ mode:null } }); }
});
test('independent schedule reader manually selects exact dates and only a manager may cancel the reviewed future row', async ({ page, request }) => {
  await login(page);
  await request.post(trace, { data:{ mode:'scheduler', schoolToday:'2027-10-01', reset:true } });
  try {
    await page.goto(school);
    const entry = page.getByRole('link', { name:'School facilities' });
    await entry.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await entry.press('Enter');
    await expect(page.getByRole('heading', { name:'School facilities' })).toBeVisible();
    await page.getByRole('link', { name:'View a schedule' }).click();
    await expect(page.getByRole('button', { name:'Show schedule' })).toBeEnabled();
    await expect(page.getByRole('link', { name:'Browse facility categories' })).toHaveCount(0);
    await refs(page);
    await page.getByLabel('First day').fill('2027-11-07');
    await page.getByLabel('Last day').fill('2027-11-07');
    await page.getByRole('button', { name:'Show schedule' }).click();
    const schedule = page.getByRole('region', { name:'Private facility schedule' });
    await expect(schedule.getByText('2027-11-07 01:45 UTC-04:00 (America/New_York)')).toBeVisible();
    await expect(schedule.getByText('2027-11-07 01:15 UTC-05:00 (America/New_York)')).toBeVisible();
    expect(await page.content()).not.toContain('private-fixture-booker');
    expect(page.url()).not.toContain(room);
    await page.setViewportSize({ width:320, height:760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    const href = (await schedule.getByRole('link', { name:'Review cancellation' }).getAttribute('href'))!;
    await request.post(trace, { data:{ mode:'schedule' } });
    await page.reload();
    await expect(schedule.getByRole('link', { name:'Review cancellation' })).toHaveCount(0);
    const statusLink = schedule.getByRole('link', { name:'View reservation status' });
    const statusHref = (await statusLink.getAttribute('href'))!;
    await statusLink.click();
    const status = page.getByRole('region', { name:'Current status of this reservation' });
    await expect(status.getByRole('status')).toHaveText('Booked in Eduverse');
    await expect(status.getByText('2027-11-07 01:15 UTC-05:00 (America/New_York)')).toBeVisible();
    await expect(status.getByRole('button')).toHaveCount(0);
    expect(await status.textContent()).not.toContain('private-fixture-booker');
    expect(page.url()).not.toContain(room);
    await status.getByRole('link', { name:'Back to schedule' }).click();
    await expect(schedule.getByText('Requested school-local dates: 2027-11-07 to 2027-11-07.',{exact:false})).toBeVisible();
    await expect(schedule.getByRole('link', { name:'Review cancellation' })).toHaveCount(0);
    expect((await page.goto(href))?.status()).toBe(404);
    await request.post(trace, { data:{ mode:'scheduler' } });
    await page.goto(href);
    await expect(page.getByRole('button', {name:'Review change'})).toBeEnabled();
    await page.getByRole('button', {name:'Review change'}).click();
    const review = page.getByRole('region', { name:'Cancel reservation', exact:true });
    await expect(review.getByRole('button', { name:'Confirm change' })).toBeDisabled();
    await review.getByRole('checkbox').check();
    await review.getByRole('button', { name:'Confirm change' }).click();
    await expect(review.getByRole('status')).toContainText('Reservation cancelled.');
    await page.getByRole('link', { name:'Back to schedule' }).click();
    await expect(schedule.getByText('Cancelled', {exact:true})).toBeVisible();
    // Reopen the original signed status link after state changes; no new cancellation.
    expect((await page.goto(statusHref))?.status()).toBe(200);
    await expect(status.getByRole('status')).toHaveText('Cancelled in Eduverse');
    const events = await (await request.get(trace)).json();
    expect(events.every(({action}:{action:string}) => ['schedule','schedule-exact','cancel'].includes(action))).toBe(true);
    expect(events.filter(({action}:{action:string}) => action === 'schedule-exact')).toEqual([
      {action:'schedule-exact',after:'ae1bc2fe-a268-4f89-840c-000000000000'},
      {action:'schedule-exact',after:'ae1bc2fe-a268-4f89-840c-000000000000'},
    ]);
    expect(events.filter(({action}:{action:string}) => action === 'cancel')).toEqual([{action:'cancel',input:{expectedRevision:0}}]);
    await request.post(trace, { data:{ mode:'off' } });
    expect((await page.goto(statusHref))?.status()).toBe(404);
    expect((await page.goto(root))?.status()).toBe(404);
  } finally { await request.post(trace, { data:{ mode:null } }); }
});

test('catalogue-only staff can check the exact facility’s repeated local start without consulting calendar or reservations', async ({ page, request }, testInfo) => {
  await login(page);
  let completed = false;
  try {
    expect((await request.post(trace, { data:{ mode:'catalog', schoolToday:'2027-10-01', reset:true } })).ok()).toBe(true);
    await page.goto(root);
    await page.getByRole('link', { name:'Browse facility categories', exact:true }).click();
    await page.getByRole('link', { name:'Synthetic rooms (SYNTH)', exact:true }).click();
    await page.getByRole('link', { name:'Synthetic conference room (SYNTH-CONF)', exact:true }).click();

    const detail = page.getByRole('region', { name:'Facility details', exact:true });
    await expect(detail.getByText('Synthetic conference room (SYNTH-CONF)', { exact:true })).toBeVisible();
    await expect(detail.locator('code').filter({ hasText:room })).toHaveCount(1);
    const proposal = detail.getByRole('region', { name:'Check a proposed local start time', exact:true });
    const form = proposal.getByRole('form', { name:'Check a proposed facility start time', exact:true });
    const check = form.getByRole('button', { name:'Check local time', exact:true });
    await expect(check).toBeEnabled();
    const before = (await (await request.get(trace)).json()) as {action:string}[];
    await expect(proposal.getByRole('status')).toHaveCount(0);

    const detailUrl = page.url();
    await form.getByLabel('Date', { exact:true }).fill('2027-11-07');
    await form.getByLabel('Start time', { exact:true }).fill('01:15');
    await check.click();
    const result = proposal.getByRole('status');
    await expect(result.getByText('2027-11-07 at 01:15 in America/New_York.', { exact:true })).toBeVisible();
    await expect(result.getByText('This local time occurs twice: UTC-04:00 or UTC-05:00. Specify which offset you intend.', { exact:true })).toBeVisible();
    await expect(proposal.getByText(/does not check the calendar or availability, reserve this facility, or save a plan/)).toBeVisible();
    expect(page.url() === detailUrl).toBe(true);

    for (const name of ['Manage facility catalogue','View a schedule','Book a known facility','Book this facility','Cancel a known reservation'])
      await expect(page.getByRole('link', { name, exact:true })).toHaveCount(0);
    const calls = (await (await request.get(trace)).json()) as {action:string}[];
    // These are server-to-fixture observations, not browser request events.
    expect(calls.slice(before.length, before.length + 3).map(({action})=>action))
      .toEqual(['capabilities','detail','capabilities']);
    expect(calls.every(({action})=>['categories','items','capabilities','detail'].includes(action))).toBe(true);
    completed = true;
  } finally {
    const restored = await request.post(trace, { data:{ mode:null, reset:true } }).then(async response => {
      if (!response.ok()) return false;
      const payload:unknown = await response.json();
      return typeof payload === 'object' && payload !== null && !Array.isArray(payload) &&
        Object.keys(payload).length === 1 && 'mode' in payload && payload.mode === null;
    }).catch(() => false);
    if (!restored) {
      const message = 'Synthetic Facilities fixture cleanup was not confirmed.';
      if (completed) throw new Error(message);
      // A cleanup failure must not replace an existing scenario failure.
      testInfo.annotations.push({ type:'fixture-cleanup', description:message });
    }
  }
});

test('book-only checks one recorded cancellation without using a schedule or replaying a write', async ({ page, request }) => {
  const own = 'ae1bc2fe-a268-4f89-840c-000000000001';
  const peer = 'ae1bc2fe-a268-4f89-840c-000000000003';
  await login(page);
  await request.post(trace, { data:{ mode:'own-receipt-partial', reset:true } });
  try {
    await page.goto(root);
    await expect(page.getByRole('link', { name:'View a schedule' })).toHaveCount(0);
    const title = 'Check a recorded cancellation for my reservation';
    await page.getByText(title, { exact:true }).click();
    const form = page.locator('details').filter({ hasText:title });
    const check = form.getByRole('button', { name:'Check my exact reservation' });
    await expect(check).toBeEnabled();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await form.getByLabel('Category reference').fill(category);
    await form.getByLabel('Facility reference').fill(room);
    await form.getByLabel('Reservation reference').fill(own);
    await check.click();
    await expect(form.getByRole('alert')).toContainText('could not be verified');
    await expect(form.getByRole('status')).toHaveCount(0);
    await request.post(trace, { data:{ mode:'own-receipt' } });
    await check.click();
    await expect(form.getByRole('status')).toHaveText('This reservation is recorded as cancelled in Eduverse.');
    expect(new URL(page.url()).search).toBe('');
    await form.getByLabel('Reservation reference').fill(peer);
    await expect(form.getByRole('status')).toHaveCount(0);
    await check.click();
    await expect(form.getByRole('alert')).toContainText('could not be verified');
    expect(await (await request.get(trace)).json()).toEqual([
      { action:'own-cancellation', method:'GET', exact:true },
      { action:'own-cancellation', method:'GET', exact:true },
      { action:'own-cancellation', method:'GET', exact:false },
    ]);
  } finally {
    await request.post(trace, { data:{ mode:null, reset:true, schoolToday:'2027-10-01' } });
  }
});

test('book-only explicitly checks exact own upcoming starts without prefetch, a schedule or any mutation', async ({ page, request }) => {
  await login(page);
  try {
    expect((await request.post(trace, {data:{mode:'own-upcoming-partial', schoolToday:'2027-10-01', reset:true}})).ok()).toBe(true);
    await page.goto(root);
    await page.getByRole('link', {name:'Book a known facility', exact:true}).click();
    const section = page.getByRole('region', {name:'My upcoming reservations for this facility', exact:true});
    const check = section.getByRole('button', {name:'Check my upcoming reservations', exact:true});
    await expect(check).toBeEnabled();
    await expect(page.getByRole('link', {name:'View a schedule', exact:true})).toHaveCount(0);
    await expect(page.getByRole('link', {name:'Browse facility categories', exact:true})).toHaveCount(0);
    await expect(page.getByRole('button', {name:'Verify school offsets', exact:true})).toBeEnabled();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await section.getByLabel('Category ID', {exact:true}).fill(category);
    const roomField = section.getByLabel('Room ID', {exact:true});
    await roomField.fill(room);
    await section.getByLabel('From date', {exact:true}).fill('2027-11-07');
    await section.getByLabel('Through date', {exact:true}).fill('2027-11-07');
    expect(await (await request.get(trace)).json()).toEqual([]);
    await check.click();
    await expect(section.getByRole('alert')).toContainText('could not be verified');
    await expect(section.getByRole('status')).toHaveCount(0);
    await request.post(trace, {data:{mode:'own-upcoming-overflow'}});
    await check.click();
    await expect(section.getByRole('alert')).toContainText('No partial list is shown.');
    await expect(section.getByRole('status')).toHaveCount(0);
    await request.post(trace, {data:{mode:'own-upcoming-empty'}});
    await check.click();
    await expect(section.getByRole('status')).toContainText('No upcoming bookings of yours start in this room during those dates.');
    await request.post(trace, {data:{mode:'own-upcoming'}});
    await check.click();
    await expect(section.getByRole('status')).toContainText('2027-11-07 01:45 UTC-04:00 (America/New_York)');
    await expect(section.getByRole('status')).toContainText('2027-11-07 01:15 UTC-05:00 (America/New_York)');
    await expect(section.getByRole('status')).toContainText('ae1bc2fe-a268-4f89-840c-000000000001');
    await expect(section).not.toContainText('private-fixture');
    expect(page.url()).not.toContain(room);
    await roomField.fill('cb0670ce-3647-4a76-8cbd-000000000003');
    await expect(section.getByRole('status')).toHaveCount(0);
    await check.click();
    await expect(section.getByRole('alert')).toContainText('could not be verified');
    expect(await (await request.get(trace)).json()).toEqual([
      ...Array.from({length:4}, () => ({action:'own-upcoming', method:'GET', exact:true})),
      {action:'own-upcoming', method:'GET', exact:false},
    ]);
  } finally {
    await request.post(trace, {data:{mode:null, reset:true, schoolToday:'2027-10-01'}});
  }
});

test('book-only staff review and explicitly cancel an exact own upcoming row without opening a room schedule',async({page,request})=>{
  await login(page);
  try{
    expect((await request.post(trace,{data:{mode:'own-upcoming-cancel',schoolToday:'2099-11-01',reset:true}})).ok()).toBe(true);
    await page.goto(root);
    await page.getByRole('link',{name:'Book a known facility',exact:true}).click();
    const section=page.getByRole('region',{name:'My upcoming reservations for this facility',exact:true});
    await section.getByLabel('Category ID',{exact:true}).fill(category);
    await section.getByLabel('Room ID',{exact:true}).fill(room);
    await section.getByLabel('From date',{exact:true}).fill('2099-11-03');
    await section.getByLabel('Through date',{exact:true}).fill('2099-11-03');
    await section.getByRole('button',{name:'Check my upcoming reservations',exact:true}).click();
    await section.getByRole('button',{name:'Review cancellation',exact:true}).click();
    const confirm=section.getByRole('button',{name:'Cancel this reservation',exact:true});
    await expect(confirm).toBeDisabled();
    await expect(section.getByText('Review your reservation from', {exact:false})).toContainText('2099-11-03');
    const read={action:'own-upcoming', method:'GET', exact:true};
    expect(await (await request.get(trace)).json()).toEqual([read,read]);
    await section.getByRole('checkbox',{name:'I confirm this exact reservation cancellation',exact:true}).check();
    await confirm.click();
    await expect(section.getByText('This reservation was cancelled in Eduverse.',{exact:true})).toBeVisible();
    await expect(confirm).toHaveCount(0);
    await section.getByRole('button',{name:'Check my upcoming reservations',exact:true}).click();
    await expect(section.getByText('No upcoming bookings of yours start in this room during those dates.',{exact:true})).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([
      read,read,{action:'reservation-request'},{action:'facility-write-request'},{action:'cancel',input:{expectedRevision:0}},read,
    ]);
    await expect(page.getByRole('link',{name:'View a schedule',exact:true})).toHaveCount(0);
    expect(page.url()).not.toContain(room);
  }finally{
    await request.post(trace,{data:{mode:null, reset:true, schoolToday:'2027-10-01'}});
  }
});

test('pending or unconfirmed own cancellation cannot be resubmitted when its result row disappears',async({page,request})=>{
  await login(page);
  const mode='own-upcoming-cancel-lost-ack';
  const currentCalls=async()=>await (await request.get(trace)).json() as {action:string;exact?:boolean}[];
  try{
    expect((await request.post(trace,{data:{mode,schoolToday:'2099-11-01',reset:true}})).ok()).toBe(true);
    await page.goto(root);
    await page.getByRole('link',{name:'Book a known facility',exact:true}).click();
    const section=page.getByRole('region',{name:'My upcoming reservations for this facility',exact:true});
    const roomField=section.getByLabel('Room ID',{exact:true});
    const list=section.getByRole('button',{name:'Check my upcoming reservations',exact:true});
    await section.getByLabel('Category ID',{exact:true}).fill(category);
    await roomField.fill(room);
    await section.getByLabel('From date',{exact:true}).fill('2099-11-03');
    await section.getByLabel('Through date',{exact:true}).fill('2099-11-03');
    await list.click();
    await section.getByRole('button',{name:'Review cancellation',exact:true}).click();
    await section.getByRole('checkbox',{name:'I confirm this exact reservation cancellation',exact:true}).check();
    await section.getByRole('button',{name:'Cancel this reservation',exact:true}).click();
    await expect.poll(async()=>(await currentCalls()).filter(event=>event.action==='cancel').length).toBe(1);
    await expect(list).toBeDisabled();
    await expect(roomField).toBeDisabled();
    await expect(section.getByRole('button',{name:'Close review without cancelling',exact:true})).toHaveCount(0);
    await expect(section.getByRole('button',{name:'Review cancellation',exact:true})).toHaveCount(0);

    // Simulate the existing pagehide list invalidation without destroying the page's in-memory parent.
    await page.evaluate(()=>window.dispatchEvent(new Event('pagehide')));
    const proof=section.getByRole('button',{name:'Check recorded cancellation',exact:true});
    await proof.click();
    await expect.poll(async()=>(await currentCalls()).filter(event=>event.action==='own-cancellation'&&event.exact).length).toBe(1);
    await expect(proof).toBeEnabled(); // unavailable receipt does not clear the fence
    await expect(list).toBeDisabled();
    await expect(section.getByRole('button',{name:'Review cancellation',exact:true})).toHaveCount(0);
    expect((await currentCalls()).filter(event=>event.action==='cancel')).toHaveLength(1);

    expect((await request.post(trace,{data:{mode,releaseOwnCancel:true,ownReceiptVisible:true}})).ok()).toBe(true);
    await expect.poll(async()=>(await currentCalls()).some(event=>event.action==='own-cancel-lost-ack')).toBe(true);
    await proof.click();
    await expect(section.getByText('This reservation was cancelled in Eduverse.',{exact:true})).toBeVisible();
    await expect(list).toBeEnabled();
    await list.click();
    await expect(section.getByText('No upcoming bookings of yours start in this room during those dates.',{exact:true})).toBeVisible();
    expect((await currentCalls()).filter(event=>event.action==='cancel')).toHaveLength(1);
  }finally{
    await request.post(trace,{data:{mode:null,reset:true,schoolToday:'2027-10-01'}});
  }
});
