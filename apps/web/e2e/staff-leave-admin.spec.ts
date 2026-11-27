import {expect,test,type Page} from '@playwright/test';
const review='18cd7ce7-4723-4747-8f7c-b681729fd5a2',config='f7af4d96-9e77-4068-b68b-b286b908c12a',
  own='70843008-d942-47d6-8039-2401debdbc1b',off='abb61adf-9e30-4b21-84ed-d14cf80ae169';
const first='812927f9-388b-4101-95f0-51f683d00e28',second='ca0ccbef-1166-44eb-af9d-8f40e73c614d',hidden='7302fbd8-67a8-4e96-907a-82adcb8a367b';
const space=(school:string)=>'/workspace/'+school;
const admin=(school:string)=>space(school)+'/staff-leave';
const exact=(school:string,id:string)=>admin(school)+'/review/'+id;
const stats='http://127.0.0.1:8024/health/staff-leave-admin';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('configuration permission cannot open leave queue and reviewed settings retain canonical code',async({page,request})=>{
  await signIn(page);
  for(const school of [off,own]){
    await page.goto(space(school));
    await expect(page.getByRole('link',{name:'Staff leave administration',exact:true})).toHaveCount(0);
    expect((await page.goto(admin(school)))?.status()).toBe(404);
  }
  await page.goto(space(config));
  const nav=page.getByRole('link',{name:'Staff leave administration',exact:true});
  await expect(nav).toBeVisible();
  const initial=(await(await request.get(stats)).json()).filter(({tenant}:{tenant:string})=>tenant===config);
  expect(initial.map(({operation}:{operation:string})=>operation)).toEqual(['capabilities']);
  await nav.click();
  await expect(page.getByRole('link',{name:'Open pending review queue'})).toHaveCount(0);
  expect((await page.goto(exact(config,first)))?.status()).toBe(404);
  await page.goto(admin(config));
  await page.getByRole('link',{name:'Configure leave categories'}).click();
  const create=page.getByRole('form',{name:'Create leave category'});
  await create.getByLabel('Category code').fill('staff-time');
  await create.getByLabel('Category label').fill('Fictional Time Off');
  await expect(create.getByRole('button',{name:'Create reviewed category'})).toBeDisabled();
  await create.getByRole('checkbox').check();
  await create.getByRole('button',{name:'Create reviewed category'}).click();
  const category=page.getByRole('listitem').filter({hasText:'Fictional Time Off'});
  await expect(category.getByText('STAFF-TIME · Enabled')).toBeVisible();
  await category.getByText('Review category settings',{exact:true}).click();
  const edit=category.getByRole('form',{name:'Edit leave category STAFF-TIME'});
  await edit.getByLabel('Category availability').selectOption('disabled');
  await edit.getByRole('checkbox').check();
  await edit.getByRole('button',{name:'Save reviewed category'}).click();
  await expect(category.getByText('STAFF-TIME · Disabled')).toBeVisible();
});
test('review list excludes self; exact pending approval and rejection need confirmation and stale decisions cannot overwrite',async({page,context,request})=>{
  await signIn(page);
  await page.goto(admin(review));
  await expect(page.getByRole('link',{name:'Configure leave categories'})).toHaveCount(0);
  await page.getByRole('link',{name:'Open pending review queue'}).click();
  await expect(page.getByText('Fictional Own Record',{exact:false})).toHaveCount(0);
  expect((await page.goto(exact(review,hidden)))?.status()).toBe(404);
  expect((await page.goto(exact(review,first)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByText('2026-12-02 to 2026-12-06',{exact:false})).toBeVisible();
  const late=await context.newPage();
  await late.goto(exact(review,first));
  const form=(tab:Page)=>tab.getByRole('form',{name:'Decide exact staff leave request'});
  const choose=(tab:Page)=>form(tab).getByRole('combobox',{name:/Leave decision/});
  for(const tab of [page,late]){
    await choose(tab).selectOption('REJECT');
    await form(tab).getByRole('checkbox').check();
  }
  await choose(page).selectOption('APPROVE');
  await expect(form(page).getByRole('button',{name:'Approve reviewed request'})).toBeDisabled();
  await form(page).getByRole('checkbox').check();
  await form(page).getByRole('button',{name:'Approve reviewed request'}).click();
  await expect(page.getByText('Approved · Revision 1',{exact:false})).toBeVisible();
  await form(late).getByRole('button',{name:'Reject reviewed request'}).click();
  await expect(form(late).getByRole('alert')).toContainText('exact record or revision changed');
  await late.close();
  await page.getByRole('link',{name:'Back to pending requests'}).click();
  await expect(page.getByRole('link',{name:/Fictional First Staff/})).toHaveCount(0);
  await page.getByRole('link',{name:/Fictional Second Staff/}).click();
  await choose(page).selectOption('REJECT');
  await form(page).getByRole('checkbox').check();
  await form(page).getByRole('button',{name:'Reject reviewed request'}).click();
  await expect(page.getByText('Rejected · Revision 1',{exact:false})).toBeVisible();
  const decisions=(await(await request.get(stats)).json()).filter(({tenant,method}:{tenant:string;method:string})=>tenant===review&&method==='PUT');
  expect(decisions.map(({id}:{id:string})=>id)).toEqual([first,second]);
});
