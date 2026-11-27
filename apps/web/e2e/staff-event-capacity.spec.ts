import {expect,test,type Page} from '@playwright/test';
const full='71024975-3b52-4dd4-b0ef-7fcf90798418',reader='f241d0b9-dd76-451d-887c-dd9c44ba6305',
  manager='87e19138-a550-4b0e-9915-4e897222feb5',off='02cc3cbb-0cd8-4d74-84cb-643755e8f00c';
const event='086b5ff5-5e28-4b4b-9653-22654ef07a67',closure='08e22f23-e343-490c-bfc6-a7ad647b4233',
  draft='6f1b5d2b-fdcb-426d-9a01-f3e01b833e90',title='Fictional <b>Science Fair</b>';
const workspace=(school:string)=>'/workspace/'+school;
const exact=(school:string,id=event)=>workspace(school)+'/calendar-event-capacity/'+id;
const stats='http://127.0.0.1:8024/health/staff-event-capacity';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('capacity discovery makes no aggregate read until exact published event is opened',async({page,request})=>{
  await signIn(page);
  await page.goto(workspace(off));
  await expect(page.getByRole('link',{name:'Event seat capacity',exact:true})).toHaveCount(0);
  expect((await page.goto(exact(off)))?.status()).toBe(404);
  await page.goto(workspace(reader)+'/calendar-events?from=2090-01-01&to=2090-02-28');
  const link=page.getByRole('link',{name:'Seat capacity for '+title,exact:true});
  await expect(link).toBeVisible();
  await expect(page.getByRole('link',{name:/Seat capacity for Fictional (closure|draft)/})).toHaveCount(0);
  const trace=await(await request.get(stats)).json();
  expect(trace.filter(({school,op}:{school:string;op:string})=>school===reader&&op.endsWith('/registration-capacity'))).toHaveLength(0);
  await link.click();
  await expect(page.getByRole('heading',{name:title,exact:true})).toBeVisible();
  await expect(page.locator('h2 b')).toHaveCount(0);
  await expect(page.getByText('3 of 10',{exact:true})).toBeVisible();
  await expect(page.getByRole('form',{name:'Review exact seat capacity'})).toHaveCount(0);
  expect((await page.goto(exact(reader,closure)))?.status()).toBe(404);
  expect((await page.goto(exact(reader,draft)))?.status()).toBe(404);
  expect((await page.goto(exact(reader)))?.headers()['cache-control']).toContain('no-store');
});
test('guided settings use exact revision and manage-only does not read counts',async({page,context,request})=>{
  await signIn(page);
  await page.goto(exact(full));
  const stale=await context.newPage();
  await stale.goto(exact(full));
  const form=(tab:Page)=>tab.getByRole('form',{name:'Review exact seat capacity'});
  const save=(tab:Page)=>form(tab).getByRole('button',{name:'Save reviewed registration settings'});
  for(const tab of [page,stale]){
    await form(tab).getByLabel('Seat capacity').fill('2');
    await expect(form(tab).getByRole('alert')).toContainText('occupied seat total');
    await form(tab).getByLabel('Seat capacity').fill('12');
    await form(tab).getByLabel('New seat intake').selectOption('disabled');
    await expect(save(tab)).toBeDisabled();
    await form(tab).getByRole('checkbox').check();
  }
  await save(page).click();
  await expect(form(page).getByRole('status')).toContainText('Registration settings confirmed');
  await save(stale).click();
  await expect(form(stale).getByRole('alert')).toContainText('revision');
  await stale.close();
  await page.goto(exact(manager));
  await expect(page.getByText('Occupied seats',{exact:true})).toHaveCount(0);
  await form(page).getByLabel('Known capacity revision').fill('0');
  await form(page).getByLabel('Seat capacity').fill('20');
  await form(page).getByLabel('Opens on').fill('2090-01-10');
  await form(page).getByLabel('Closes on').fill('2090-02-09');
  await form(page).getByRole('checkbox').check();
  await save(page).click();
  await expect(form(page).getByRole('status')).toContainText('Registration settings confirmed');
  await expect(form(page).getByText('Event receipt:',{exact:false})).toContainText('revision 1');
  const trace=await(await request.get(stats)).json() as {school:string;method:string;op:string;body?:{capacity:number;expectedRevision:number;enabled:boolean}}[];
  expect(trace.filter(x=>x.school===manager&&x.op.endsWith('/registration-capacity')).map(x=>x.method)).toEqual(['PUT']);
  expect(trace.filter(x=>x.school===full&&x.method==='PUT').map(x=>x.body)).toEqual([{capacity:12,opensOn:'2090-01-10',
    closesOn:'2090-02-09',enabled:false,expectedRevision:1}]);
});
