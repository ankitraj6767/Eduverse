import {expect,test,type Page} from '@playwright/test';

const author='dcc79de1-a566-49ab-a240-0f85fb51eb6a',reader='62bbcc9f-c994-4075-a395-142af9d65c4d',
  disabled='79925e7f-458c-4d2c-8f97-04899fb26a98';
const closed='df62e984-fa6c-4982-b3e2-77385dae6ac7',open='514a62ad-6a00-4038-9ec1-b0cc7d3d0a70',
  created='6c5c549f-b9df-40ba-a0f9-e7ad1fadb1a6';
const workspace=(school:string)=>'/workspace/'+school;
const admin=(school:string)=>workspace(school)+'/staff-surveys';
const results=(school:string,id:string)=>admin(school)+'/results/'+id;
const stats='http://127.0.0.1:8024/health/staff-survey-admin';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('separate results grant reads only exact closed survey and labelled unsuppressed histograms',async({page,request})=>{
  await signIn(page);
  await page.goto(workspace(disabled));
  await expect(page.getByRole('link',{name:'Survey administration',exact:true})).toHaveCount(0);
  expect((await page.goto(results(disabled,closed)))?.status()).toBe(404);
  await page.goto(workspace(reader));
  await page.getByRole('link',{name:'Survey administration',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Survey definitions',exact:true})).toHaveCount(0);
  await page.getByLabel('Known survey ID').fill(closed);
  await page.getByRole('button',{name:'Check survey ID'}).click();
  await page.getByRole('link',{name:'View exact closed survey results'}).click();
  await expect(page.getByRole('heading',{name:'Fictional <b>survey</b>',exact:true})).toBeVisible();
  await expect(page.locator('h2 b')).toHaveCount(0);
  const allowed=page.getByRole('region',{name:/Fictional meeting cadence/});
  await expect(allowed.locator('dt')).toHaveText(['Daily','Weekly','Monthly']);
  await expect(allowed.locator('dd')).toHaveText(['6','5','0']);
  const withheld=page.getByRole('region',{name:/Fictional room timing/});
  await expect(withheld.getByText('Counts hidden under the survey privacy rules.')).toBeVisible();
  await expect(withheld.locator('dt,dd')).toHaveCount(0);
  await expect(page.getByText('Confidential, not anonymous.',{exact:false})).toBeVisible();
  expect((await page.goto(results(reader,open)))?.status()).toBe(404);
  expect((await page.goto(admin(reader)+'/'+closed))?.status()).toBe(404);
  expect((await page.goto(results(reader,closed)))?.headers()['cache-control']).toContain('no-store');
  const calls=(await(await request.get(stats)).json()) as {school:string;id?:string;op?:string}[];
  expect(calls.filter(call=>call.school===reader&&call.id!=='capabilities').every(call=>call.op==='results')).toBe(true);
});
test('author reviews complete choice-only drafts and revision-safe permanent publication and closure',async({page,context,request})=>{
  await signIn(page);
  await page.goto(admin(author)+'/new');
  await page.getByLabel('Survey title').fill('Fictional meeting feedback');
  await page.getByLabel('Question 1 prompt').fill('How often to meet?');
  await page.getByLabel('Question 1 choice 1').fill('Daily');
  await page.getByLabel('Question 1 choice 2').fill('daily');
  await expect(page.getByRole('button',{name:'Review draft',exact:true})).toBeDisabled();
  await page.getByLabel('Question 1 choice 2').fill('Weekly');
  await page.getByRole('button',{name:'Add choice to question 1'}).click();
  await page.getByLabel('Question 1 choice 3').fill('Monthly');
  await page.getByRole('button',{name:'Review draft',exact:true}).click();
  const draft=page.getByRole('form',{name:'Save reviewed survey draft'});
  await expect(draft.getByRole('button',{name:'Save reviewed draft'})).toBeDisabled();
  await draft.getByRole('checkbox').check();
  await draft.getByRole('button',{name:'Save reviewed draft'}).click();
  await expect(draft.getByRole('status')).toContainText('Draft saved');
  await draft.getByRole('link',{name:'Open saved draft'}).click();
  const stale=await context.newPage();
  await stale.goto(admin(author)+'/'+created);
  const publish=(tab:Page)=>tab.getByRole('form',{name:'Review survey publication',exact:true});
  await publish(stale).getByRole('checkbox').check();

  const edit=page.getByRole('region',{name:'Edit saved draft'});
  await edit.getByLabel('Question 1 choice 3').fill('Quarterly');
  await edit.getByRole('button',{name:'Review draft',exact:true}).click();
  await draft.getByRole('checkbox').check();
  await draft.getByRole('button',{name:'Save reviewed draft'}).click();
  await expect(draft.getByRole('status')).toContainText('Draft saved');
  await publish(stale).getByRole('button',{name:'Publish reviewed survey'}).click();
  await expect(publish(stale).getByRole('alert')).toContainText('revision');
  await stale.close();
  await draft.getByRole('link',{name:'Open saved draft'}).click();
  await expect(page.getByText('Quarterly',{exact:true})).toBeVisible();
  await publish(page).getByRole('checkbox').check();
  await publish(page).getByRole('button',{name:'Publish reviewed survey'}).click();
  await expect(publish(page).getByRole('status')).toContainText('Survey published in the staff portal');
  await publish(page).getByRole('link',{name:'Reload this survey'}).click();
  await expect(page.getByRole('region',{name:'Edit saved draft'})).toHaveCount(0);
  const close=page.getByRole('form',{name:'Review permanent survey closure',exact:true});
  await close.getByRole('checkbox').check();
  await close.getByRole('button',{name:'Close reviewed survey permanently'}).click();
  await expect(close.getByRole('status')).toContainText('Survey closed permanently');
  await close.getByRole('link',{name:'Reload this survey'}).click();
  await expect(close).toHaveCount(0);
  await expect(page.getByRole('link',{name:'View exact closed survey results'})).toHaveCount(0);
  expect((await page.goto(results(author,created)))?.status()).toBe(404);
  const calls=(await(await request.get(stats)).json()) as {school:string;method:string;op?:string;body?:{state:string;expectedRevision:number}}[];
  expect(calls.filter(call=>call.school===author&&call.method==='PUT'&&call.op==='state').map(call=>call.body))
    .toEqual([{state:'OPEN',expectedRevision:1},{state:'CLOSED',expectedRevision:2}]);
});
