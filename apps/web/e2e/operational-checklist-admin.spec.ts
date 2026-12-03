import {expect,test,type Page} from '@playwright/test';
const full='8cf3f079-16e8-4ea3-a7e8-15aa87f6551f',config='991c5371-2f7c-42c1-bf3a-af3bc2742ade',
  closer='c5836778-24cc-47b1-824e-9fb4071d5309',incomplete='1734d20a-5dc6-4306-8a66-75e4899475ad',
  off='c1c16c50-23b7-4df7-8a02-500a730019a3';
const today='2090-01-10';
const root=(school:string)=>'/workspace/'+school;
const admin=(school:string)=>root(school)+'/operational-checklist-admin';
const closure=(school:string,day=today)=>admin(school)+'/CLOSING/'+day;
const stats='http://127.0.0.1:8024/health/operational-checklist-admin';
type Trace={school:string;op:string;action?:string;method:string;kind?:string;body?:{expectedRevision:number;itemCodes?:string[]}}[];
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('fixed template edits create a version, guided retirement preserves daily snapshots and configure-only does not read',async({page,request})=>{
  await signIn(page);
  await page.goto(root(off));
  await expect(page.getByRole('link',{name:'Operational checklist administration',exact:true})).toHaveCount(0);
  expect((await page.goto(admin(off)))?.status()).toBe(404);
  await page.goto(root(full));
  await page.getByRole('link',{name:'Operational checklist administration',exact:true}).click();
  await page.getByText('Edit this routine template',{exact:true}).click();
  const editor=page.locator('details').filter({hasText:'Edit this routine template'});
  await editor.getByRole('button',{name:'Move item 1 down'}).click();
  await editor.getByRole('button',{name:'Review exact template',exact:true}).click();
  const reviewed=page.getByRole('form',{name:'Save reviewed routine template'});
  await expect(reviewed.getByRole('listitem')).toHaveText(['Next day setup ready','Workspace tidied']);
  await expect(reviewed.getByRole('button',{name:'Save reviewed routine template'})).toBeDisabled();
  await reviewed.getByRole('checkbox').check();
  await reviewed.getByRole('button',{name:'Save reviewed routine template'}).click();
  await expect(reviewed.getByRole('status')).toContainText('keep their original version');
  await reviewed.getByRole('link',{name:'Reload checklist administration'}).click();
  await page.getByText('Review permanent retirement',{exact:true}).click();
  const retire=page.getByRole('form',{name:'Review retirement of Closing'});
  await retire.getByRole('checkbox').check();
  await retire.getByRole('button',{name:'Retire reviewed template permanently'}).click();
  await expect(retire.getByRole('status')).toContainText('New days cannot open');
  await page.goto(closure(full));
  await expect(page.getByText(/^Open · Frozen template version 1 · Revision [0-9]+$/)).toBeVisible();

  await page.goto(admin(config));
  await expect(page.getByRole('heading',{name:'Saved routine templates'})).toHaveCount(0);
  await expect(page.getByText('Review permanent retirement',{exact:true})).toHaveCount(0);
  await page.getByLabel('Routine kind').selectOption('OPENING');
  await page.getByLabel('Known template revision').fill('0');
  await page.getByLabel('Available routine item').selectOption('SHARED_AREAS_READY');
  await page.getByRole('button',{name:'Add selected item'}).click();
  await page.getByRole('button',{name:'Review exact template',exact:true}).click();
  await reviewed.getByRole('checkbox').check();
  await reviewed.getByRole('button',{name:'Save reviewed routine template'}).click();
  await expect(reviewed.getByRole('status')).toContainText('Reviewed routine template saved');
  const calls=await(await request.get(stats)).json() as Trace;
  expect(calls.filter(call=>call.school===config&&call.op!=='capabilities').map(call=>[call.method,call.kind]))
    .toEqual([['PUT','OPENING']]);
  expect(calls.find(call=>call.school===full&&call.method==='PUT')?.body)
    .toEqual({expectedRevision:2,itemCodes:['NEXT_DAY_SETUP_READY','WORKSPACE_TIDIED']});
});
test('current exact fully checked run can close once, with no blind scope probing or stale overwrites',async({page,context,request})=>{
  await signIn(page);
  await page.goto(admin(closer));
  await expect(page.getByText('This account cannot read its items',{exact:false})).toBeVisible();
  expect((await page.goto(closure(closer)))?.status()).toBe(404);
  expect((await page.goto(closure(full,'2090-01-09')))?.status()).toBe(404);

  await page.goto(closure(incomplete));
  await expect(page.getByText('Every item must be checked before permanent closure.')).toBeVisible();
  await expect(page.getByRole('form',{name:'Review terminal checklist closure'})).toHaveCount(0);
  expect((await page.goto(closure(full)))?.headers()['cache-control']).toContain('no-store');
  const stale=await context.newPage();
  await stale.goto(closure(full));
  const review=(tab:Page)=>tab.getByRole('form',{name:'Review terminal checklist closure'});
  for(const tab of [page,stale]){
    await expect(review(tab).getByRole('button',{name:'Close reviewed checklist permanently'})).toBeDisabled();
    await review(tab).getByRole('checkbox').check();
  }
  await review(page).getByRole('button',{name:'Close reviewed checklist permanently'}).click();
  await expect(review(page).getByRole('status')).toContainText('closed permanently');
  await review(stale).getByRole('button',{name:'Close reviewed checklist permanently'}).click();
  await expect(review(stale).getByRole('alert')).toContainText('changed');
  const exactDay='/workspace/'+full+'/operational-checklists/CLOSING/'+today;
  await expect(review(stale).getByRole('link',{name:'Reload this exact daily checklist'})).toHaveAttribute('href',exactDay);
  await stale.close();
  await review(page).getByRole('link',{name:'Reload this exact daily checklist'}).click();
  await expect(page).toHaveURL(exactDay);
  await expect(review(page)).toHaveCount(0);
  await expect(page.getByText('Closed · Frozen template version 1 · Revision 5.')).toBeVisible();
  const calls=await(await request.get(stats)).json() as Trace;
  expect(calls.filter(call=>call.school===closer&&call.op!=='capabilities')).toHaveLength(0);
  expect(calls.filter(call=>call.school===full&&call.method==='POST'&&call.action?.endsWith('/close')).map(call=>call.body))
    .toEqual([{expectedRevision:4}]);
});
