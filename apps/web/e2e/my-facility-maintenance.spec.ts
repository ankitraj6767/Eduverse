import { expect as standardExpect,test,type Page } from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:130_000});
const school='/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const root=school+'/my-facility-maintenance';
const trace='http://127.0.0.1:8024/health/my-facility-maintenance';
const facilitiesTrace='http://127.0.0.1:8024/health/facilities';
const category='09cbfc22-552a-4300-9ec3-000000000001';
const facility='cb0670ce-3647-4a76-8cbd-000000000001';
const text='Loose hinge <b>near the wall</b>';
async function login(page:Page) {
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('reporter enters exact known references without catalogue, reviews one physical line and checks only the original recorded operation after uncertainty',async({page,request})=>{
  await login(page);
  await request.post(trace,{data:{mode:'ambiguous',reset:true}});
  try {
    await page.goto(school);
    const entry=page.getByRole('link',{name:'My facility maintenance'});
    await entry.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await entry.press('Enter');
    await expect(page.getByRole('button',{name:'Continue to this facility'})).toBeEnabled();
    await page.getByLabel('Category reference').fill(category);
    await page.getByLabel('Facility reference').fill(facility);
    await page.getByRole('button',{name:'Continue to this facility'}).click();
    await expect(page.getByRole('heading',{name:'Selected facility references'})).toBeVisible();
    expect(page.url()).not.toContain(category);
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link',{name:'Report a physical issue'}).click();
    await expect(page.getByRole('button',{name:'Review report'})).toBeEnabled();
    await page.getByLabel('Issue type').selectOption('FURNISHINGS');
    await page.getByLabel('Physical issue summary').fill(text);
    await page.getByRole('button',{name:'Review report'}).click();
    const review=page.getByRole('region',{name:'Review physical issue'});
    await expect(review.getByRole('heading')).toBeFocused();
    await expect(review.getByText(text,{exact:true})).toBeVisible();
    await expect(review.locator('b')).toHaveCount(0);
    await expect(review.getByRole('button',{name:'Confirm report'})).toBeDisabled();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await review.getByRole('checkbox').check();
    await review.getByRole('button',{name:'Confirm report'}).click();
    await expect(review.getByRole('alert')).toContainText('We could not verify the result.');
    await expect(review.getByRole('button',{name:'Retry same report'})).toHaveCount(0);
    await expect(review.getByRole('button',{name:'Confirm report'})).toHaveCount(0);
    const observe=review.getByRole('button',{name:'Check recorded report'});
    await expect(observe).toBeDisabled();
    await review.getByRole('checkbox').check();
    await observe.click();
    await expect(review.getByRole('status')).toContainText('A matching recorded report was observed. Status at the check: Open.');
    await expect(review.getByRole('button',{name:'Check recorded report'})).toHaveCount(0);
    const observed=await (await request.get(trace)).json();
    expect(observed).toHaveLength(3);
    expect(observed[0]).toMatchObject({action:'report',input:{kind:'FURNISHINGS',summary:text,operationId:expect.stringMatching(/^[a-f0-9-]{36}$/)}});
    expect(observed[1]).toEqual({...observed[0],action:'observe'});
    expect(observed[2]).toEqual({action:'read-exact'});
    await review.getByRole('link',{name:'View current request'}).click();
    const detail=page.getByRole('region',{name:'Maintenance request details'});
    await expect(detail.getByText('Open',{exact:true})).toBeVisible();
    await detail.getByRole('link',{name:'Review cancellation'}).click();
    const cancel=page.getByRole('region',{name:'Review exact cancellation'});
    await expect(cancel.getByRole('button',{name:'Confirm cancellation'})).toBeDisabled();
    await cancel.getByRole('checkbox').check();
    await cancel.getByRole('button',{name:'Confirm cancellation'}).click();
    await expect(cancel.getByRole('status')).toContainText('Maintenance request cancelled.');
    await cancel.getByRole('link',{name:'View current request'}).click();
    await expect(detail.getByText('Cancelled',{exact:true})).toBeVisible();
    const actions=await (await request.get(trace)).json();
    expect(actions.filter(({action}:{action:string})=>action==='read')).toHaveLength(0);
    const writes=actions.filter(({action}:{action:string})=>['report','observe','cancel'].includes(action));
    expect(writes).toEqual([observed[0],observed[1],{action:'cancel',input:{expectedRevision:0}}]);
  } finally {await request.post(trace,{data:{mode:null}});}
});
test('catalogue exact entry opens only own history and a concurrently triaged request cannot be withdrawn',async({page,request,browser,baseURL})=>{
  await login(page);
  const other=await browser.newContext({baseURL});
  await request.post(trace,{data:{mode:'stale',reset:true,seed:true}});
  await request.post(facilitiesTrace,{data:{mode:'catalog',reset:true}});
  try {
    await page.goto(school+'/facilities');
    await page.getByRole('link',{name:'Browse facility categories'}).click();
    await page.getByRole('link',{name:'Synthetic rooms (SYNTH)'}).click();
    await page.getByRole('link',{name:'Synthetic conference room (SYNTH-CONF)'}).click();
    const entry=page.getByRole('link',{name:'My maintenance requests for this facility'});
    const first=(await entry.getAttribute('href'))!;
    expect(first).not.toContain(facility);
    expect((await page.goto(first))?.headers()['cache-control']).toContain('no-store');
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link',{name:'View my requests'}).click();
    const history=page.getByRole('region',{name:'My maintenance requests'});
    await expect(history.getByRole('listitem')).toHaveCount(24);
    await history.getByRole('link',{name:'Next page'}).click();
    await expect(history.getByRole('listitem')).toHaveCount(1);
    await history.getByRole('link',{name:'First page'}).click();
    await history.getByRole('link',{name:'Lighting',exact:true}).click();
    const detail=page.getByRole('region',{name:'Maintenance request details'});
    await expect(detail.getByText('Open',{exact:true})).toBeVisible();
    expect(await page.content()).not.toContain('fixture-maintenance-private-reporter');
    await detail.getByRole('link',{name:'Review cancellation'}).click();
    const review=page.getByRole('region',{name:'Review exact cancellation'});
    await review.getByRole('checkbox').check();
    await review.getByRole('button',{name:'Confirm cancellation'}).click();
    await expect(review.getByRole('alert')).toContainText('no longer open at the reviewed revision');
    await expect(review.getByRole('button',{name:'Retry same report'})).toHaveCount(0);
    await review.getByRole('link',{name:'Back to current request'}).click();
    await expect(detail.getByText('Triaged',{exact:true})).toBeVisible();
    await expect(detail.getByRole('link',{name:'Review cancellation'})).toHaveCount(0);
    await page.setViewportSize({width:320,height:760});
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
    expect((await page.goto(root+'?facility='+facility))?.status()).toBe(404);
    await other.addCookies([{name:'fixture-student',value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
    const stranger=await other.newPage();await login(stranger);
    expect((await stranger.goto(first))?.status()).toBe(404);
    await request.post(trace,{data:{mode:'off'}});
    expect((await page.goto(first))?.status()).toBe(404);
  } finally {await other.close();await request.post(trace,{data:{mode:null}});await request.post(facilitiesTrace,{data:{mode:null}});}
});

test('reporter explicitly checks one exact status for changes without exposing history or replaying an action',async({page,request,browser,baseURL})=>{
  await login(page);
  const other=await browser.newContext({baseURL});
  const choose=page.getByRole('form',{name:'Select a known facility',exact:true});
  const status=page.getByRole('region',{name:'Check recorded request status',exact:true});
  const detail=page.getByRole('region',{name:'Maintenance request details',exact:true});
  const stateChange=async(mode:string,extra:Record<string,unknown>={})=>{
    expect((await request.post(trace,{data:{mode,...extra}})).ok()).toBe(true);
  };
  const calls=async()=>await (await request.get(trace)).json();
  await stateChange('on',{reset:true,seed:true});
  try {
    await page.goto(root);
    await choose.getByLabel('Category reference').fill(category);
    await choose.getByLabel('Facility reference').fill(facility);
    await choose.getByRole('button',{name:'Continue to this facility'}).click();
    await page.getByRole('link',{name:'View my requests',exact:true}).click();
    await page.getByRole('link',{name:'Lighting',exact:true}).click();
    const open=detail.getByRole('link',{name:'Check for status changes',exact:true});
    await expect(open).toBeVisible();
    const exactStatus=(await open.getAttribute('href'))!;
    expect(exactStatus).not.toContain(facility);
    expect(exactStatus).not.toContain('45c8dee2-3dc9-47a2-9ae3-000000000001');
    expect(await calls()).toEqual([{action:'read'},{action:'read-exact'}]);
    await open.click();
    await expect(status.getByRole('status')).toHaveText('No later recorded status was found on this check.');
    await expect(status.getByText('Open · Revision 0',{exact:true})).toHaveCount(2);
    await expect(status.getByText('Synthetic physical issue 1',{exact:true})).toHaveCount(0);

    await stateChange('status-outage');
    await status.getByRole('link',{name:'Check this same request again',exact:true}).click();
    await expect(status.getByRole('alert')).toHaveText('Could not verify a current status for this request. No status is shown.');
    await expect(status.getByText('Open · Revision 0',{exact:true})).toHaveCount(0);
    await stateChange('status-mismatch');
    await status.getByRole('link',{name:'Check this same request again',exact:true}).click();
    await expect(status.getByRole('alert')).toHaveText('Could not verify a current status for this request. No status is shown.');
    await expect(status.getByText('Open · Revision 0',{exact:true})).toHaveCount(0);
    await stateChange('on',{advanceOwnStatus:true});
    await status.getByRole('link',{name:'Check this same request again',exact:true}).click();
    await expect(status.getByRole('status')).toHaveText('The recorded status advanced since your review.');
    await expect(status.getByText('Triaged · Revision 1',{exact:true})).toBeVisible();
    await expect(status.getByRole('button',{name:'Confirm cancellation',exact:true})).toHaveCount(0);
    const observed=[{action:'read'},...Array.from({length:5},()=>({action:'read-exact'}))];
    expect(await calls()).toEqual(observed);

    await other.addCookies([{name:'fixture-student',value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
    const outsider=await other.newPage();
    await login(outsider);
    expect((await outsider.goto(exactStatus))?.status()).toBe(404);
    await expect(outsider.getByText('Triaged · Revision 1',{exact:true})).toHaveCount(0);
    expect(await calls()).toEqual(observed);
  } finally {
    await other.close();
    await request.post(trace,{data:{mode:null}});
  }
});

test('own facility cancellation requires a complete exact review and retries the same request',async({page,request})=>{
  await login(page);
  await request.post(trace,{data:{mode:'on',reset:true,seed:true}});
  try {
    await page.goto(school);
    await page.getByRole('link',{name:'My facility maintenance'}).click();
    await page.getByLabel('Category reference').fill(category);
    await page.getByLabel('Facility reference').fill(facility);
    await page.getByRole('button',{name:'Continue to this facility'}).click();
    await page.getByRole('link',{name:'View my requests'}).click();
    await page.getByRole('link',{name:'Lighting',exact:true}).click();
    const detail=page.getByRole('region',{name:'Maintenance request details'});
    const reviewLink=detail.getByRole('link',{name:'Review cancellation'});
    await expect(reviewLink).toBeVisible();
    const href=await reviewLink.getAttribute('href');
    expect(href).toBeTruthy();
    expect(href).not.toContain(facility);
    expect(href).not.toContain('45c8dee2');
    await request.post(trace,{data:{mode:'cancel-review-partial'}});
    await reviewLink.click();
    const review=page.getByRole('region',{name:'Review exact cancellation'});
    await expect(review.getByRole('heading')).toBeVisible();
    await expect(review.getByRole('button',{name:'Confirm cancellation'})).toHaveCount(0);
    await expect(review.getByText('Synthetic physical issue 1',{exact:true})).toHaveCount(0);
    await expect(review.getByRole('alert')).toContainText('Could not verify');
    const retry=review.getByRole('link',{name:'Retry this exact cancellation review'});
    await expect(retry).toHaveAttribute('href',href!);
    await request.post(trace,{data:{mode:'status-outage'}});
    await retry.click();
    await expect(review.getByRole('alert')).toContainText('Could not verify');
    await expect(review.getByRole('button',{name:'Confirm cancellation'})).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([
      {action:'read'},{action:'read-exact'},{action:'read-exact'},{action:'read-exact'},
    ]);
    await request.post(trace,{data:{mode:'on'}});
    const recovered=page.waitForResponse((res)=>res.request().isNavigationRequest()&&new URL(res.url()).pathname===root);
    await retry.click();
    expect((await recovered).headers()['cache-control']).toContain('no-store');
    await expect(review.getByText('Synthetic physical issue 1',{exact:true})).toBeVisible();
    const confirm=review.getByRole('button',{name:'Confirm cancellation'});
    await expect(confirm).toBeDisabled();
    await review.getByRole('checkbox').check();
    await confirm.click();
    await expect(review.getByRole('status')).toContainText('Maintenance request cancelled.');
    expect(await (await request.get(trace)).json()).toEqual([
      {action:'read'},{action:'read-exact'},{action:'read-exact'},{action:'read-exact'},
      {action:'read-exact'},{action:'cancel',input:{expectedRevision:0}},
    ]);
  } finally {await request.post(trace,{data:{mode:null}});}
});
