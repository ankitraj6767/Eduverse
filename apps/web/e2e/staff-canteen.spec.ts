import {expect,test,type Page} from '@playwright/test';
const publisher='bda0b535-3670-4830-87f9-efe6c106b116',author='f619ddf3-c66e-4f17-9fc4-e2dae331a491',
  blindAuthor='c5675fe5-61a2-40e6-a430-fb2021545138',blindPublisher='84b8acf8-1f67-46eb-887c-d528a906a6e2',
  off='51b0f7bc-3a8d-4368-9ccc-edb14d8a4447';
const category='65bf68b5-45be-424f-980b-f788529bc787',initial='cfd89597-0897-4044-958c-38168b468eed',other='efb7aa2c-eb4b-47aa-ba0b-bb435a8a905f';
const workspace=(school:string)=>'/workspace/'+school;
const home=(school:string)=>workspace(school)+'/staff-canteen';
const bucket=(school:string)=>home(school)+'/'+category;
const exact=(school:string,id=initial)=>bucket(school)+'/'+id;
const stats='http://127.0.0.1:8024/health/staff-canteen';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('exact publisher sees original snapshots and can publish or withdraw only after review',async({page,context,request})=>{
  await signIn(page);
  await page.goto(workspace(off));
  await expect(page.getByRole('link',{name:'Staff canteen schedules',exact:true})).toHaveCount(0);
  expect((await page.goto(exact(off)))?.status()).toBe(404);
  await page.goto(workspace(publisher));
  await page.getByRole('link',{name:'Staff canteen schedules',exact:true}).click();
  await page.getByRole('link',{name:'Open Fictional lunch menus'}).click();
  await page.getByRole('link',{name:/Menu for 2090-01-11/}).click();
  await expect(page.getByText('Fictional <b>soup</b>',{exact:true})).toBeVisible();
  await expect(page.getByRole('region',{name:/Fictional lunch menu/}).locator('b')).toHaveCount(0);
  const stale=await context.newPage();
  await stale.goto(exact(publisher));
  const publish=(tab:Page)=>tab.getByRole('form',{name:'Publish reviewed menu',exact:true});
  for(const tab of [page,stale]){
    await expect(publish(tab).getByRole('button',{name:'Publish reviewed menu'})).toBeDisabled();
    await publish(tab).getByRole('checkbox').check();
  }
  await publish(page).getByRole('button',{name:'Publish reviewed menu'}).click();
  await expect(publish(page).getByRole('status')).toContainText('published to active school members');
  await publish(stale).getByRole('button',{name:'Publish reviewed menu'}).click();
  await expect(publish(stale).getByRole('alert')).toContainText('revision');
  await stale.close();
  await publish(page).getByRole('link',{name:'Reload exact menu'}).click();
  await expect(page.getByRole('region',{name:'Edit saved menu draft'})).toHaveCount(0);
  const withdraw=page.getByRole('form',{name:'Withdraw reviewed published menu',exact:true});
  await withdraw.getByRole('checkbox').check();
  await withdraw.getByRole('button',{name:'Withdraw reviewed published menu'}).click();
  await expect(withdraw.getByRole('status')).toContainText('withdrawn permanently');

  expect((await page.goto(exact(publisher,other)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByText('Original school serving time: 10:00 to 12:00 (Europe/London)',{exact:true})).toBeVisible();
  await page.goto(home(publisher));
  await page.getByText('Review category changes',{exact:true}).click();
  const categoryForm=page.getByRole('form',{name:'Review category settings for Fictional lunch'});
  await categoryForm.getByLabel('Category label').fill('Fictional midday');
  await categoryForm.getByLabel('New drafts and publication').selectOption('disabled');
  await categoryForm.getByRole('checkbox').check();
  await categoryForm.getByRole('button',{name:'Save reviewed category settings'}).click();
  await expect(categoryForm.getByRole('status')).toContainText('snapshots are unchanged');
  await page.goto(exact(publisher,other));
  await expect(page.getByRole('heading',{name:'Fictional lunch menu for 2090-01-12'})).toBeVisible();
  const trace=await(await request.get(stats)).json() as {school:string;method:string;action?:string;body?:object}[];
  expect(trace.filter(call=>call.school===publisher&&call.method==='PUT'&&call.action==='state').map(call=>call.body))
    .toEqual([{state:'PUBLISHED',expectedRevision:0},{state:'WITHDRAWN',expectedRevision:1}]);
});
test('write-only author creates a reviewed draft without menu reads and exact authors cannot publish',async({page,request})=>{
  await signIn(page);
  await page.goto(home(blindPublisher));
  await expect(page.getByText('Publication needs an exact reviewed schedule.',{exact:false})).toBeVisible();
  expect((await page.goto(exact(blindPublisher)))?.status()).toBe(404);
  await page.goto(bucket(blindAuthor));
  await expect(page.getByRole('link',{name:/Menu for 2090/})).toHaveCount(0);
  const compose=page.getByRole('region',{name:'Draft a menu in Fictional lunch'});
  await compose.getByLabel('Serving date').fill('2090-01-16');
  await compose.getByLabel('Serving start').fill('12:00');
  await compose.getByLabel('Serving end').fill('13:00');
  await compose.getByLabel('Food names, one per line').fill('Fictional rice\nfictional rice');
  await expect(compose.getByRole('button',{name:'Review menu draft'})).toBeDisabled();
  await compose.getByLabel('Food names, one per line').fill('Fictional rice\nFictional lentils');
  await compose.getByRole('button',{name:'Review menu draft'}).click();
  const save=compose.getByRole('form',{name:'Save reviewed menu draft'});
  await expect(save.getByText('2090-01-16 · 12:00 to 13:00 (Asia/Kolkata)',{exact:false})).toBeVisible();
  await save.getByRole('checkbox').check();
  await save.getByRole('button',{name:'Save reviewed menu draft'}).click();
  await expect(save.getByRole('status')).toContainText('not been published');
  await expect(save.getByRole('link',{name:'Open saved menu draft'})).toHaveCount(0);
  expect((await page.goto(exact(blindAuthor)))?.status()).toBe(404);

  await page.goto(exact(author));
  await expect(page.getByRole('form',{name:'Publish reviewed menu',exact:true})).toHaveCount(0);
  const edit=page.getByRole('region',{name:'Edit saved menu draft'});
  await expect(edit.getByLabel('Serving date')).toHaveCount(0);
  await edit.getByLabel('Serving end').fill('13:45');
  await edit.getByRole('button',{name:'Review menu draft'}).click();
  await edit.getByRole('checkbox').check();
  await edit.getByRole('button',{name:'Save reviewed menu draft'}).click();
  await expect(edit.getByRole('status')).toContainText('not been published');
  const trace=await(await request.get(stats)).json() as {school:string;method:string;kind?:string;categoryId?:string;body?:object}[];
  expect(trace.filter(call=>call.school===blindPublisher&&call.categoryId)).toHaveLength(0);
  expect(trace.filter(call=>call.school===blindAuthor&&call.kind?.startsWith('menus')).map(call=>call.method)).toEqual(['POST']);
});
