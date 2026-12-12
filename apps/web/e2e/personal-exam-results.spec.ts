import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const calendar = orchard + '/my-exams';
const exam = '6f49088d-c520-451a-a889-000000000001';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const other = '79e0852f-f4c1-433f-a222-8bf7426be438';
const stats = 'http://127.0.0.1:8024/health/personal-exam-results';
const ownPath = calendar + '/' + exam + '/result?view=self';
const familyPath = calendar + '/' + exam + '/result?view=family';

test('student requests a released result explicitly and sees exact points or neutral unavailable states', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  const prior = await (await request.get(stats)).json();
  await page.goto(calendar);
  await expect(page.getByRole('heading', { name: 'Exam calendar' })).toBeVisible();
  await expect(page.getByText('8.10 out of 10.00')).toHaveCount(0);
  await expect(page.getByText('Synthetic Learner')).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Choose a child’s result for Linked science exam' })).toHaveCount(0);
  expect(await (await request.get(stats)).json()).toEqual(prior);

  await page.getByRole('link', { name: 'View my result for Linked science exam' }).click();
  await expect(page.getByRole('heading', { name: 'Released exam result' })).toBeVisible();
  await expect(page.getByText('8.10 out of 10.00')).toBeVisible();
  await expect(page.getByText('Percentage of exam points', { exact: true })).toBeVisible();
  await expect(page.getByText('81.00%', { exact: true })).toBeVisible();
  await expect(page.getByText('Fixture Student', { exact: true })).toBeVisible();
  await expect(page.getByText('Hidden draft mark')).toHaveCount(0);
  expect((await page.goto(ownPath))?.headers()['cache-control']).toContain('no-store');
  expect((await request.post(stats, { data: { released: false } })).ok()).toBeTruthy();
  try {
    await page.getByRole('link', { name: 'Back to exam calendar' }).click();
    await page.getByRole('link', { name: 'View my result for Linked science exam' }).click();
    await expect(page.getByRole('heading', { name: 'Result unavailable', exact: true })).toBeVisible();
    await expect(page.getByText('No released result is available for this exam.')).toBeVisible();
    await expect(page.getByText('8.10 out of 10.00')).toHaveCount(0);
    await expect(page.getByText('Fixture Student', { exact: true })).toHaveCount(0);
    await expect(page.getByText('Linked science exam', { exact: true })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Open print view for my result' })).toHaveCount(0);
  } finally {
    await request.post(stats, { data: { released: true } });
  }
  await page.getByRole('link', { name: 'Back to exam calendar' }).click();
  await page.getByRole('link', { name: 'View my result for Linked exam 1', exact: true }).click();
  await expect(page.getByText('Absent', { exact: true })).toBeVisible();
  await expect(page.getByText('0.00 out of 10.00')).toHaveCount(0);
  await page.getByRole('link', { name: 'Back to exam calendar' }).click();
  await page.getByRole('link', { name: 'Next page' }).click();
  await page.getByRole('link', { name: 'View my result for Last listed exam' }).click();
  await expect(page.getByRole('heading', { name: 'Result unavailable', exact: true })).toBeVisible();
  await expect(page.getByText('No released result is available for this exam.')).toBeVisible();
  await expect(page.getByText('Last listed exam', { exact: true })).toHaveCount(0);
  await page.getByRole('link', { name: 'Back to exam calendar' }).click();
  await expect(page.getByRole('link', { name: 'View my result for Last listed exam' })).toBeVisible();
});

test('guardian chooses an exact linked child; altered scopes never query any released mark', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  const before = await (await request.get(stats)).json();
  expect((await page.goto(ownPath))?.status()).toBe(404);
  expect((await page.goto(familyPath + '&child=' + other))?.status()).toBe(404);
  expect((await page.goto(calendar + '/' + other + '/result?view=family&child=' + child))?.status()).toBe(404);
  expect(await (await request.get(stats)).json()).toEqual(before);

  await page.goto(calendar);
  await expect(page.getByRole('link', { name: 'View my result for Linked science exam' })).toHaveCount(0);
  await expect(page.getByText('Synthetic Learner')).toHaveCount(0);
  await page.getByRole('link', { name: 'Choose a child’s result for Linked science exam' }).click();
  await expect(page.getByText('Choose a linked child to view their released result.')).toBeVisible();
  expect(await (await request.get(stats)).json()).toEqual(before);
  await page.getByRole('link', { name: 'View result for Synthetic Learner' }).click();
  await expect(page.getByText('9.05 out of 10.00')).toBeVisible();
  await expect(page.getByText('Percentage of exam points', { exact: true })).toHaveCount(0);
  await expect(page.getByText('A1', { exact: true })).toBeVisible();
  await expect(page.getByRole('link',{name:'Open print view for my result'})).toHaveCount(0);
  expect(await (await request.get(stats)).json()).toEqual([...before, { exam, child }]);
  expect((await page.goto(calendar+'/'+exam+'/result/print'))?.status()).toBe(404);
  expect(await (await request.get(stats)).json()).toEqual([...before, { exam, child }]);
});

test('temporary selected guardian proof retries the same exam and child without reading a mark first', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  const after = '16f49088-dc52-451a-a889-000000000009';
  const childAfter = '0a140406-c255-4030-832e-9e09760a5dbb';
  const selected = familyPath + '&after=' + after + '&child=' + child + '&childAfter=' + childAfter;
  const proof = (linkProof: string) => request.post('http://127.0.0.1:8024/health/family-reports', { data: { linkProof } });
  const rows = async () => (await (await request.get(stats)).json()) as Array<{ exam: string; child?: string }>;
  const before = await rows();
  expect((await proof('outage')).ok()).toBeTruthy();
  try {
    await page.goto(selected);
    await expect(page.getByRole('heading', { name: 'Could not check this released result' })).toBeVisible();
    await expect(page.getByText('No result was shown. You can retry the same selection.')).toBeVisible();
    await expect(page.getByText('9.05 out of 10.00')).toHaveCount(0);
    await expect(page.getByText('Synthetic Learner')).toHaveCount(0);
    await expect(page.getByText('Linked science exam')).toHaveCount(0);
    await expect(page.getByText('Synthetic linkage failure canary')).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Choose a different child' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Open print view for my result' })).toHaveCount(0);
    const retry = page.getByRole('link', { name: 'Retry this result' });
    await expect(retry).toHaveAttribute('href', selected);
    expect(await rows()).toEqual(before);

    expect((await proof('normal')).ok()).toBeTruthy();
    await retry.click();
    await expect(page.getByText('9.05 out of 10.00')).toBeVisible();
    expect(await rows()).toEqual([...before, { exam, child }]);

    expect((await proof('sibling-only')).ok()).toBeTruthy();
    expect((await page.goto(selected))?.status()).toBe(404);
    await expect(page.getByRole('link', { name: 'Retry this result' })).toHaveCount(0);
    await expect(page.getByText('Synthetic sibling canary')).toHaveCount(0);
    expect(await rows()).toEqual([...before, { exam, child }]);
  } finally {
    await proof('normal');
  }
});

test('own private print needs a fresh released result and a separate deliberate print action', async ({page,context,request})=>{
  await context.addCookies([{name:'fixture-student',value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
  await page.addInitScript(()=>{window.print=()=>document.documentElement.setAttribute('data-exam-printed','yes');});
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  const rows=async()=>(await(await request.get(stats)).json()) as Array<{exam:string;child?:string}>;
  const printPath=calendar+'/'+exam+'/result/print';
  const exact=printPath+'?version=1';
  const reset=(released:boolean)=>request.post(stats,{data:{released}});
  expect((await reset(true)).ok()).toBeTruthy();
  try{
    await page.goto(ownPath);
    const link=page.getByRole('link',{name:'Open print view for my result'});
    await expect(link).toHaveAttribute('href',exact);
    const before=await rows();
    await link.click();
    await expect(page.getByRole('heading',{name:'Print my released exam result'})).toBeVisible();
    await expect(page.getByRole('article')).toContainText('8.10 out of 10.00');
    await expect(page.getByText('Released version',{exact:true})).toBeVisible();
    await expect(page.getByText('Fixture Student',{exact:true})).toHaveCount(0);
    await expect(page.getByText('Hidden draft mark',{exact:true})).toHaveCount(0);
    expect((await rows()).slice(before.length)).toEqual([{exam}]);
    const print=page.getByRole('button',{name:'Print this released result'});
    await expect(print).toBeEnabled();
    await expect(page.locator('html')).not.toHaveAttribute('data-exam-printed','yes');
    await print.click();
    await expect(page.locator('html')).toHaveAttribute('data-exam-printed','yes');
    expect((await rows()).slice(before.length)).toEqual([{exam}]);

    await page.goto(printPath+'?version=2');
    await expect(page.getByRole('status')).toContainText('does not match the result currently released');
    await expect(page.getByRole('article')).toHaveCount(0);
    await expect(print).toHaveCount(0);
    await expect(page.locator('html')).not.toHaveAttribute('data-exam-printed','yes');
    expect((await rows()).slice(before.length)).toEqual([{exam},{exam}]);

    const mismatched=await rows();
    await page.goto(printPath);
    await expect(page.getByRole('status')).toContainText('Review your current released result');
    await expect(page.getByRole('article')).toHaveCount(0);
    await expect(print).toHaveCount(0);
    expect(await rows()).toEqual(mismatched);

    expect((await reset(false)).ok()).toBeTruthy();
    await page.goto(exact);
    await expect(page.getByRole('heading',{name:'No result was opened'})).toBeVisible();
    await expect(print).toHaveCount(0);
    await expect(page.getByText('8.10 out of 10.00')).toHaveCount(0);
    const revoked=await rows();
    expect((await page.goto(exact+'&child='+child))?.status()).toBe(404);
    expect(await rows()).toEqual(revoked);
  }finally{await reset(true);}
});
