import {expect,test,type Page} from '@playwright/test';

const publisher='07de2964-dec4-4fdb-aac0-35ba8990de75',author='1033d53d-e64a-49a3-bc01-d7e03a143eb5',
  distinctBlocked='62abe564-6c45-4f16-8c04-7cd3846b6ff2',off='a88874d8-d65b-4d28-9cda-da55876685ec',conflict='d7752b6e-7a39-4d53-9676-56002e785bdc';
const period='4e534e9a-13f7-4258-94cc-8d0c85fe56b5',cls='2ef7865d-8a2b-4be3-ac0d-eae1d84bb22b',term='7dd0ff1e-c170-4735-adfa-59483ba92974',
  year='9ecaf3ea-a469-450a-90f0-94081b67153d',teacher='17ee09e9-5af7-477b-8ea3-e939cc2bcc49',record='4bc91ea3-294d-4ca1-8f96-894e4178f7a7';
const date='2090-02-02',candidate='Fictional <b>Coverage Teacher</b>';
const workspace=(school:string)=>'/workspace/'+school;
const staff=(school:string)=>workspace(school)+'/staff-timetable-substitutions';
const dated=(school:string,detail=false,patch?:Record<string,string>)=>staff(school)+'/occurrence'+(detail?'/'+record:'')+'?'+new URLSearchParams({
  year,cls,term,period,date,...patch,
});
const stats='http://127.0.0.1:8024/health/staff-substitution';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('opted-in proposal stays exact to manual period and write-only drafter never receives records',async({page,request})=>{
  await signIn(page);
  await page.goto(workspace(off));
  await expect(page.getByRole('link',{name:'Staff teacher substitutions',exact:true})).toHaveCount(0);
  await page.goto(workspace(author));
  await page.getByRole('link',{name:'Staff teacher substitutions',exact:true}).click();
  await page.getByLabel('Academic year ID').fill(year);
  await page.getByLabel('Class ID').fill(cls);
  await page.getByLabel('Academic term ID').fill(term);
  await page.getByLabel('Manual period ID').fill(period);
  await page.getByLabel('School-local date').fill(date);
  await page.getByRole('button',{name:'Check known period and date'}).click();
  await page.getByRole('link',{name:'Open this dated manual period',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Fictional class · Fictional algebra',exact:true})).toBeVisible();
  await expect(page.getByRole('heading',{name:'Substitutions for this occurrence',exact:true})).toHaveCount(0);
  const draft=page.getByRole('form',{name:'Propose reviewed teacher cover'});
  await draft.getByLabel('Opted-in teacher').selectOption(teacher);
  await expect(draft.locator('p').filter({hasText:candidate})).toBeVisible();
  await expect(draft.locator('b')).toHaveCount(0);
  await expect(draft.getByRole('button',{name:'Save reviewed cover proposal'})).toBeDisabled();
  await draft.getByRole('checkbox').check();
  await draft.getByRole('button',{name:'Save reviewed cover proposal'}).click();
  await expect(draft.getByRole('status')).toContainText('has not been assigned');
  await expect(draft.getByRole('link',{name:'Open saved substitution'})).toHaveCount(0);
  expect((await page.goto(dated(author,true)))?.status()).toBe(404);
  expect((await page.goto(dated(author,false,{date:'2090-02-03'})))?.status()).toBe(404);
  const trace=await(await request.get(stats)).json() as {school:string;date?:string;id?:string;method:string;body?:object}[];
  expect(trace.filter(call=>call.school===author&&call.date&&call.method==='GET').every(call=>['context','candidates'].includes(call.id??''))).toBe(true);
  expect(trace.filter(call=>call.school===author&&call.method==='POST').map(call=>call.body)).toEqual([{candidateId:teacher}]);
});
test('independent reviewer sees exact wall time, stale or conflicted changes stop, and cancellation is terminal',async({page,context,request})=>{
  await signIn(page);
  expect((await page.goto(dated(distinctBlocked,true)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading',{name:candidate,exact:true})).toBeVisible();
  await expect(page.getByRole('form',{name:'Assign reviewed teacher cover',exact:true})).toHaveCount(0);
  await page.goto(dated(publisher));
  await page.getByRole('link',{name:candidate+' · Draft',exact:true}).click();
  await expect(page.getByText('Current timetable: '+date+' · 12:00 to 13:00 (Asia/Kolkata)',{exact:true})).toBeVisible();
  const stale=await context.newPage();
  await stale.goto(dated(publisher,true));
  const assign=(tab:Page)=>tab.getByRole('form',{name:'Assign reviewed teacher cover',exact:true});
  for(const tab of [page,stale]){
    await expect(assign(tab).getByRole('button',{name:'Assign reviewed teacher cover'})).toBeDisabled();
    await assign(tab).getByRole('checkbox').check();
  }
  await assign(page).getByRole('button',{name:'Assign reviewed teacher cover'}).click();
  await expect(assign(page).getByRole('status')).toContainText('assigned to this occurrence only');
  await assign(stale).getByRole('button',{name:'Assign reviewed teacher cover'}).click();
  await expect(assign(stale).getByRole('alert')).toContainText('may have changed');
  await stale.close();
  await assign(page).getByRole('link',{name:'Reload this exact substitution'}).click();
  const cancel=page.getByRole('form',{name:'Cancel reviewed teacher cover',exact:true});
  await cancel.getByRole('checkbox').check();
  await cancel.getByRole('button',{name:'Cancel reviewed teacher cover'}).click();
  await expect(cancel.getByRole('status')).toContainText('base timetable has not changed');
  await cancel.getByRole('link',{name:'Reload this exact substitution'}).click();
  await expect(cancel).toHaveCount(0);

  await page.goto(dated(conflict,true));
  await assign(page).getByRole('checkbox').check();
  await assign(page).getByRole('button',{name:'Assign reviewed teacher cover'}).click();
  await expect(assign(page).getByRole('alert')).toContainText('teacher availability');
  const trace=await(await request.get(stats)).json() as {school:string;method:string;body?:object}[];
  expect(trace.filter(call=>call.school===publisher&&call.method==='PUT').map(call=>call.body))
    .toEqual([{state:'ASSIGNED',expectedRevision:0},{state:'CANCELLED',expectedRevision:1}]);
});
