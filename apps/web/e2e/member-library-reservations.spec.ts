import { expect as standardExpect, test, type BrowserContext, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 130_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const library = school + '/my-library';
const root = library + '/reservations';
const trace = 'http://127.0.0.1:8024/health/member-library-reservations';
const catalogueTrace = 'http://127.0.0.1:8024/health/member-library';
const book = '77f319f7-0dc6-4608-adab-090000000001';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
async function login(page: Page, context: BrowserContext, identity: 'student' | 'family') {
  await context.addCookies([{ name:'fixture-'+identity, value:'enabled', domain:'127.0.0.1', path:'/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name:'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name:'Choose a school' })).toBeVisible();
}

test('learner reviews the exact published edition, retries one reserve, and cancels an exact active revision', async ({ page, context, request }) => {
  await login(page,context,'student');
  await request.post(trace,{ data:{ mode:'ambiguous', reset:true } });
  await request.post(catalogueTrace,{ data:{enabled:true, reset:true} });
  try {
    await page.goto(library);
    await expect(page.getByRole('link',{ name:'Library reservations', exact:true })).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link',{name:'Browse all books'}).click();
    const results = page.getByRole('region',{name:'Published books'});
    const reservation = results.getByRole('link',{name:'Review reservation for Synthetic Library Volume 01'});
    await expect(results.getByRole('link',{name:/Review reservation for/})).toHaveCount(1);
    await reservation.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    const href = (await reservation.getAttribute('href'))!;
    expect(href).not.toContain(book);
    expect((await page.goto(href))?.headers()['cache-control']).toContain('no-store');
    const review = page.getByRole('region',{name:'Review exact reservation'});
    await expect(review.getByRole('heading',{name:'Synthetic Library Volume 01'})).toBeVisible();
    await expect(review.getByText('ISBN: 9781234567897')).toBeVisible();
    await expect(review.getByRole('button',{name:'Confirm reservation'})).toBeDisabled();
    await review.getByRole('checkbox').check();
    await review.getByRole('button',{name:'Confirm reservation'}).click();
    await expect(review.getByRole('alert')).toContainText('We could not verify the reservation.');
    await review.getByRole('button',{name:'Retry same reservation'}).click();
    await expect(review.getByRole('status')).toContainText('Original reservation receipt confirmed.');
    await review.getByRole('link',{name:'View my reservations'}).click();
    const history = page.getByRole('region',{name:'My reservation history'});
    await expect(history.getByText('Ready',{exact:true})).toBeVisible();
    await expect(history.getByText('1',{exact:true})).toBeVisible();
    await expect(history.getByText('2026-12-04',{exact:true})).toBeVisible();
    await history.getByRole('link',{name:'Review cancellation'}).click();
    const cancel = page.getByRole('region',{name:'Review exact cancellation'});
    await expect(cancel.getByRole('button',{name:'Confirm cancellation'})).toBeDisabled();
    await cancel.getByRole('checkbox').check();
    await cancel.getByRole('button',{name:'Confirm cancellation'}).click();
    await expect(cancel.getByRole('status')).toContainText('Reservation cancelled.');
    await cancel.getByRole('link',{name:'View my reservations'}).click();
    await expect(history.getByText('Cancelled',{exact:true})).toBeVisible();
    await expect(history.getByRole('link',{name:'Review cancellation'})).toHaveCount(0);
    const writes = (await (await request.get(trace)).json()).filter(({action}:{action:string}) => action!=='read');
    expect(writes).toHaveLength(3);
    expect(writes[0]).toEqual(writes[1]);
    expect(writes[0]).toMatchObject({action:'reserve',input:{operationId:expect.stringMatching(/^[a-f0-9-]{36}$/)}});
    expect(writes[2]).toEqual({action:'cancel',input:{expectedRevision:0}});
  } finally { await request.post(trace,{data:{mode:null}}); await request.post(catalogueTrace,{data:{enabled:null}}); }
});

test('linked child exact history is read-only, unnamed, and unavailable after link loss', async ({ page, context, request, browser, baseURL }) => {
  await login(page,context,'family');
  const other = await browser.newContext({ baseURL });
  await request.post(trace,{data:{mode:'on', reset:true}});
  await request.post(catalogueTrace,{data:{enabled:true}});
  try {
    await page.goto(root);
    await expect(page.getByRole('link',{name:'View my reservations'})).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link',{name:'Choose a linked child'}).click();
    const linked = page.getByRole('region',{name:'Linked students'});
    await expect(linked.getByText('Synthetic Learner',{exact:true})).toBeVisible();
    const entry = linked.getByRole('link',{name:'View library reservations for Synthetic Learner',exact:true});
    const href = (await entry.getAttribute('href'))!;
    expect(href).not.toContain(child);
    expect((await page.goto(href))?.headers()['cache-control']).toContain('no-store');
    const history = page.getByRole('region',{name:'Linked child reservation history'});
    await expect(history.getByText('Read-only.',{exact:false})).toBeVisible();
    await expect(history.getByRole('listitem')).toHaveCount(24);
    expect(await page.content()).not.toContain('fixture-reservation-private-actor');
    expect(await page.content()).not.toContain('Synthetic Learner');
    await history.getByRole('link',{name:'Next page'}).click();
    await expect(history.getByRole('listitem')).toHaveCount(1);
    await expect(history.getByRole('link',{name:'Review cancellation'})).toHaveCount(0);
    await page.setViewportSize({width:320,height:760});
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    expect((await page.goto(root+'?child='+child))?.status()).toBe(404);
    const stranger = await other.newPage();
    await login(stranger,other,'student');
    expect((await stranger.goto(href))?.status()).toBe(404);
    await request.post(trace,{data:{mode:'revoked'}});
    expect((await page.goto(href))?.status()).toBe(404);
    const calls = await (await request.get(trace)).json();
    expect(calls.filter(({action}:{action:string}) => action==='read')).toHaveLength(2);
  } finally { await request.post(trace,{data:{mode:null}}); await request.post(catalogueTrace,{data:{enabled:null}}); await other.close(); }
});

for(const role of ['student','family'] as const){
  test('incomplete '+role+' reservation history keeps the exact read private until a manual retry',async({page,context,request})=>{
    await login(page,context,role);
    const set=async(mode:string|null,reset=false)=>expect((await request.post(trace,{data:{mode,reset}})).ok()).toBe(true);
    const calls=async()=>await(await request.get(trace)).json();
    await set('history-complete',true);
    await request.post(catalogueTrace,{data:{enabled:true}});
    try{
      await page.goto(root);
      const own=role==='student';
      const history=page.getByRole('region',{name:own?'My reservation history':'Linked child reservation history'});
      const title=own?'Synthetic Library Volume 01':'Synthetic linked reservation 25';
      let entry;
      if(own){
        entry=page.getByRole('link',{name:'View my reservations'});
      }else{
        await page.getByRole('link',{name:'Choose a linked child'}).click();
        await page.getByRole('link',{name:'View library reservations for Synthetic Learner',exact:true}).click();
        await expect(history.getByRole('listitem')).toHaveCount(24);
        entry=history.getByRole('link',{name:'Next page'});
      }
      const href=(await entry.getAttribute('href'))!;
      expect(href).not.toContain(child);
      expect(href).not.toContain(book);
      const before=(await calls()).length;
      await set('history-partial');
      await entry.click();
      await expect(history.getByRole('status')).toContainText('This reservation history page could not be verified');
      await expect(history.getByRole('heading',{name:title,exact:true})).toHaveCount(0);
      await expect(history.getByText('No reservations are recorded on this page.')).toHaveCount(0);
      await expect(history.getByRole('link',{name:'Review cancellation'})).toHaveCount(0);
      const retry=history.getByRole('link',{name:'Retry this reservation page',exact:true});
      await expect(retry).toHaveAttribute('href',href);
      const expected={action:'read',linked:!own,after:own?'':'1ded01ff-6fe7-443a-83ef-000000000024'};
      expect((await calls()).slice(before)).toEqual([expected]);
      await set('history-complete');
      expect((await calls()).slice(before)).toEqual([expected]);
      await retry.click();
      await expect(history.getByRole('heading',{name:title,exact:true})).toBeVisible();
      await expect(history.getByRole('link',{name:'Review cancellation'})).toHaveCount(own?1:0);
      await expect(history.getByRole('link',{name:'Retry this reservation page'})).toHaveCount(0);
      expect((await calls()).slice(before)).toEqual([expected,expected]);
      expect((await calls()).every(({action}:{action:string})=>action==='read')).toBe(true);
    }finally{
      await set(null);
      await request.post(catalogueTrace,{data:{enabled:null}});
    }
  });
}

test('a member cancellation with an untrusted acknowledgement requires an explicit history read', async ({page,context,request}) => {
  await login(page,context,'student');
  await request.post(trace,{data:{mode:'cancel-receipt-plain',reset:true}});
  await request.post(catalogueTrace,{data:{enabled:true,reset:true}});
  try {
    await page.goto(root);
    const entry=page.getByRole('link',{name:'View my reservations',exact:true});
    const historyHref=await entry.getAttribute('href');
    expect(historyHref).toBeTruthy();
    await entry.click();
    const history=page.getByRole('region',{name:'My reservation history'});
    await expect(history.getByText('Ready',{exact:true})).toBeVisible();
    await history.getByRole('link',{name:'Review cancellation'}).click();
    const cancel=page.getByRole('region',{name:'Review exact cancellation'});
    await cancel.getByRole('checkbox').check();
    await cancel.getByRole('button',{name:'Confirm cancellation'}).click();
    await expect(cancel.getByRole('alert')).toContainText('We could not verify the cancellation.');
    await expect(cancel.getByText('Reservation cancelled.',{exact:true})).toHaveCount(0);
    await expect(cancel.getByRole('button',{name:'Confirm cancellation'})).toHaveCount(0);
    const beforeRead=await(await request.get(trace)).json() as {action:string}[];
    expect(beforeRead.filter(row=>row.action==='cancel')).toEqual([{action:'cancel',input:{expectedRevision:0}}]);
    await page.goto(historyHref!);
    await expect(history.getByText('Cancelled',{exact:true})).toBeVisible();
    await expect(history.getByRole('link',{name:'Review cancellation'})).toHaveCount(0);
    const afterRead=await(await request.get(trace)).json() as {action:string}[];
    expect(afterRead.slice(beforeRead.length)).toEqual([{action:'read',linked:false,after:''}]);
  } finally { await request.post(trace,{data:{mode:null}}); await request.post(catalogueTrace,{data:{enabled:null}}); }
});
