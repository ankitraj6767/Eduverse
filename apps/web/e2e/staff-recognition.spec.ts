import {expect,test,type Page} from '@playwright/test';

const review='4e9f72f6-2b19-4346-9b74-e4198cc817df',author='2ce4b57c-8608-437c-a24b-69fdde0a4012',
  publish='c0ae4572-9a2c-4933-9605-ef9c684b71bf',disabled='4b2bf238-7dd5-41cc-85f0-d8026a537c75',
  distinctBlocked='718c699a-5cd3-4ad3-9b97-7157ebbae73b';
const student='d11b970b-945d-4e1d-a3f8-9d3c711418cd',record='d4bc9f77-6dd5-4651-9b98-8a9af892b2eb',
  year='621ce0cc-fd87-458f-bf70-066cb7cff097',wrongStudent='87911849-0354-462d-8d12-ee82d723edfa';
const title='Fictional <b>community help</b>';
const home=(school:string)=>'/workspace/'+school;
const scoped=(school:string,learner=student)=>home(school)+'/students/'+learner+'/recognition';
const exact=(school:string,learner=student)=>scoped(school,learner)+'/'+record;
const stats='http://127.0.0.1:8024/health/staff-recognition';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('guided read and review stay exact, scoped and actor-separated',async({page,context,request})=>{
  await signIn(page);
  await page.goto(home(disabled));
  await expect(page.getByRole('link',{name:'Staff student recognition',exact:true})).toHaveCount(0);
  expect((await page.goto(exact(disabled)))?.status()).toBe(404);
  expect((await page.goto(exact(distinctBlocked)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading',{name:title,exact:true})).toBeVisible();
  await expect(page.getByRole('form',{name:'Review exact recognition change'})).toHaveCount(0);
  expect((await page.goto(exact(review,wrongStudent)))?.status()).toBe(404);
  await page.goto(home(review));
  await page.getByRole('link',{name:'Staff student recognition',exact:true}).click();
  await page.getByLabel('Known student ID').fill(student);
  await page.getByRole('button',{name:'Check student ID',exact:true}).click();
  await page.getByRole('link',{name:"Open this student's recognition",exact:true}).click();
  await page.getByRole('link',{name:title,exact:true}).click();
  await expect(page.getByRole('heading',{name:title,exact:true})).toBeVisible();
  await expect(page.locator('h2 b')).toHaveCount(0);
  const stale=await context.newPage();
  await stale.goto(exact(review));
  const form=(tab:Page)=>tab.getByRole('form',{name:'Review exact recognition change'});
  const save=(tab:Page)=>form(tab).getByRole('button',{name:'Save reviewed recognition change'});
  for(const tab of [page,stale]){
    const action=form(tab).getByLabel('Recognition action');
    await expect(action.getByRole('option',{name:'Release privately',exact:true})).toHaveCount(0);
    await action.selectOption('APPROVED');
    await expect(save(tab)).toBeDisabled();
    await form(tab).getByRole('checkbox').check();
  }
  await save(page).click();
  await expect(form(page).getByRole('status')).toContainText('Recognition review recorded');
  await save(stale).click();
  await expect(form(stale).getByRole('alert')).toContainText('changed');
  await stale.close();
  const calls=await(await request.get(stats)).json() as {school:string;method:string;action?:string;body?:object}[];
  expect(calls.filter(call=>call.school===review&&call.method==='PUT').map(call=>call.body))
    .toEqual([{state:'APPROVED',expectedRevision:0}]);
});
test('draft-only and publish-only journeys reveal only scoped context or minimal receipts',async({page,request})=>{
  await signIn(page);
  expect((await page.goto(scoped(author,wrongStudent)))?.status()).toBe(404);
  await page.goto(scoped(author));
  const draft=page.getByRole('form',{name:'Draft exact positive recognition'});
  await expect(page.getByRole('heading',{name:'Recognition for this exact student'})).toHaveCount(0);
  await draft.getByLabel('Academic placement').selectOption(year);
  await draft.getByLabel('Recognition category').selectOption('TEAMWORK');
  await draft.getByLabel('Positive achievement title').fill('Fictional teamwork achievement');
  await draft.getByRole('checkbox').check();
  await draft.getByRole('button',{name:'Save reviewed recognition draft'}).click();
  await expect(draft.getByRole('status')).toContainText('not yet visible');
  await expect(draft.getByRole('link',{name:'Open saved recognition'})).toHaveCount(0);

  expect((await page.goto(exact(publish)))?.status()).toBe(404);
  await page.goto(scoped(publish));
  const blind=page.getByRole('form',{name:'Change known recognition without read access'});
  await expect(page.getByText(title,{exact:true})).toHaveCount(0);
  await blind.getByLabel('Known recognition ID').fill(record);
  await blind.getByLabel('Known revision').fill('0');
  await blind.getByLabel('Recognition action').selectOption('RELEASED');
  await expect(blind.getByRole('button',{name:'Save reviewed recognition change'})).toBeDisabled();
  await blind.getByLabel('Known revision').fill('1');
  await blind.getByRole('checkbox').check();
  await blind.getByRole('button',{name:'Save reviewed recognition change'}).click();
  await expect(blind.getByRole('status')).toContainText('released to verified learner and guardian views only');
  await expect(blind.getByText('Released privately · Revision 2.',{exact:false})).toBeVisible();
  const calls=await(await request.get(stats)).json() as {school:string;method:string;learner?:string;id?:string;body?:object}[];
  expect(calls.filter(call=>call.school===publish&&call.learner).map(call=>call.method)).toEqual(['PUT']);
  expect(calls.filter(call=>call.school===author&&call.learner&&call.method==='GET').every(call=>call.id==='draft-context')).toBe(true);
});
